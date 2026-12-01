import datetime
import uuid
from decimal import Decimal
from unittest import mock

import pytest
from django.db import IntegrityError, transaction
from django.urls import reverse

from apps.care.tests.conftest import make_user
from apps.health.models import HealthIndicator

pytestmark = pytest.mark.django_db

SAO_PAULO = datetime.timezone(datetime.timedelta(hours=-3))


def list_url(recipient):
    return reverse("indicator-list", args=[recipient.pk])


def detail_url(recipient, indicator):
    pk = indicator if isinstance(indicator, int) else indicator.pk
    return reverse("indicator-detail", args=[recipient.pk, pk])


def at(iso_utc):
    """Congela "agora" (UTC)."""
    moment = datetime.datetime.fromisoformat(iso_utc).replace(tzinfo=datetime.UTC)
    return mock.patch("django.utils.timezone.now", return_value=moment)


def local(day, hour=9, minute=0):
    """Instante em São Paulo (UTC-3)."""
    y, m, d = map(int, day.split("-"))
    return datetime.datetime(y, m, d, hour, minute, tzinfo=SAO_PAULO)


def make(recipient, kind="glucose", when=None, **values):
    if kind == "pressure":
        values.setdefault("systolic", Decimal("120"))
        values.setdefault("diastolic", Decimal("80"))
    else:
        values.setdefault("value", Decimal("100"))
    return HealthIndicator.objects.create(
        care_recipient=recipient, type=kind, measured_at=when or local("2026-12-01"), **values
    )


# "Agora": 01/12/2026 15h em São Paulo.
NOW = "2026-12-01T18:00:00"

PRESSURE = {
    "type": "pressure",
    "measured_at": "2026-12-01T08:30:00-03:00",
    "systolic": 126,
    "diastolic": 80,
}
GLUCOSE = {"type": "glucose", "measured_at": "2026-12-01T07:00:00-03:00", "value": 109}
TEMPERATURE = {"type": "temperature", "measured_at": "2026-12-01T14:00:00-03:00", "value": 36.5}
WEIGHT = {"type": "weight", "measured_at": "2026-12-01T09:00:00-03:00", "value": 68.4}


def post(client, recipient, payload):
    with at(NOW):
        return client.post(list_url(recipient), payload, format="json")


# CRUD ------------------------------------------------------------------------------


def test_01_membro_lista(client_member, maria):
    make(maria, "weight", value=Decimal("68.4"))
    response = client_member.get(list_url(maria))
    assert response.status_code == 200
    assert [(i["type"], i["value"]) for i in response.json()] == [("weight", 68.4)]


def test_02_sem_vinculo_404(client_b, maria):
    indicator = make(maria)
    assert client_b.get(list_url(maria)).status_code == 404
    assert post(client_b, maria, GLUCOSE).status_code == 404
    assert client_b.get(detail_url(maria, indicator)).status_code == 404
    assert client_b.patch(detail_url(maria, indicator), {"value": 1}).status_code == 404
    assert client_b.delete(detail_url(maria, indicator)).status_code == 404
    indicator.refresh_from_db()
    assert indicator.value == Decimal("100")


def test_03_criar_pressao(client_a, user_a, maria):
    response = post(client_a, maria, PRESSURE)

    assert response.status_code == 201
    body = response.json()
    assert body["type"] == "pressure"
    assert body["unit"] == "mmHg"
    assert body["systolic"] == 126
    assert body["diastolic"] == 80
    assert body["value"] is None
    assert body["recorded_by"] == {"id": str(user_a.pk), "full_name": user_a.full_name}
    indicator = HealthIndicator.objects.get(pk=body["id"])
    assert indicator.care_recipient == maria
    assert indicator.measured_at == local("2026-12-01", 8, 30)


@pytest.mark.parametrize(
    ("payload", "unit", "value"),
    [(GLUCOSE, "mg/dL", 109), (TEMPERATURE, "°C", 36.5), (WEIGHT, "kg", 68.4)],
    ids=["04-glicemia", "05-temperatura", "06-peso"],
)
def test_04_05_06_criar_valor_simples(client_a, maria, payload, unit, value):
    response = post(client_a, maria, payload)

    assert response.status_code == 201
    body = response.json()
    assert body["type"] == payload["type"]
    assert body["unit"] == unit
    assert body["value"] == value
    assert body["systolic"] is None and body["diastolic"] is None
    assert HealthIndicator.objects.get(pk=body["id"]).value == Decimal(str(value))


def test_aceita_texto_numerico_e_duas_casas(client_a, maria):
    response = post(client_a, maria, {**WEIGHT, "value": "68.45"})
    assert response.status_code == 201
    assert response.json()["value"] == 68.45


def test_07_detalhe(client_a, maria):
    indicator = make(maria, "temperature", value=Decimal("36.5"))
    response = client_a.get(detail_url(maria, indicator))
    assert response.status_code == 200
    body = response.json()
    assert body["id"] == indicator.pk
    assert body["value"] == 36.5
    assert body["unit"] == "°C"
    assert set(body) == {
        "id",
        "type",
        "unit",
        "measured_at",
        "value",
        "systolic",
        "diastolic",
        "recorded_by",
        "created_at",
        "updated_at",
    }


def test_08_editar(client_member, maria):
    indicator = make(maria, "pressure")
    with at(NOW):
        response = client_member.patch(
            detail_url(maria, indicator),
            {"systolic": 130, "measured_at": "2026-12-01T10:00:00-03:00"},
        )
    assert response.status_code == 200
    indicator.refresh_from_db()
    assert indicator.systolic == Decimal("130")
    assert indicator.diastolic == Decimal("80")  # mantido
    assert indicator.measured_at == local("2026-12-01", 10)


def test_editar_preserva_autor(client_member, user_a, maria):
    indicator = make(maria, recorded_by=user_a)
    client_member.patch(detail_url(maria, indicator), {"value": 120})
    indicator.refresh_from_db()
    assert indicator.recorded_by == user_a


def test_editar_nao_muda_tipo(client_a, maria):
    indicator = make(maria, "glucose")
    response = client_a.patch(detail_url(maria, indicator), {"type": "weight"})
    assert response.status_code == 400
    assert "type" in response.json()
    indicator.refresh_from_db()
    assert indicator.type == "glucose"


def test_editar_valida_forma_com_valores_salvos(client_a, maria):
    indicator = make(maria, "pressure")
    # Valor simples numa pressão.
    assert client_a.patch(detail_url(maria, indicator), {"value": 100}).status_code == 400
    # Apagar um campo obrigatório.
    assert (
        client_a.patch(detail_url(maria, indicator), {"systolic": None}, format="json").status_code
        == 400
    )
    indicator.refresh_from_db()
    assert (indicator.systolic, indicator.diastolic) == (Decimal("120"), Decimal("80"))


def test_09_excluir(client_member, maria):
    indicator = make(maria)
    assert client_member.delete(detail_url(maria, indicator)).status_code == 204
    assert not HealthIndicator.objects.filter(pk=indicator.pk).exists()
    assert client_member.get(detail_url(maria, indicator)).status_code == 404


def test_put_nao_permitido(client_a, maria):
    assert client_a.put(detail_url(maria, make(maria)), GLUCOSE).status_code == 405


def test_10_11_arquivada_bloqueia_escrita_e_permite_leitura(client_a, maria):
    indicator = make(maria)
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))

    assert client_a.get(list_url(maria)).status_code == 200
    assert client_a.get(detail_url(maria, indicator)).status_code == 200
    assert post(client_a, maria, GLUCOSE).status_code == 409
    assert client_a.patch(detail_url(maria, indicator), {"value": 1}).status_code == 409
    assert client_a.delete(detail_url(maria, indicator)).status_code == 409
    assert HealthIndicator.objects.count() == 1


def test_exige_autenticacao(api_client, maria):
    assert api_client.get(list_url(maria)).status_code == 401


# Validação -------------------------------------------------------------------------


def _drop(payload, field):
    return {k: v for k, v in payload.items() if k != field}


def test_12_pressao_sem_sistolica(client_a, maria):
    response = post(client_a, maria, _drop(PRESSURE, "systolic"))
    assert response.status_code == 400
    assert "systolic" in response.json()


def test_13_pressao_sem_diastolica(client_a, maria):
    response = post(client_a, maria, _drop(PRESSURE, "diastolic"))
    assert response.status_code == 400
    assert "diastolic" in response.json()


def test_14_pressao_nao_aceita_valor_simples(client_a, maria):
    response = post(client_a, maria, {**PRESSURE, "value": 126})
    assert response.status_code == 400
    assert "value" in response.json()
    only_value = post(
        client_a, maria, {"type": "pressure", "measured_at": PRESSURE["measured_at"], "value": 126}
    )
    assert only_value.status_code == 400
    assert {"systolic", "diastolic"} <= only_value.json().keys()


def test_pressao_registra_valores_como_informados(client_a, maria):
    # Sem regra clínica entre sistólica e diastólica: só estrutura.
    for diastolic in (126, 130):
        response = post(client_a, maria, {**PRESSURE, "diastolic": diastolic})
        assert response.status_code == 201
        assert response.json()["diastolic"] == diastolic
    indicator = HealthIndicator.objects.first()
    response = client_a.patch(detail_url(maria, indicator), {"systolic": 90})
    assert response.status_code == 200
    assert response.json()["systolic"] == 90


@pytest.mark.parametrize("field", ["systolic", "diastolic"])
@pytest.mark.parametrize("value", [0, -80, "abc"])
def test_pressao_exige_numeros_positivos(client_a, maria, field, value):
    response = post(client_a, maria, {**PRESSURE, field: value})
    assert response.status_code == 400
    assert field in response.json()


@pytest.mark.parametrize("payload", [GLUCOSE, TEMPERATURE, WEIGHT], ids=["15", "16", "17"])
def test_15_16_17_valor_obrigatorio(client_a, maria, payload):
    response = post(client_a, maria, _drop(payload, "value"))
    assert response.status_code == 400
    assert "value" in response.json()


def test_18_tipo_invalido(client_a, maria):
    for kind in ["heart_rate", "Peso", "", None]:
        response = post(client_a, maria, {**GLUCOSE, "type": kind})
        assert response.status_code == 400
        assert "type" in response.json()


@pytest.mark.parametrize(
    ("payload", "extra"),
    [(GLUCOSE, "systolic"), (TEMPERATURE, "diastolic"), (WEIGHT, "systolic")],
)
def test_19_campos_incompativeis_recusados(client_a, maria, payload, extra):
    response = post(client_a, maria, {**payload, extra: 80})
    assert response.status_code == 400
    assert extra in response.json()
    assert not HealthIndicator.objects.exists()


@pytest.mark.parametrize("value", ["abc", "36,5", [], "1,5e2", {"v": 1}, "12.345", 0, -1, 100000])
def test_20_valores_nao_numericos_ou_invalidos(client_a, maria, value):
    response = post(client_a, maria, {**WEIGHT, "value": value})
    assert response.status_code == 400
    assert "value" in response.json()


@pytest.mark.parametrize("when", ["", "01/12/2026 08:00", "2026-13-01T08:00:00", "amanhã"])
def test_data_hora_invalida(client_a, maria, when):
    response = post(client_a, maria, {**GLUCOSE, "measured_at": when})
    assert response.status_code == 400
    assert "measured_at" in response.json()


def test_data_hora_obrigatoria_e_nao_futura(client_a, maria):
    assert "measured_at" in post(client_a, maria, _drop(GLUCOSE, "measured_at")).json()
    # 15:01 em São Paulo, quando "agora" é 15:00.
    future = post(client_a, maria, {**GLUCOSE, "measured_at": "2026-12-01T15:01:00-03:00"})
    assert future.status_code == 400
    assert "measured_at" in future.json()


def test_21_campos_read_only_nao_trocam_pessoa_nem_autor(client_a, user_a, maria, jose):
    other = make_user("eva@example.com")
    response = post(
        client_a,
        maria,
        {
            **GLUCOSE,
            "id": 999,
            "care_recipient": str(jose.pk),
            "recorded_by": str(other.pk),
            "unit": "mmol/L",
            "created_at": "2000-01-01T00:00:00Z",
        },
    )
    assert response.status_code == 201
    assert response.json()["unit"] == "mg/dL"
    indicator = HealthIndicator.objects.get(pk=response.json()["id"])
    assert indicator.pk != 999
    assert indicator.care_recipient == maria
    assert indicator.recorded_by == user_a
    assert indicator.created_at.year != 2000

    client_a.patch(
        detail_url(maria, indicator),
        {"care_recipient": str(jose.pk), "recorded_by": str(other.pk)},
    )
    indicator.refresh_from_db()
    assert indicator.care_recipient == maria
    assert indicator.recorded_by == user_a


def test_banco_garante_a_forma_de_cada_tipo(maria):
    bad = [
        {"type": "pressure", "value": 1, "systolic": None, "diastolic": None},
        {"type": "glucose", "value": None},
        {"type": "weight", "value": 1, "systolic": 120, "diastolic": 80},
        {"type": "pressure", "systolic": 120, "diastolic": 0},
        {"type": "weight", "value": 0},
        {"type": "heart_rate", "value": 70},
    ]
    for fields in bad:
        with pytest.raises(IntegrityError), transaction.atomic():
            HealthIndicator.objects.create(
                care_recipient=maria, measured_at=local("2026-12-01"), **fields
            )
    # Sem regra entre sistólica e diastólica também no banco.
    HealthIndicator.objects.create(
        care_recipient=maria,
        measured_at=local("2026-12-01"),
        type="pressure",
        systolic=80,
        diastolic=120,
    )


# Filtros ---------------------------------------------------------------------------


@pytest.fixture
def historico(maria):
    """Medições da Maria em vários dias (09h em São Paulo)."""
    days = {
        "2026-08-01": "weight",  # 122 dias antes
        "2026-09-03": "weight",  # 89 dias antes: dentro de 90 dias
        "2026-09-02": "glucose",  # 90 dias antes: fora de 90 dias
        "2026-11-01": "glucose",  # 30 dias antes: fora de 30 dias
        "2026-11-02": "weight",  # 29 dias antes: dentro de 30 dias
        "2026-11-24": "glucose",  # 7 dias antes: fora de 7 dias
        "2026-11-25": "weight",  # 6 dias antes: dentro de 7 dias
        "2026-12-01": "glucose",  # hoje
    }
    for day, kind in days.items():
        make(maria, kind, local(day))
    make(maria, "pressure", local("2026-11-30"))
    return maria


def _days(response):
    return [i["measured_at"][:10] for i in response.json()]


def test_22_filtro_type(client_a, historico):
    response = client_a.get(list_url(historico), {"type": "weight"})
    assert {i["type"] for i in response.json()} == {"weight"}
    assert len(response.json()) == 4


def test_23_filtro_from(client_a, historico):
    response = client_a.get(list_url(historico), {"from": "2026-11-30"})
    assert _days(response) == ["2026-12-01", "2026-11-30"]


def test_24_filtro_to(client_a, historico):
    response = client_a.get(list_url(historico), {"to": "2026-09-02"})
    assert _days(response) == ["2026-09-02", "2026-08-01"]


def test_25_intervalo(client_a, historico):
    response = client_a.get(list_url(historico), {"from": "2026-11-02", "to": "2026-11-25"})
    assert _days(response) == ["2026-11-25", "2026-11-24", "2026-11-02"]


def test_26_from_depois_de_to(client_a, historico):
    response = client_a.get(list_url(historico), {"from": "2026-12-01", "to": "2026-11-01"})
    assert response.status_code == 400
    assert "from" in response.json()


@pytest.mark.parametrize("params", [{"type": "Peso"}, {"from": "01/11/2026"}, {"to": "2026-02-30"}])
def test_filtros_invalidos(client_a, historico, params):
    assert client_a.get(list_url(historico), params).status_code == 400


@pytest.mark.parametrize(
    ("days", "start", "expected"),
    [
        (7, "2026-11-25", ["2026-12-01", "2026-11-30", "2026-11-25"]),
        (30, "2026-11-02", ["2026-12-01", "2026-11-30", "2026-11-25", "2026-11-24", "2026-11-02"]),
        (
            90,
            "2026-09-03",
            [
                "2026-12-01",
                "2026-11-30",
                "2026-11-25",
                "2026-11-24",
                "2026-11-02",
                "2026-11-01",
                "2026-09-03",
            ],
        ),
    ],
    ids=["27-7dias", "28-30dias", "29-90dias"],
)
def test_27_28_29_periodos_do_app(client_a, historico, days, start, expected):
    # Período do app: de hoje − (dias − 1) até hoje.
    today = datetime.date(2026, 12, 1)
    assert today - datetime.timedelta(days=days - 1) == datetime.date.fromisoformat(start)
    response = client_a.get(list_url(historico), {"from": start, "to": "2026-12-01"})
    assert _days(response) == expected


def test_30_tipo_e_periodo_combinados(client_a, historico):
    response = client_a.get(
        list_url(historico), {"type": "glucose", "from": "2026-11-02", "to": "2026-12-01"}
    )
    assert [(i["type"], i["measured_at"][:10]) for i in response.json()] == [
        ("glucose", "2026-12-01"),
        ("glucose", "2026-11-24"),
    ]


def test_periodo_usa_dias_no_fuso_da_pessoa(client_a, maria):
    # 23:30 do dia 30 em São Paulo = 02:30 do dia 1 em UTC.
    late = make(maria, when=local("2026-11-30", 23, 30))
    # 00:30 do dia 1 em São Paulo = 03:30 do dia 1 em UTC.
    early = make(maria, when=local("2026-12-01", 0, 30))

    def ids(params):
        return [i["id"] for i in client_a.get(list_url(maria), params).json()]

    assert ids({"from": "2026-12-01"}) == [early.pk]
    assert ids({"to": "2026-11-30"}) == [late.pk]
    assert ids({"from": "2026-11-30", "to": "2026-11-30"}) == [late.pk]

    # Para uma pessoa em Lisboa (UTC+0), 02:30 UTC do dia 1 já é dia 1.
    maria.timezone = "Europe/Lisbon"
    maria.save()
    assert ids({"from": "2026-12-01"}) == [early.pk, late.pk]
    assert ids({"to": "2026-11-30"}) == []


# Isolamento ------------------------------------------------------------------------


def test_31_maria_nao_mistura_com_jose(client_a, client_b, maria, jose):
    make(maria, "weight", value=Decimal("68"))
    make(jose, "weight", value=Decimal("80"))
    assert [i["value"] for i in client_a.get(list_url(maria)).json()] == [68]
    assert [i["value"] for i in client_b.get(list_url(jose)).json()] == [80]


def test_32_indicador_da_maria_pela_url_do_jose(client_b, maria, jose):
    indicator = make(maria)
    assert client_b.get(detail_url(jose, indicator)).status_code == 404
    assert client_b.patch(detail_url(jose, indicator), {"value": 1}).status_code == 404
    assert client_b.delete(detail_url(jose, indicator)).status_code == 404
    indicator.refresh_from_db()
    assert indicator.value == Decimal("100")


def test_404_igual_para_inexistente_e_alheio(client_b, maria, jose):
    alheio = client_b.get(detail_url(jose, make(maria)))
    inexistente = client_b.get(detail_url(jose, 999_999))
    assert alheio.status_code == inexistente.status_code == 404
    assert alheio.json() == inexistente.json()


def test_33_usuario_b_nao_acessa_maria(client_b, maria):
    make(maria)
    assert client_b.get(list_url(maria)).status_code == 404
    assert client_b.get(list_url(maria), {"type": "glucose"}).status_code == 404
    url = reverse("indicator-list", args=[uuid.uuid4()])
    assert client_b.get(url).status_code == 404


def test_34_membro_adicional_registra(client_member, member, maria):
    response = post(client_member, maria, PRESSURE)
    assert response.status_code == 201
    assert HealthIndicator.objects.get().recorded_by == member


def test_quem_sai_do_vinculo_perde_acesso(client_member, member, maria):
    make(maria)
    member.care_relationships.all().delete()
    assert client_member.get(list_url(maria)).status_code == 404


# Ordenação e gráficos ---------------------------------------------------------------


def test_35_mais_recentes_primeiro(client_a, maria):
    make(maria, when=local("2026-11-29"))
    make(maria, when=local("2026-12-01", 7))
    make(maria, when=local("2026-11-30"))
    make(maria, when=local("2026-12-01", 20))
    response = client_a.get(list_url(maria))
    assert [i["measured_at"] for i in response.json()] == [
        "2026-12-01T20:00:00-03:00",
        "2026-12-01T07:00:00-03:00",
        "2026-11-30T09:00:00-03:00",
        "2026-11-29T09:00:00-03:00",
    ]


def test_36_dados_para_graficos(client_a, maria):
    # Pressão e glicemia em dias alternados: cada série, invertida, fica
    # cronológica, com números (não strings) e a unidade do tipo.
    for day, systolic in [("2026-11-28", 130), ("2026-11-30", 125)]:
        make(maria, "pressure", local(day), systolic=Decimal(systolic), diastolic=Decimal("82.5"))
    for day, value in [("2026-11-29", "98.5"), ("2026-12-01", "104")]:
        make(maria, "glucose", local(day), value=Decimal(value))

    pressure = client_a.get(list_url(maria), {"type": "pressure"}).json()[::-1]
    glucose = client_a.get(list_url(maria), {"type": "glucose"}).json()[::-1]

    assert [(p["systolic"], p["diastolic"]) for p in pressure] == [(130, 82.5), (125, 82.5)]
    assert all(isinstance(p["systolic"], int | float) for p in pressure)
    assert {p["unit"] for p in pressure} == {"mmHg"}
    assert [g["value"] for g in glucose] == [98.5, 104]
    assert [g["measured_at"][:10] for g in glucose] == ["2026-11-29", "2026-12-01"]
    assert {g["unit"] for g in glucose} == {"mg/dL"}


def test_mesmo_instante_desempata_por_id(client_a, maria):
    first = make(maria, when=local("2026-12-01"))
    second = make(maria, when=local("2026-12-01"))
    assert [i["id"] for i in client_a.get(list_url(maria)).json()] == [second.pk, first.pk]
