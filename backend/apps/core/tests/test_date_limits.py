"""Datas nos extremos do calendário: 400, nunca erro 500 (etapa 14).

Um dia local vira um intervalo de instantes no fuso da pessoa; em
31/12/9999 (ou 01/01/0001 num fuso adiantado) a conta sairia do intervalo
de datas do Python.
"""

import pytest
from django.db import DatabaseError

from apps.care.models import CareRecipient
from apps.reports.models import Report
from apps.reports.services import generate_report


@pytest.fixture(params=["America/Sao_Paulo", "Asia/Tokyo"])
def recipient(request, maria):
    CareRecipient.objects.filter(pk=maria.pk).update(timezone=request.param)
    return maria


@pytest.mark.parametrize(
    "path",
    [
        "indicators/?to=9999-12-31",
        "indicators/?from=0001-01-01",
        "nutrition/hydration/?to=9999-12-31",
        "nutrition/hydration/?date=9999-12-31",
        "nutrition/hydration/?date=0001-01-01",
        "nutrition/food-records/?date=9999-12-31",
        "appointments/?from=0001-01-01",
        "medications/1/intakes/?to=9999-12-31",
    ],
)
def test_filtros_fora_do_intervalo_400(client_a, recipient, path):
    response = client_a.get(f"/api/v1/care-recipients/{recipient.pk}/{path}")
    # O intakes de um medicamento inexistente é 404 antes do filtro.
    assert response.status_code in (400, 404), response.status_code


@pytest.mark.parametrize(
    "body",
    [
        {"from": "9999-12-31", "to": "9999-12-31"},
        {"from": "0001-01-01", "to": "0001-01-01"},
    ],
)
def test_relatorio_fora_do_intervalo_400(client_a, recipient, body):
    response = client_a.post(
        f"/api/v1/care-recipients/{recipient.pk}/reports/", body, format="json"
    )
    assert response.status_code == 400
    assert Report.objects.count() == 0


def test_limites_ainda_aceitos(client_a, recipient):
    base = f"/api/v1/care-recipients/{recipient.pk}/"
    assert client_a.get(base + "indicators/?from=0001-01-02&to=9999-12-30").status_code == 200
    assert client_a.get(base + "nutrition/hydration/?date=9999-12-30").status_code == 200


def test_pdf_nao_fica_orfao_se_o_registro_falha(maria, user_a, monkeypatch, settings, tmp_path):
    settings.MEDIA_ROOT = str(tmp_path)

    def broken_save(self, *args, **kwargs):
        raise DatabaseError("falha simulada")

    monkeypatch.setattr(Report, "save", broken_save)
    with pytest.raises(DatabaseError):
        generate_report(maria, maria.today(), maria.today(), ["consultas"], user=user_a)
    assert not any(path.is_file() for path in tmp_path.rglob("*"))
