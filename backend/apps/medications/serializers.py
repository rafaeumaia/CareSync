from rest_framework import serializers

from apps.core.serializers import (
    AuthorSerializer,
    DateRangeFilterSerializer,
    HhMmTimeField,
    LocalDayField,
)

from .models import (
    Medication,
    MedicationFrequency,
    MedicationIntake,
    MedicationSchedule,
    Weekday,
)

WEEKDAY_REQUIRED = (
    "Medicamento semanal: informe o dia da semana do horário (1 = segunda ... 7 = domingo)."
)
WEEKDAY_NOT_ALLOWED = "Só medicamentos semanais têm dia da semana no horário."


def schedule_weekday_error(frequency, weekday):
    """Erro se o dia da semana não combina com a frequência, ou `None`.

    Semanal exige dia da semana; as demais frequências não usam (todo dia).
    """
    weekly = frequency == MedicationFrequency.SEMANALMENTE
    if weekly and weekday is None:
        return WEEKDAY_REQUIRED
    if not weekly and weekday is not None:
        return WEEKDAY_NOT_ALLOWED
    return None


class MedicationScheduleSerializer(serializers.ModelSerializer):
    time = HhMmTimeField()
    weekday = serializers.ChoiceField(
        choices=Weekday.choices,
        required=False,
        allow_null=True,
        help_text="Só para medicamentos semanais: 1 = segunda ... 7 = domingo. Nos demais, null.",
    )

    class Meta:
        model = MedicationSchedule
        fields = ["id", "weekday", "time", "created_at"]
        read_only_fields = ["id", "created_at"]


def _strip_required(value, message):
    value = value.strip()
    if not value:
        raise serializers.ValidationError(message)
    return value


class MedicationSerializer(serializers.ModelSerializer):
    """Medicamento com os horários (ordenados).

    Os horários são só leitura aqui; mudam por `.../schedules/`. Na criação,
    `schedules` aceita a lista inicial de horários (ver
    [MedicationCreateSerializer]).
    """

    schedules = MedicationScheduleSerializer(many=True, read_only=True)
    created_by = AuthorSerializer(read_only=True)

    class Meta:
        model = Medication
        fields = [
            "id",
            "name",
            "dosage",
            "frequency",
            "is_active",
            "schedules",
            "created_by",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_by", "created_at", "updated_at"]

    def validate_name(self, value):
        return _strip_required(value, "Informe o nome do medicamento.")

    def validate_dosage(self, value):
        return _strip_required(value, "Informe a dosagem.")

    def validate_frequency(self, value):
        # Mudar a frequência não pode deixar horários incompatíveis (ex.: de
        # diariamente para semanalmente com horários sem dia da semana). Os
        # horários são ajustados antes, por `.../schedules/`.
        if self.instance is not None and value != self.instance.frequency:
            for schedule in self.instance.schedules.all():
                if schedule_weekday_error(value, schedule.weekday):
                    raise serializers.ValidationError(
                        "Os horários atuais não combinam com essa frequência "
                        "(semanal usa dia da semana; as demais, não). "
                        "Ajuste os horários antes de mudar a frequência."
                    )
        return value


class MedicationCreateSerializer(MedicationSerializer):
    """Cadastro: os campos do formulário do app e os horários iniciais."""

    schedules = MedicationScheduleSerializer(
        many=True,
        required=False,
        help_text=(
            'Horários iniciais, ex.: [{"time": "08:00"}, {"time": "20:00"}]; semanal: '
            '[{"weekday": 1, "time": "08:00"}]. Pode ser vazio.'
        ),
    )

    class Meta(MedicationSerializer.Meta):
        read_only_fields = [*MedicationSerializer.Meta.read_only_fields, "is_active"]

    def validate_schedules(self, value):
        if len(value) > 24:
            raise serializers.ValidationError("No máximo 24 horários.")
        keys = [(item.get("weekday"), item["time"]) for item in value]
        if len(set(keys)) != len(keys):
            raise serializers.ValidationError("Há horários repetidos.")
        return value

    def validate(self, attrs):
        attrs = super().validate(attrs)
        frequency = attrs.get("frequency")
        for item in attrs.get("schedules", []):
            error = schedule_weekday_error(frequency, item.get("weekday"))
            if error:
                raise serializers.ValidationError({"schedules": [error]})
        return attrs


class MedicationIntakeSerializer(serializers.ModelSerializer):
    """Uma dose tomada. Tudo é definido pelo servidor, exceto a dose escolhida."""

    scheduled_time = HhMmTimeField(read_only=True, allow_null=True)
    recorded_by = AuthorSerializer(read_only=True)

    class Meta:
        model = MedicationIntake
        fields = [
            "id",
            "medication",
            "schedule",
            "date",
            "scheduled_time",
            "taken_at",
            "recorded_by",
            "created_at",
        ]
        read_only_fields = fields


class TodayDoseSerializer(serializers.Serializer):
    """Uma dose de hoje: horário previsto e, se tomada, o registro."""

    schedule = serializers.IntegerField(
        allow_null=True, help_text="Id do horário (null: sem horário)."
    )
    time = HhMmTimeField(allow_null=True)
    taken = serializers.BooleanField()
    intake = MedicationIntakeSerializer(allow_null=True, help_text="Registro da tomada, se houver.")


class TodayMedicationSerializer(serializers.Serializer):
    id = serializers.IntegerField()
    name = serializers.CharField()
    dosage = serializers.CharField()
    frequency = serializers.ChoiceField(choices=MedicationFrequency.choices)
    doses = TodayDoseSerializer(many=True)


class TodaySerializer(serializers.Serializer):
    date = serializers.DateField(help_text="Hoje, no fuso horário da pessoa cuidada.")
    medications = TodayMedicationSerializer(many=True)


class MedicationIntakeCreateSerializer(serializers.Serializer):
    """Qual dose foi tomada.

    - `schedule`: id de um horário DESTE medicamento; sem ele, é a dose sem
      horário do dia (ex.: medicamento "Quando necessário" sem horários).
    - `date`: dia da dose; padrão: hoje no fuso da pessoa. Não pode ser futuro.
    """

    schedule = serializers.IntegerField(required=False, allow_null=True)
    date = serializers.DateField(required=False)


class MedicationIntakeFilterSerializer(DateRangeFilterSerializer):
    date = LocalDayField(required=False, help_text="Um dia específico (AAAA-MM-DD).")


class MeMedicationRecipientSerializer(serializers.Serializer):
    id = serializers.UUIDField()
    full_name = serializers.CharField()
    timezone = serializers.CharField()


class MeMedicationSerializer(serializers.ModelSerializer):
    """Medicamento com a pessoa cuidada, para sincronizar lembretes locais."""

    care_recipient = MeMedicationRecipientSerializer(read_only=True)
    schedules = MedicationScheduleSerializer(many=True, read_only=True)

    class Meta:
        model = Medication
        fields = [
            "id",
            "care_recipient",
            "name",
            "dosage",
            "frequency",
            "is_active",
            "schedules",
            "created_at",
            "updated_at",
        ]
        read_only_fields = fields
