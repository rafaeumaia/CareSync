from django.apps import AppConfig


class DashboardConfig(AppConfig):
    """Inicio: resumo de hoje que agrega as demais areas (sem modelos)."""

    name = "apps.dashboard"
    label = "dashboard"
    verbose_name = "Inicio"
