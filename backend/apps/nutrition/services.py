"""Regras de Alimentação e Hidratação compartilhadas (`nutrition/today/` e o Início)."""

import datetime
import zoneinfo

from .models import FoodRecord, HydrationRecord, MealPlanItem


def meals_for_day(care_recipient, day):
    """Refeições de [day]: o plano ativo com o registro de cada item, e as
    refeições do dia fora do plano ativo (avulsas ou de itens desativados ou
    excluídos). Duas consultas."""
    plan = list(MealPlanItem.objects.filter(care_recipient=care_recipient, is_active=True))
    records = list(
        FoodRecord.objects.filter(care_recipient=care_recipient, date=day).select_related(
            "recorded_by"
        )
    )
    by_item = {r.meal_plan_item_id: r for r in records if r.meal_plan_item_id}
    plan_ids = {item.pk for item in plan}
    meals = [
        {"plan_item": item, "completed": item.pk in by_item, "food_record": by_item.get(item.pk)}
        for item in plan
    ]
    others = [r for r in records if r.meal_plan_item_id not in plan_ids]
    return meals, others


def hydration_for_day(care_recipient, day):
    """Água de [day] (dia no fuso da pessoa) e o progresso na meta diária:
    `goal_ml`, `consumed_ml` (real, pode passar da meta), `remaining_ml`
    (nunca negativo), `progress_percent` (arredondado meio para cima, como
    o app, e limitado a 100) e `records`. Uma consulta."""
    tz = zoneinfo.ZoneInfo(care_recipient.timezone)
    start = datetime.datetime.combine(day, datetime.time.min, tzinfo=tz)
    records = list(
        HydrationRecord.objects.filter(
            care_recipient=care_recipient,
            recorded_at__gte=start,
            recorded_at__lt=start + datetime.timedelta(days=1),
        ).select_related("recorded_by")
    )
    goal = care_recipient.daily_water_goal_ml
    consumed = sum(r.amount_ml for r in records)
    return {
        "goal_ml": goal,
        "consumed_ml": consumed,
        "remaining_ml": max(goal - consumed, 0),
        # Meio para cima, como o `.round()` do app (62,5% → 63%), até 100.
        "progress_percent": min((consumed * 200 + goal) // (2 * goal), 100) if goal else 0,
        "records": records,
    }
