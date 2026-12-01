import pytest
from django.urls import reverse

from apps.accounts.models import LegalDocument, LegalDocumentKind, User

pytestmark = pytest.mark.django_db

URL = reverse("auth-register")


@pytest.fixture
def payload():
    return {
        "full_name": "Ana Lima",
        "email": "Ana.Lima@Example.com",
        "phone": "11987654321",
        "user_type": "responsavel",
        "password": "Cuidado!Seguro2026",
        "accepted_terms": True,
        "terms_version": "1.0",
    }


def test_cadastro_valido(api_client, terms, payload):
    response = api_client.post(URL, payload)

    assert response.status_code == 201
    body = response.json()
    assert body["email"] == "ana.lima@example.com"
    assert body["full_name"] == "Ana Lima"
    assert body["user_type"] == "responsavel"
    assert body["terms_version"] == "1.0"
    assert body["terms_accepted_at"] is not None

    user = User.objects.get(email="ana.lima@example.com")
    assert user.check_password("Cuidado!Seguro2026")
    assert user.terms_version == "1.0"
    assert user.terms_accepted_at is not None
    assert not user.is_staff and not user.is_superuser


def test_senha_nunca_aparece_na_resposta(api_client, terms, payload):
    response = api_client.post(URL, payload)

    text = response.content.decode()
    assert "password" not in response.json()
    assert "Cuidado!Seguro2026" not in text
    assert "argon2" not in text


def test_aceite_registrado_pelo_servidor(api_client, terms, payload):
    payload["terms_accepted_at"] = "2000-01-01T00:00:00Z"  # ignorado
    api_client.post(URL, payload)

    user = User.objects.get(email="ana.lima@example.com")
    assert user.terms_accepted_at.year != 2000


@pytest.mark.parametrize(
    "senha",
    ["curta1!", "12345678901", "password123", "ana.lima@example"],
    ids=["curta", "numerica", "comum", "parecida-com-o-email"],
)
def test_senha_fraca(api_client, terms, payload, senha):
    payload["password"] = senha
    response = api_client.post(URL, payload)

    assert response.status_code == 400
    assert "password" in response.json()
    assert not User.objects.exists()


def test_email_duplicado_sem_diferenciar_maiusculas(api_client, terms, payload, user):
    payload["email"] = "MARIA@example.com"
    response = api_client.post(URL, payload)

    assert response.status_code == 400
    assert response.json()["email"] == ["Este e-mail já está cadastrado."]
    assert User.objects.count() == 1


def test_termos_nao_aceitos(api_client, terms, payload):
    payload["accepted_terms"] = False
    response = api_client.post(URL, payload)

    assert response.status_code == 400
    assert "accepted_terms" in response.json()
    assert not User.objects.exists()


def test_termos_ausentes(api_client, terms, payload):
    del payload["accepted_terms"]
    del payload["terms_version"]
    response = api_client.post(URL, payload)

    assert response.status_code == 400
    assert {"accepted_terms", "terms_version"} <= response.json().keys()


def test_versao_de_termos_desatualizada(api_client, terms, payload):
    LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="2.0", content="v2", is_active=True
    )
    response = api_client.post(URL, payload)  # ainda aceita a 1.0

    assert response.status_code == 400
    assert "terms_version" in response.json()
    assert not User.objects.exists()


def test_sem_termos_publicados(api_client, payload):
    response = api_client.post(URL, payload)

    assert response.status_code == 400
    assert "terms_version" in response.json()


@pytest.mark.parametrize(
    ("campo", "valor"),
    [("user_type", "admin"), ("phone", "123"), ("email", "nao-e-email"), ("full_name", "")],
)
def test_campos_invalidos(api_client, terms, payload, campo, valor):
    payload[campo] = valor
    response = api_client.post(URL, payload)

    assert response.status_code == 400
    assert campo in response.json()


def test_campos_administrativos_ignorados(api_client, terms, payload):
    payload.update(is_staff=True, is_superuser=True, is_active=False)
    response = api_client.post(URL, payload)

    assert response.status_code == 201
    user = User.objects.get(email="ana.lima@example.com")
    assert user.is_active and not user.is_staff and not user.is_superuser


def test_cadastro_e_publico_mesmo_com_token_invalido(api_client, terms, payload):
    api_client.credentials(HTTP_AUTHORIZATION="Bearer token-invalido")
    assert api_client.post(URL, payload).status_code == 201
