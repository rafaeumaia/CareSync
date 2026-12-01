from django.conf import settings
from django.db import models

from apps.care.models import CareRecipient


class IndicatorType(models.TextChoices):
    """Os quatro indicadores do app (os mesmos nomes do `IndicatorType` do Flutter)."""

    PRESSURE = "pressure", "Pressão Arterial"
    GLUCOSE = "glucose", "Glicemia"
    TEMPERATURE = "temperature", "Temperatura"
    WEIGHT = "weight", "Peso"


# A unidade é definida pelo tipo; não é guardada em cada medição.
INDICATOR_UNITS = {
    IndicatorType.PRESSURE: "mmHg",
    IndicatorType.GLUCOSE: "mg/dL",
    IndicatorType.TEMPERATURE: "°C",
    IndicatorType.WEIGHT: "kg",
}


def _measurement(verbose_name):
    # Até 9999,99, com 2 casas decimais (o app exibe até 2 casas).
    return models.DecimalField(verbose_name, max_digits=6, decimal_places=2, null=True, blank=True)


class HealthIndicator(models.Model):
    """Uma medição registrada manualmente para uma pessoa cuidada.

    Uma tabela para os quatro tipos:
    - pressão arterial: `systolic` e `diastolic` (mmHg); `value` vazio;
    - glicemia, temperatura e peso: `value`; `systolic`/`diastolic` vazios.

    As constraints garantem a forma de cada tipo, valores maiores que zero e
    a diastólica menor que a sistólica (as mesmas regras do formulário do
    app). Não há faixas de normalidade nem interpretação clínica.
    """

    care_recipient = models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name="health_indicators",
        db_index=False,  # coberto pelos índices compostos abaixo
    )
    type = models.CharField("tipo", max_length=20, choices=IndicatorType.choices)
    measured_at = models.DateTimeField("medido em")
    value = _measurement("valor")
    systolic = _measurement("sistólica")
    diastolic = _measurement("diastólica")
    recorded_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="registrado por",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "indicador de saúde"
        verbose_name_plural = "indicadores de saúde"
        ordering = ["-measured_at", "-id"]
        indexes = [
            models.Index(
                fields=["care_recipient", "-measured_at"], name="indicator_recipient_time"
            ),
            models.Index(
                fields=["care_recipient", "type", "-measured_at"],
                name="indicator_recipient_type_time",
            ),
        ]
        constraints = [
            models.CheckConstraint(
                condition=(
                    models.Q(
                        type=IndicatorType.PRESSURE,
                        value__isnull=True,
                        systolic__isnull=False,
                        diastolic__isnull=False,
                    )
                    | (
                        ~models.Q(type=IndicatorType.PRESSURE)
                        & models.Q(
                            value__isnull=False, systolic__isnull=True, diastolic__isnull=True
                        )
                    )
                ),
                name="indicator_fields_match_type",
            ),
            models.CheckConstraint(
                condition=models.Q(type__in=IndicatorType.values), name="indicator_type_valid"
            ),
            models.CheckConstraint(
                condition=(
                    (models.Q(value__isnull=True) | models.Q(value__gt=0))
                    & (models.Q(systolic__isnull=True) | models.Q(systolic__gt=0))
                    & (models.Q(diastolic__isnull=True) | models.Q(diastolic__gt=0))
                ),
                name="indicator_values_positive",
            ),
            models.CheckConstraint(
                condition=(
                    models.Q(systolic__isnull=True) | models.Q(diastolic__lt=models.F("systolic"))
                ),
                name="indicator_diastolic_below_systolic",
            ),
        ]

    def __str__(self):
        return f"{self.get_type_display()} {self.display_value} {self.unit}"

    @property
    def unit(self):
        return INDICATOR_UNITS[self.type]

    @property
    def display_value(self):
        if self.type == IndicatorType.PRESSURE:
            return f"{self.systolic}/{self.diastolic}"
        return str(self.value)
