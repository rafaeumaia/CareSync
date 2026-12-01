"""Frequência x horários: a frequência descreve a recorrência; os horários
concretos vêm sempre de `MedicationSchedule`."""

import datetime

import pytest
from django.urls import reverse

from apps.medications.models import Medication, MedicationIntake, MedicationSchedule

from .conftest import at, make_medication

pytestmark = pytest.mark.django_db

# 01/12/2026 é terça-feira (weekday ISO 2); 15h em São Paulo.
TERCA = "2026-12-01T18:00:00"


def list_url(recipient):
    return reverse("medication-list", args=[recipient.pk])


def detail_url(recipient, medication):
    return reverse("medication-detail", args=[recipient.pk, medication.pk])


def schedules_url(recipient, medication):
    return reverse("medication-schedule-list", args=[recipient.pk, medication.pk])


def intakes_url(recipient, medication):
    return reverse("medication-intake-list", args=[recipient.pk, medication.pk])


def today(client, recipient):
    return client.get(reverse("medication-today", args=[recipient.pk])).json()


def doses_of(body, name):
    return next(m["doses"] for m in body["medications"] if m["name"] == name)


# Várias vezes ao dia ------------------------------------------------------------------


@pytest.mark.parametrize("frequency", ["2x_dia", "3x_dia", "diariamente"])
def test_horarios_nao_sao_presumidos(client_a, maria, frequency):
    # 2x/3x ao dia não geram horários automaticamente nem exigem a quantidade.
    response = client_a.post(
        list_url(maria), {"name": "Metformina", "dosage": "850mg", "frequency": frequency}
    )
    assert response.status_code == 201
    assert response.json()["schedules"] == []
    assert not MedicationSchedule.objects.exists()


def test_2x_ao_dia_com_os_horarios_reais(client_a, maria):
    response = client_a.post(
        list_url(maria),
        {
            "name": "Metformina",
            "dosage": "850mg",
            "frequency": "2x_dia",
            "schedules": [{"time": "20:00"}, {"time": "08:00"}],
        },
        format="json",
    )
    body = response.json()
    assert [(s["weekday"], s["time"]) for s in body["schedules"]] == [
        (None, "08:00"),
        (None, "20:00"),
    ]
    with at(TERCA):
        doses = doses_of(today(client_a, maria), "Metformina")
    assert [d["time"] for d in doses] == ["08:00", "20:00"]


@pytest.mark.parametrize("frequency", ["diariamente", "2x_dia", "3x_dia", "quando_necessario"])
def test_nao_semanais_recusam_dia_da_semana(client_a, maria, frequency):
    response = client_a.post(
        list_url(maria),
        {
            "name": "X",
            "dosage": "1mg",
            "frequency": frequency,
            "schedules": [{"weekday": 1, "time": "08:00"}],
        },
        format="json",
    )
    assert response.status_code == 400
    assert "schedules" in response.json()
    medication = make_medication(maria, "Y", frequency=frequency)
    response = client_a.post(schedules_url(maria, medication), {"weekday": 1, "time": "08:00"})
    assert response.status_code == 400
    assert "weekday" in response.json()


# Semanalmente ----------------------------------------------------------------------


@pytest.fixture
def alendronato(maria):
    """Semanal: segunda e quinta às 08:00."""
    return make_medication(
        maria, "Alendronato", frequency="semanalmente", times=((4, "08:00"), (1, "08:00"))
    )


def test_semanal_exige_dia_da_semana(client_a, maria):
    response = client_a.post(
        list_url(maria),
        {
            "name": "Alendronato",
            "dosage": "70mg",
            "frequency": "semanalmente",
            "schedules": [{"time": "08:00"}],
        },
        format="json",
    )
    assert response.status_code == 400
    assert "schedules" in response.json()
    assert not Medication.objects.exists()


def test_semanal_com_dias_e_ordem(client_a, maria):
    response = client_a.post(
        list_url(maria),
        {
            "name": "Alendronato",
            "dosage": "70mg",
            "frequency": "semanalmente",
            "schedules": [{"weekday": 4, "time": "08:00"}, {"weekday": 1, "time": "08:00"}],
        },
        format="json",
    )
    assert response.status_code == 201
    assert [(s["weekday"], s["time"]) for s in response.json()["schedules"]] == [
        (1, "08:00"),
        (4, "08:00"),
    ]


@pytest.mark.parametrize("weekday", [0, 8, "segunda"])
def test_dia_da_semana_invalido(client_a, maria, alendronato, weekday):
    response = client_a.post(
        schedules_url(maria, alendronato), {"weekday": weekday, "time": "09:00"}
    )
    assert response.status_code == 400
    assert "weekday" in response.json()


def test_semanal_adicionar_horario(client_a, maria, alendronato):
    assert client_a.post(schedules_url(maria, alendronato), {"time": "09:00"}).status_code == 400
    # Mesmo horário em outro dia é permitido; no mesmo dia, repetido.
    ok = client_a.post(schedules_url(maria, alendronato), {"weekday": 6, "time": "08:00"})
    repeated = client_a.post(schedules_url(maria, alendronato), {"weekday": 1, "time": "08:00"})
    assert ok.status_code == 201
    assert repeated.status_code == 400


def test_hoje_so_mostra_semanal_do_dia(client_a, maria, alendronato):
    with at(TERCA):
        assert doses_of(today(client_a, maria), "Alendronato") == []
    with at("2026-12-03T18:00:00"):  # quinta
        doses = doses_of(today(client_a, maria), "Alendronato")
    assert [d["time"] for d in doses] == ["08:00"]


def test_tomada_semanal_precisa_ser_do_dia(client_a, maria, alendronato):
    monday = alendronato.schedules.get(weekday=1)
    with at(TERCA):
        wrong_day = client_a.post(intakes_url(maria, alendronato), {"schedule": monday.pk})
        right_day = client_a.post(
            intakes_url(maria, alendronato), {"schedule": monday.pk, "date": "2026-11-30"}
        )
    assert wrong_day.status_code == 400
    assert "schedule" in wrong_day.json()
    assert right_day.status_code == 201
    assert right_day.json()["date"] == "2026-11-30"


def test_mudar_frequencia_exige_horarios_compativeis(client_a, maria, alendronato):
    # Semanal → diariamente com horários de segunda/quinta: recusa.
    response = client_a.patch(detail_url(maria, alendronato), {"frequency": "diariamente"})
    assert response.status_code == 400
    assert "frequency" in response.json()

    # Sem horários, a mudança é livre; depois os novos horários seguem a regra.
    alendronato.schedules.all().delete()
    assert (
        client_a.patch(detail_url(maria, alendronato), {"frequency": "diariamente"}).status_code
        == 200
    )
    assert client_a.post(schedules_url(maria, alendronato), {"time": "08:00"}).status_code == 201

    diaria = make_medication(maria, "Losartana", times=("08:00",))
    response = client_a.patch(detail_url(maria, diaria), {"frequency": "semanalmente"})
    assert response.status_code == 400
    # Entre frequências diárias a mudança é livre.
    assert client_a.patch(detail_url(maria, diaria), {"frequency": "2x_dia"}).status_code == 200


def test_me_inclui_dia_da_semana(client_a, maria, alendronato):
    item = client_a.get(reverse("me-medication-list")).json()[0]
    assert [(s["weekday"], s["time"]) for s in item["schedules"]] == [(1, "08:00"), (4, "08:00")]


# Quando necessário ---------------------------------------------------------------------


def test_quando_necessario_sem_horario_registra_tomada(client_a, maria):
    created = client_a.post(
        list_url(maria),
        {"name": "Paracetamol", "dosage": "750mg", "frequency": "quando_necessario"},
    ).json()
    medication = Medication.objects.get(pk=created["id"])

    with at(TERCA):
        assert doses_of(today(client_a, maria), "Paracetamol") == [
            {"schedule": None, "time": None, "taken": False, "intake": None}
        ]
        response = client_a.post(intakes_url(maria, medication), {})
        dose = doses_of(today(client_a, maria), "Paracetamol")[0]

    assert response.status_code == 201
    assert response.json()["schedule"] is None
    assert response.json()["scheduled_time"] is None
    assert dose["taken"] is True
    assert dose["intake"]["id"] == response.json()["id"]


def test_quando_necessario_aceita_horario_opcional(client_a, maria):
    response = client_a.post(
        list_url(maria),
        {
            "name": "Dipirona",
            "dosage": "500mg",
            "frequency": "quando_necessario",
            "schedules": [{"time": "22:00"}],
        },
        format="json",
    )
    assert response.status_code == 201
    with at(TERCA):
        doses = doses_of(today(client_a, maria), "Dipirona")
    assert [d["time"] for d in doses] == ["22:00"]


def test_tomada_sem_horario_em_medicamento_com_horarios(client_a, maria):
    # Dose avulsa fora dos horários: registrada sem horário e visível hoje.
    medication = make_medication(maria, "Dipirona", frequency="quando_necessario", times=("22:00",))
    with at(TERCA):
        assert client_a.post(intakes_url(maria, medication), {}).status_code == 201
        doses = doses_of(today(client_a, maria), "Dipirona")
    assert [(d["time"], d["taken"]) for d in doses] == [(None, True), ("22:00", False)]


# Histórico ---------------------------------------------------------------------------------


def test_historico_sobrevive_a_horario_frequencia_e_desativacao(client_a, maria, alendronato):
    monday = alendronato.schedules.get(weekday=1)
    with at(TERCA):
        client_a.post(
            intakes_url(maria, alendronato), {"schedule": monday.pk, "date": "2026-11-30"}
        )
    # Remove os horários, muda a frequência e desativa.
    alendronato.schedules.all().delete()
    client_a.patch(detail_url(maria, alendronato), {"frequency": "diariamente"})
    client_a.delete(detail_url(maria, alendronato))

    intake = MedicationIntake.objects.get()
    assert intake.date == datetime.date(2026, 11, 30)
    assert intake.scheduled_time == datetime.time(8, 0)
    assert intake.schedule is None
    history = client_a.get(intakes_url(maria, alendronato)).json()
    assert [(i["date"], i["scheduled_time"]) for i in history] == [("2026-11-30", "08:00")]
