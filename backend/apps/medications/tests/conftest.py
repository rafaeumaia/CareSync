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
from apps.medications.models import Medication, MedicationSchedule


def make_medication(recipient, name="Losartana", times=(), **fields):
    """`times`: "HH:MM" (todo dia) ou (dia da semana, "HH:MM") para semanais."""
    fields.setdefault("dosage", "50mg")
    fields.setdefault("frequency", "diariamente")
    medication = Medication.objects.create(care_recipient=recipient, name=name, **fields)
    for item in times:
        weekday, time = item if isinstance(item, tuple) else (None, item)
        MedicationSchedule.objects.create(
            medication=medication, weekday=weekday, time=datetime.time.fromisoformat(time)
        )
    return medication


def at(iso_utc):
    """Congela "agora" (UTC) para as regras de "hoje"."""
    moment = datetime.datetime.fromisoformat(iso_utc).replace(tzinfo=datetime.UTC)
    return mock.patch("django.utils.timezone.now", return_value=moment)


@pytest.fixture
def losartana(maria):  # noqa: F811 (fixture importada acima)
    """Losartana da Maria, 08:00 e 20:00."""
    return make_medication(maria, "Losartana", times=("20:00", "08:00"))
