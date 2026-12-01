from rest_framework import serializers

from .models import Appointment, AppointmentStatus


class AuthorSerializer(serializers.Serializer):
    id = serializers.UUIDField(read_only=True)
    full_name = serializers.CharField(read_only=True)


class OptionalTimeField(serializers.TimeField):
    """Horário `HH:mm` opcional, como no app (vazio = sem horário)."""

    def __init__(self, **kwargs):
        super().__init__(
            format="%H:%M",
            input_formats=["%H:%M", "%H:%M:%S"],
            allow_null=True,
            required=False,
            **kwargs,
        )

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


class AppointmentFilterSerializer(serializers.Serializer):
    """Filtros da listagem (query string)."""

    # `from` é palavra reservada em Python; o campo é renomeado em `validate`.
    from_ = serializers.DateField(required=False, help_text="Data inicial (AAAA-MM-DD), inclusiva.")
    to = serializers.DateField(required=False, help_text="Data final (AAAA-MM-DD), inclusiva.")
    status = serializers.ChoiceField(choices=AppointmentStatus.choices, required=False)
    upcoming = serializers.BooleanField(required=False, allow_null=True, default=None)

    def get_fields(self):
        fields = super().get_fields()
        fields["from"] = fields.pop("from_")
        return fields

    def validate(self, attrs):
        start, end = attrs.get("from"), attrs.get("to")
        if start and end and start > end:
            raise serializers.ValidationError({"from": "A data inicial é posterior à final."})
        return attrs
