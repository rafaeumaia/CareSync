import datetime
import json
from decimal import Decimal

import pytest
from django.db import connection
from django.test.utils import CaptureQueriesContext
from django.urls import reverse

from apps.appointments.models import Appointment
from apps.care.services import create_care_recipient
from apps.health.models import HealthIndicator
from apps.medications.models import MedicationIntake
from apps.medications.tests.conftest import make_medication
from apps.nutrition.models import FoodRecord, HydrationRecord
from apps.nutrition.tests.conftest import at, local, make_plan

pytestmark = pytest.mark.django_db

# Terça, 01/12/2026, 15h em São Paulo.
NOW = "2026-12-01T18:00:00"


def url(recipient):
    return reverse("dashboard-today", args=[recipient.pk])


def get(client, recipient, now=NOW):
    with at(now):
        return client.get(url(recipient))


def appointment(recipient, day, time=None, **fields):
    return Appointment.objects.create(
        care_recipient=recipient,
        date=day,
        time=datetime.time.fromisoformat(time) if time else None,
        **fields,
    )


def take(medication, day, time):
    schedule = medication.schedules.filter(time=time).first() if time else None
    return MedicationIntake.objects.create(
        medication=medication,
        schedule=schedule,
        date=day,
        scheduled_time=datetime.time.fromisoformat(time) if time else None,
        taken_at=local(day, 8, 5),
    )


def drink(recipient, amount, when):
    return HydrationRecord.objects.create(
        care_recipient=recipient, amount_ml=amount, recorded_at=when
    )


def measure(recipient, kind, when, **values):
    if kind == "pressure":
        values.setdefault("systolic", Decimal("120"))
        values.setdefault("diastolic", Decimal("80"))
    else:
        values.setdefault("value", Decimal("100"))
    return HealthIndicator.objects.create(
        care_recipient=recipient, type=kind, measured_at=when, **values
    )


# Básico -----------------------------------------------------------------------------


def test_01_membro_acessa(client_member, maria):
    response = get(client_member, maria)
    assert response.status_code == 200
    body = response.json()
    assert body["date"] == "2026-12-01"
    assert body["care_recipient"] == {
        "id": str(maria.pk),
        "full_name": "Maria Silva",
        "timezone": "America/Sao_Paulo",
        "is_archived": False,
    }
    assert set(body) == {
        "date",
        "care_recipient",
        "appointments",
        "medications",
        "nutrition",
        "hydration",
        "indicators",
    }


def test_pessoa_sem_dados(client_a, maria):
    body = get(client_a, maria).json()
    assert body["appointments"] == {"next": None, "today": []}
    assert body["medications"] == {"count": 0, "doses_total": 0, "doses_taken": 0, "doses": []}
    assert body["nutrition"] == {
        "meals_total": 0,
        "meals_completed": 0,
        "meals": [],
        "other_food_records": [],
    }
    assert body["hydration"] == {
        "goal_ml": 2000,
        "consumed_ml": 0,
        "remaining_ml": 2000,
        "progress_percent": 0,
    }
    assert body["indicators"] == {
        "pressure": None,
        "glucose": None,
        "temperature": None,
        "weight": None,
    }


def test_02_sem_vinculo_404(client_b, maria, jose):
    assert get(client_b, maria).status_code == 404
    assert get(client_b, jose).status_code == 200


def test_exige_autenticacao(api_client, maria):
    assert api_client.get(url(maria)).status_code == 401


def test_03_pessoa_arquivada_continua_acessivel(client_a, maria):
    drink(maria, 300, local("2026-12-01", 10))
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    body = get(client_a, maria).json()
    assert body["care_recipient"]["is_archived"] is True
    assert body["hydration"]["consumed_ml"] == 300


def test_somente_leitura(client_a, maria):
    for method in ("post", "put", "patch", "delete"):
        assert getattr(client_a, method)(url(maria), {}).status_code == 405


def test_04_data_no_fuso_da_pessoa(client_a, maria):
    # 02:30 UTC do dia 2 = 23:30 do dia 1 em São Paulo.
    assert get(client_a, maria, "2026-12-02T02:30:00").json()["date"] == "2026-12-01"


# Consultas ---------------------------------------------------------------------------


def test_05_06_consulta_de_hoje_e_proxima(client_a, maria):
    appointment(maria, "2026-11-30", "09:00", doctor="Passada")
    hoje = appointment(maria, "2026-12-01", "16:00", doctor="Dra. Ana")
    appointment(maria, "2026-12-05", "10:00", doctor="Depois")

    body = get(client_a, maria).json()["appointments"]
    assert [a["doctor"] for a in body["today"]] == ["Dra. Ana"]
    assert body["today"][0]["time"] == "16:00"
    # A próxima inclui hoje (como a aba Próximas).
    assert body["next"]["id"] == hoje.pk
    assert body["next"]["days_until"] == 0


def test_06_proxima_consulta_futura_com_dias(client_a, maria):
    appointment(maria, "2026-12-08", None, doctor="Depois")
    proxima = appointment(
        maria, "2026-12-03", "15:30", doctor="Dr. Carlos", specialty="Cardiologia"
    )
    body = get(client_a, maria).json()["appointments"]
    assert body["next"] == {
        "id": proxima.pk,
        "date": "2026-12-03",
        "time": "15:30",
        "doctor": "Dr. Carlos",
        "specialty": "Cardiologia",
        "location": "",
        "status": "agendada",
        "days_until": 2,
    }
    assert body["today"] == []


def test_08_status_preservado_e_cancelada_nao_e_proxima(client_a, maria):
    appointment(maria, "2026-12-01", "08:00", doctor="Realizada", status="realizada")
    appointment(maria, "2026-12-01", "11:00", doctor="Cancelada", status="cancelada")
    agendada = appointment(maria, "2026-12-04", "09:00", doctor="Agendada")

    body = get(client_a, maria).json()["appointments"]
    assert [(a["doctor"], a["status"]) for a in body["today"]] == [
        ("Realizada", "realizada"),
        ("Cancelada", "cancelada"),
    ]
    assert body["next"]["id"] == agendada.pk


def test_09_consulta_sem_horario(client_a, maria):
    appointment(maria, "2026-12-01", "10:00", doctor="Com horário")
    appointment(maria, "2026-12-01", None, doctor="Sem horário")
    body = get(client_a, maria).json()["appointments"]
    assert [(a["doctor"], a["time"]) for a in body["today"]] == [
        ("Com horário", "10:00"),
        ("Sem horário", None),
    ]
    assert body["next"]["doctor"] == "Com horário"


def test_07_consulta_de_outra_pessoa(client_a, maria, jose):
    appointment(jose, "2026-12-01", "10:00", doctor="Do José")
    appointment(jose, "2026-12-02", "10:00", doctor="Do José 2")
    body = get(client_a, maria).json()["appointments"]
    assert body == {"next": None, "today": []}


# Medicamentos ------------------------------------------------------------------------------


def test_10_11_15_doses_do_dia(client_a, maria):
    losartana = make_medication(maria, "Losartana", times=("20:00", "08:00"), frequency="2x_dia")
    make_medication(maria, "Sinvastatina", times=("21:00",), dosage="20mg")
    intake = take(losartana, "2026-12-01", "08:00")
    take(losartana, "2026-11-30", "20:00")  # ontem: não conta

    body = get(client_a, maria).json()["medications"]
    assert body["count"] == 2
    assert body["doses_total"] == 3
    assert body["doses_taken"] == 1
    assert [(d["name"], d["time"], d["taken"]) for d in body["doses"]] == [
        ("Losartana", "08:00", True),
        ("Losartana", "20:00", False),
        ("Sinvastatina", "21:00", False),
    ]
    first = body["doses"][0]
    assert first["medication_id"] == losartana.pk
    assert first["dosage"] == "50mg"
    assert first["frequency"] == "2x_dia"
    assert first["schedule"] == losartana.schedules.get(time="08:00").pk
    assert first["intake"]["id"] == intake.pk
    assert body["doses"][1]["intake"] is None


def test_12_semanal_so_no_dia(client_a, maria):
    # 01/12/2026 é terça (2); quinta é 4.
    make_medication(maria, "Alendronato", frequency="semanalmente", times=((4, "08:00"),))
    make_medication(maria, "Vitamina B12", frequency="semanalmente", times=((2, "09:00"),))

    tuesday = get(client_a, maria).json()["medications"]
    assert [d["name"] for d in tuesday["doses"]] == ["Vitamina B12"]
    assert tuesday["count"] == 1

    thursday = get(client_a, maria, "2026-12-03T18:00:00").json()["medications"]
    assert [d["name"] for d in thursday["doses"]] == ["Alendronato"]


def test_13_quando_necessario(client_a, maria):
    paracetamol = make_medication(maria, "Paracetamol", frequency="quando_necessario")
    body = get(client_a, maria).json()["medications"]
    assert [(d["name"], d["time"], d["schedule"], d["taken"]) for d in body["doses"]] == [
        ("Paracetamol", None, None, False)
    ]
    take(paracetamol, "2026-12-01", None)
    body = get(client_a, maria).json()["medications"]
    assert body["doses"][0]["taken"] is True
    assert body["doses_taken"] == 1


def test_medicamento_inativo_nao_entra(client_a, maria):
    make_medication(maria, "Antigo", times=("08:00",), is_active=False)
    assert get(client_a, maria).json()["medications"]["doses"] == []


def test_14_medicamento_de_outra_pessoa(client_a, maria, jose):
    make_medication(jose, "Cálcio", times=("12:00",))
    body = get(client_a, maria).json()["medications"]
    assert body["doses"] == []
    assert body["count"] == 0


def test_mesma_regra_do_endpoint_de_medicamentos(client_a, maria):
    losartana = make_medication(maria, "Losartana", times=("08:00", "20:00"))
    make_medication(maria, "Paracetamol", frequency="quando_necessario")
    take(losartana, "2026-12-01", "20:00")
    with at(NOW):
        own = client_a.get(reverse("medication-today", args=[maria.pk])).json()
        dashboard = client_a.get(url(maria)).json()["medications"]["doses"]
    flattened = [
        (m["id"], d["schedule"], d["time"], d["taken"])
        for m in own["medications"]
        for d in m["doses"]
    ]
    assert sorted(flattened, key=str) == sorted(
        [(d["medication_id"], d["schedule"], d["time"], d["taken"]) for d in dashboard], key=str
    )


# Alimentação ---------------------------------------------------------------------------


def test_16_17_refeicoes_planejadas(client_a, maria):
    cafe = make_plan(maria, "Café da manhã", "cafe_da_manha", "07:00", 0)
    make_plan(maria, "Almoço", "almoco", "12:00", 1)
    make_plan(maria, "Lanche", "lanche", "15:00", 2, is_active=False)
    record = FoodRecord.objects.create(
        care_recipient=maria, meal_plan_item=cafe, date="2026-12-01", name="Café da manhã"
    )
    FoodRecord.objects.create(  # ontem: não conta
        care_recipient=maria,
        meal_plan_item=cafe,
        date="2026-11-30",
        name="Café da manhã",
    )

    body = get(client_a, maria).json()["nutrition"]
    assert body["meals_total"] == 2
    assert body["meals_completed"] == 1
    assert body["meals"] == [
        {
            "plan_item_id": cafe.pk,
            "name": "Café da manhã",
            "meal_type": "cafe_da_manha",
            "time": "07:00",
            "completed": True,
            "food_record_id": record.pk,
        },
        {
            "plan_item_id": body["meals"][1]["plan_item_id"],
            "name": "Almoço",
            "meal_type": "almoco",
            "time": "12:00",
            "completed": False,
            "food_record_id": None,
        },
    ]


def test_18_refeicao_avulsa(client_a, maria):
    avulsa = FoodRecord.objects.create(
        care_recipient=maria,
        date="2026-12-01",
        name="Lanche da tarde",
        time=datetime.time(16, 30),
    )
    body = get(client_a, maria).json()["nutrition"]
    assert body["other_food_records"] == [
        {"id": avulsa.pk, "name": "Lanche da tarde", "meal_type": "", "time": "16:30"}
    ]


def test_mesma_regra_do_nutrition_today(client_a, maria):
    cafe = make_plan(maria, "Café", "cafe_da_manha", "07:00", 0)
    make_plan(maria, "Jantar", "jantar", "19:00", 1)
    FoodRecord.objects.create(
        care_recipient=maria, meal_plan_item=cafe, date="2026-12-01", name="Café"
    )
    drink(maria, 700, local("2026-12-01", 9))
    with at(NOW):
        own = client_a.get(reverse("nutrition-today", args=[maria.pk])).json()
        dashboard = client_a.get(url(maria)).json()
    assert [(m["plan_item"]["id"], m["completed"]) for m in own["meals"]] == [
        (m["plan_item_id"], m["completed"]) for m in dashboard["nutrition"]["meals"]
    ]
    own_hydration = {k: v for k, v in own["hydration"].items() if k != "records"}
    assert own_hydration == dashboard["hydration"]


def test_19_alimentacao_de_outra_pessoa(client_a, maria, jose):
    item = make_plan(jose, "Almoço do José", "almoco", "12:00", 0)
    FoodRecord.objects.create(care_recipient=jose, meal_plan_item=item, date="2026-12-01", name="A")
    FoodRecord.objects.create(care_recipient=jose, date="2026-12-01", name="Avulsa do José")
    body = get(client_a, maria).json()["nutrition"]
    assert body["meals"] == []
    assert body["other_food_records"] == []


# Hidratação ------------------------------------------------------------------------------


def test_20_21_consumo_e_meta(client_a, maria):
    maria.daily_water_goal_ml = 1500
    maria.save()
    drink(maria, 500, local("2026-12-01", 8))
    drink(maria, 750, local("2026-12-01", 14))
    assert get(client_a, maria).json()["hydration"] == {
        "goal_ml": 1500,
        "consumed_ml": 1250,
        "remaining_ml": 250,
        "progress_percent": 83,
    }


def test_22_23_passar_da_meta(client_a, maria):
    drink(maria, 2600, local("2026-12-01", 10))
    hydration = get(client_a, maria).json()["hydration"]
    assert hydration["consumed_ml"] == 2600
    assert hydration["remaining_ml"] == 0
    assert hydration["progress_percent"] == 100


def test_24_agua_de_outro_dia(client_a, maria):
    drink(maria, 300, local("2026-11-30", 23, 59))
    drink(maria, 400, local("2026-12-02", 0, 1))
    drink(maria, 200, local("2026-12-01", 0, 0))
    assert get(client_a, maria).json()["hydration"]["consumed_ml"] == 200


def test_25_agua_de_outra_pessoa(client_a, maria, jose):
    drink(jose, 1800, local("2026-12-01", 10))
    assert get(client_a, maria).json()["hydration"]["consumed_ml"] == 0


# Indicadores --------------------------------------------------------------------------------


def test_26_27_ultimo_de_cada_tipo(client_a, maria):
    recent = measure(maria, "pressure", local("2026-12-01", 8), systolic=Decimal("126"))
    # Registrado depois, mas medido antes: não substitui o mais recente.
    measure(maria, "pressure", local("2026-11-20", 8), systolic=Decimal("150"))
    measure(maria, "weight", local("2026-11-01"), value=Decimal("70"))
    weight = measure(maria, "weight", local("2026-11-29"), value=Decimal("68.4"))

    body = get(client_a, maria).json()["indicators"]
    assert body["pressure"] == {
        "id": recent.pk,
        "measured_at": "2026-12-01T08:00:00-03:00",
        "value": None,
        "systolic": 126,
        "diastolic": 80,
        "unit": "mmHg",
    }
    assert body["weight"]["id"] == weight.pk
    assert body["weight"]["value"] == 68.4
    assert body["weight"]["unit"] == "kg"
    assert body["glucose"] is None
    assert body["temperature"] is None


def test_mesmo_instante_desempata_pelo_id(client_a, maria):
    measure(maria, "glucose", local("2026-12-01", 7))
    second = measure(maria, "glucose", local("2026-12-01", 7), value=Decimal("99"))
    assert get(client_a, maria).json()["indicators"]["glucose"]["id"] == second.pk


def test_28_indicador_de_outra_pessoa(client_a, maria, jose):
    measure(jose, "glucose", local("2026-12-01"))
    assert get(client_a, maria).json()["indicators"]["glucose"] is None


# Fuso horário ------------------------------------------------------------------------------


def test_29_sao_paulo_perto_da_virada_utc(client_a, maria):
    make_medication(maria, "Vitamina B12", frequency="semanalmente", times=((2, "09:00"),))
    appointment(maria, "2026-12-01", "21:00", doctor="Hoje à noite")
    appointment(maria, "2026-12-02", "09:00", doctor="Amanhã")
    drink(maria, 300, local("2026-12-01", 22))  # 01h UTC do dia 2

    # 02:30 UTC do dia 2 = 23:30 de terça (dia 1) em São Paulo.
    body = get(client_a, maria, "2026-12-02T02:30:00").json()
    assert body["date"] == "2026-12-01"
    assert [a["doctor"] for a in body["appointments"]["today"]] == ["Hoje à noite"]
    assert [d["name"] for d in body["medications"]["doses"]] == ["Vitamina B12"]  # terça
    assert body["hydration"]["consumed_ml"] == 300


def test_30_lisboa_produz_o_dia_local(client_a, maria):
    maria.timezone = "Europe/Lisbon"
    maria.save()
    make_medication(maria, "Vitamina B12", frequency="semanalmente", times=((2, "09:00"),))
    appointment(maria, "2026-12-02", "09:00", doctor="Quarta")
    drink(maria, 300, datetime.datetime(2026, 12, 2, 0, 30, tzinfo=datetime.UTC))

    # 02:30 UTC do dia 2 = 02:30 de quarta (dia 2) em Lisboa.
    body = get(client_a, maria, "2026-12-02T02:30:00").json()
    assert body["date"] == "2026-12-02"
    assert [a["doctor"] for a in body["appointments"]["today"]] == ["Quarta"]
    assert body["medications"]["doses"] == []  # a dose semanal é de terça
    assert body["hydration"]["consumed_ml"] == 300


# Isolamento completo ------------------------------------------------------------------------


def _fill(recipient, tag):
    appointment(recipient, "2026-12-01", "10:00", doctor=f"Médico {tag}")
    appointment(recipient, "2026-12-04", "10:00", doctor=f"Próximo {tag}")
    medication = make_medication(recipient, f"Remédio {tag}", times=("08:00",))
    take(medication, "2026-12-01", "08:00")
    item = make_plan(recipient, f"Refeição {tag}", "almoco", "12:00", 0)
    FoodRecord.objects.create(
        care_recipient=recipient, meal_plan_item=item, date="2026-12-01", name=f"Refeição {tag}"
    )
    FoodRecord.objects.create(care_recipient=recipient, date="2026-12-01", name=f"Avulsa {tag}")
    drink(recipient, 333 if tag == "JOSE" else 500, local("2026-12-01", 9))
    for kind in ("pressure", "glucose", "temperature", "weight"):
        measure(recipient, kind, local("2026-12-01", 7))


def test_31_32_33_resposta_da_maria_sem_nada_do_jose(client_a, client_b, maria, jose):
    _fill(maria, "MARIA")
    _fill(jose, "JOSE")
    jose_ids = {
        "appointments": set(
            Appointment.objects.filter(care_recipient=jose).values_list("pk", flat=True)
        ),
        "medications": set(jose.medications.values_list("pk", flat=True)),
        "meals": set(jose.meal_plan_items.values_list("pk", flat=True)),
        "food": set(FoodRecord.objects.filter(care_recipient=jose).values_list("pk", flat=True)),
        "indicators": set(jose.health_indicators.values_list("pk", flat=True)),
    }

    maria_body = get(client_a, maria).json()
    text = json.dumps(maria_body, ensure_ascii=False)
    assert "JOSE" not in text
    assert "José" not in text
    assert str(jose.pk) not in text

    appointments = maria_body["appointments"]
    assert {a["id"] for a in appointments["today"]} & jose_ids["appointments"] == set()
    assert appointments["next"]["id"] not in jose_ids["appointments"]
    assert {d["medication_id"] for d in maria_body["medications"]["doses"]} & jose_ids[
        "medications"
    ] == set()
    assert {m["plan_item_id"] for m in maria_body["nutrition"]["meals"]} & jose_ids[
        "meals"
    ] == set()
    assert {r["id"] for r in maria_body["nutrition"]["other_food_records"]} & jose_ids[
        "food"
    ] == set()
    assert {i["id"] for i in maria_body["indicators"].values()} & jose_ids["indicators"] == set()
    assert maria_body["hydration"]["consumed_ml"] == 500

    # E o contrário, pela conta do José.
    jose_text = json.dumps(get(client_b, jose).json(), ensure_ascii=False)
    assert "MARIA" not in jose_text
    assert str(maria.pk) not in jose_text


# Eficiência ----------------------------------------------------------------------------------


def _count_queries(client, recipient):
    with at(NOW), CaptureQueriesContext(connection) as ctx:
        assert client.get(url(recipient)).status_code == 200
    return len(ctx.captured_queries)


def test_quantidade_de_consultas_ao_banco_nao_cresce_com_os_dados(client_a, user_a):
    small = create_care_recipient(user=user_a, full_name="Pequena", birth_date="1950-01-01")
    _fill(small, "P")
    big = create_care_recipient(user=user_a, full_name="Grande", birth_date="1950-01-01")
    for i in range(6):
        _fill(big, f"G{i}")

    small_count = _count_queries(client_a, small)
    big_count = _count_queries(client_a, big)
    assert small_count == big_count  # sem N+1
    assert small_count <= 12
