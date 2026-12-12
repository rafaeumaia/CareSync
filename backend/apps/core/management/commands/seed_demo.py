"""Popula uma pessoa cuidada FICTÍCIA para demonstrar o app.

    python manage.py seed_demo --email conta@exemplo.com

- A conta precisa existir (o comando nunca cria usuários).
- A pessoa de demonstração é identificada pela marca [DEMO_MARKER] nas
  observações médicas: só ela é criada, reutilizada ou "resetada". Outras
  pessoas cuidadas da conta e os dados delas nunca são tocados.
- Idempotente: rodar de novo apaga e recria somente os dados de cuidado da
  pessoa de demonstração (consultas, medicamentos, tomadas, indicadores,
  alimentação, hidratação e contatos). Relatórios já gerados são mantidos
  (histórico imutável).
- Datas relativas a "hoje" no fuso da pessoa; nada fica no futuro, exceto
  as consultas agendadas.

Todos os nomes, telefones e valores são inventados e não têm significado
clínico (nenhum valor é classificado como normal ou alterado).
"""

import datetime
import zoneinfo
from decimal import Decimal

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone

from apps.appointments.models import Appointment, AppointmentStatus
from apps.care.models import CareRecipient, CareRelationship, EmergencyContact
from apps.care.services import create_care_recipient
from apps.health.models import HealthIndicator, IndicatorType
from apps.medications.models import (
    Medication,
    MedicationFrequency,
    MedicationIntake,
    MedicationSchedule,
)
from apps.nutrition.models import FoodRecord, HydrationRecord, MealPlanItem, MealType

DEMO_MARKER = "Dados fictícios de demonstração (CareSync)."

RECIPIENT = {
    "full_name": "Maria da Silva Santos",
    "birth_date": datetime.date(1948, 5, 14),
    "timezone": "America/Sao_Paulo",
    "daily_water_goal_ml": 2000,
    "address": "Rua das Flores, 123 - Centro (endereço fictício)",
    "conditions": ["Hipertensão", "Diabetes tipo 2"],
    "medical_notes": f"Prefere tomar os medicamentos pela manhã. {DEMO_MARKER}",
}

CONTACTS = [
    ("Ana Silva", "Filha", "24999112233"),
    ("Carlos Silva", "Filho", "24998223344"),
]

# (dias a partir de hoje, especialidade, médico, horário, local, situação)
APPOINTMENTS = [
    (5, "Cardiologia", "Dr. Ricardo Almeida", "10:30", "Clínica Vida", AppointmentStatus.AGENDADA),
    (
        20,
        "Geriatria",
        "Dra. Fernanda Costa",
        "14:00",
        "Centro Médico",
        AppointmentStatus.AGENDADA,
    ),
    (
        -15,
        "Clínica Geral",
        "Dr. Paulo Mendes",
        "09:00",
        "Clínica Vida",
        AppointmentStatus.REALIZADA,
    ),
]

# (nome, dosagem, frequência, horários, horários já tomados hoje)
MEDICATIONS = [
    ("Losartana", "50 mg", MedicationFrequency.DIARIAMENTE, ["08:00"], ["08:00"]),
    ("Metformina", "500 mg", MedicationFrequency.DUAS_VEZES, ["08:00", "20:00"], ["08:00"]),
    ("Vitamina D", "1.000 UI", MedicationFrequency.DIARIAMENTE, ["12:00"], []),
]

# Dias atrás de cada medição: alguns nos últimos 7 dias, outros entre 8 e
# 30 e entre 31 e 90 (para os filtros 7/30/90 do app). Valores fictícios.
PRESSURE = [(1, 118, 76), (2, 121, 78), (3, 124, 80), (5, 119, 77), (6, 126, 81)] + [
    (10, 122, 79),
    (14, 120, 78),
    (18, 125, 80),
    (23, 119, 76),
    (28, 123, 79),
    (40, 121, 77),
    (55, 124, 80),
    (70, 120, 78),
    (85, 122, 79),
]
GLUCOSE = [(1, 92), (3, 95), (6, 101), (12, 98), (20, 94), (28, 97), (45, 99), (75, 96)]
TEMPERATURE = [(2, "36.4"), (4, "36.5"), (9, "36.6"), (16, "36.5"), (25, "36.4")]
WEIGHT = [(1, "67.4"), (8, "67.6"), (15, "67.8"), (22, "67.9"), (29, "68.0"), (60, "68.3")]

# (tipo, nome, horário, descrição)
MEAL_PLAN = [
    (MealType.CAFE_DA_MANHA, "Café da manhã", "08:00", "Café da manhã"),
    (MealType.ALMOCO, "Almoço", "12:30", "Almoço"),
    (MealType.LANCHE, "Lanche", "16:00", "Lanche da tarde"),
    (MealType.JANTAR, "Jantar", "19:30", "Jantar"),
]
MEALS_DONE_TODAY = {MealType.CAFE_DA_MANHA, MealType.ALMOCO}
PAST_MEAL_DAYS = 6  # dias anteriores com todas as refeições do plano

# Água de hoje: (horário, ml) → 1000 de 2000 ml.
WATER_TODAY = [("08:30", 500), ("11:00", 300), ("14:30", 200)]
WATER_PAST_DAYS = [(1, [500, 500, 400, 300]), (2, [500, 300, 300, 400, 200])]


def _time(text):
    return datetime.time.fromisoformat(text)


class Command(BaseCommand):
    help = "Cria (ou recria) uma pessoa cuidada fictícia, com dados, para demonstração."

    def add_arguments(self, parser):
        parser.add_argument("--email", required=True, help="E-mail de uma conta já existente.")

    def handle(self, *args, email, **options):
        User = get_user_model()
        normalized = User.objects.normalize_email(email)
        user = User.objects.filter(email=normalized).first()
        if user is None:
            raise CommandError(
                f"Nenhuma conta com o e-mail {normalized!r}. Crie a conta pelo app "
                "(cadastro) e rode o comando de novo."
            )

        with transaction.atomic():
            recipient, created = self._recipient(user)
            self.tz = zoneinfo.ZoneInfo(recipient.timezone)
            self.now = timezone.now()
            self.today = recipient.today()
            self._reset(recipient)
            counts = {
                "contatos": self._contacts(recipient),
                "consultas": self._appointments(recipient, user),
                **self._medications(recipient, user),
                "indicadores": self._indicators(recipient, user),
                **self._nutrition(recipient, user),
            }

        self.stdout.write(self.style.SUCCESS("Demo CareSync criada com sucesso."))
        self.stdout.write(
            f"Pessoa cuidada: {recipient.full_name} "
            f"({'criada' if created else 'reutilizada'}, id {recipient.pk})"
        )
        for label, value in counts.items():
            self.stdout.write(f"- {label}: {value}")

    # Pessoa e vínculo ------------------------------------------------------------

    def _recipient(self, user):
        """A pessoa de demonstração da conta (pela marca), ou uma nova; a
        conta fica com vínculo de gestão (`can_manage`)."""
        recipient = (
            CareRecipient.objects.for_user(user)
            .filter(medical_notes__contains=DEMO_MARKER)
            .order_by("created_at")
            .first()
        )
        if recipient is None:
            return create_care_recipient(user=user, **RECIPIENT), True

        for field, value in RECIPIENT.items():
            setattr(recipient, field, value)
        recipient.archived_at = None  # arquivada numa demonstração anterior
        recipient.save()
        relationship = CareRelationship.objects.get(user=user, care_recipient=recipient)
        if not relationship.can_manage:
            relationship.can_manage = True
            relationship.save(update_fields=["can_manage", "updated_at"])
        return recipient, False

    def _reset(self, recipient):
        """Apaga só os dados de cuidado da pessoa de demonstração."""
        # Tomadas antes dos medicamentos (`PROTECT`); horários vão em cascata.
        MedicationIntake.objects.filter(medication__care_recipient=recipient).delete()
        Medication.objects.filter(care_recipient=recipient).delete()
        Appointment.objects.filter(care_recipient=recipient).delete()
        HealthIndicator.objects.filter(care_recipient=recipient).delete()
        FoodRecord.objects.filter(care_recipient=recipient).delete()
        MealPlanItem.objects.filter(care_recipient=recipient).delete()
        HydrationRecord.objects.filter(care_recipient=recipient).delete()
        EmergencyContact.objects.filter(care_recipient=recipient).delete()

    # Instantes ------------------------------------------------------------------

    def _at(self, day, text):
        """[day] às [text] no fuso da pessoa, nunca depois de agora."""
        moment = datetime.datetime.combine(day, _time(text), tzinfo=self.tz)
        return min(moment, self.now)

    def _days_ago(self, days, text="08:00"):
        return self._at(self.today - datetime.timedelta(days=days), text)

    # Dados ----------------------------------------------------------------------

    def _contacts(self, recipient):
        EmergencyContact.objects.bulk_create(
            EmergencyContact(
                care_recipient=recipient, name=name, relationship=relation, phone=phone, position=i
            )
            for i, (name, relation, phone) in enumerate(CONTACTS)
        )
        return len(CONTACTS)

    def _appointments(self, recipient, user):
        Appointment.objects.bulk_create(
            Appointment(
                care_recipient=recipient,
                date=self.today + datetime.timedelta(days=offset),
                time=_time(time),
                specialty=specialty,
                doctor=doctor,
                location=location,
                status=status,
                notes="Consulta fictícia de demonstração.",
                created_by=user,
            )
            for offset, specialty, doctor, time, location, status in APPOINTMENTS
        )
        return len(APPOINTMENTS)

    def _medications(self, recipient, user):
        doses = taken = 0
        for name, dosage, frequency, times, taken_today in MEDICATIONS:
            medication = Medication.objects.create(
                care_recipient=recipient,
                name=name,
                dosage=dosage,
                frequency=frequency,
                created_by=user,
            )
            for text in times:
                schedule = MedicationSchedule.objects.create(
                    medication=medication, time=_time(text)
                )
                doses += 1
                if text in taken_today:
                    # Mesmo formato de uma tomada pela API: dose de hoje.
                    MedicationIntake.objects.create(
                        medication=medication,
                        schedule=schedule,
                        date=self.today,
                        scheduled_time=schedule.time,
                        taken_at=self._at(self.today, text),
                        recorded_by=user,
                    )
                    taken += 1
        return {
            "medicamentos": len(MEDICATIONS),
            "doses de hoje": f"{taken} tomadas de {doses}",
        }

    def _indicators(self, recipient, user):
        def indicator(kind, days, **values):
            return HealthIndicator(
                care_recipient=recipient,
                type=kind,
                measured_at=self._days_ago(days, "08:30"),
                recorded_by=user,
                **values,
            )

        items = [
            *(
                indicator(IndicatorType.PRESSURE, d, systolic=s, diastolic=di)
                for d, s, di in PRESSURE
            ),
            *(indicator(IndicatorType.GLUCOSE, d, value=Decimal(v)) for d, v in GLUCOSE),
            *(indicator(IndicatorType.TEMPERATURE, d, value=Decimal(v)) for d, v in TEMPERATURE),
            *(indicator(IndicatorType.WEIGHT, d, value=Decimal(v)) for d, v in WEIGHT),
        ]
        HealthIndicator.objects.bulk_create(items)
        return len(items)

    def _nutrition(self, recipient, user):
        plan = MealPlanItem.objects.bulk_create(
            MealPlanItem(
                care_recipient=recipient,
                meal_type=meal_type,
                name=name,
                time=_time(time),
                description=description,
                position=position,
                created_by=user,
            )
            for position, (meal_type, name, time, description) in enumerate(MEAL_PLAN)
        )

        def confirmed(item, day):
            # Como "Confirmar refeição": cópia do plano no momento do registro.
            return FoodRecord(
                care_recipient=recipient,
                meal_plan_item=item,
                date=day,
                time=item.time,
                meal_type=item.meal_type,
                name=item.name,
                description=item.description,
                recorded_by=user,
            )

        records = [
            confirmed(item, self.today) for item in plan if item.meal_type in MEALS_DONE_TODAY
        ]
        for days in range(1, PAST_MEAL_DAYS + 1):
            day = self.today - datetime.timedelta(days=days)
            records += [confirmed(item, day) for item in plan]
        FoodRecord.objects.bulk_create(records)

        water = [
            HydrationRecord(
                care_recipient=recipient,
                amount_ml=amount,
                recorded_at=self._at(self.today, time),
                recorded_by=user,
            )
            for time, amount in WATER_TODAY
        ]
        for days, amounts in WATER_PAST_DAYS:
            water += [
                HydrationRecord(
                    care_recipient=recipient,
                    amount_ml=amount,
                    recorded_at=self._days_ago(days, f"{8 + 2 * i:02d}:00"),
                    recorded_by=user,
                )
                for i, amount in enumerate(amounts)
            ]
        HydrationRecord.objects.bulk_create(water)

        today_ml = sum(amount for _, amount in WATER_TODAY)
        return {
            "plano alimentar": f"{len(plan)} refeições",
            "refeições registradas": (
                f"{len(records)} (hoje: {len(MEALS_DONE_TODAY)} de {len(plan)})"
            ),
            "hidratação": (
                f"{len(water)} registros; hoje {today_ml} / {recipient.daily_water_goal_ml} ml"
            ),
        }
