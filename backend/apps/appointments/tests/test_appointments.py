import datetime
import uuid
from unittest import mock

import pytest
from django.urls import reverse

from apps.appointments.models import Appointment
from apps.care.tests.conftest import make_user

pytestmark = pytest.mark.django_db


def list_url(recipient):
    return reverse("appointment-list", args=[recipient.pk])


def detail_url(recipient, appointment):
    pk = appointment if isinstance(appointment, int) else appointment.pk
    return reverse("appointment-detail", args=[recipient.pk, pk])


def make(recipient, date, **fields):
    return Appointment.objects.create(care_recipient=recipient, date=date, **fields)


def at(iso_utc):
    """Congela "agora" (UTC) para as regras de "hoje"."""
    moment = datetime.datetime.fromisoformat(iso_utc).replace(tzinfo=datetime.UTC)
    return mock.patch("django.utils.timezone.now", return_value=moment)


def dates(response):
    return [item["date"] for item in response.json()]


PAYLOAD = {
    "doctor": "Dr. Carlos Mendes",
    "specialty": "Cardiologista",
    "date": "2026-12-20",
    "time": "14:30",
    "location": "Hospital São Lucas",
    "notes": "Levar exames.",
}


# Autorização ---------------------------------------------------------------------


def test_01_membro_lista_consultas(client_member, maria):
    make(maria, "2026-12-20", doctor="Dr. Carlos")
    response = client_member.get(list_url(maria))
    assert response.status_code == 200
    assert [a["doctor"] for a in response.json()] == ["Dr. Carlos"]


def test_02_sem_vinculo_recebe_404(client_b, maria):
    appointment = make(maria, "2026-12-20")
    assert client_b.get(list_url(maria)).status_code == 404
    assert client_b.post(list_url(maria), PAYLOAD).status_code == 404
    assert client_b.get(detail_url(maria, appointment)).status_code == 404
    assert client_b.patch(detail_url(maria, appointment), {"doctor": "X"}).status_code == 404
    assert client_b.delete(detail_url(maria, appointment)).status_code == 404
    appointment.refresh_from_db()
    assert appointment.doctor == ""


def test_03_membro_comum_cadastra(client_member, member, maria):
    response = client_member.post(list_url(maria), PAYLOAD)
    assert response.status_code == 201
    appointment = Appointment.objects.get(pk=response.json()["id"])
    assert appointment.created_by == member
    assert appointment.care_recipient == maria


def test_04_membro_comum_edita(client_member, maria):
    appointment = make(maria, "2026-12-20", doctor="Dr. Carlos")
    response = client_member.patch(detail_url(maria, appointment), {"status": "realizada"})
    assert response.status_code == 200
    appointment.refresh_from_db()
    assert appointment.status == "realizada"


def test_05_membro_comum_exclui(client_member, maria):
    appointment = make(maria, "2026-12-20")
    assert client_member.delete(detail_url(maria, appointment)).status_code == 204
    assert not Appointment.objects.filter(pk=appointment.pk).exists()


def test_06_conta_de_outra_pessoa_nao_ve_consultas(client_a, client_b, maria, jose):
    make(maria, "2026-12-20", doctor="Consulta da Maria")
    make(jose, "2026-12-21", doctor="Consulta do José")

    assert [a["doctor"] for a in client_a.get(list_url(maria)).json()] == ["Consulta da Maria"]
    assert [a["doctor"] for a in client_b.get(list_url(jose)).json()] == ["Consulta do José"]
    assert client_b.get(list_url(maria)).status_code == 404


def test_07_consulta_de_a_pela_url_de_b_retorna_404(client_b, maria, jose):
    # B tem vínculo com José, mas a consulta é de Maria.
    appointment = make(maria, "2026-12-20", doctor="Dr. Carlos")

    assert client_b.get(detail_url(jose, appointment)).status_code == 404
    assert client_b.patch(detail_url(jose, appointment), {"doctor": "X"}).status_code == 404
    assert client_b.delete(detail_url(jose, appointment)).status_code == 404
    appointment.refresh_from_db()
    assert appointment.doctor == "Dr. Carlos"


def test_404_igual_para_inexistente_e_alheia(client_b, maria, jose):
    alheia = client_b.get(detail_url(jose, make(maria, "2026-12-20")))
    inexistente = client_b.get(detail_url(jose, 999_999))
    assert alheia.status_code == inexistente.status_code == 404
    assert alheia.json() == inexistente.json()


def test_pessoa_inexistente_404(client_a):
    url = reverse("appointment-list", args=[uuid.uuid4()])
    assert client_a.get(url).status_code == 404


def test_exige_autenticacao(api_client, maria):
    assert api_client.get(list_url(maria)).status_code == 401
    assert api_client.post(list_url(maria), PAYLOAD).status_code == 401


def test_quem_sai_do_vinculo_perde_acesso(client_member, member, maria):
    make(maria, "2026-12-20")
    member.care_relationships.all().delete()
    assert client_member.get(list_url(maria)).status_code == 404


def test_pessoa_arquivada_consultas_somente_leitura(client_a, maria):
    appointment = make(maria, "2026-12-20")
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))

    assert client_a.get(list_url(maria)).status_code == 200
    assert client_a.get(detail_url(maria, appointment)).status_code == 200
    assert client_a.post(list_url(maria), PAYLOAD).status_code == 409
    assert client_a.patch(detail_url(maria, appointment), {"doctor": "X"}).status_code == 409
    assert client_a.delete(detail_url(maria, appointment)).status_code == 409


# CRUD -------------------------------------------------------------------------------


def test_08_criar(client_a, user_a, maria):
    response = client_a.post(list_url(maria), PAYLOAD)

    assert response.status_code == 201
    body = response.json()
    assert {k: body[k] for k in PAYLOAD} == PAYLOAD
    assert body["status"] == "agendada"
    assert body["created_by"] == {"id": str(user_a.pk), "full_name": user_a.full_name}
    assert set(body) == {
        "id",
        "doctor",
        "specialty",
        "date",
        "time",
        "location",
        "notes",
        "status",
        "created_by",
        "created_at",
        "updated_at",
    }


def test_criar_so_com_data_como_no_app(client_a, maria):
    response = client_a.post(list_url(maria), {"date": "2026-12-20"})
    assert response.status_code == 201
    body = response.json()
    assert body["time"] is None
    assert body["doctor"] == body["specialty"] == body["location"] == body["notes"] == ""


@pytest.mark.parametrize("vazio", ["", None])
def test_horario_vazio_vira_nulo(client_a, maria, vazio):
    response = client_a.post(list_url(maria), {"date": "2026-12-20", "time": vazio})
    assert response.status_code == 201
    assert response.json()["time"] is None


def test_horario_aceita_segundos_e_responde_hh_mm(client_a, maria):
    response = client_a.post(list_url(maria), {"date": "2026-12-20", "time": "09:05:00"})
    assert response.json()["time"] == "09:05"


def test_09_listar_ordenado_por_data_e_horario(client_a, maria):
    make(maria, "2026-12-22", doctor="C")
    make(maria, "2026-12-20", doctor="B", time=datetime.time(15, 0))
    make(maria, "2026-12-20", doctor="sem horário")
    make(maria, "2026-12-20", doctor="A", time=datetime.time(9, 0))

    doctors = [a["doctor"] for a in client_a.get(list_url(maria)).json()]
    assert doctors == ["A", "B", "sem horário", "C"]


def test_10_detalhe(client_a, maria):
    appointment = make(maria, "2026-12-20", doctor="Dr. Carlos", time=datetime.time(14, 30))
    response = client_a.get(detail_url(maria, appointment))
    assert response.status_code == 200
    assert response.json()["doctor"] == "Dr. Carlos"
    assert response.json()["time"] == "14:30"


def test_11_editar(client_a, maria):
    appointment = make(maria, "2026-12-20", doctor="Dr. Carlos")
    response = client_a.patch(
        detail_url(maria, appointment),
        {"date": "2026-12-27", "time": "10:00", "location": "Clínica Nova", "status": "cancelada"},
    )
    assert response.status_code == 200
    appointment.refresh_from_db()
    assert appointment.date == datetime.date(2026, 12, 27)
    assert appointment.time == datetime.time(10, 0)
    assert appointment.location == "Clínica Nova"
    assert appointment.status == "cancelada"
    assert appointment.doctor == "Dr. Carlos"


def test_editar_pode_remover_horario(client_a, maria):
    appointment = make(maria, "2026-12-20", time=datetime.time(10, 0))
    client_a.patch(detail_url(maria, appointment), {"time": ""})
    appointment.refresh_from_db()
    assert appointment.time is None


def test_12_excluir(client_a, maria):
    appointment = make(maria, "2026-12-20")
    assert client_a.delete(detail_url(maria, appointment)).status_code == 204
    assert client_a.get(detail_url(maria, appointment)).status_code == 404


def test_put_nao_permitido(client_a, maria):
    appointment = make(maria, "2026-12-20")
    assert client_a.put(detail_url(maria, appointment), PAYLOAD).status_code == 405


# Filtros -------------------------------------------------------------------------


@pytest.fixture
def agenda(maria):
    for day in ["2026-12-01", "2026-12-10", "2026-12-20", "2027-01-05"]:
        make(maria, day)
    make(maria, "2026-12-15", status="cancelada")
    return maria


def test_13_filtro_from(client_a, agenda):
    response = client_a.get(list_url(agenda), {"from": "2026-12-15"})
    assert dates(response) == ["2026-12-15", "2026-12-20", "2027-01-05"]


def test_14_filtro_to(client_a, agenda):
    response = client_a.get(list_url(agenda), {"to": "2026-12-10"})
    assert dates(response) == ["2026-12-01", "2026-12-10"]


def test_15_filtro_intervalo_inclusivo(client_a, agenda):
    response = client_a.get(list_url(agenda), {"from": "2026-12-10", "to": "2026-12-20"})
    assert dates(response) == ["2026-12-10", "2026-12-15", "2026-12-20"]


def test_filtro_intervalo_de_um_dia(client_a, agenda):
    response = client_a.get(list_url(agenda), {"from": "2026-12-10", "to": "2026-12-10"})
    assert dates(response) == ["2026-12-10"]


def test_16_filtro_status(client_a, agenda):
    assert dates(client_a.get(list_url(agenda), {"status": "cancelada"})) == ["2026-12-15"]
    assert len(client_a.get(list_url(agenda), {"status": "agendada"}).json()) == 4


def test_17_upcoming_true(client_a, agenda):
    with at("2026-12-12T15:00:00"):
        response = client_a.get(list_url(agenda), {"upcoming": "true"})
    assert dates(response) == ["2026-12-15", "2026-12-20", "2027-01-05"]


def test_18_consulta_de_hoje_aparece_em_upcoming(client_a, agenda):
    with at("2026-12-10T23:00:00"):  # 20h em São Paulo, mesmo dia
        response = client_a.get(list_url(agenda), {"upcoming": "true"})
    assert dates(response)[0] == "2026-12-10"


def test_19_consulta_passada_nao_aparece_em_upcoming(client_a, agenda):
    with at("2026-12-11T12:00:00"):
        upcoming = dates(client_a.get(list_url(agenda), {"upcoming": "true"}))
        past = dates(client_a.get(list_url(agenda), {"upcoming": "false"}))
    assert "2026-12-10" not in upcoming
    assert "2026-12-01" not in upcoming
    assert past == ["2026-12-01", "2026-12-10"]


def test_upcoming_usa_fuso_da_pessoa_e_nao_do_servidor(client_a, maria):
    make(maria, "2026-06-09")
    # 01h UTC do dia 10 = 22h do dia 9 em São Paulo: a consulta do dia 9 é "hoje".
    with at("2026-06-10T01:00:00"):
        assert dates(client_a.get(list_url(maria), {"upcoming": "true"})) == ["2026-06-09"]
        # Para uma pessoa em Lisboa, já é dia 10: a consulta do dia 9 já passou.
        maria.timezone = "Europe/Lisbon"
        maria.save()
        assert dates(client_a.get(list_url(maria), {"upcoming": "true"})) == []


def test_filtros_combinados(client_a, agenda):
    with at("2026-12-12T15:00:00"):
        response = client_a.get(
            list_url(agenda), {"upcoming": "true", "status": "agendada", "to": "2026-12-31"}
        )
    assert dates(response) == ["2026-12-20"]


# Validação ---------------------------------------------------------------------------


@pytest.mark.parametrize("status", ["pendente", "AGENDADA", ""])
def test_20_status_invalido(client_a, maria, status):
    response = client_a.post(list_url(maria), {"date": "2026-12-20", "status": status})
    assert response.status_code == 400
    assert "status" in response.json()


def test_status_invalido_no_filtro(client_a, maria):
    assert client_a.get(list_url(maria), {"status": "pendente"}).status_code == 400


@pytest.mark.parametrize("valor", ["20/12/2026", "2026-13-01", "2026-02-30", "amanhã", ""])
def test_21_data_invalida(client_a, maria, valor):
    response = client_a.post(list_url(maria), {"date": valor})
    assert response.status_code == 400
    assert "date" in response.json()


def test_data_obrigatoria(client_a, maria):
    response = client_a.post(list_url(maria), {"doctor": "Dr. Carlos"})
    assert response.status_code == 400
    assert "date" in response.json()


@pytest.mark.parametrize("valor", ["25:00", "14h30", "2:5pm"])
def test_horario_invalido(client_a, maria, valor):
    response = client_a.post(list_url(maria), {"date": "2026-12-20", "time": valor})
    assert response.status_code == 400
    assert "time" in response.json()


@pytest.mark.parametrize(
    "params",
    [{"from": "20/12/2026"}, {"to": "2026-13-01"}, {"upcoming": "talvez"}],
)
def test_21_filtros_com_valores_invalidos(client_a, maria, params):
    assert client_a.get(list_url(maria), params).status_code == 400


def test_22_from_posterior_a_to(client_a, maria):
    response = client_a.get(list_url(maria), {"from": "2026-12-20", "to": "2026-12-10"})
    assert response.status_code == 400
    assert "from" in response.json()


def test_limites_de_tamanho(client_a, maria):
    response = client_a.post(
        list_url(maria), {"date": "2026-12-20", "doctor": "x" * 151, "notes": "y" * 2001}
    )
    assert response.status_code == 400
    assert {"doctor", "notes"} <= response.json().keys()


def test_23_campos_read_only_nao_trocam_pessoa_nem_autor(client_a, user_a, maria, jose):
    other = make_user("eva@example.com")
    response = client_a.post(
        list_url(maria),
        {
            **PAYLOAD,
            "id": 123456,
            "care_recipient": str(jose.pk),
            "created_by": str(other.pk),
            "created_at": "2000-01-01T00:00:00Z",
        },
    )
    assert response.status_code == 201
    appointment = Appointment.objects.get(pk=response.json()["id"])
    assert appointment.pk != 123456
    assert appointment.care_recipient == maria
    assert appointment.created_by == user_a
    assert appointment.created_at.year != 2000

    client_a.patch(
        detail_url(maria, appointment),
        {"care_recipient": str(jose.pk), "created_by": str(other.pk), "id": 1},
    )
    appointment.refresh_from_db()
    assert appointment.care_recipient == maria
    assert appointment.created_by == user_a


def test_edicao_por_outro_membro_preserva_autor(client_member, user_a, maria):
    appointment = make(maria, "2026-12-20", created_by=user_a)
    client_member.patch(detail_url(maria, appointment), {"doctor": "Outro"})
    appointment.refresh_from_db()
    assert appointment.created_by == user_a
