"""Consultas de seleção de Consultas compartilhadas (ex.: o Início)."""

from .models import Appointment, AppointmentStatus


def next_and_today(care_recipient, day):
    """A próxima consulta agendada a partir de [day] (inclusive, como a aba
    "Próximas") e as consultas de [day] em qualquer situação. Duas consultas."""
    base = Appointment.objects.filter(care_recipient=care_recipient)
    upcoming = (
        base.filter(date__gte=day, status=AppointmentStatus.AGENDADA)
        .order_by("date", "time", "id")
        .first()
    )
    today = list(base.filter(date=day))  # ordem padrão: horário, sem horário por último
    return upcoming, today
