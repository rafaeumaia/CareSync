import pytest
from django.urls import reverse

from apps.care.tests.conftest import make_user
from apps.medications.models import Medication, MedicationSchedule

from .conftest import make_medication

pytestmark = pytest.mark.django_db


def list_url(recipient):
    return reverse("medication-list", args=[recipient.pk])


def detail_url(recipient, medication):
    pk = medication if isinstance(medication, int) else medication.pk
    return reverse("medication-detail", args=[recipient.pk, pk])


def schedules_url(recipient, medication):
    return reverse("medication-schedule-list", args=[recipient.pk, medication.pk])


def schedule_url(recipient, medication, schedule):
    return reverse("medication-schedule-detail", args=[recipient.pk, medication.pk, schedule.pk])


def times(body):
    return [s["time"] for s in body["schedules"]]


PAYLOAD = {
    "name": "Metformina",
    "dosage": "850mg",
    "frequency": "2x_dia",
    "schedules": [{"time": "20:00"}, {"time": "08:00"}],
}


# CRUD ---------------------------------------------------------------------------


def test_01_membro_lista(client_member, maria, losartana):
    response = client_member.get(list_url(maria))
    assert response.status_code == 200
    body = response.json()
    assert [m["name"] for m in body] == ["Losartana"]
    assert times(body[0]) == ["08:00", "20:00"]


def test_02_sem_vinculo_404(client_b, maria, losartana):
    assert client_b.get(list_url(maria)).status_code == 404
    assert client_b.post(list_url(maria), PAYLOAD).status_code == 404
    assert client_b.get(detail_url(maria, losartana)).status_code == 404
    assert client_b.patch(detail_url(maria, losartana), {"name": "X"}).status_code == 404
    assert client_b.delete(detail_url(maria, losartana)).status_code == 404
    losartana.refresh_from_db()
    assert losartana.name == "Losartana" and losartana.is_active


def test_03_criar(client_member, member, maria):
    response = client_member.post(list_url(maria), PAYLOAD)

    assert response.status_code == 201
    body = response.json()
    assert body["name"] == "Metformina"
    assert body["dosage"] == "850mg"
    assert body["frequency"] == "2x_dia"
    assert body["is_active"] is True
    assert times(body) == ["08:00", "20:00"]
    assert body["created_by"] == {"id": str(member.pk), "full_name": member.full_name}
    medication = Medication.objects.get(pk=body["id"])
    assert medication.care_recipient == maria
    assert medication.created_by == member


def test_criar_sem_horarios(client_a, maria):
    response = client_a.post(
        list_url(maria),
        {"name": "Paracetamol", "dosage": "750mg", "frequency": "quando_necessario"},
    )
    assert response.status_code == 201
    assert response.json()["schedules"] == []


def test_04_detalhe(client_a, maria, losartana):
    response = client_a.get(detail_url(maria, losartana))
    assert response.status_code == 200
    body = response.json()
    assert body["id"] == losartana.pk
    assert times(body) == ["08:00", "20:00"]
    assert set(body) == {
        "id",
        "name",
        "dosage",
        "frequency",
        "is_active",
        "schedules",
        "created_by",
        "created_at",
        "updated_at",
    }


def test_05_editar(client_member, maria, losartana):
    response = client_member.patch(
        detail_url(maria, losartana), {"dosage": "100mg", "frequency": "3x_dia"}
    )
    assert response.status_code == 200
    losartana.refresh_from_db()
    assert losartana.dosage == "100mg"
    assert losartana.frequency == "3x_dia"
    assert losartana.name == "Losartana"


def test_editar_nao_mexe_nos_horarios(client_a, maria, losartana):
    response = client_a.patch(detail_url(maria, losartana), {"schedules": ["10:00"]})
    assert response.status_code == 200
    assert times(response.json()) == ["08:00", "20:00"]


def test_06_delete_desativa_e_preserva(client_member, maria, losartana):
    response = client_member.delete(detail_url(maria, losartana))

    assert response.status_code == 204
    losartana.refresh_from_db()
    assert losartana.is_active is False
    assert losartana.schedules.count() == 2
    # Sai da lista padrão, aparece em active=false e continua acessível.
    assert client_member.get(list_url(maria)).json() == []
    inactive = client_member.get(list_url(maria), {"active": "false"}).json()
    assert [m["id"] for m in inactive] == [losartana.pk]
    assert client_member.get(detail_url(maria, losartana)).status_code == 200


def test_delete_duas_vezes_e_reativar(client_a, maria, losartana):
    assert client_a.delete(detail_url(maria, losartana)).status_code == 204
    assert client_a.delete(detail_url(maria, losartana)).status_code == 204
    response = client_a.patch(detail_url(maria, losartana), {"is_active": True})
    assert response.status_code == 200
    assert response.json()["is_active"] is True


def test_put_nao_permitido(client_a, maria, losartana):
    assert client_a.put(detail_url(maria, losartana), PAYLOAD).status_code == 405


def test_07_nao_mistura_pessoas(client_a, client_b, maria, jose, losartana):
    calcio = make_medication(jose, "Cálcio")

    assert [m["name"] for m in client_a.get(list_url(maria)).json()] == ["Losartana"]
    assert [m["name"] for m in client_b.get(list_url(jose)).json()] == ["Cálcio"]
    # Medicamento da Maria pela URL do José (B tem vínculo com José): 404.
    assert client_b.get(detail_url(jose, losartana)).status_code == 404
    assert client_b.patch(detail_url(jose, losartana), {"name": "X"}).status_code == 404
    assert client_b.delete(detail_url(jose, losartana)).status_code == 404
    # E o do José pela URL da Maria, por A.
    assert client_a.get(detail_url(maria, calcio)).status_code == 404


def test_404_igual_para_inexistente_e_alheio(client_b, maria, jose, losartana):
    alheio = client_b.get(detail_url(jose, losartana))
    inexistente = client_b.get(detail_url(jose, 999_999))
    assert alheio.status_code == inexistente.status_code == 404
    assert alheio.json() == inexistente.json()


def test_08_pessoa_arquivada_bloqueia_escrita(client_a, maria, losartana):
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    schedule = losartana.schedules.first()

    assert client_a.get(list_url(maria)).status_code == 200
    assert client_a.get(detail_url(maria, losartana)).status_code == 200
    assert client_a.get(schedules_url(maria, losartana)).status_code == 200
    assert client_a.post(list_url(maria), PAYLOAD).status_code == 409
    assert client_a.patch(detail_url(maria, losartana), {"name": "X"}).status_code == 409
    assert client_a.delete(detail_url(maria, losartana)).status_code == 409
    assert client_a.post(schedules_url(maria, losartana), {"time": "12:00"}).status_code == 409
    assert client_a.delete(schedule_url(maria, losartana, schedule)).status_code == 409
    losartana.refresh_from_db()
    assert losartana.is_active and losartana.schedules.count() == 2


def test_exige_autenticacao(api_client, maria):
    assert api_client.get(list_url(maria)).status_code == 401


# Validação ----------------------------------------------------------------------


@pytest.mark.parametrize(
    ("campo", "valor"),
    [
        ("name", ""),
        ("name", "   "),
        ("dosage", ""),
        ("frequency", "Diariamente"),
        ("frequency", "4x_dia"),
        ("schedules", [{"time": "25:00"}]),
        ("schedules", [{"time": "8h"}]),
        ("schedules", ["08:00"]),
        ("schedules", "08:00"),
    ],
)
def test_validacao_do_cadastro(client_a, maria, campo, valor):
    response = client_a.post(list_url(maria), {**PAYLOAD, campo: valor}, format="json")
    assert response.status_code == 400
    assert campo in response.json()
    assert not Medication.objects.exists()


def test_campos_obrigatorios(client_a, maria):
    response = client_a.post(list_url(maria), {})
    assert response.status_code == 400
    assert {"name", "dosage", "frequency"} <= response.json().keys()


def test_11_horario_duplicado_no_cadastro(client_a, maria):
    response = client_a.post(
        list_url(maria), {**PAYLOAD, "schedules": [{"time": "08:00"}, {"time": "08:00:00"}]}
    )
    assert response.status_code == 400
    assert "schedules" in response.json()
    assert not Medication.objects.exists()


def test_campos_do_servidor_ignorados(client_a, user_a, maria, jose):
    other = make_user("eva@example.com")
    response = client_a.post(
        list_url(maria),
        {
            **PAYLOAD,
            "id": 999,
            "care_recipient": str(jose.pk),
            "created_by": str(other.pk),
            "created_at": "2000-01-01T00:00:00Z",
            "is_active": False,
        },
    )
    assert response.status_code == 201
    medication = Medication.objects.get(pk=response.json()["id"])
    assert medication.pk != 999
    assert medication.care_recipient == maria
    assert medication.created_by == user_a
    assert medication.is_active is True
    assert medication.created_at.year != 2000

    client_a.patch(
        detail_url(maria, medication),
        {"care_recipient": str(jose.pk), "created_by": str(other.pk)},
    )
    medication.refresh_from_db()
    assert medication.care_recipient == maria
    assert medication.created_by == user_a


def test_filtro_active_invalido(client_a, maria):
    assert client_a.get(list_url(maria), {"active": "talvez"}).status_code == 400


# Horários -----------------------------------------------------------------------


def test_09_10_varios_horarios_ordenados(client_a, maria):
    medication = make_medication(maria, times=("21:00", "07:30", "13:00"))
    response = client_a.get(schedules_url(maria, medication))
    assert response.status_code == 200
    assert [s["time"] for s in response.json()] == ["07:30", "13:00", "21:00"]


def test_12_adicionar_horario(client_member, maria, losartana):
    response = client_member.post(schedules_url(maria, losartana), {"time": "14:00"})
    assert response.status_code == 201
    assert response.json()["time"] == "14:00"
    detail = client_member.get(detail_url(maria, losartana)).json()
    assert times(detail) == ["08:00", "14:00", "20:00"]


def test_11_horario_duplicado_recusado(client_a, maria, losartana):
    response = client_a.post(schedules_url(maria, losartana), {"time": "08:00"})
    assert response.status_code == 400
    assert "time" in response.json()
    assert losartana.schedules.count() == 2


def test_mesmo_horario_em_medicamentos_diferentes(client_a, maria, losartana):
    outro = make_medication(maria, "Metformina")
    assert client_a.post(schedules_url(maria, outro), {"time": "08:00"}).status_code == 201


@pytest.mark.parametrize("valor", ["", "24:00", "8:5", "manhã"])
def test_horario_invalido(client_a, maria, losartana, valor):
    response = client_a.post(schedules_url(maria, losartana), {"time": valor})
    assert response.status_code == 400


def test_13_remover_horario(client_member, maria, losartana):
    schedule = losartana.schedules.get(time="08:00")
    response = client_member.delete(schedule_url(maria, losartana, schedule))
    assert response.status_code == 204
    assert not MedicationSchedule.objects.filter(pk=schedule.pk).exists()
    assert client_member.delete(schedule_url(maria, losartana, schedule)).status_code == 404


def test_14_horario_de_outro_medicamento_404(client_a, client_b, maria, jose, losartana):
    outro = make_medication(maria, "Metformina", times=("09:00",))
    schedule = outro.schedules.get()

    # Horário da Metformina pela URL da Losartana.
    assert client_a.delete(schedule_url(maria, losartana, schedule)).status_code == 404
    assert MedicationSchedule.objects.filter(pk=schedule.pk).exists()
    # Horários da Maria pelas URLs do José.
    calcio = make_medication(jose, "Cálcio")
    assert client_b.get(schedules_url(jose, losartana)).status_code == 404
    assert client_b.delete(schedule_url(jose, calcio, schedule)).status_code == 404
    assert client_b.post(schedules_url(maria, losartana), {"time": "10:00"}).status_code == 404
