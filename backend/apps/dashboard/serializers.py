"""Resposta do Início: resumos compactos, sem histórico."""

from rest_framework import serializers

from apps.appointments.models import AppointmentStatus
from apps.core.serializers import HhMmTimeField
from apps.health.models import INDICATOR_UNITS
from apps.medications.models import MedicationFrequency
from apps.nutrition.models import MealType


class RecipientSummarySerializer(serializers.Serializer):
    id = serializers.UUIDField()
    full_name = serializers.CharField()
    timezone = serializers.CharField()
    is_archived = serializers.BooleanField()


class AppointmentSummarySerializer(serializers.Serializer):
    id = serializers.IntegerField()
    date = serializers.DateField()
    time = HhMmTimeField(allow_null=True)
    doctor = serializers.CharField()
    specialty = serializers.CharField()
    location = serializers.CharField()
    status = serializers.ChoiceField(choices=AppointmentStatus.choices)


class NextAppointmentSerializer(AppointmentSummarySerializer):
    days_until = serializers.IntegerField(help_text="Dias a partir de hoje (0 = hoje).")


class AppointmentsBlockSerializer(serializers.Serializer):
    next = NextAppointmentSerializer(
        allow_null=True,
        help_text='Próxima consulta agendada de hoje em diante ("Próxima em"); null se não houver.',
    )
    today = AppointmentSummarySerializer(
        many=True, help_text="Consultas de hoje, em qualquer situação, por horário."
    )


class IntakeSummarySerializer(serializers.Serializer):
    id = serializers.IntegerField()
    taken_at = serializers.DateTimeField()


class DoseSerializer(serializers.Serializer):
    medication_id = serializers.IntegerField()
    name = serializers.CharField()
    dosage = serializers.CharField()
    frequency = serializers.ChoiceField(choices=MedicationFrequency.choices)
    schedule = serializers.IntegerField(
        allow_null=True, help_text="Id do horário; null: sem horário."
    )
    time = HhMmTimeField(allow_null=True)
    taken = serializers.BooleanField()
    intake = IntakeSummarySerializer(allow_null=True)


class MedicationsBlockSerializer(serializers.Serializer):
    count = serializers.IntegerField(help_text='Medicamentos com dose hoje ("Medicações: N hoje").')
    doses_total = serializers.IntegerField()
    doses_taken = serializers.IntegerField()
    doses = DoseSerializer(
        many=True, help_text="Doses de hoje, por horário (sem horário primeiro)."
    )


class MealSummarySerializer(serializers.Serializer):
    plan_item_id = serializers.IntegerField()
    name = serializers.CharField()
    meal_type = serializers.ChoiceField(choices=MealType.choices)
    time = HhMmTimeField(allow_null=True)
    completed = serializers.BooleanField()
    food_record_id = serializers.IntegerField(allow_null=True)


class OtherFoodRecordSerializer(serializers.Serializer):
    id = serializers.IntegerField()
    name = serializers.CharField()
    meal_type = serializers.CharField(help_text="Vazio em refeição avulsa sem tipo.")
    time = HhMmTimeField(allow_null=True)


class NutritionBlockSerializer(serializers.Serializer):
    meals_total = serializers.IntegerField()
    meals_completed = serializers.IntegerField()
    meals = MealSummarySerializer(many=True, help_text="Refeições planejadas ativas, na ordem.")
    other_food_records = OtherFoodRecordSerializer(
        many=True, help_text="Refeições de hoje fora do plano ativo (ex.: avulsas)."
    )


class HydrationBlockSerializer(serializers.Serializer):
    goal_ml = serializers.IntegerField()
    consumed_ml = serializers.IntegerField(help_text="Total real de hoje (pode passar da meta).")
    remaining_ml = serializers.IntegerField(help_text="Nunca negativo.")
    progress_percent = serializers.IntegerField(help_text="Limitado a 100.")


class LatestIndicatorSerializer(serializers.Serializer):
    id = serializers.IntegerField()
    measured_at = serializers.DateTimeField()
    value = serializers.DecimalField(
        max_digits=6, decimal_places=2, coerce_to_string=False, allow_null=True
    )
    systolic = serializers.DecimalField(
        max_digits=6, decimal_places=2, coerce_to_string=False, allow_null=True
    )
    diastolic = serializers.DecimalField(
        max_digits=6, decimal_places=2, coerce_to_string=False, allow_null=True
    )
    unit = serializers.SerializerMethodField()

    def get_unit(self, indicator) -> str:
        return INDICATOR_UNITS[indicator.type]


class IndicatorsBlockSerializer(serializers.Serializer):
    pressure = LatestIndicatorSerializer(allow_null=True)
    glucose = LatestIndicatorSerializer(allow_null=True)
    temperature = LatestIndicatorSerializer(allow_null=True)
    weight = LatestIndicatorSerializer(allow_null=True)


class DashboardTodaySerializer(serializers.Serializer):
    date = serializers.DateField(help_text="Hoje, no fuso horário da pessoa cuidada.")
    care_recipient = RecipientSummarySerializer()
    appointments = AppointmentsBlockSerializer()
    medications = MedicationsBlockSerializer()
    nutrition = NutritionBlockSerializer()
    hydration = HydrationBlockSerializer()
    indicators = IndicatorsBlockSerializer(
        help_text="Última medição de cada tipo (null se não houver); sem histórico."
    )
