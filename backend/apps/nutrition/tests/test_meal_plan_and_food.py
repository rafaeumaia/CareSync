import datetime
import threading

import pytest
from django.db import IntegrityError, connection, transaction
from django.urls import reverse

from apps.care.services import create_care_recipient
from apps.care.tests.conftest import client_for, make_user
from apps.nutrition.models import FoodRecord, MealPlanItem

from .conftest import at, make_plan

pytestmark = pytest.mark.django_db

# 01/12/2026 15h em São Paulo.
NOW = "2026-12-01T18:00:00"


def plan_url(recipient):
    return reverse("meal-plan-list", args=[recipient.pk])


def plan_item_url(recipient, item):
    return reverse("meal-plan-detail", args=[recipient.pk, item.pk])


def food_url(recipient):
    return reverse("food-record-list", args=[recipient.pk])


def food_item_url(recipient, record):
    pk = record if isinstance(record, int) else record.pk
    return reverse("food-record-detail", args=[recipient.pk, pk])


def names(response):
    return [i["name"] for i in response.json()]


# Planejamento ----------------------------------------------------------------------


def test_01_listar_plano(client_member, maria, plano):
    response = client_member.get(plan_url(maria))
    assert response.status_code == 200
    assert names(response) == ["Café da manhã", "Almoço", "Lanche", "Jantar"]
    first = response.json()[0]
    assert first["meal_type"] == "cafe_da_manha"
    assert first["time"] == "07:00"
    assert first["is_active"] is True


def test_02_criar_item_no_fim(client_member, member, maria, plano):
    response = client_member.post(
        plan_url(maria), {"meal_type": "lanche", "name": "Ceia", "time": "21:30"}
    )
    assert response.status_code == 201
    body = response.json()
    assert body["position"] == 4
    assert body["created_by"]["id"] == str(member.pk)
    assert MealPlanItem.objects.get(pk=body["id"]).care_recipient == maria


def test_criar_item_sem_horario(client_a, maria):
    response = client_a.post(plan_url(maria), {"meal_type": "almoco", "name": "Almoço"})
    assert response.status_code == 201
    assert response.json()["time"] is None
    assert response.json()["position"] == 0


@pytest.mark.parametrize(
    ("campo", "valor"),
    [("meal_type", "brunch"), ("meal_type", ""), ("name", "  "), ("time", "7h"), ("position", -1)],
)
def test_validacao_do_plano(client_a, maria, campo, valor):
    payload = {"meal_type": "almoco", "name": "Almoço", campo: valor}
    response = client_a.post(plan_url(maria), payload)
    assert response.status_code == 400
    assert campo in response.json()


def test_03_editar_item(client_a, maria, plano):
    response = client_a.patch(
        plan_item_url(maria, plano[1]), {"time": "12:30", "description": "Peixe"}
    )
    assert response.status_code == 200
    plano[1].refresh_from_db()
    assert plano[1].time == datetime.time(12, 30)
    assert plano[1].description == "Peixe"


def test_04_desativar_e_excluir(client_a, maria, plano):
    assert client_a.patch(plan_item_url(maria, plano[2]), {"is_active": False}).status_code == 200
    assert names(client_a.get(plan_url(maria))) == ["Café da manhã", "Almoço", "Jantar"]
    assert names(client_a.get(plan_url(maria), {"active": "false"})) == ["Lanche"]

    assert client_a.delete(plan_item_url(maria, plano[3])).status_code == 204
    assert not MealPlanItem.objects.filter(pk=plano[3].pk).exists()


def test_05_ordenacao(client_a, maria):
    make_plan(maria, "C", "jantar", "19:00", 2)
    make_plan(maria, "A2", "almoco", "13:00", 0)
    make_plan(maria, "A1", "cafe_da_manha", "07:00", 0)
    make_plan(maria, "B", "lanche", None, 1)
    assert names(client_a.get(plan_url(maria))) == ["A1", "A2", "B", "C"]


def test_filtro_active_invalido(client_a, maria):
    assert client_a.get(plan_url(maria), {"active": "talvez"}).status_code == 400


def test_06_isolamento_do_plano(client_a, client_b, maria, jose, plano):
    jose_item = make_plan(jose, "Almoço do José", "almoco", "12:00", 0)

    assert client_b.get(plan_url(maria)).status_code == 404
    assert client_b.post(plan_url(maria), {"meal_type": "almoco", "name": "X"}).status_code == 404
    # Item da Maria pela URL do José, e o contrário.
    assert client_b.get(plan_item_url(jose, plano[0])).status_code == 404
    assert client_b.patch(plan_item_url(jose, plano[0]), {"name": "X"}).status_code == 404
    assert client_b.delete(plan_item_url(jose, plano[0])).status_code == 404
    assert client_a.get(plan_item_url(maria, jose_item)).status_code == 404
    assert names(client_a.get(plan_url(maria))) == [p.name for p in plano]
    plano[0].refresh_from_db()
    assert plano[0].name == "Café da manhã"


def test_07_arquivada_bloqueia_escrita_no_plano(client_a, maria, plano):
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    assert client_a.get(plan_url(maria)).status_code == 200
    assert client_a.post(plan_url(maria), {"meal_type": "almoco", "name": "X"}).status_code == 409
    assert client_a.patch(plan_item_url(maria, plano[0]), {"name": "X"}).status_code == 409
    assert client_a.delete(plan_item_url(maria, plano[0])).status_code == 409


def test_banco_valida_tipo_do_plano(maria):
    with pytest.raises(IntegrityError), transaction.atomic():
        make_plan(maria, "X", "brunch", "10:00", 0)


# Registros de refeição -----------------------------------------------------------------


def test_08_13_confirmar_refeicao_planejada(client_member, member, maria, plano):
    with at(NOW):
        response = client_member.post(food_url(maria), {"meal_plan_item": plano[1].pk})

    assert response.status_code == 201
    body = response.json()
    assert body["meal_plan_item"] == plano[1].pk
    assert body["date"] == "2026-12-01"
    # Cópia do plano.
    assert (body["name"], body["meal_type"], body["time"], body["description"]) == (
        "Almoço",
        "almoco",
        "12:00",
        "Arroz + feijão",
    )
    assert body["recorded_by"]["id"] == str(member.pk)
    assert FoodRecord.objects.get().care_recipient == maria


def test_confirmar_de_novo_e_idempotente(client_a, client_member, maria, plano):
    with at(NOW):
        first = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk})
        second = client_member.post(food_url(maria), {"meal_plan_item": plano[0].pk})
    assert first.status_code == 201
    assert second.status_code == 200
    assert second.json()["id"] == first.json()["id"]
    assert FoodRecord.objects.count() == 1


def test_mesma_refeicao_em_dias_diferentes(client_a, maria, plano):
    with at(NOW):
        ontem = client_a.post(
            food_url(maria), {"meal_plan_item": plano[0].pk, "date": "2026-11-30"}
        )
        hoje = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk})
    assert ontem.status_code == hoje.status_code == 201
    assert FoodRecord.objects.count() == 2


def test_refeicao_avulsa(client_a, maria):
    with at(NOW):
        response = client_a.post(
            food_url(maria),
            {"name": "Lanche da tarde", "time": "16:30", "description": "Banana com aveia"},
        )
    assert response.status_code == 201
    body = response.json()
    assert body["meal_plan_item"] is None
    assert body["meal_type"] == ""
    assert body["time"] == "16:30"


@pytest.mark.parametrize(
    "payload",
    [
        {},
        {"name": "  "},
        {"name": "X", "meal_type": "brunch"},
        {"name": "X", "date": "2026-12-02"},
        {"name": "X", "date": "01/12/2026"},
        {"name": "X", "time": "16h"},
        {"meal_plan_item": 999_999},
        {"meal_plan_item": "abc"},
    ],
)
def test_validacao_do_registro(client_a, maria, payload):
    with at(NOW):
        response = client_a.post(food_url(maria), payload)
    assert response.status_code == 400
    assert not FoodRecord.objects.exists()


def test_09_10_listar_e_detalhe(client_a, maria, plano):
    with at(NOW):
        created = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk}).json()
        client_a.post(food_url(maria), {"name": "Avulsa", "date": "2026-11-30"})
        listing = client_a.get(food_url(maria))
        detail = client_a.get(food_item_url(maria, created["id"]))
    assert [(r["date"], r["name"]) for r in listing.json()] == [
        ("2026-12-01", "Café da manhã"),
        ("2026-11-30", "Avulsa"),
    ]
    assert detail.status_code == 200
    assert detail.json()["name"] == "Café da manhã"


def test_11_editar_registro(client_member, maria, plano):
    with at(NOW):
        record = client_member.post(food_url(maria), {"meal_plan_item": plano[1].pk}).json()
        response = client_member.patch(
            food_item_url(maria, record["id"]), {"description": "Só salada", "time": "13:00"}
        )
    assert response.status_code == 200
    saved = FoodRecord.objects.get()
    assert saved.description == "Só salada"
    assert saved.time == datetime.time(13, 0)
    assert saved.meal_plan_item == plano[1]


def test_registro_nao_troca_item_do_plano(client_a, maria, plano):
    with at(NOW):
        record = client_a.post(food_url(maria), {"meal_plan_item": plano[1].pk}).json()
        response = client_a.patch(
            food_item_url(maria, record["id"]), {"meal_plan_item": plano[2].pk}
        )
    assert response.status_code == 400
    assert "meal_plan_item" in response.json()


def test_12_excluir_registro_desfaz_confirmacao(client_a, maria, plano):
    with at(NOW):
        record = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk}).json()
        assert client_a.delete(food_item_url(maria, record["id"])).status_code == 204
        assert client_a.delete(food_item_url(maria, record["id"])).status_code == 404
        again = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk})
    assert again.status_code == 201


def test_14_registro_permanece_apos_editar_o_plano(client_a, maria, plano):
    with at(NOW):
        record = client_a.post(food_url(maria), {"meal_plan_item": plano[1].pk}).json()
    client_a.patch(
        plan_item_url(maria, plano[1]),
        {"name": "Almoço leve", "time": "11:30", "description": "Peixe", "meal_type": "lanche"},
    )
    saved = client_a.get(food_item_url(maria, record["id"])).json()
    assert (saved["name"], saved["time"], saved["description"], saved["meal_type"]) == (
        "Almoço",
        "12:00",
        "Arroz + feijão",
        "almoco",
    )
    assert saved["meal_plan_item"] == plano[1].pk


def test_15_registro_permanece_apos_desativar_e_excluir_o_plano(client_a, maria, plano):
    with at(NOW):
        lunch = client_a.post(food_url(maria), {"meal_plan_item": plano[1].pk}).json()
        dinner = client_a.post(
            food_url(maria), {"meal_plan_item": plano[3].pk, "date": "2026-11-30"}
        ).json()
    client_a.patch(plan_item_url(maria, plano[1]), {"is_active": False})
    client_a.delete(plan_item_url(maria, plano[3]))

    lunch_saved = client_a.get(food_item_url(maria, lunch["id"])).json()
    dinner_saved = client_a.get(food_item_url(maria, dinner["id"])).json()
    assert lunch_saved["name"] == "Almoço"
    assert lunch_saved["meal_plan_item"] == plano[1].pk
    assert dinner_saved["name"] == "Jantar"
    assert dinner_saved["date"] == "2026-11-30"
    assert dinner_saved["meal_plan_item"] is None  # item excluído
    assert FoodRecord.objects.count() == 2


def test_16_isolamento_dos_registros(client_a, client_b, maria, jose, plano):
    jose_item = make_plan(jose, "Almoço do José", "almoco", "12:00", 0)
    with at(NOW):
        record = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk}).json()
        # B não confirma refeição planejada da Maria pela URL do José.
        cross = client_b.post(food_url(jose), {"meal_plan_item": plano[0].pk})
        # A não confirma o item do José pela URL da Maria.
        cross_a = client_a.post(food_url(maria), {"meal_plan_item": jose_item.pk})

    assert cross.status_code == 400
    assert cross_a.status_code == 400
    assert client_b.get(food_url(maria)).status_code == 404
    assert client_b.get(food_item_url(jose, record["id"])).status_code == 404
    assert client_b.patch(food_item_url(jose, record["id"]), {"name": "X"}).status_code == 404
    assert client_b.delete(food_item_url(jose, record["id"])).status_code == 404
    assert FoodRecord.objects.count() == 1


def test_17_arquivada_bloqueia_escrita_nos_registros(client_a, maria, plano):
    with at(NOW):
        record = client_a.post(food_url(maria), {"meal_plan_item": plano[0].pk}).json()
        client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
        assert client_a.get(food_url(maria)).status_code == 200
        assert client_a.post(food_url(maria), {"meal_plan_item": plano[1].pk}).status_code == 409
        assert client_a.post(food_url(maria), {"name": "X"}).status_code == 409
        assert client_a.patch(food_item_url(maria, record["id"]), {"name": "X"}).status_code == 409
        assert client_a.delete(food_item_url(maria, record["id"])).status_code == 409


@pytest.mark.parametrize(
    ("params", "expected"),
    [
        ({"date": "2026-11-30"}, ["2026-11-30"]),
        ({"from": "2026-11-30"}, ["2026-12-01", "2026-11-30"]),
        ({"to": "2026-11-29"}, ["2026-11-29"]),
    ],
)
def test_filtros_dos_registros(client_a, maria, params, expected):
    for day in ["2026-11-29", "2026-11-30", "2026-12-01"]:
        FoodRecord.objects.create(care_recipient=maria, date=day, name=f"R {day}")
    response = client_a.get(food_url(maria), params)
    assert [r["date"] for r in response.json()] == expected


@pytest.mark.parametrize(
    "params", [{"date": "ontem"}, {"from": "2026-12-01", "to": "2026-11-01"}, {"to": "x"}]
)
def test_filtros_invalidos_dos_registros(client_a, maria, params):
    assert client_a.get(food_url(maria), params).status_code == 400


def test_banco_uma_confirmacao_por_item_e_dia(maria, plano):
    FoodRecord.objects.create(
        care_recipient=maria, meal_plan_item=plano[0], date="2026-12-01", name="Café"
    )
    with pytest.raises(IntegrityError), transaction.atomic():
        FoodRecord.objects.create(
            care_recipient=maria, meal_plan_item=plano[0], date="2026-12-01", name="Café"
        )
    # Avulsas não têm essa restrição.
    FoodRecord.objects.create(care_recipient=maria, date="2026-12-01", name="Avulsa")
    FoodRecord.objects.create(care_recipient=maria, date="2026-12-01", name="Avulsa")


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("rodada", range(3))
def test_confirmar_ao_mesmo_tempo_nao_duplica(rodada):
    ana = make_user(f"ana{rodada}@example.com")
    maria = create_care_recipient(user=ana, full_name="Maria", birth_date="1945-03-15")
    item = make_plan(maria, "Almoço", "almoco", "12:00", 0)
    url = food_url(maria)

    barrier = threading.Barrier(4)
    statuses = []

    def worker():
        try:
            client = client_for(ana)
            barrier.wait()
            statuses.append(client.post(url, {"meal_plan_item": item.pk}).status_code)
        finally:
            connection.close()

    threads = [threading.Thread(target=worker) for _ in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)

    assert sorted(statuses) == [200, 200, 200, 201]
    assert FoodRecord.objects.filter(meal_plan_item=item).count() == 1
