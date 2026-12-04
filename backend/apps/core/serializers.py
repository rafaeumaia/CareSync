import datetime
import re

from rest_framework import serializers


class AuthorSerializer(serializers.Serializer):
    """Quem registrou (só id e nome)."""

    id = serializers.UUIDField(read_only=True)
    full_name = serializers.CharField(read_only=True)


class HhMmTimeField(serializers.TimeField):
    """Horário no formato do app: responde `HH:mm`; aceita `HH:mm` e `HH:mm:ss`.

    Estrito: sempre dois dígitos (o `strptime` aceitaria "8:5" como 08:05).
    """

    _pattern = re.compile(r"^\d{2}:\d{2}(:\d{2})?$")

    def __init__(self, **kwargs):
        kwargs.setdefault("format", "%H:%M")
        kwargs.setdefault("input_formats", ["%H:%M", "%H:%M:%S"])
        super().__init__(**kwargs)

    def to_internal_value(self, value):
        if isinstance(value, str) and not self._pattern.match(value):
            self.fail("invalid", format="HH:mm")
        return super().to_internal_value(value)


class LocalDayField(serializers.DateField):
    """Dia local de filtros e períodos (`AAAA-MM-DD`).

    Limite técnico, não de domínio: o dia vira um intervalo de instantes no
    fuso da pessoa (00:00 até 00:00 do dia seguinte), e nos extremos do
    calendário (01/01/0001 e 31/12/9999) essa conta sai do intervalo de
    datas do Python (erro 500). Fora de 02/01/0001 a 30/12/9999 → 400.
    """

    MIN = datetime.date.min + datetime.timedelta(days=1)
    MAX = datetime.date.max - datetime.timedelta(days=1)

    def to_internal_value(self, value):
        day = super().to_internal_value(value)
        if not self.MIN <= day <= self.MAX:
            raise serializers.ValidationError("Data fora do intervalo suportado.")
        return day


class DateRangeFilterSerializer(serializers.Serializer):
    """Filtro de período da query string: `?from=AAAA-MM-DD&to=AAAA-MM-DD`.

    As duas datas são inclusivas; `from` posterior a `to` é erro 400.
    """

    # `from` é palavra reservada em Python; o campo é renomeado em `get_fields`.
    from_ = LocalDayField(required=False, help_text="Data inicial (AAAA-MM-DD), inclusiva.")
    to = LocalDayField(required=False, help_text="Data final (AAAA-MM-DD), inclusiva.")

    def get_fields(self):
        fields = super().get_fields()
        fields["from"] = fields.pop("from_")
        return fields

    def validate(self, attrs):
        start, end = attrs.get("from"), attrs.get("to")
        if start and end and start > end:
            raise serializers.ValidationError({"from": "A data inicial é posterior à final."})
        return attrs


def filter_date_range(queryset, params, field="date"):
    """Aplica `from`/`to` já validados por [DateRangeFilterSerializer]."""
    if "from" in params:
        queryset = queryset.filter(**{f"{field}__gte": params["from"]})
    if "to" in params:
        queryset = queryset.filter(**{f"{field}__lte": params["to"]})
    return queryset


def filter_local_day_range(queryset, params, field, tz):
    """Como [filter_date_range], para um campo de data e hora: os dias de
    `date`/`from`/`to` são dias no fuso [tz] (o da pessoa cuidada), de
    00:00 até antes de 00:00 do dia seguinte."""

    def start_of(day):
        return datetime.datetime.combine(day, datetime.time.min, tzinfo=tz)

    one_day = datetime.timedelta(days=1)
    if "date" in params:
        queryset = queryset.filter(
            **{
                f"{field}__gte": start_of(params["date"]),
                f"{field}__lt": start_of(params["date"] + one_day),
            }
        )
    if "from" in params:
        queryset = queryset.filter(**{f"{field}__gte": start_of(params["from"])})
    if "to" in params:
        queryset = queryset.filter(**{f"{field}__lt": start_of(params["to"] + one_day)})
    return queryset
