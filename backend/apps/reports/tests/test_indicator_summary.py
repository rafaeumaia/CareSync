import datetime
from decimal import Decimal

import pytest

from apps.health.models import HealthIndicator
from apps.nutrition.tests.conftest import local
from apps.reports.services import Stats, collect, summarize_indicators

from .conftest import pdf_pages, pdf_text
from .test_reports import NOVEMBER, download, generate, measure

pytestmark = pytest.mark.django_db

START, END = datetime.date(2026, 11, 1), datetime.date(2026, 11, 30)


def summaries_for(recipient):
    data = collect(
        recipient, START, END, ["indicadores"], generated_by=None, generated_at=local("2026-12-01")
    )
    return {s.type: s for s in data.indicator_summaries}


@pytest.fixture
def glicemias(maria):
    """Glicemias de novembro, criadas fora da ordem de medição."""
    late = measure(maria, "glucose", local("2026-11-20", 7), value=Decimal("104"))
    measure(maria, "glucose", local("2026-11-05", 7), value=Decimal("98.5"))
    measure(maria, "glucose", local("2026-11-12", 7), value=Decimal("121"))
    return late


# Cálculo ---------------------------------------------------------------------------------


def test_ultima_por_measured_at_e_nao_por_criacao(maria, glicemias):
    # Criada por último, mas medida antes de todas: não é a "última".
    measure(maria, "glucose", local("2026-11-02", 7), value=Decimal("90"))
    summary = summaries_for(maria)["glucose"]
    assert summary.latest.pk == glicemias.pk
    assert summary.latest.value == Decimal("104")


def test_minima_maxima_media(maria, glicemias):
    summary = summaries_for(maria)["glucose"]
    assert summary.count == 3
    assert summary.value == Stats(
        minimum=Decimal("98.5"), maximum=Decimal("121"), average=Decimal("107.83")
    )
    assert summary.systolic is None and summary.diastolic is None


def test_media_com_decimal_e_arredondamento_meio_para_cima():
    # (1 + 2) / 2 = 1.5; (0.005 + 0) / 1 = 0.005 → 0.01 (meio para cima).
    assert Stats.of([Decimal("1"), Decimal("2")]).average == Decimal("1.50")
    assert Stats.of([Decimal("0.005")]).average == Decimal("0.01")
    assert isinstance(Stats.of([Decimal("36.5"), Decimal("37")]).average, Decimal)


def test_pressao_sistolica_e_diastolica_separadas(maria):
    measure(
        maria, "pressure", local("2026-11-03", 8), systolic=Decimal("130"), diastolic=Decimal("70")
    )
    measure(
        maria, "pressure", local("2026-11-10", 8), systolic=Decimal("110"), diastolic=Decimal("85")
    )
    latest = measure(
        maria, "pressure", local("2026-11-25", 8), systolic=Decimal("120"), diastolic=Decimal("80")
    )
    summary = summaries_for(maria)["pressure"]
    assert summary.latest.pk == latest.pk
    # A mínima sistólica (110) e a mínima diastólica (70) vêm de medições diferentes.
    assert summary.systolic == Stats(Decimal("110"), Decimal("130"), Decimal("120.00"))
    assert summary.diastolic == Stats(Decimal("70"), Decimal("85"), Decimal("78.33"))
    assert summary.value is None


def test_um_unico_registro(maria):
    only = measure(maria, "weight", local("2026-11-15"), value=Decimal("68.4"))
    summary = summaries_for(maria)["weight"]
    assert summary.count == 1
    assert summary.latest.pk == only.pk
    assert summary.value == Stats(Decimal("68.4"), Decimal("68.4"), Decimal("68.40"))


def test_so_registros_do_periodo(maria):
    measure(maria, "temperature", local("2026-10-31", 23, 59), value=Decimal("39"))
    measure(maria, "temperature", local("2026-12-01", 0, 0), value=Decimal("35"))
    measure(maria, "temperature", local("2026-11-30", 23, 30), value=Decimal("36.5"))
    summary = summaries_for(maria)["temperature"]
    assert summary.count == 1
    assert summary.value == Stats(Decimal("36.5"), Decimal("36.5"), Decimal("36.50"))


def test_tipo_sem_registros_nao_gera_resumo(maria, glicemias):
    summaries = summaries_for(maria)
    assert set(summaries) == {"glucose"}
    assert summarize_indicators([]) == []


def test_isolamento_entre_pessoas(maria, jose, glicemias):
    measure(jose, "glucose", local("2026-11-20", 9), value=Decimal("300"))
    measure(jose, "weight", local("2026-11-20", 9), value=Decimal("90"))
    summaries = summaries_for(maria)
    assert set(summaries) == {"glucose"}
    assert summaries["glucose"].value.maximum == Decimal("121")
    assert summaries["glucose"].count == 3


def test_ordem_dos_tipos_como_no_app(maria):
    for kind in ("weight", "temperature", "glucose", "pressure"):
        measure(maria, kind, local("2026-11-10"))
    assert [s.type for s in summarize_indicators(list(HealthIndicator.objects.all()))] == [
        "pressure",
        "glucose",
        "temperature",
        "weight",
    ]


# PDF -------------------------------------------------------------------------------------------


def _text(client, recipient):
    report = generate(client, recipient, NOVEMBER).json()
    return pdf_text(download(client, recipient, report["id"])[1])


def test_pdf_tem_resumo_e_medicoes(client_a, maria, glicemias):
    measure(
        maria, "pressure", local("2026-11-03", 8), systolic=Decimal("130"), diastolic=Decimal("70")
    )
    measure(
        maria, "pressure", local("2026-11-25", 8), systolic=Decimal("110"), diastolic=Decimal("85")
    )

    text = _text(client_a, maria)
    assert "Resumo do período" in text
    assert "Medições" in text
    for header in ("Última", "Data da última", "Mínima", "Máxima", "Média"):
        assert header in text
    # Pressão: última, mínima, máxima e média, sistólica/diastólica.
    assert "110/85 mmHg" in text  # última
    assert "110/70 mmHg" in text  # mínima
    assert "130/85 mmHg" in text  # máxima
    assert "120/77.5 mmHg" in text  # média
    # Glicemia: última 104, mínima 98.5, máxima 121, média 107.83.
    assert "104 mg/dL" in text
    assert "98.5 mg/dL" in text
    assert "121 mg/dL" in text
    assert "107.83 mg/dL" in text
    assert "20/11/2026 07:00" in text  # data da última glicemia
    # A tabela de medições individuais continua.
    assert "05/11/2026 07:00" in text


def test_pdf_sem_tipos_ausentes_no_resumo(client_a, maria, glicemias):
    text = _text(client_a, maria)
    assert "Glicemia" in text
    assert "Temperatura" not in text
    assert "Peso" not in text
    assert "mmHg" not in text


def test_pdf_longo_continua_valido_e_paginado(client_a, maria):
    for day in range(1, 31):
        for hour, kind in ((6, "glucose"), (8, "pressure"), (12, "temperature"), (18, "weight")):
            measure(maria, kind, local(f"2026-11-{day:02d}", hour))
    report = generate(client_a, maria, NOVEMBER).json()
    content = download(client_a, maria, report["id"])[1]
    assert content.startswith(b"%PDF-")
    pages = pdf_pages(content)
    assert pages > 2
    text = pdf_text(content)
    assert f"Página {pages} de {pages}" in text
    assert "Resumo do período" in text
    assert text.count("Resumo do período") == 1
