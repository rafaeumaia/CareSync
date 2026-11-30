from unittest import mock

import pytest
from django.db import OperationalError
from django.urls import reverse
from rest_framework.test import APIClient


@pytest.fixture
def client():
    return APIClient()


@pytest.mark.django_db
def test_health_ok_quando_o_banco_responde(client):
    response = client.get(reverse("health"))

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "database": "ok"}


@pytest.mark.django_db
def test_health_e_publico(client):
    # Sem nenhuma credencial; não pode exigir autenticação.
    assert client.get("/api/v1/health/").status_code == 200


@pytest.mark.django_db
def test_health_503_sem_detalhes_quando_o_banco_falha(client):
    with mock.patch(
        "apps.core.views.connection.cursor",
        side_effect=OperationalError("senha errada para o usuário caresync"),
    ):
        response = client.get(reverse("health"))

    assert response.status_code == 503
    assert response.json() == {"status": "unavailable", "database": "unavailable"}
    assert "senha" not in response.content.decode()


@pytest.mark.django_db
def test_health_aceita_so_get(client):
    assert client.post(reverse("health")).status_code == 405


def test_banco_configurado_e_postgresql(settings):
    assert settings.DATABASES["default"]["ENGINE"] == "django.db.backends.postgresql"
