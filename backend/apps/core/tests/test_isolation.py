"""Isolamento entre contas em TODAS as rotas por pessoa cuidada.

Varredura única (etapa 14), além dos testes de cada feature:
- conta sem vínculo recebe 404 em qualquer método, com a mesma resposta de
  uma pessoa inexistente (não dá para inferir que a pessoa existe);
- trocar na URL o id de um item (medicamento, consulta, medição...) por um
  de outra pessoa também dá 404, mesmo com vínculo com a pessoa da URL;
- nada é criado, alterado ou apagado nessas tentativas.
"""

import datetime
import uuid

import pytest
from django.utils import timezone

from apps.appointments.models import Appointment
from apps.care.models import CareRelationship, EmergencyContact
from apps.health.models import HealthIndicator
from apps.medications.models import Medication, MedicationIntake, MedicationSchedule
from apps.nutrition.models import FoodRecord, HydrationRecord, MealPlanItem
from apps.reports.services import generate_report

TODAY = datetime.date(2026, 11, 20)


def _seed(recipient, user):
    """Um item de cada tipo para [recipient]; devolve os ids."""
    medication = Medication.objects.create(
        care_recipient=recipient, name="Losartana", dosage="50mg", frequency="diariamente"
    )
    schedule = MedicationSchedule.objects.create(medication=medication, time=datetime.time(8))
    intake = MedicationIntake.objects.create(
        medication=medication,
        schedule=schedule,
        date=TODAY,
        scheduled_time=schedule.time,
        taken_at=timezone.now(),
    )
    plan = MealPlanItem.objects.create(care_recipient=recipient, meal_type="almoco", name="Almoço")
    report = generate_report(recipient, TODAY, TODAY, ["consultas"], user=user)
    return {
        "recipient": recipient.pk,
        "contact": EmergencyContact.objects.create(
            care_recipient=recipient, name="Ana", phone="11987654321"
        ).pk,
        "relationship": CareRelationship.objects.get(care_recipient=recipient, user=user).pk,
        "appointment": Appointment.objects.create(care_recipient=recipient, date=TODAY).pk,
        "medication": medication.pk,
        "schedule": schedule.pk,
        "intake": intake.pk,
        "indicator": HealthIndicator.objects.create(
            care_recipient=recipient, type="weight", measured_at=timezone.now(), value=60
        ).pk,
        "plan": plan.pk,
        "food": FoodRecord.objects.create(care_recipient=recipient, date=TODAY, name="Lanche").pk,
        "hydration": HydrationRecord.objects.create(
            care_recipient=recipient, amount_ml=200, recorded_at=timezone.now()
        ).pk,
        "report": report.pk,
    }


def _routes(ids, recipient=None):
    """(método, URL, corpo) de todas as rotas por pessoa, com os itens de
    [ids] e a pessoa [recipient] (padrão: a dona dos itens)."""
    base = f"/api/v1/care-recipients/{recipient or ids['recipient']}/"
    med = f"{base}medications/{ids['medication']}/"
    return [
        ("get", base, None),
        ("patch", base, {"full_name": "Invasor"}),
        ("post", f"{base}archive/", None),
        ("get", f"{base}emergency-contacts/", None),
        ("post", f"{base}emergency-contacts/", {"name": "X", "phone": "11987654321"}),
        ("patch", f"{base}emergency-contacts/{ids['contact']}/", {"name": "X"}),
        ("delete", f"{base}emergency-contacts/{ids['contact']}/", None),
        ("get", f"{base}relationships/", None),
        ("patch", f"{base}relationships/{ids['relationship']}/", {"can_manage": False}),
        ("delete", f"{base}relationships/{ids['relationship']}/", None),
        ("get", f"{base}appointments/", None),
        ("post", f"{base}appointments/", {"date": "2026-11-21"}),
        ("get", f"{base}appointments/{ids['appointment']}/", None),
        ("patch", f"{base}appointments/{ids['appointment']}/", {"doctor": "X"}),
        ("delete", f"{base}appointments/{ids['appointment']}/", None),
        ("get", f"{base}medications/", None),
        ("post", f"{base}medications/", {"name": "X", "dosage": "1", "frequency": "diariamente"}),
        ("get", f"{base}medications/today/", None),
        ("get", med, None),
        ("patch", med, {"name": "X"}),
        ("delete", med, None),
        ("get", f"{med}schedules/", None),
        ("post", f"{med}schedules/", {"time": "21:00"}),
        ("delete", f"{med}schedules/{ids['schedule']}/", None),
        ("get", f"{med}intakes/", None),
        ("post", f"{med}intakes/", {"schedule": ids["schedule"]}),
        ("delete", f"{med}intakes/{ids['intake']}/", None),
        ("get", f"{base}indicators/", None),
        (
            "post",
            f"{base}indicators/",
            {"type": "weight", "measured_at": "2026-11-20T08:00:00Z", "value": 1},
        ),
        ("get", f"{base}indicators/{ids['indicator']}/", None),
        ("patch", f"{base}indicators/{ids['indicator']}/", {"value": 2}),
        ("delete", f"{base}indicators/{ids['indicator']}/", None),
        ("get", f"{base}nutrition/today/", None),
        ("get", f"{base}nutrition/meal-plan/", None),
        ("post", f"{base}nutrition/meal-plan/", {"meal_type": "jantar", "name": "X"}),
        ("get", f"{base}nutrition/meal-plan/{ids['plan']}/", None),
        ("patch", f"{base}nutrition/meal-plan/{ids['plan']}/", {"name": "X"}),
        ("delete", f"{base}nutrition/meal-plan/{ids['plan']}/", None),
        ("get", f"{base}nutrition/food-records/", None),
        ("post", f"{base}nutrition/food-records/", {"meal_plan_item": ids["plan"]}),
        ("get", f"{base}nutrition/food-records/{ids['food']}/", None),
        ("patch", f"{base}nutrition/food-records/{ids['food']}/", {"name": "X"}),
        ("delete", f"{base}nutrition/food-records/{ids['food']}/", None),
        ("get", f"{base}nutrition/hydration/", None),
        ("post", f"{base}nutrition/hydration/", {"amount_ml": 200}),
        ("get", f"{base}nutrition/hydration/{ids['hydration']}/", None),
        ("patch", f"{base}nutrition/hydration/{ids['hydration']}/", {"amount_ml": 1}),
        ("delete", f"{base}nutrition/hydration/{ids['hydration']}/", None),
        ("get", f"{base}today/", None),
        ("get", f"{base}reports/", None),
        ("post", f"{base}reports/", {"from": "2026-11-01", "to": "2026-11-30"}),
        ("get", f"{base}reports/{ids['report']}/", None),
        ("get", f"{base}reports/{ids['report']}/download/", None),
    ]


def _snapshot():
    """Quantos registros de cada tipo existem (para provar que nada mudou)."""
    models = [
        CareRelationship,
        EmergencyContact,
        Appointment,
        Medication,
        MedicationSchedule,
        MedicationIntake,
        HealthIndicator,
        MealPlanItem,
        FoodRecord,
        HydrationRecord,
    ]
    return {m.__name__: list(m.objects.order_by("pk").values()) for m in models}


@pytest.fixture
def seeded(maria, user_a, jose, user_b):
    return _seed(maria, user_a), _seed(jose, user_b)


def test_conta_sem_vinculo_recebe_404_em_todas_as_rotas(client_b, seeded):
    ids_maria, _ = seeded
    before = _snapshot()
    routes = _routes(ids_maria)
    assert len(routes) >= 50
    for method, url, body in routes:
        response = getattr(client_b, method)(url, body, format="json")
        assert response.status_code == 404, (method, url, response.status_code)
    assert _snapshot() == before


def test_404_igual_ao_de_pessoa_inexistente(client_b, seeded):
    """Mesma resposta para pessoa alheia e pessoa que não existe."""
    ids_maria, _ = seeded
    missing = {**ids_maria, "recipient": uuid.uuid4()}
    for (method, url, body), (_, missing_url, _) in zip(
        _routes(ids_maria), _routes(missing), strict=True
    ):
        alheia = getattr(client_b, method)(url, body, format="json")
        inexistente = getattr(client_b, method)(missing_url, body, format="json")
        assert (alheia.status_code, alheia.content) == (
            inexistente.status_code,
            inexistente.content,
        ), (method, url)


def test_ids_de_outra_pessoa_na_url_da_minha_pessoa(client_b, seeded):
    """B tem vínculo com José, mas os itens da URL são de Maria → 404."""
    ids_maria, ids_jose = seeded
    before = _snapshot()
    mixed = _routes(ids_maria, recipient=ids_jose["recipient"])
    checked = 0
    for (method, url, body), (_, own_url, own_body) in zip(mixed, _routes(ids_jose), strict=True):
        if (url, body) == (own_url, own_body):
            continue  # rota sem item de Maria: é só da pessoa de B
        response = getattr(client_b, method)(url, body, format="json")
        checked += 1
        if url != own_url:  # item alheio na URL
            assert response.status_code == 404, (method, url, response.status_code)
        else:  # item alheio no corpo (ex.: `meal_plan_item` de Maria)
            assert response.status_code == 400, (method, url, response.status_code)
    assert checked >= 30
    assert _snapshot() == before


def test_nao_uuid_na_url_e_404(client_b):
    assert client_b.get("/api/v1/care-recipients/123/").status_code == 404
    assert client_b.get("/api/v1/care-recipients/abc/medications/").status_code == 404
