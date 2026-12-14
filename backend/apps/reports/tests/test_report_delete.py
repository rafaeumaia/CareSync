import datetime
import hashlib
import logging

import pytest
from django.db import DatabaseError
from django.urls import reverse

from apps.appointments.models import Appointment
from apps.nutrition.models import FoodRecord, HydrationRecord
from apps.nutrition.tests.conftest import at, local, make_plan
from apps.reports.models import Report

pytestmark = pytest.mark.django_db

NOW = "2026-12-01T18:00:00"
NOVEMBER = {"from": "2026-11-01", "to": "2026-11-30"}


def list_url(recipient):
    return reverse("report-list", args=[recipient.pk])


def detail_url(recipient, report_id):
    return reverse("report-detail", args=[recipient.pk, report_id])


def generate(client, recipient):
    with at(NOW):
        response = client.post(list_url(recipient), NOVEMBER, format="json")
    assert response.status_code == 201
    return Report.objects.get(pk=response.json()["id"])


def stored(report):
    return report.file.storage.exists(report.file.name)


@pytest.fixture
def dados(maria):
    """Registros do período que o relatório consolida."""
    Appointment.objects.create(
        care_recipient=maria, date=datetime.date(2026, 11, 10), doctor="Dr. Silva"
    )
    plan = make_plan(maria, "Almoço", "almoco", "12:00", 0)
    FoodRecord.objects.create(
        care_recipient=maria, meal_plan_item=plan, date=datetime.date(2026, 11, 10), name="Almoço"
    )
    HydrationRecord.objects.create(
        care_recipient=maria, amount_ml=300, recorded_at=local("2026-11-10", 9)
    )
    return maria


def test_gestor_exclui_registro_e_pdf(client_a, dados, django_capture_on_commit_callbacks):
    report = generate(client_a, dados)
    assert stored(report)

    with django_capture_on_commit_callbacks(execute=True):
        response = client_a.delete(detail_url(dados, report.pk))

    assert response.status_code == 204
    assert not Report.objects.filter(pk=report.pk).exists()
    assert not stored(report)
    assert client_a.get(detail_url(dados, report.pk)).status_code == 404
    assert client_a.get(list_url(dados)).json() == []


def test_dados_usados_na_geracao_continuam(client_a, dados, django_capture_on_commit_callbacks):
    report = generate(client_a, dados)
    with django_capture_on_commit_callbacks(execute=True):
        client_a.delete(detail_url(dados, report.pk))
    assert Appointment.objects.filter(care_recipient=dados).count() == 1
    assert FoodRecord.objects.filter(care_recipient=dados).count() == 1
    assert HydrationRecord.objects.filter(care_recipient=dados).count() == 1
    assert dados.meal_plan_items.count() == 1


def test_outros_relatorios_continuam_intactos(client_a, dados, django_capture_on_commit_callbacks):
    first = generate(client_a, dados)
    second = generate(client_a, dados)
    content = second.file.read()
    second.file.close()

    with django_capture_on_commit_callbacks(execute=True):
        client_a.delete(detail_url(dados, first.pk))

    second.refresh_from_db()
    assert stored(second)
    assert hashlib.sha256(second.file.read()).hexdigest() == second.sha256
    assert second.file.size == len(content)
    assert [r["id"] for r in client_a.get(list_url(dados)).json()] == [second.pk]


def test_membro_comum_exclui_so_o_que_gerou(
    client_a, client_member, maria, django_capture_on_commit_callbacks
):
    do_gestor = generate(client_a, maria)
    do_membro = generate(client_member, maria)

    listing = {r["id"]: r["can_delete"] for r in client_member.get(list_url(maria)).json()}
    assert listing == {do_gestor.pk: False, do_membro.pk: True}

    assert client_member.delete(detail_url(maria, do_gestor.pk)).status_code == 403
    assert Report.objects.filter(pk=do_gestor.pk).exists()
    assert stored(do_gestor)

    with django_capture_on_commit_callbacks(execute=True):
        assert client_member.delete(detail_url(maria, do_membro.pk)).status_code == 204
    assert not Report.objects.filter(pk=do_membro.pk).exists()


def test_gestor_exclui_relatorio_gerado_por_outro(
    client_a, client_member, maria, django_capture_on_commit_callbacks
):
    do_membro = generate(client_member, maria)
    assert client_a.get(list_url(maria)).json()[0]["can_delete"] is True
    with django_capture_on_commit_callbacks(execute=True):
        assert client_a.delete(detail_url(maria, do_membro.pk)).status_code == 204


def test_sem_vinculo_e_isolamento_entre_pessoas(client_a, client_b, maria, jose):
    da_maria = generate(client_a, maria)
    do_jose = generate(client_b, jose)

    # Sem vínculo com Maria: 404, como se não existisse.
    assert client_b.delete(detail_url(maria, da_maria.pk)).status_code == 404
    # O relatório do José pela URL da Maria: 404.
    assert client_a.delete(detail_url(maria, do_jose.pk)).status_code == 404
    # Nem pela URL do José, sem vínculo com ele.
    assert client_a.delete(detail_url(jose, do_jose.pk)).status_code == 404
    assert Report.objects.filter(pk__in=[da_maria.pk, do_jose.pk]).count() == 2
    assert stored(da_maria) and stored(do_jose)


def test_exige_autenticacao(api_client, client_a, maria):
    report = generate(client_a, maria)
    assert api_client.delete(detail_url(maria, report.pk)).status_code == 401
    assert Report.objects.filter(pk=report.pk).exists()


def test_relatorio_inexistente(client_a, maria):
    assert client_a.delete(detail_url(maria, 999999)).status_code == 404


def test_pessoa_arquivada_e_somente_leitura(client_a, maria):
    report = generate(client_a, maria)
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    assert client_a.delete(detail_url(maria, report.pk)).status_code == 409
    assert Report.objects.filter(pk=report.pk).exists()
    assert stored(report)


def test_excluir_duas_vezes(client_a, maria, django_capture_on_commit_callbacks):
    report = generate(client_a, maria)
    with django_capture_on_commit_callbacks(execute=True):
        assert client_a.delete(detail_url(maria, report.pk)).status_code == 204
    assert client_a.delete(detail_url(maria, report.pk)).status_code == 404


def test_falha_no_banco_mantem_o_arquivo(client_a, maria, monkeypatch):
    report = generate(client_a, maria)

    def falha(self, *args, **kwargs):
        raise DatabaseError("falha simulada")

    monkeypatch.setattr(Report, "delete", falha)
    client_a.raise_request_exception = False
    response = client_a.delete(detail_url(maria, report.pk))

    assert response.status_code == 500
    assert Report.objects.filter(pk=report.pk).exists()
    assert stored(report)


def test_falha_no_storage_nao_deixa_registro_sem_arquivo(
    client_a, maria, monkeypatch, caplog, django_capture_on_commit_callbacks
):
    report = generate(client_a, maria)
    storage = report.file.storage

    def falha(name):
        raise OSError("disco indisponível")

    monkeypatch.setattr(storage, "delete", falha)
    with caplog.at_level(logging.WARNING), django_capture_on_commit_callbacks(execute=True):
        response = client_a.delete(detail_url(maria, report.pk))

    assert response.status_code == 204
    assert not Report.objects.filter(pk=report.pk).exists()
    assert "PDF não foi removido" in caplog.text
