# Mesmas contas e pessoas cuidadas dos testes de `care` (A gestora de Maria,
# B gestor de José, C membro comum de Maria).
import datetime
from unittest import mock

import pytest

from apps.care.tests.conftest import (  # noqa: F401
    client_a,
    client_b,
    client_member,
    jose,
    maria,
    member,
    user_a,
    user_b,
)
from apps.nutrition.models import MealPlanItem

SAO_PAULO = datetime.timezone(datetime.timedelta(hours=-3))


def at(iso_utc):
    """Congela "agora" (UTC)."""
    moment = datetime.datetime.fromisoformat(iso_utc).replace(tzinfo=datetime.UTC)
    return mock.patch("django.utils.timezone.now", return_value=moment)


def local(day, hour=9, minute=0):
    """Instante em São Paulo (UTC-3)."""
    y, m, d = map(int, day.split("-"))
    return datetime.datetime(y, m, d, hour, minute, tzinfo=SAO_PAULO)


def make_plan(recipient, name, meal_type, time, position, **fields):
    return MealPlanItem.objects.create(
        care_recipient=recipient,
        name=name,
        meal_type=meal_type,
        time=datetime.time.fromisoformat(time) if time else None,
        position=position,
        **fields,
    )


@pytest.fixture
def plano(maria):  # noqa: F811 (fixture importada acima)
    """As 4 refeições do protótipo para a Maria."""
    return [
        make_plan(maria, "Café da manhã", "cafe_da_manha", "07:00", 0, description="Leite"),
        make_plan(maria, "Almoço", "almoco", "12:00", 1, description="Arroz + feijão"),
        make_plan(maria, "Lanche", "lanche", "15:00", 2, description="Iogurte"),
        make_plan(maria, "Jantar", "jantar", "19:00", 3, description="Sopa leve"),
    ]
