from rest_framework import serializers

from apps.core.serializers import AuthorSerializer, DateRangeFilterSerializer, HhMmTimeField

from .models import Appointment, AppointmentStatus


class OptionalTimeField(HhMmTimeField):
    """Horário `HH:mm` opcional, como no app (vazio = sem horário)."""

    def __init__(self, **kwargs):
        super().__init__(allow_null=True, required=False, **kwargs)

    def to_internal_value(self, value):
        if value in ("", None):
            return None
        return super().to_internal_value(value)


class AppointmentSerializer(serializers.ModelSerializer):
    """Consulta. Pessoa cuidada, autor e datas de controle vêm do servidor."""

    time = OptionalTimeField()
    created_by = AuthorSerializer(read_only=True)

    class Meta:
        model = Appointment
        fields = [
            "id",
            "doctor",
            "specialty",
            "date",
            "time",
            "location",
            "notes",
            "status",
            "created_by",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_by", "created_at", "updated_at"]
        extra_kwargs = {"notes": {"max_length": 2000}}


class AppointmentFilterSerializer(DateRangeFilterSerializer):
    """Filtros da listagem (query string): período, situação e próximas."""

    status = serializers.ChoiceField(choices=AppointmentStatus.choices, required=False)
    upcoming = serializers.BooleanField(required=False, allow_null=True, default=None)
