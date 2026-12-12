"""Comando `seed_dev_legal`: textos legais provisórios de desenvolvimento."""

import io

import pytest
from django.core.management import CommandError, call_command
from django.urls import reverse

from apps.accounts.management.commands.seed_dev_legal import DEV_VERSION
from apps.accounts.models import LegalDocument, LegalDocumentKind, User

pytestmark = pytest.mark.django_db

KINDS = [LegalDocumentKind.TERMOS, LegalDocumentKind.PRIVACIDADE]


@pytest.fixture(autouse=True)
def _debug(settings):
    # O comando só roda em desenvolvimento (DEBUG ativo).
    settings.DEBUG = True


def _run():
    out = io.StringIO()
    call_command("seed_dev_legal", stdout=out)
    return out.getvalue()


def test_banco_vazio_publica_termos_e_privacidade():
    output = _run()

    for kind in KINDS:
        doc = LegalDocument.current(kind)
        assert doc is not None
        assert doc.version == DEV_VERSION
        assert "DESENVOLVIMENTO" in doc.content
        assert "acadêmico" in doc.content
        assert "demonstração" in doc.content
    assert LegalDocument.objects.count() == 2
    assert output.count("publicada") == 2


def test_idempotente():
    _run()
    first = {d.pk: (d.version, d.content, d.updated_at) for d in LegalDocument.objects.all()}

    output = _run()

    after = {d.pk: (d.version, d.content, d.updated_at) for d in LegalDocument.objects.all()}
    assert after == first
    assert output.count("já configurado") == 2


def test_mantem_documentos_vigentes_existentes():
    termos = LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="2.0", content="Texto oficial", is_active=True
    )

    output = _run()

    termos.refresh_from_db()
    assert termos.is_active and termos.content == "Texto oficial"
    assert LegalDocument.current(LegalDocumentKind.TERMOS) == termos
    assert LegalDocument.objects.filter(kind=LegalDocumentKind.TERMOS).count() == 1
    # Só a política, que não tinha versão vigente, foi publicada.
    assert LegalDocument.current(LegalDocumentKind.PRIVACIDADE).version == DEV_VERSION
    assert "já configurado (versão vigente 2.0)" in output


def test_nao_apaga_versoes_antigas_inativas():
    antiga = LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="0.9", content="Antiga", is_active=False
    )

    _run()

    antiga.refresh_from_db()
    assert not antiga.is_active and antiga.content == "Antiga"
    assert LegalDocument.current(LegalDocumentKind.TERMOS).version == DEV_VERSION
    assert LegalDocument.objects.filter(kind=LegalDocumentKind.TERMOS).count() == 2


def test_reativa_versao_de_desenvolvimento_desativada():
    _run()
    LegalDocument.objects.filter(kind=LegalDocumentKind.TERMOS).update(is_active=False)

    output = _run()

    assert LegalDocument.current(LegalDocumentKind.TERMOS).version == DEV_VERSION
    assert LegalDocument.objects.filter(kind=LegalDocumentKind.TERMOS).count() == 1
    assert "reativada" in output


def test_recusa_fora_de_desenvolvimento(settings):
    settings.DEBUG = False

    with pytest.raises(CommandError, match="desenvolvimento"):
        _run()

    assert LegalDocument.objects.count() == 0


def test_cadastro_funciona_depois_do_comando(api_client):
    _run()

    termos = api_client.get(reverse("legal-document", args=["termos"]))
    privacidade = api_client.get(reverse("legal-document", args=["privacidade"]))
    assert termos.status_code == 200 and privacidade.status_code == 200

    response = api_client.post(
        reverse("auth-register"),
        {
            "full_name": "Ana Lima",
            "email": "ana@example.com",
            "phone": "11987654321",
            "user_type": "responsavel",
            "password": "Cuidado!Seguro2026",
            "accepted_terms": True,
            "terms_version": termos.json()["version"],
        },
    )

    assert response.status_code == 201
    assert User.objects.get(email="ana@example.com").terms_version == DEV_VERSION
