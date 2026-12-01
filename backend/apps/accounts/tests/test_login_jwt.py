import logging

import pytest
from django.urls import reverse
from rest_framework.test import APIClient

from apps.accounts.models import User

pytestmark = pytest.mark.django_db

ME = reverse("auth-me")
REFRESH = reverse("auth-refresh")
LOGOUT = reverse("auth-logout")


def _bearer(access):
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {access}")
    return client


# Login --------------------------------------------------------------------


def test_login_valido(user, login):
    response = login()

    assert response.status_code == 200
    body = response.json()
    assert set(body) == {"access", "refresh"}


def test_login_registra_last_login(user, login):
    login()
    user.refresh_from_db()
    assert user.last_login is not None


def test_login_email_sem_diferenciar_maiusculas(user, login):
    assert login(email="  MARIA@Example.COM ").status_code == 200


def test_login_senha_invalida(user, login):
    response = login(password="SenhaErrada!2026")

    assert response.status_code == 401
    assert "access" not in response.json()


def test_login_email_inexistente_mesma_resposta_da_senha_errada(user, login):
    wrong_password = login(password="SenhaErrada!2026")
    unknown_email = login(email="ninguem@example.com")

    assert unknown_email.status_code == wrong_password.status_code == 401
    assert unknown_email.json() == wrong_password.json()
    assert unknown_email.json()["detail"] == "E-mail ou senha inválidos."


def test_login_conta_inativa(user, login):
    user.is_active = False
    user.save()
    response = login()

    assert response.status_code == 401
    assert response.json()["detail"] == "E-mail ou senha inválidos."


def test_login_nao_registra_senha_nos_logs(user, login, caplog, password):
    with caplog.at_level(logging.DEBUG):
        login(password="SenhaErrada!2026")
        tokens = login().json()

    assert "SenhaErrada!2026" not in caplog.text
    assert password not in caplog.text
    assert tokens["access"] not in caplog.text
    assert tokens["refresh"] not in caplog.text


def test_login_tem_limite_de_tentativas(user, login):
    statuses = [login(password="SenhaErrada!2026").status_code for _ in range(11)]
    assert statuses[:10] == [401] * 10
    assert statuses[10] == 429


# JWT ----------------------------------------------------------------------


def test_access_valido(tokens):
    assert _bearer(tokens["access"]).get(ME).status_code == 200


def test_access_invalido(user):
    assert _bearer("nao-e-um-jwt").get(ME).status_code == 401


def test_refresh_nao_serve_como_access(tokens):
    assert _bearer(tokens["refresh"]).get(ME).status_code == 401


def test_refresh_funciona_e_rotaciona(api_client, tokens):
    response = api_client.post(REFRESH, {"refresh": tokens["refresh"]})

    assert response.status_code == 200
    body = response.json()
    assert set(body) == {"access", "refresh"}
    assert body["refresh"] != tokens["refresh"]
    assert _bearer(body["access"]).get(ME).status_code == 200


def test_refresh_anterior_invalidado_apos_rotacao(api_client, tokens):
    first = api_client.post(REFRESH, {"refresh": tokens["refresh"]}).json()

    reused = api_client.post(REFRESH, {"refresh": tokens["refresh"]})
    assert reused.status_code == 401

    # O refresh novo continua valendo.
    assert api_client.post(REFRESH, {"refresh": first["refresh"]}).status_code == 200


def test_refresh_de_conta_inativa(api_client, user, tokens):
    user.is_active = False
    user.save()
    assert api_client.post(REFRESH, {"refresh": tokens["refresh"]}).status_code == 401


def test_refresh_de_conta_apagada_nao_quebra(api_client, user, tokens):
    user.delete()
    assert api_client.post(REFRESH, {"refresh": tokens["refresh"]}).status_code == 401


def test_refresh_invalido(api_client, user):
    assert api_client.post(REFRESH, {"refresh": "lixo"}).status_code == 401


def test_access_de_conta_inativa(user, tokens):
    user.is_active = False
    user.save()
    assert _bearer(tokens["access"]).get(ME).status_code == 401


# Logout -------------------------------------------------------------------


def test_logout_invalida_o_refresh(api_client, auth_client, tokens):
    response = auth_client.post(LOGOUT, {"refresh": tokens["refresh"]})
    assert response.status_code == 204

    reused = api_client.post(REFRESH, {"refresh": tokens["refresh"]})
    assert reused.status_code == 401


def test_logout_duas_vezes(auth_client, tokens):
    auth_client.post(LOGOUT, {"refresh": tokens["refresh"]})
    assert auth_client.post(LOGOUT, {"refresh": tokens["refresh"]}).status_code == 400


def test_logout_exige_autenticacao(api_client, tokens):
    assert api_client.post(LOGOUT, {"refresh": tokens["refresh"]}).status_code == 401


def test_logout_exige_refresh(auth_client):
    assert auth_client.post(LOGOUT, {}).status_code == 400


def test_logout_nao_encerra_sessao_de_outra_conta(api_client, auth_client, login):
    User.objects.create_user(
        email="outra@example.com", password="Cuidado!Seguro2026", full_name="Outra"
    )
    other = login(email="outra@example.com").json()

    assert auth_client.post(LOGOUT, {"refresh": other["refresh"]}).status_code == 400
    assert api_client.post(REFRESH, {"refresh": other["refresh"]}).status_code == 200
