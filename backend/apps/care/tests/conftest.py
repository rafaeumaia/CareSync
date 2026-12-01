import pytest
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.accounts.models import User
from apps.care.models import CareRelationship, CareRole
from apps.care.services import create_care_recipient


def make_user(email, user_type="familiar"):
    return User.objects.create_user(
        email=email,
        password="Cuidado!Seguro2026",
        full_name=email.split("@")[0].title(),
        user_type=user_type,
    )


def client_for(user):
    """Cliente autenticado com um JWT real da conta."""
    client = APIClient()
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {RefreshToken.for_user(user).access_token}")
    return client


@pytest.fixture
def user_a(db):
    return make_user("ana@example.com")


@pytest.fixture
def user_b(db):
    return make_user("bruno@example.com", user_type="profissional")


@pytest.fixture
def client_a(user_a):
    return client_for(user_a)


@pytest.fixture
def client_b(user_b):
    return client_for(user_b)


@pytest.fixture
def maria(user_a):
    """Pessoa cuidada por A (gestora)."""
    return create_care_recipient(user=user_a, full_name="Maria Silva", birth_date="1945-03-15")


@pytest.fixture
def jose(user_b):
    """Pessoa cuidada por B (gestor)."""
    return create_care_recipient(user=user_b, full_name="José Santos", birth_date="1940-07-01")


@pytest.fixture
def member(maria):
    """Conta C com vínculo comum (sem gestão) com Maria."""
    user = make_user("carla@example.com", user_type="profissional")
    CareRelationship.objects.create(
        user=user, care_recipient=maria, role=CareRole.PROFISSIONAL, can_manage=False
    )
    return user


@pytest.fixture
def client_member(member):
    return client_for(member)
