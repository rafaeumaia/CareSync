from django.apps import AppConfig


class CoreConfig(AppConfig):
    """Infraestrutura comum do backend (health check e utilidades compartilhadas)."""

    name = "apps.core"
    label = "core"
