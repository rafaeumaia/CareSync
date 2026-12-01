from django.apps import AppConfig


class HealthConfig(AppConfig):
    """Indicadores de saude registrados manualmente."""

    name = "apps.health"
    label = "health"
    verbose_name = "Indicadores de saude"
