import datetime
import threading

import pytest
from django.db import connection
from django.urls import reverse

from apps.care.models import CareRelationship
from apps.care.services import create_care_recipient
from apps.care.tests.conftest import client_for, make_user
from apps.medications.models import MedicationIntake

from .conftest import at, make_medication


def intakes_url(recipient, medication):
    return reverse("medication-intake-list", args=[recipient.pk, medication.pk])


def intake_url(recipient, medication, intake_id):
    return reverse("medication-intake-detail", args=[recipient.pk, medication.pk, intake_id])


def today_url(recipient):
    return reverse("medication-today", args=[recipient.pk])


def me_url():
    return reverse("me-medication-list")


def schedule(medication, time):
    return medication.schedules.get(time=time)


# 01/12/2026 15:00 em São Paulo.
NOW = "2026-12-01T18:00:00"


# Marcar e desfazer --------------------------------------------------------------


@pytest.mark.django_db
def test_15_16_17_marcar_dose_como_tomada(client_member, member, maria, losartana):
    with at(NOW):
        response = client_member.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        )

    assert response.status_code == 201
    body = response.json()
    assert body["medication"] == losartana.pk
    assert body["date"] == "2026-12-01"  # hoje em São Paulo
    assert body["scheduled_time"] == "08:00"
    assert body["taken_at"].startswith("2026-12-01T")
    assert body["recorded_by"] == {"id": str(member.pk), "full_name": member.full_name}


@pytest.mark.django_db
def test_16_17_campos_do_servidor_ignorados(client_member, member, maria, losartana):
    other = make_user("eva@example.com")
    with at(NOW):
        response = client_member.post(
            intakes_url(maria, losartana),
            {
                "schedule": schedule(losartana, "08:00").pk,
                "taken_at": "2000-01-01T00:00:00Z",
                "recorded_by": str(other.pk),
                "medication": 999,
                "scheduled_time": "23:59",
            },
        )
    intake = MedicationIntake.objects.get(pk=response.json()["id"])
    assert intake.taken_at.year == 2026
    assert intake.recorded_by == member
    assert intake.medication == losartana
    assert intake.scheduled_time == datetime.time(8, 0)


@pytest.mark.django_db
def test_18_marcar_de_novo_e_idempotente(client_a, client_member, maria, losartana):
    payload = {"schedule": schedule(losartana, "08:00").pk}
    with at(NOW):
        first = client_a.post(intakes_url(maria, losartana), payload)
        second = client_member.post(intakes_url(maria, losartana), payload)

    assert first.status_code == 201
    assert second.status_code == 200
    assert second.json()["id"] == first.json()["id"]
    # Continua registrado por quem marcou primeiro.
    assert second.json()["recorded_by"] == first.json()["recorded_by"]
    assert MedicationIntake.objects.count() == 1


@pytest.mark.django_db
def test_19_20_desfazer_tomada(client_a, maria, losartana):
    with at(NOW):
        intake_id = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        ).json()["id"]

        assert client_a.delete(intake_url(maria, losartana, intake_id)).status_code == 204
        assert not MedicationIntake.objects.exists()
        # Desfazer de novo: 404, sem efeito colateral.
        assert client_a.delete(intake_url(maria, losartana, intake_id)).status_code == 404
        assert not MedicationIntake.objects.exists()
        # A dose pode ser marcada outra vez.
        again = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        )
    assert again.status_code == 201


@pytest.mark.django_db
def test_21_manha_e_noite_independentes(client_a, maria, losartana):
    with at(NOW):
        morning = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        )
        night = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "20:00").pk}
        )
        client_a.delete(intake_url(maria, losartana, morning.json()["id"]))

    assert night.status_code == 201
    remaining = MedicationIntake.objects.get()
    assert remaining.scheduled_time == datetime.time(20, 0)


@pytest.mark.django_db
def test_22_mesmo_horario_em_dias_diferentes(client_a, maria, losartana):
    payload = {"schedule": schedule(losartana, "08:00").pk}
    with at(NOW):
        ontem = client_a.post(intakes_url(maria, losartana), {**payload, "date": "2026-11-30"})
        hoje = client_a.post(intakes_url(maria, losartana), payload)
    assert ontem.status_code == hoje.status_code == 201
    assert MedicationIntake.objects.count() == 2


@pytest.mark.django_db
def test_dose_sem_horario(client_a, maria):
    paracetamol = make_medication(maria, "Paracetamol", frequency="quando_necessario")
    with at(NOW):
        first = client_a.post(intakes_url(maria, paracetamol), {})
        second = client_a.post(intakes_url(maria, paracetamol), {"schedule": None})
    assert first.status_code == 201
    assert first.json()["scheduled_time"] is None
    assert second.status_code == 200  # uma dose sem horário por dia
    assert MedicationIntake.objects.count() == 1


@pytest.mark.django_db
def test_23_historico_permanece_apos_mudar_horarios(client_a, maria, losartana):
    morning = schedule(losartana, "08:00")
    with at(NOW):
        client_a.post(intakes_url(maria, losartana), {"schedule": morning.pk, "date": "2026-11-30"})
        # O horário das 08:00 vira 09:00: remove e adiciona.
        client_a.delete(
            reverse("medication-schedule-detail", args=[maria.pk, losartana.pk, morning.pk])
        )
        client_a.post(
            reverse("medication-schedule-list", args=[maria.pk, losartana.pk]), {"time": "09:00"}
        )
        history = client_a.get(intakes_url(maria, losartana)).json()

    assert len(history) == 1
    assert history[0]["date"] == "2026-11-30"
    assert history[0]["scheduled_time"] == "08:00"  # o horário previsto daquele dia
    assert history[0]["schedule"] is None  # o horário de origem não existe mais


@pytest.mark.django_db
def test_desativar_medicamento_preserva_historico(client_a, maria, losartana):
    with at(NOW):
        client_a.post(intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk})
        client_a.delete(reverse("medication-detail", args=[maria.pk, losartana.pk]))
        history = client_a.get(intakes_url(maria, losartana))
        # Medicamento desativado não aceita novas tomadas.
        blocked = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "20:00").pk}
        )
    assert len(history.json()) == 1
    assert blocked.status_code == 409


# Validação ----------------------------------------------------------------------


@pytest.mark.django_db
def test_horario_de_outro_medicamento_no_payload(client_a, maria, losartana):
    outro = make_medication(maria, "Metformina", times=("09:00",))
    with at(NOW):
        response = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(outro, "09:00").pk}
        )
    assert response.status_code == 400
    assert "schedule" in response.json()
    assert not MedicationIntake.objects.exists()


@pytest.mark.django_db
@pytest.mark.parametrize(
    "payload",
    [{"date": "2026-12-02"}, {"date": "01/12/2026"}, {"date": "2026-02-30"}, {"schedule": "x"}],
)
def test_datas_e_payload_invalidos(client_a, maria, losartana, payload):
    with at(NOW):
        response = client_a.post(intakes_url(maria, losartana), payload)
    assert response.status_code == 400
    assert not MedicationIntake.objects.exists()


@pytest.mark.django_db
def test_medicamento_inexistente_404(client_a, maria):
    url = reverse("medication-intake-list", args=[maria.pk, 999_999])
    assert client_a.post(url, {}).status_code == 404
    assert client_a.get(url).status_code == 404


# Filtros do histórico --------------------------------------------------------------


@pytest.fixture
def historico(maria, losartana):
    for day in ["2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01"]:
        MedicationIntake.objects.create(
            medication=losartana,
            schedule=schedule(losartana, "08:00"),
            date=day,
            scheduled_time=datetime.time(8, 0),
            taken_at="2026-12-01T12:00:00Z",
        )
    return losartana


def _dates(response):
    return [i["date"] for i in response.json()]


@pytest.mark.django_db
def test_24_filtro_date(client_a, maria, historico):
    assert _dates(client_a.get(intakes_url(maria, historico), {"date": "2026-11-29"})) == [
        "2026-11-29"
    ]


@pytest.mark.django_db
def test_25_filtro_from(client_a, maria, historico):
    response = client_a.get(intakes_url(maria, historico), {"from": "2026-11-30"})
    assert _dates(response) == ["2026-12-01", "2026-11-30"]


@pytest.mark.django_db
def test_26_filtro_to(client_a, maria, historico):
    response = client_a.get(intakes_url(maria, historico), {"to": "2026-11-29"})
    assert _dates(response) == ["2026-11-29", "2026-11-28"]


@pytest.mark.django_db
def test_27_from_depois_de_to(client_a, maria, historico):
    response = client_a.get(
        intakes_url(maria, historico), {"from": "2026-12-01", "to": "2026-11-28"}
    )
    assert response.status_code == 400
    assert "from" in response.json()


@pytest.mark.django_db
@pytest.mark.parametrize("params", [{"date": "ontem"}, {"from": "2026-13-01"}, {"to": "x"}])
def test_filtros_invalidos(client_a, maria, historico, params):
    assert client_a.get(intakes_url(maria, historico), params).status_code == 400


# Isolamento ----------------------------------------------------------------------


@pytest.mark.django_db
def test_28_isolamento_das_tomadas(client_a, client_b, maria, jose, losartana):
    calcio = make_medication(jose, "Cálcio", times=("12:00",))
    with at(NOW):
        intake_id = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        ).json()["id"]

        # B não vê nem desfaz a tomada da Maria, por nenhuma URL.
        assert client_b.get(intakes_url(maria, losartana)).status_code == 404
        assert client_b.delete(intake_url(maria, losartana, intake_id)).status_code == 404
        assert client_b.delete(intake_url(jose, calcio, intake_id)).status_code == 404
        assert client_b.get(intakes_url(jose, losartana)).status_code == 404
        # B não marca dose da Losartana pela URL do José.
        assert (
            client_b.post(
                intakes_url(jose, losartana), {"schedule": schedule(losartana, "20:00").pk}
            ).status_code
            == 404
        )
        # Tomada da Losartana pela URL de outro medicamento da Maria: 404.
        outro = make_medication(maria, "Metformina")
        assert client_a.delete(intake_url(maria, outro, intake_id)).status_code == 404
    assert MedicationIntake.objects.count() == 1


@pytest.mark.django_db
def test_29_pessoa_arquivada_bloqueia_tomada(client_a, maria, losartana):
    with at(NOW):
        intake_id = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        ).json()["id"]
        client_a.post(reverse("care-recipient-archive", args=[maria.pk]))

        assert client_a.get(intakes_url(maria, losartana)).status_code == 200
        blocked = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "20:00").pk}
        )
        undo = client_a.delete(intake_url(maria, losartana, intake_id))
    assert blocked.status_code == 409
    assert undo.status_code == 409
    assert MedicationIntake.objects.count() == 1


# Hoje ----------------------------------------------------------------------------


@pytest.mark.django_db
def test_30_31_doses_de_hoje(client_member, maria, losartana):
    paracetamol = make_medication(maria, "Paracetamol", frequency="quando_necessario")
    make_medication(maria, "Antigo", times=("07:00",), is_active=False)
    with at(NOW):
        client_member.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk}
        )
        # Tomada de ontem não conta para hoje.
        client_member.post(
            intakes_url(maria, losartana),
            {"schedule": schedule(losartana, "20:00").pk, "date": "2026-11-30"},
        )
        response = client_member.get(today_url(maria))

    assert response.status_code == 200
    body = response.json()
    assert body["date"] == "2026-12-01"
    assert [m["name"] for m in body["medications"]] == ["Losartana", "Paracetamol"]

    losartana_doses = body["medications"][0]["doses"]
    assert [(d["time"], d["taken"]) for d in losartana_doses] == [
        ("08:00", True),
        ("20:00", False),
    ]
    assert losartana_doses[0]["intake"]["scheduled_time"] == "08:00"
    assert losartana_doses[1]["intake"] is None
    assert losartana_doses[0]["schedule"] == schedule(losartana, "08:00").pk

    assert body["medications"][1]["doses"] == [
        {"schedule": None, "time": None, "taken": False, "intake": None}
    ]
    assert paracetamol.pk == body["medications"][1]["id"]


@pytest.mark.django_db
def test_hoje_mostra_tomada_de_horario_removido(client_a, maria, losartana):
    morning = schedule(losartana, "08:00")
    with at(NOW):
        client_a.post(intakes_url(maria, losartana), {"schedule": morning.pk})
        morning.delete()
        doses = client_a.get(today_url(maria)).json()["medications"][0]["doses"]
    assert [(d["time"], d["taken"], d["schedule"]) for d in doses] == [
        ("08:00", True, None),
        ("20:00", False, schedule(losartana, "20:00").pk),
    ]


@pytest.mark.django_db
def test_32_hoje_no_fuso_da_pessoa(client_a, maria, losartana):
    # 01h UTC do dia 2 = 22h do dia 1 em São Paulo.
    with at("2026-12-02T01:00:00"):
        response = client_a.post(
            intakes_url(maria, losartana), {"schedule": schedule(losartana, "20:00").pk}
        )
        assert response.json()["date"] == "2026-12-01"
        assert client_a.get(today_url(maria)).json()["date"] == "2026-12-01"

        # Em Lisboa já é dia 2: a tomada do dia 1 não é "de hoje".
        maria.timezone = "Europe/Lisbon"
        maria.save()
        body = client_a.get(today_url(maria)).json()
    assert body["date"] == "2026-12-02"
    assert not any(d["taken"] for d in body["medications"][0]["doses"])


@pytest.mark.django_db
def test_33_troca_de_pessoa_nao_mistura(client_a, user_a, maria, losartana):
    joao = create_care_recipient(user=user_a, full_name="João", birth_date="1938-01-01")
    vitamina = make_medication(joao, "Vitamina D", times=("08:00",))
    with at(NOW):
        client_a.post(intakes_url(maria, losartana), {"schedule": schedule(losartana, "08:00").pk})
        maria_today = client_a.get(today_url(maria)).json()
        joao_today = client_a.get(today_url(joao)).json()

    assert [m["name"] for m in maria_today["medications"]] == ["Losartana"]
    assert [m["name"] for m in joao_today["medications"]] == ["Vitamina D"]
    assert joao_today["medications"][0]["doses"][0]["taken"] is False
    assert vitamina.pk == joao_today["medications"][0]["id"]


@pytest.mark.django_db
def test_hoje_sem_vinculo_404(client_b, maria, losartana):
    assert client_b.get(today_url(maria)).status_code == 404


# /me/medications/ -----------------------------------------------------------------


@pytest.mark.django_db
def test_34_35_me_so_pessoas_vinculadas(client_a, user_a, maria, jose, losartana):
    make_medication(jose, "Cálcio", times=("12:00",))
    joao = create_care_recipient(user=user_a, full_name="João", birth_date="1938-01-01")
    make_medication(joao, "Vitamina D", times=("09:00",))

    body = client_a.get(me_url()).json()
    assert sorted(m["name"] for m in body) == ["Losartana", "Vitamina D"]
    assert {m["care_recipient"]["full_name"] for m in body} == {"Maria Silva", "João"}


@pytest.mark.django_db
def test_me_membro_comum_tambem_recebe(client_member, maria, losartana):
    body = client_member.get(me_url()).json()
    assert [m["id"] for m in body] == [losartana.pk]


@pytest.mark.django_db
def test_36_me_active_exclui_inativos(client_a, maria, losartana):
    antigo = make_medication(maria, "Antigo", is_active=False)
    assert [m["id"] for m in client_a.get(me_url()).json()] == [losartana.pk]
    assert [m["id"] for m in client_a.get(me_url(), {"active": "true"}).json()] == [losartana.pk]
    assert [m["id"] for m in client_a.get(me_url(), {"active": "false"}).json()] == [antigo.pk]


@pytest.mark.django_db
def test_37_me_inclui_dados_para_lembretes(client_a, maria, losartana):
    item = client_a.get(me_url()).json()[0]
    assert item["id"] == losartana.pk
    assert item["name"] == "Losartana"
    assert item["dosage"] == "50mg"
    assert item["frequency"] == "diariamente"
    assert item["is_active"] is True
    assert [s["time"] for s in item["schedules"]] == ["08:00", "20:00"]
    assert item["care_recipient"] == {
        "id": str(maria.pk),
        "full_name": "Maria Silva",
        "timezone": "America/Sao_Paulo",
    }
    assert "created_at" in item


@pytest.mark.django_db
def test_me_exclui_pessoas_arquivadas_e_vinculos_removidos(client_a, user_a, maria, losartana):
    joao = create_care_recipient(user=user_a, full_name="João", birth_date="1938-01-01")
    make_medication(joao, "Vitamina D")
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    assert [m["name"] for m in client_a.get(me_url()).json()] == ["Vitamina D"]


@pytest.mark.django_db
def test_me_exige_autenticacao(api_client):
    assert api_client.get(me_url()).status_code == 401


@pytest.mark.django_db
def test_me_sem_vinculos_vazio(maria, losartana):
    outsider = make_user("zed@example.com")
    assert client_for(outsider).get(me_url()).json() == []


@pytest.mark.django_db
def test_me_vinculo_removido_deixa_de_receber(client_member, member, maria, losartana):
    CareRelationship.objects.filter(user=member).delete()
    assert client_member.get(me_url()).json() == []


# Concorrência ---------------------------------------------------------------------


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("rodada", range(5))
def test_marcar_a_mesma_dose_ao_mesmo_tempo(rodada):
    ana = make_user(f"ana{rodada}@example.com")
    maria = create_care_recipient(user=ana, full_name="Maria", birth_date="1945-03-15")
    medication = make_medication(maria, times=("08:00",))
    url = intakes_url(maria, medication)
    payload = {"schedule": schedule(medication, "08:00").pk}

    barrier = threading.Barrier(4)
    statuses = []

    def worker():
        try:
            client = client_for(ana)
            barrier.wait()
            statuses.append(client.post(url, payload).status_code)
        finally:
            connection.close()

    threads = [threading.Thread(target=worker) for _ in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)

    assert sorted(statuses) == [200, 200, 200, 201]
    assert MedicationIntake.objects.filter(medication=medication).count() == 1
