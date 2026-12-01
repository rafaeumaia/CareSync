from django.apps import AppConfig


class ReportsConfig(AppConfig):
    """Relatorios em PDF gerados no servidor, com historico."""

    name = "apps.reports"
    label = "reports"
    verbose_name = "Relatorios"
