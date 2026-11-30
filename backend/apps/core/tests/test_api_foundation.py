import pytest
from django.urls import reverse
from rest_framework.test import APIClient


@pytest.fixture
def client():
    return APIClient()


def test_api_exige_autenticacao_por_padrao(settings):
    permissions = settings.REST_FRAMEWORK["DEFAULT_PERMISSION_CLASSES"]
    assert permissions == ["rest_framework.permissions.IsAuthenticated"]


def test_api_responde_apenas_json(settings):
    renderers = settings.REST_FRAMEWORK["DEFAULT_RENDERER_CLASSES"]
    assert renderers == ["rest_framework.renderers.JSONRenderer"]


@pytest.mark.django_db
def test_schema_openapi_gerado_com_o_health_check(client):
    response = client.get(reverse("schema"), {"format": "json"})

    assert response.status_code == 200
    schema = response.json()
    assert schema["info"]["title"] == "CareSync API"
    assert "/api/v1/health/" in schema["paths"]


@pytest.mark.django_db
def test_swagger_ui_disponivel(client):
    assert client.get(reverse("docs")).status_code == 200


def test_rota_inexistente_retorna_404(client):
    assert client.get("/api/v1/nao-existe/").status_code == 404
