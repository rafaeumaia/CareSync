from django.utils import timezone
from rest_framework import serializers

from apps.core.serializers import (
    AuthorSerializer,
    DateRangeFilterSerializer,
    HhMmTimeField,
    LocalDayField,
)

from .models import FoodRecord, HydrationRecord, MealPlanItem


def _strip_required(value, message):
    value = value.strip()
    if not value:
        raise serializers.ValidationError(message)
    return value


class MealPlanItemSerializer(serializers.ModelSerializer):
    time = HhMmTimeField(required=False, allow_null=True)
    created_by = AuthorSerializer(read_only=True)

    class Meta:
        model = MealPlanItem
        fields = [
            "id",
            "meal_type",
            "name",
            "time",
            "description",
            "position",
            "is_active",
            "created_by",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_by", "created_at", "updated_at"]
        extra_kwargs = {"position": {"required": False}}

    def validate_name(self, value):
        return _strip_required(value, "Informe o nome da refeição.")


class FoodRecordSerializer(serializers.ModelSerializer):
    """Refeição feita num dia.

    - Com `meal_plan_item`: confirma a refeição planejada daquele dia; nome,
      tipo, horário e descrição são copiados do plano (o histórico não muda
      se o plano mudar). Confirmar de novo no mesmo dia não duplica.
    - Sem `meal_plan_item`: refeição avulsa; `name` é obrigatório e
      `meal_type`, `time` e `description` são opcionais.

    `date`: dia da refeição; padrão: hoje no fuso da pessoa. Não pode ser
    futuro. O item do plano não muda depois do registro.
    """

    time = HhMmTimeField(required=False, allow_null=True)
    date = serializers.DateField(required=False)
    meal_plan_item = serializers.IntegerField(
        required=False, allow_null=True, source="meal_plan_item_id"
    )
    name = serializers.CharField(max_length=100, required=False)
    recorded_by = AuthorSerializer(read_only=True)

    class Meta:
        model = FoodRecord
        fields = [
            "id",
            "meal_plan_item",
            "date",
            "time",
            "meal_type",
            "name",
            "description",
            "recorded_by",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "recorded_by", "created_at", "updated_at"]

    def validate_meal_plan_item(self, value):
        if self.instance is not None and value != self.instance.meal_plan_item_id:
            raise serializers.ValidationError("A refeição planejada não muda depois do registro.")
        return value

    def validate_date(self, value):
        if value > self.context["care_recipient"].today():
            raise serializers.ValidationError("Não é possível registrar uma refeição futura.")
        return value

    def validate_name(self, value):
        return _strip_required(value, "Informe o nome da refeição.")

    def validate(self, attrs):
        if self.instance is None:
            item_id = attrs.get("meal_plan_item_id")
            if item_id is not None:
                item = MealPlanItem.objects.filter(
                    care_recipient=self.context["care_recipient"], pk=item_id
                ).first()
                if item is None:
                    raise serializers.ValidationError(
                        {"meal_plan_item": ["Refeição planejada não encontrada."]}
                    )
                # Cópia do plano no momento do registro.
                attrs.update(
                    meal_plan_item=item,
                    name=item.name,
                    meal_type=item.meal_type,
                    time=item.time,
                    description=item.description,
                )
            elif not attrs.get("name"):
                raise serializers.ValidationError(
                    {"name": ["Informe o nome da refeição (ou a refeição planejada)."]}
                )
            attrs.pop("meal_plan_item_id", None)
        return attrs


class HydrationRecordSerializer(serializers.ModelSerializer):
    """Água ingerida. `recorded_at` padrão: agora; não pode ser futuro."""

    # Só regra estrutural: maior que zero. O máximo é o limite técnico da
    # coluna `integer` do PostgreSQL (evita erro 500), não uma regra clínica.
    amount_ml = serializers.IntegerField(
        min_value=1,
        max_value=2_147_483_647,
        help_text="Mililitros, maior que zero (ex.: 200, 300, 500).",
    )
    recorded_at = serializers.DateTimeField(required=False)
    recorded_by = AuthorSerializer(read_only=True)

    class Meta:
        model = HydrationRecord
        fields = ["id", "amount_ml", "recorded_at", "recorded_by", "created_at", "updated_at"]
        read_only_fields = ["id", "recorded_by", "created_at", "updated_at"]

    def validate_recorded_at(self, value):
        if value > timezone.now():
            raise serializers.ValidationError("A data e hora não pode estar no futuro.")
        return value


class DayFilterSerializer(DateRangeFilterSerializer):
    date = LocalDayField(required=False, help_text="Um dia específico (AAAA-MM-DD).")


class ActiveFilterSerializer(serializers.Serializer):
    active = serializers.BooleanField(required=False, default=True)


# Hoje -----------------------------------------------------------------------------


class TodayMealSerializer(serializers.Serializer):
    plan_item = MealPlanItemSerializer()
    completed = serializers.BooleanField()
    food_record = FoodRecordSerializer(allow_null=True)


class HydrationSummarySerializer(serializers.Serializer):
    goal_ml = serializers.IntegerField(help_text="Meta diária da pessoa cuidada.")
    consumed_ml = serializers.IntegerField(help_text="Soma de hoje (pode passar da meta).")
    remaining_ml = serializers.IntegerField(help_text="Quanto falta para a meta; nunca negativo.")
    progress_percent = serializers.IntegerField(
        help_text="consumed/goal em %, arredondado e limitado a 100 (como no app)."
    )
    records = HydrationRecordSerializer(many=True)


class NutritionTodaySerializer(serializers.Serializer):
    date = serializers.DateField(help_text="Hoje, no fuso horário da pessoa cuidada.")
    meals = TodayMealSerializer(many=True, help_text="Refeições planejadas ativas, na ordem.")
    other_food_records = FoodRecordSerializer(
        many=True,
        help_text=(
            "Registros de hoje fora do plano ativo (avulsos ou de itens desativados/excluídos)."
        ),
    )
    hydration = HydrationSummarySerializer()
