from django.utils import timezone
from rest_framework import serializers

from apps.core.serializers import AuthorSerializer, DateRangeFilterSerializer

from .models import INDICATOR_UNITS, HealthIndicator, IndicatorType

PRESSURE_FIELDS = ("systolic", "diastolic")
VALUE_FIELDS = ("value",)


def _number(**kwargs):
    # Número no JSON (não string), pronto para os gráficos do app.
    return serializers.DecimalField(
        max_digits=6,
        decimal_places=2,
        min_value=0,
        coerce_to_string=False,
        allow_null=True,
        required=False,
        **kwargs,
    )


class HealthIndicatorSerializer(serializers.ModelSerializer):
    """Medição de um indicador.

    - `pressure`: `systolic` e `diastolic` (sem `value`);
    - `glucose`, `temperature`, `weight`: `value` (sem `systolic`/`diastolic`).

    `unit` vem do tipo. O tipo não muda depois do cadastro (excluir e
    registrar de novo). Só regras de estrutura: nenhuma faixa clínica.
    """

    value = _number(help_text="Glicemia, temperatura ou peso. Vazio na pressão.")
    systolic = _number(help_text="Só na pressão arterial.")
    diastolic = _number(help_text="Só na pressão arterial; menor que a sistólica.")
    unit = serializers.SerializerMethodField()
    recorded_by = AuthorSerializer(read_only=True)

    class Meta:
        model = HealthIndicator
        fields = [
            "id",
            "type",
            "unit",
            "measured_at",
            "value",
            "systolic",
            "diastolic",
            "recorded_by",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "unit", "recorded_by", "created_at", "updated_at"]

    def get_unit(self, instance) -> str:
        return INDICATOR_UNITS[instance.type]

    def validate_type(self, value):
        if self.instance is not None and value != self.instance.type:
            raise serializers.ValidationError(
                "O tipo não pode ser alterado; exclua a medição e registre de novo."
            )
        return value

    def validate_measured_at(self, value):
        if value > timezone.now():
            raise serializers.ValidationError("A data e hora não pode estar no futuro.")
        return value

    def validate(self, attrs):
        # Em PATCH, a forma é conferida com os valores já salvos.
        current = {}
        if self.instance is not None:
            current = {f: getattr(self.instance, f) for f in ("type", *PRESSURE_FIELDS, "value")}
        merged = {**current, **attrs}
        kind = merged.get("type")
        if kind is None:
            return attrs

        required, forbidden = (
            (PRESSURE_FIELDS, VALUE_FIELDS)
            if kind == IndicatorType.PRESSURE
            else (VALUE_FIELDS, PRESSURE_FIELDS)
        )
        errors = {}
        for field in forbidden:
            if merged.get(field) is not None:
                errors[field] = [f"Não se aplica a {IndicatorType(kind).label.lower()}."]
        for field in required:
            if merged.get(field) is None:
                errors[field] = ["Este campo é obrigatório para este tipo."]
            elif merged[field] <= 0:
                errors[field] = ["O valor deve ser maior que zero."]
        if errors:
            raise serializers.ValidationError(errors)

        if kind == IndicatorType.PRESSURE and merged["diastolic"] >= merged["systolic"]:
            raise serializers.ValidationError(
                {"diastolic": ["A diastólica deve ser menor que a sistólica."]}
            )
        return attrs


class HealthIndicatorFilterSerializer(DateRangeFilterSerializer):
    type = serializers.ChoiceField(choices=IndicatorType.choices, required=False)
