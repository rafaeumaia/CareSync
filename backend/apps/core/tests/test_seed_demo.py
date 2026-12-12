"""Comando `seed_demo`: pessoa cuidada fictícia para demonstração."""

import io

import pytest
from django.core.management import CommandError, call_command
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.appointments.models import Appointment, AppointmentStatus
from apps.care.models import CareRecipient, CareRelationship, EmergencyContact
from apps.care.services import create_care_recipient
from apps.core.management.commands.seed_demo import DEMO_MARKER
from apps.health.models import HealthIndicator
from apps.medications.models import Medication, MedicationIntake, MedicationSchedule
from apps.nutrition.models import FoodRecord, HydrationRecord, MealPlanItem


def _seed(email="maria@example.com"):
    out = io.StringIO()
    call_command("seed_demo", "--email", email, stdout=out)
    return out.getvalue()


def _demo(user):
    return CareRecipient.objects.for_user(user).get(medical_notes__contains=DEMO_MARKER)


def _counts(recipient):
    return {
        "contatos": EmergencyContact.objects.filter(care_recipient=recipient).count(),
        "consultas": Appointment.objects.filter(care_recipient=recipient).count(),
        "medicamentos": Medication.objects.filter(care_recipient=recipient).count(),
        "horarios": MedicationSchedule.objects.filter(medication__care_recipient=recipient).count(),
        "tomadas": MedicationIntake.objects.filter(medication__care_recipient=recipient).count(),
        "indicadores": HealthIndicator.objects.filter(care_recipient=recipient).count(),
        "plano": MealPlanItem.objects.filter(care_recipient=recipient).count(),
        "refeicoes": FoodRecord.objects.filter(care_recipient=recipient).count(),
        "agua": HydrationRecord.objects.filter(care_recipient=recipient).count(),
    }


def _client(user):
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {RefreshToken.for_user(user).access_token}")
    return client


def test_conta_inexistente_da_erro_e_nao_cria_nada(db):
    with pytest.raises(CommandError, match="Nenhuma conta"):
        _seed("ninguem@example.com")
    assert CareRecipient.objects.count() == 0


def test_cria_a_pessoa_demo_com_vinculo_de_gestao(user):
    output = _seed("  Maria@Example.com ")  # e-mail normalizado como no login
    recipient = _demo(user)
    assert recipient.full_name == "Maria da Silva Santos"
    assert str(recipient.birth_date) == "1948-05-14"
    assert recipient.timezone == "America/Sao_Paulo"
    assert recipient.daily_water_goal_ml == 2000
    relationship = CareRelationship.objects.get(user=user, care_recipient=recipient)
    assert relationship.can_manage is True
    assert relationship.role == user.user_type
    assert "Demo CareSync criada com sucesso." in output
    assert "criada" in output


def test_dados_principais(user):
    _seed()
    recipient = _demo(user)
    assert _counts(recipient) == {
        "contatos": 2,
        "consultas": 3,
        "medicamentos": 3,
        "horarios": 4,
        "tomadas": 2,
        "indicadores": 33,
        "plano": 4,
        "refeicoes": 26,
        "agua": 12,
    }
    contacts = list(EmergencyContact.objects.filter(care_recipient=recipient))
    assert [(c.name, c.relationship, c.phone) for c in contacts] == [
        ("Ana Silva", "Filha", "24999112233"),
        ("Carlos Silva", "Filho", "24998223344"),
    ]
    today = recipient.today()
    statuses = {
        (a.doctor, a.status, (a.date - today).days)
        for a in Appointment.objects.filter(care_recipient=recipient)
    }
    assert ("Dr. Ricardo Almeida", AppointmentStatus.AGENDADA, 5) in statuses
    assert ("Dra. Fernanda Costa", AppointmentStatus.AGENDADA, 20) in statuses
    assert any(s == AppointmentStatus.REALIZADA and d < 0 for _, s, d in statuses)


def test_rodar_de_novo_nao_duplica(user):
    _seed()
    recipient = _demo(user)
    first = _counts(recipient)
    output = _seed()
    assert CareRecipient.objects.for_user(user).count() == 1
    assert _demo(user).pk == recipient.pk
    assert _counts(recipient) == first
    assert "reutilizada" in output


def test_nao_toca_outras_pessoas_da_conta(user):
    other = create_care_recipient(user=user, full_name="Pessoa Real", birth_date="1950-01-01")
    Appointment.objects.create(care_recipient=other, date="2026-01-01", doctor="Dr. X")
    Medication.objects.create(
        care_recipient=other, name="Remédio", dosage="1", frequency="diariamente"
    )
    _seed()
    _seed()
    assert Appointment.objects.filter(care_recipient=other).count() == 1
    assert Medication.objects.filter(care_recipient=other).count() == 1
    assert CareRecipient.objects.for_user(user).count() == 2


def test_demo_arquivada_e_reutilizada_e_desarquivada(user):
    _seed()
    recipient = _demo(user)
    client = _client(user)
    client.post(reverse("care-recipient-archive", args=[recipient.pk]))
    _seed()
    recipient.refresh_from_db()
    assert recipient.archived_at is None
    assert CareRecipient.objects.for_user(user).count() == 1


def test_dashboard_consulta_os_dados_da_demo(user):
    _seed()
    recipient = _demo(user)
    response = _client(user).get(f"/api/v1/care-recipients/{recipient.pk}/today/")
    assert response.status_code == 200
    data = response.json()
    assert data["care_recipient"]["full_name"] == "Maria da Silva Santos"
    assert data["appointments"]["next"]["doctor"] == "Dr. Ricardo Almeida"
    assert data["appointments"]["next"]["days_until"] == 5
    # Doses de hoje: algumas tomadas, pelo menos uma pendente.
    medications = data["medications"]
    assert medications["count"] == 3
    assert medications["doses_total"] == 4
    assert 0 < medications["doses_taken"] < medications["doses_total"]
    assert data["nutrition"]["meals_total"] == 4
    assert data["nutrition"]["meals_completed"] == 2
    assert data["hydration"]["consumed_ml"] == 1000
    assert data["hydration"]["goal_ml"] == 2000
    assert all(
        data["indicators"][kind] for kind in ("pressure", "glucose", "temperature", "weight")
    )


def test_periodos_dos_graficos_tem_dados(user):
    """7 dias e 30 dias têm medições diferentes (filtros demonstráveis)."""
    _seed()
    recipient = _demo(user)
    client = _client(user)
    today = recipient.today()
    url = f"/api/v1/care-recipients/{recipient.pk}/indicators/"

    def count(days):
        start = today.toordinal() - (days - 1)
        from_ = type(today).fromordinal(start).isoformat()
        return len(client.get(url, {"from": from_, "to": today.isoformat()}).json())

    assert 0 < count(7) < count(30) < count(90)
