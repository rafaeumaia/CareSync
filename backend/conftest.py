import pytest
from django.core.cache import cache
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.models import LegalDocument, LegalDocumentKind, User

PASSWORD = "Cuidado!Seguro2026"


@pytest.fixture(autouse=True)
def _clear_cache():
    # O throttling guarda contadores no cache; cada teste começa do zero.
    cache.clear()


@pytest.fixture
def api_client():
    return APIClient()


@pytest.fixture
def password():
    return PASSWORD


@pytest.fixture
def terms(db):
    return LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="1.0", content="Termos de uso.", is_active=True
    )


@pytest.fixture
def user(db):
    return User.objects.create_user(
        email="maria@example.com",
        password=PASSWORD,
        full_name="Maria Souza",
        user_type="familiar",
    )


@pytest.fixture
def login(api_client):
    """Faz login e devolve a resposta."""

    def _login(email="maria@example.com", password=PASSWORD):
        return api_client.post(
            reverse("auth-login"), {"email": email, "password": password}, format="json"
        )

    return _login


@pytest.fixture
def tokens(user, login):
    response = login()
    assert response.status_code == 200
    return response.json()


@pytest.fixture
def auth_client(tokens):
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {tokens['access']}")
    return client
