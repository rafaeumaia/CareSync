from django.conf import settings
from django.db import models

from apps.care.models import CareRecipient


class AppointmentStatus(models.TextChoices):
    AGENDADA = "agendada", "Agendada"
    REALIZADA = "realizada", "Realizada"
    CANCELADA = "cancelada", "Cancelada"


class Appointment(models.Model):
    """Consulta médica de uma pessoa cuidada.

    Os campos seguem o formulário "Nova Consulta" do app: só a data é
    obrigatória; horário, médico, especialidade, local e observações podem
    ficar vazios, como no protótipo.
    """

    care_recipient = models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name="appointments",
    )
    doctor = models.CharField("médico", max_length=150, blank=True)
    specialty = models.CharField("especialidade", max_length=100, blank=True)
    date = models.DateField("data")
    time = models.TimeField("horário", null=True, blank=True)
    location = models.CharField("local", max_length=255, blank=True)
    notes = models.TextField("observações", blank=True)
    status = models.CharField(
        "situação",
        max_length=20,
        choices=AppointmentStatus.choices,
        default=AppointmentStatus.AGENDADA,
    )
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="cadastrada por",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )
    created_at = models.DateTimeField("criada em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizada em", auto_now=True)

    class Meta:
        verbose_name = "consulta"
        verbose_name_plural = "consultas"
        ordering = ["date", models.F("time").asc(nulls_last=True), "id"]
        indexes = [
            models.Index(fields=["care_recipient", "date"], name="appointment_recipient_date"),
        ]

    def __str__(self):
        return f"{self.date} {self.doctor or self.specialty}".strip()
