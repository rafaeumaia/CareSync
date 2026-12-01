import pytest
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.models import User

pytestmark = pytest.mark.django_db

ME = reverse("auth-me")
CHANGE_PASSWORD = reverse("auth-change-password")
REFRESH = reverse("auth-refresh")
NEW_PASSWORD = "NovaSenha#Forte2026"


def _bearer(access):
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {access}")
    return client


# Me -----------------------------------------------------------------------


def test_me_autenticado(auth_client, user):
    response = auth_client.get(ME)

    assert response.status_code == 200
    body = response.json()
    assert body["id"] == str(user.pk)
    assert body["email"] == "maria@example.com"
    assert set(body) == {
        "id",
        "email",
        "full_name",
        "phone",
        "user_type",
        "terms_version",
        "terms_accepted_at",
        "created_at",
        "updated_at",
    }


def test_me_sem_autenticacao_401(api_client, user):
    assert api_client.get(ME).status_code == 401
    assert api_client.patch(ME, {"full_name": "X"}).status_code == 401


def test_patch_altera_campos_da_propria_conta(auth_client, user):
    response = auth_client.patch(
        ME, {"full_name": "Maria S. Souza", "phone": "21912345678", "user_type": "responsavel"}
    )

    assert response.status_code == 200
    user.refresh_from_db()
    assert user.full_name == "Maria S. Souza"
    assert user.phone == "21912345678"
    assert user.user_type == "responsavel"


def test_patch_ignora_campos_administrativos_e_protegidos(auth_client, user):
    response = auth_client.patch(
        ME,
        {
            "is_staff": True,
            "is_superuser": True,
            "is_active": False,
            "email": "hacker@example.com",
            "id": "00000000-0000-0000-0000-000000000000",
            "terms_version": "9.9",
            "password": "OutraSenha#2026",
        },
    )

    assert response.status_code == 200
    user.refresh_from_db()
    assert not user.is_staff and not user.is_superuser and user.is_active
    assert user.email == "maria@example.com"
    assert user.terms_version == ""
    assert user.check_password("Cuidado!Seguro2026")


def test_patch_valida_campos(auth_client):
    assert auth_client.patch(ME, {"phone": "12"}).status_code == 400
    assert auth_client.patch(ME, {"user_type": "admin"}).status_code == 400
    assert auth_client.patch(ME, {"user_type": ""}).status_code == 400
    assert auth_client.patch(ME, {"full_name": ""}).status_code == 400


def test_patch_altera_somente_a_propria_conta(auth_client, user):
    other = User.objects.create_user(email="outra@example.com", password="x", full_name="Outra")
    auth_client.patch(ME, {"full_name": "Novo Nome"})
    other.refresh_from_db()
    assert other.full_name == "Outra"


def test_put_e_delete_nao_permitidos(auth_client):
    assert auth_client.put(ME, {"full_name": "X"}).status_code == 405
    assert auth_client.delete(ME).status_code == 405


def test_me_nunca_expoe_senha(auth_client):
    text = auth_client.get(ME).content.decode()
    assert "password" not in text
    assert "argon2" not in text


# Alteração de senha ---------------------------------------------------------


def test_exige_autenticacao(api_client, user):
    response = api_client.post(
        CHANGE_PASSWORD, {"current_password": "Cuidado!Seguro2026", "new_password": NEW_PASSWORD}
    )
    assert response.status_code == 401


def test_exige_senha_atual_correta(auth_client, user):
    response = auth_client.post(
        CHANGE_PASSWORD, {"current_password": "Errada!2026", "new_password": NEW_PASSWORD}
    )

    assert response.status_code == 400
    assert "current_password" in response.json()
    user.refresh_from_db()
    assert user.check_password("Cuidado!Seguro2026")


@pytest.mark.parametrize("nova", ["curta1!", "12345678901", "password123", "maria@example"])
def test_nova_senha_passa_pelos_validadores(auth_client, user, nova):
    response = auth_client.post(
        CHANGE_PASSWORD, {"current_password": "Cuidado!Seguro2026", "new_password": nova}
    )

    assert response.status_code == 400
    assert "new_password" in response.json()


def test_senha_antiga_deixa_de_funcionar_e_nova_funciona(auth_client, user, login):
    response = auth_client.post(
        CHANGE_PASSWORD, {"current_password": "Cuidado!Seguro2026", "new_password": NEW_PASSWORD}
    )

    assert response.status_code == 200
    assert login().status_code == 401
    assert login(password=NEW_PASSWORD).status_code == 200
    user.refresh_from_db()
    assert user.password.startswith("argon2")


def test_tokens_anteriores_invalidados(api_client, auth_client, user, tokens, login):
    # Uma segunda sessão (outro aparelho), já rotacionada uma vez.
    other_device = login().json()
    other_device = api_client.post(REFRESH, {"refresh": other_device["refresh"]}).json()

    response = auth_client.post(
        CHANGE_PASSWORD, {"current_password": "Cuidado!Seguro2026", "new_password": NEW_PASSWORD}
    )
    assert response.status_code == 200
    new_tokens = response.json()

    # Access antigos param de valer na hora; refresh antigos não renovam.
    assert _bearer(tokens["access"]).get(ME).status_code == 401
    assert _bearer(other_device["access"]).get(ME).status_code == 401
    assert api_client.post(REFRESH, {"refresh": tokens["refresh"]}).status_code == 401
    assert api_client.post(REFRESH, {"refresh": other_device["refresh"]}).status_code == 401

    # O par devolvido mantém o aparelho atual logado.
    assert _bearer(new_tokens["access"]).get(ME).status_code == 200
    assert api_client.post(REFRESH, {"refresh": new_tokens["refresh"]}).status_code == 200


def test_resposta_nao_contem_senhas(auth_client, user):
    response = auth_client.post(
        CHANGE_PASSWORD, {"current_password": "Cuidado!Seguro2026", "new_password": NEW_PASSWORD}
    )
    text = response.content.decode()
    assert NEW_PASSWORD not in text
    assert "Cuidado!Seguro2026" not in text
