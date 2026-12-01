from django.conf import settings
from django.db import models

from apps.care.models import CareRecipient


class MealType(models.TextChoices):
    """Os quatro tipos de refeição do app (`TipoRefeicao`)."""

    CAFE_DA_MANHA = "cafe_da_manha", "Café da manhã"
    ALMOCO = "almoco", "Almoço"
    LANCHE = "lanche", "Lanche"
    JANTAR = "jantar", "Jantar"


def _author(verbose_name):
    return models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name=verbose_name,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )


def _recipient(related_name):
    return models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name=related_name,
        db_index=False,  # coberto pelos índices compostos de cada modelo
    )


class MealPlanItem(models.Model):
    """Refeição planejada, que se repete todo dia (ex.: "Almoço" às 12:00).

    É o plano; o que de fato foi comido fica em `FoodRecord`. Desativar
    (`is_active=False`) tira o item do dia sem apagá-lo; excluir apaga, e os
    registros feitos a partir dele continuam (têm cópia dos dados).
    """

    care_recipient = _recipient("meal_plan_items")
    meal_type = models.CharField("tipo", max_length=20, choices=MealType.choices)
    name = models.CharField("nome", max_length=100)
    time = models.TimeField("horário", null=True, blank=True)
    description = models.CharField("descrição", max_length=255, blank=True)
    position = models.PositiveSmallIntegerField("ordem", default=0)
    is_active = models.BooleanField("ativo", default=True)
    created_by = _author("cadastrado por")
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "refeição planejada"
        verbose_name_plural = "refeições planejadas"
        ordering = ["position", models.F("time").asc(nulls_last=True), "id"]
        indexes = [
            models.Index(
                fields=["care_recipient", "is_active", "position"],
                name="mealplan_recipient_active",
            ),
        ]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(meal_type__in=MealType.values), name="mealplan_type_valid"
            ),
        ]

    def __str__(self):
        return self.name


class FoodRecord(models.Model):
    """Refeição feita num dia (o "Confirmar refeição" do app, ou uma avulsa).

    `name`, `meal_type`, `time` e `description` são uma cópia do item do
    plano no momento do registro: editar ou excluir o plano não muda o
    histórico (`meal_plan_item` fica vazio se o item for excluído). Sem item
    do plano, é uma refeição avulsa ("Adicionar Refeição"); o tipo é
    opcional (vazio), como no formulário do app.

    `date` é o dia da refeição no fuso da pessoa. Uma refeição planejada é
    registrada no máximo uma vez por dia; desfazer a confirmação apaga o
    registro.
    """

    care_recipient = _recipient("food_records")
    meal_plan_item = models.ForeignKey(
        MealPlanItem,
        verbose_name="refeição planejada",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="food_records",
        db_index=False,  # coberto por `foodrecord_unique_plan_day`
    )
    date = models.DateField("dia")
    time = models.TimeField("horário", null=True, blank=True)
    # Vazio em refeição avulsa sem tipo.
    meal_type = models.CharField("tipo", max_length=20, choices=MealType.choices, blank=True)
    name = models.CharField("nome", max_length=100)
    description = models.CharField("descrição", max_length=255, blank=True)
    recorded_by = _author("registrado por")
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "registro de refeição"
        verbose_name_plural = "registros de refeição"
        ordering = ["-date", models.F("time").asc(nulls_last=True), "id"]
        indexes = [
            models.Index(fields=["care_recipient", "-date"], name="foodrecord_recipient_date"),
        ]
        constraints = [
            models.UniqueConstraint(
                fields=["meal_plan_item", "date"],
                condition=models.Q(meal_plan_item__isnull=False),
                name="foodrecord_unique_plan_day",
            ),
            models.CheckConstraint(
                condition=models.Q(meal_type="") | models.Q(meal_type__in=MealType.values),
                name="foodrecord_type_valid",
            ),
        ]

    def __str__(self):
        return f"{self.date} {self.name}"


class HydrationRecord(models.Model):
    """Água ingerida (os botões +200/+300/+500 ml do app). O total do dia é
    calculado; a meta é `CareRecipient.daily_water_goal_ml`."""

    care_recipient = _recipient("hydration_records")
    amount_ml = models.PositiveIntegerField("quantidade (ml)")
    recorded_at = models.DateTimeField("registrado em")
    recorded_by = _author("registrado por")
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "registro de hidratação"
        verbose_name_plural = "registros de hidratação"
        ordering = ["-recorded_at", "-id"]
        indexes = [
            models.Index(
                fields=["care_recipient", "-recorded_at"], name="hydration_recipient_time"
            ),
        ]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(amount_ml__gt=0), name="hydration_amount_positive"
            ),
        ]

    def __str__(self):
        return f"{self.amount_ml} ml"
