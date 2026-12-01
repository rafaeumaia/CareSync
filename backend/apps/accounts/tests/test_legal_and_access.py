import pytest
from django.urls import reverse

from apps.accounts.models import LegalDocument, LegalDocumentKind, User

pytestmark = pytest.mark.django_db


# Textos legais --------------------------------------------------------------


def test_legal_publico_retorna_versao_vigente(api_client):
    LegalDocument.objects.create(kind=LegalDocumentKind.TERMOS, version="1.0", content="v1")
    LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="1.1", content="Texto vigente", is_active=True
    )

    response = api_client.get(reverse("legal-document", args=["termos"]))

    assert response.status_code == 200
    body = response.json()
    assert body["kind"] == "termos"
    assert body["version"] == "1.1"
    assert body["content"] == "Texto vigente"
    assert set(body) == {"kind", "version", "content", "published_at"}


def test_legal_privacidade(api_client):
    LegalDocument.objects.create(
        kind=LegalDocumentKind.PRIVACIDADE, version="1.0", content="Privacidade", is_active=True
    )
    response = api_client.get(reverse("legal-document", args=["privacidade"]))
    assert response.status_code == 200
    assert response.json()["kind"] == "privacidade"


def test_legal_sem_versao_vigente_404(api_client):
    LegalDocument.objects.create(kind=LegalDocumentKind.TERMOS, version="1.0", content="v1")
    assert api_client.get(reverse("legal-document", args=["termos"])).status_code == 404


def test_legal_tipo_desconhecido_404(api_client):
    assert api_client.get(reverse("legal-document", args=["outro"])).status_code == 404


def test_legal_publico_mesmo_com_token_invalido(api_client, terms):
    api_client.credentials(HTTP_AUTHORIZATION="Bearer token-invalido")
    assert api_client.get(reverse("legal-document", args=["termos"])).status_code == 200


# Autorização padrão ---------------------------------------------------------


@pytest.mark.parametrize(
    ("method", "name"),
    [
        ("get", "auth-me"),
        ("patch", "auth-me"),
        ("post", "auth-logout"),
        ("post", "auth-change-password"),
    ],
)
def test_endpoints_privados_exigem_autenticacao(api_client, method, name):
    response = getattr(api_client, method)(reverse(name), {})
    assert response.status_code == 401
    assert response.has_header("WWW-Authenticate")


def test_health_continua_publico(api_client):
    assert api_client.get(reverse("health")).status_code == 200


# Admin ----------------------------------------------------------------------


def test_admin_lista_e_cria_usuarios(client):
    admin = User.objects.create_superuser(
        email="admin@example.com", password="Cuidado!Seguro2026", full_name="Admin"
    )
    client.force_login(admin)

    assert client.get(reverse("admin:accounts_user_changelist")).status_code == 200
    assert client.get(reverse("admin:accounts_user_change", args=[admin.pk])).status_code == 200
    assert client.get(reverse("admin:accounts_legaldocument_changelist")).status_code == 200

    response = client.post(
        reverse("admin:accounts_user_add"),
        {
            "email": "Nova@Example.com",
            "full_name": "Nova Conta",
            "user_type": "familiar",
            "password1": "Cuidado!Seguro2026",
            "password2": "Cuidado!Seguro2026",
        },
    )
    assert response.status_code == 302
    created = User.objects.get(email="nova@example.com")
    assert created.password.startswith("argon2")


def test_admin_exige_staff(client, user):
    client.force_login(user)
    response = client.get(reverse("admin:accounts_user_changelist"))
    assert response.status_code == 302
