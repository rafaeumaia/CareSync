"""Consultas de seleção de Indicadores compartilhadas (ex.: o Início)."""

from .models import HealthIndicator, IndicatorType


def latest_by_type(care_recipient):
    """A medição mais recente de cada tipo (`None` se não houver), numa
    consulta (`DISTINCT ON` do PostgreSQL, apoiada no índice
    `indicator_recipient_type_time`)."""
    latest = (
        HealthIndicator.objects.filter(care_recipient=care_recipient)
        .order_by("type", "-measured_at", "-id")
        .distinct("type")
    )
    by_type = {indicator.type: indicator for indicator in latest}
    return {kind: by_type.get(kind) for kind in IndicatorType.values}
