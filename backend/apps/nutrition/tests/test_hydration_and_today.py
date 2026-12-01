import pytest
from django.db import IntegrityError, transaction
from django.urls import reverse

from apps.care.services import create_care_recipient
from apps.care.tests.conftest import make_user
from apps.nutrition.models import FoodRecord, HydrationRecord

from .conftest import at, local, make_plan

pytestmark = pytest.mark.django_db

# 01/12/2026 15h em São Paulo.
NOW = "2026-12-01T18:00:00"


def water_url(recipient):
    return reverse("hydration-list", args=[recipient.pk])


def water_item_url(recipient, record):
    pk = record if isinstance(record, int) else record.pk
    return reverse("hydration-detail", args=[recipient.pk, pk])


def today_url(recipient):
    return reverse("nutrition-today", args=[recipient.pk])


def drink(recipient, amount, when):
    return HydrationRecord.objects.create(
        care_recipient=recipient, amount_ml=amount, recorded_at=when
    )


# Hidratação -------------------------------------------------------------------------


def test_18_registrar_agua(client_member, member, maria):
    with at(NOW):
        response = client_member.post(water_url(maria), {"amount_ml": 200})
    assert response.status_code == 201
    body = response.json()
    assert body["amount_ml"] == 200
    assert body["recorded_at"] == "2026-12-01T15:00:00-03:00"  # agora, pelo servidor
    assert body["recorded_by"]["id"] == str(member.pk)
    assert HydrationRecord.objects.get().care_recipient == maria


def test_registrar_agua_em_horario_passado(client_a, maria):
    with at(NOW):
        response = client_a.post(
            water_url(maria), {"amount_ml": 300, "recorded_at": "2026-12-01T08:00:00-03:00"}
        )
    assert response.status_code == 201
    assert response.json()["recorded_at"] == "2026-12-01T08:00:00-03:00"


@pytest.mark.parametrize("amount", [0, -200, "abc", 2.5, 2_147_483_648, None])
def test_19_quantidade_positiva(client_a, maria, amount):
    with at(NOW):
        response = client_a.post(water_url(maria), {"amount_ml": amount}, format="json")
    assert response.status_code == 400
    assert "amount_ml" in response.json()
    assert not HydrationRecord.objects.exists()


@pytest.mark.parametrize("amount", [3001, 5000])
def test_sem_teto_arbitrario_por_registro(client_a, maria, amount):
    with at(NOW):
        response = client_a.post(water_url(maria), {"amount_ml": amount})
        hydration = client_a.get(today_url(maria)).json()["hydration"]
    assert response.status_code == 201
    assert response.json()["amount_ml"] == amount
    # Total real, restante zerado e percentual limitado a 100.
    assert hydration["consumed_ml"] == amount
    assert hydration["remaining_ml"] == 0
    assert hydration["progress_percent"] == 100


def test_today_soma_registros_grandes_e_pequenos(client_a, maria):
    with at(NOW):
        for amount in (200, 3500, 300):
            client_a.post(water_url(maria), {"amount_ml": amount})
        hydration = client_a.get(today_url(maria)).json()["hydration"]
    assert hydration["consumed_ml"] == 4000
    assert hydration["remaining_ml"] == 0
    assert hydration["progress_percent"] == 100
    assert len(hydration["records"]) == 3


def test_horario_futuro_recusado(client_a, maria):
    with at(NOW):
        response = client_a.post(
            water_url(maria), {"amount_ml": 200, "recorded_at": "2026-12-01T15:30:00-03:00"}
        )
    assert response.status_code == 400
    assert "recorded_at" in response.json()


def test_banco_quantidade_positiva(maria):
    with pytest.raises(IntegrityError), transaction.atomic():
        drink(maria, 0, local("2026-12-01"))


def test_20_listar(client_a, maria):
    drink(maria, 200, local("2026-12-01", 8))
    drink(maria, 500, local("2026-12-01", 14))
    response = client_a.get(water_url(maria))
    assert [r["amount_ml"] for r in response.json()] == [500, 200]


def test_21_editar(client_member, maria):
    record = drink(maria, 200, local("2026-12-01", 8))
    with at(NOW):
        response = client_member.patch(water_item_url(maria, record), {"amount_ml": 250})
    assert response.status_code == 200
    record.refresh_from_db()
    assert record.amount_ml == 250


def test_22_excluir(client_member, maria):
    record = drink(maria, 200, local("2026-12-01", 8))
    assert client_member.delete(water_item_url(maria, record)).status_code == 204
    assert not HydrationRecord.objects.exists()
    assert client_member.delete(water_item_url(maria, record)).status_code == 404


@pytest.fixture
def historico(maria):
    # 23:30 do dia 29 em São Paulo = 02:30 UTC do dia 30.
    drink(maria, 100, local("2026-11-29", 23, 30))
    drink(maria, 200, local("2026-11-30", 0, 30))
    drink(maria, 300, local("2026-11-30", 20))
    drink(maria, 400, local("2026-12-01", 9))
    return maria


def _amounts(response):
    return sorted(r["amount_ml"] for r in response.json())


def test_23_filtro_date_no_fuso_da_pessoa(client_a, historico):
    assert _amounts(client_a.get(water_url(historico), {"date": "2026-11-30"})) == [200, 300]
    assert _amounts(client_a.get(water_url(historico), {"date": "2026-11-29"})) == [100]


def test_24_filtro_from(client_a, historico):
    assert _amounts(client_a.get(water_url(historico), {"from": "2026-11-30"})) == [200, 300, 400]


def test_25_filtro_to(client_a, historico):
    assert _amounts(client_a.get(water_url(historico), {"to": "2026-11-30"})) == [100, 200, 300]


def test_26_from_depois_de_to(client_a, historico):
    response = client_a.get(water_url(historico), {"from": "2026-12-01", "to": "2026-11-30"})
    assert response.status_code == 400
    assert "from" in response.json()


@pytest.mark.parametrize("params", [{"date": "ontem"}, {"from": "2026-13-01"}, {"to": "x"}])
def test_filtros_invalidos_da_agua(client_a, historico, params):
    assert client_a.get(water_url(historico), params).status_code == 400


def test_27_isolamento_da_agua(client_a, client_b, maria, jose):
    record = drink(maria, 200, local("2026-12-01"))
    drink(jose, 999, local("2026-12-01"))

    assert _amounts(client_a.get(water_url(maria))) == [200]
    assert client_b.get(water_url(maria)).status_code == 404
    assert client_b.post(water_url(maria), {"amount_ml": 200}).status_code == 404
    assert client_b.get(water_item_url(jose, record)).status_code == 404
    assert client_b.patch(water_item_url(jose, record), {"amount_ml": 1}).status_code == 404
    assert client_b.delete(water_item_url(jose, record)).status_code == 404
    record.refresh_from_db()
    assert record.amount_ml == 200


def test_campos_do_servidor_ignorados(client_a, user_a, maria, jose):
    other = make_user("eva@example.com")
    with at(NOW):
        response = client_a.post(
            water_url(maria),
            {
                "amount_ml": 200,
                "id": 999,
                "care_recipient": str(jose.pk),
                "recorded_by": str(other.pk),
                "created_at": "2000-01-01T00:00:00Z",
            },
        )
    record = HydrationRecord.objects.get(pk=response.json()["id"])
    assert record.pk != 999
    assert record.care_recipient == maria
    assert record.recorded_by == user_a
    assert record.created_at.year == 2026


def test_arquivada_bloqueia_escrita_na_agua(client_a, maria):
    record = drink(maria, 200, local("2026-12-01"))
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    assert client_a.get(water_url(maria)).status_code == 200
    assert client_a.post(water_url(maria), {"amount_ml": 200}).status_code == 409
    assert client_a.patch(water_item_url(maria, record), {"amount_ml": 1}).status_code == 409
    assert client_a.delete(water_item_url(maria, record)).status_code == 409


# Hoje ---------------------------------------------------------------------------


def test_28_today_no_fuso_da_pessoa(client_a, maria):
    drink(maria, 200, local("2026-12-01", 22))  # 01h UTC do dia 2
    # 01:30 UTC do dia 2 = 22:30 do dia 1 em São Paulo.
    with at("2026-12-02T01:30:00"):
        body = client_a.get(today_url(maria)).json()
        assert body["date"] == "2026-12-01"
        assert body["hydration"]["consumed_ml"] == 200

        # Em Lisboa já é dia 2: a água das 22h de São Paulo (01h UTC) conta
        # para o dia 2 de lá.
        maria.timezone = "Europe/Lisbon"
        maria.save()
        lisbon = client_a.get(today_url(maria)).json()
    assert lisbon["date"] == "2026-12-02"
    assert lisbon["hydration"]["consumed_ml"] == 200


def test_29_30_soma_so_a_agua_de_hoje(client_a, historico):
    drink(historico, 350, local("2026-12-01", 14, 59))
    with at(NOW):
        hydration = client_a.get(today_url(historico)).json()["hydration"]
    assert hydration["consumed_ml"] == 750  # 400 + 350
    assert sorted(r["amount_ml"] for r in hydration["records"]) == [350, 400]


def test_31_today_nao_mistura_pessoas(client_a, client_b, maria, jose):
    drink(maria, 600, local("2026-12-01"))
    drink(jose, 1500, local("2026-12-01"))
    make_plan(jose, "Almoço do José", "almoco", "12:00", 0)
    with at(NOW):
        maria_today = client_a.get(today_url(maria)).json()
        jose_today = client_b.get(today_url(jose)).json()
        assert client_b.get(today_url(maria)).status_code == 404
    assert maria_today["hydration"]["consumed_ml"] == 600
    assert maria_today["meals"] == []
    assert jose_today["hydration"]["consumed_ml"] == 1500
    assert [m["plan_item"]["name"] for m in jose_today["meals"]] == ["Almoço do José"]


@pytest.mark.parametrize(
    ("goal", "consumed", "remaining", "percent"),
    [(2000, 1250, 750, 63), (2000, 0, 2000, 0), (1500, 1500, 0, 100), (2000, 2600, 0, 100)],
    ids=["parcial", "nada", "exato", "passou-da-meta"],
)
def test_32_33_34_meta_e_restante(client_a, maria, goal, consumed, remaining, percent):
    maria.daily_water_goal_ml = goal
    maria.save()
    if consumed:
        drink(maria, consumed, local("2026-12-01", 10))
    with at(NOW):
        hydration = client_a.get(today_url(maria)).json()["hydration"]
    assert hydration["goal_ml"] == goal
    assert hydration["consumed_ml"] == consumed  # o real, mesmo acima da meta
    assert hydration["remaining_ml"] == remaining
    assert hydration["progress_percent"] == percent


def test_35_refeicoes_de_hoje_como_no_app(client_a, maria, plano):
    plano[2].is_active = False  # lanche desativado
    plano[2].save()
    with at(NOW):
        client_a.post(reverse("food-record-list", args=[maria.pk]), {"meal_plan_item": plano[0].pk})
        client_a.post(
            reverse("food-record-list", args=[maria.pk]),
            {"meal_plan_item": plano[1].pk, "date": "2026-11-30"},  # ontem
        )
        client_a.post(reverse("food-record-list", args=[maria.pk]), {"name": "Avulsa"})
        body = client_a.get(today_url(maria)).json()

    assert body["date"] == "2026-12-01"
    meals = [(m["plan_item"]["name"], m["completed"]) for m in body["meals"]]
    assert meals == [("Café da manhã", True), ("Almoço", False), ("Jantar", False)]
    assert body["meals"][0]["food_record"]["name"] == "Café da manhã"
    assert body["meals"][1]["food_record"] is None
    assert [r["name"] for r in body["other_food_records"]] == ["Avulsa"]


def test_today_registro_de_item_excluido_continua_visivel(client_a, maria, plano):
    with at(NOW):
        client_a.post(reverse("food-record-list", args=[maria.pk]), {"meal_plan_item": plano[3].pk})
        client_a.delete(reverse("meal-plan-detail", args=[maria.pk, plano[3].pk]))
        body = client_a.get(today_url(maria)).json()
    assert [m["plan_item"]["name"] for m in body["meals"]] == ["Café da manhã", "Almoço", "Lanche"]
    assert [r["name"] for r in body["other_food_records"]] == ["Jantar"]


def test_today_pessoa_nova_sem_dados(client_a, user_a):
    nova = create_care_recipient(user=user_a, full_name="Nova", birth_date="1950-01-01")
    with at(NOW):
        body = client_a.get(today_url(nova)).json()
    assert body["meals"] == []
    assert body["other_food_records"] == []
    assert body["hydration"] == {
        "goal_ml": 2000,
        "consumed_ml": 0,
        "remaining_ml": 2000,
        "progress_percent": 0,
        "records": [],
    }


def test_today_exige_vinculo(client_b, maria):
    assert client_b.get(today_url(maria)).status_code == 404


def test_today_le_pessoa_arquivada(client_a, maria):
    drink(maria, 200, local("2026-12-01"))
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    with at(NOW):
        response = client_a.get(today_url(maria))
    assert response.status_code == 200
    assert response.json()["hydration"]["consumed_ml"] == 200


def test_food_records_permanecem_apos_excluir_tudo_do_plano(client_a, maria, plano):
    with at(NOW):
        for item in plano:
            client_a.post(reverse("food-record-list", args=[maria.pk]), {"meal_plan_item": item.pk})
    for item in plano:
        client_a.delete(reverse("meal-plan-detail", args=[maria.pk, item.pk]))
    assert FoodRecord.objects.filter(care_recipient=maria).count() == 4
    assert set(FoodRecord.objects.values_list("name", flat=True)) == {p.name for p in plano}
