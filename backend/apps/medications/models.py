from django.conf import settings
from django.db import models

from apps.care.models import CareRecipient


class MedicationFrequency(models.TextChoices):
    """As mesmas opções do formulário do app ("Frequência")."""

    DIARIAMENTE = "diariamente", "Diariamente"
    DUAS_VEZES = "2x_dia", "2x ao dia"
    TRES_VEZES = "3x_dia", "3x ao dia"
    SEMANALMENTE = "semanalmente", "Semanalmente"
    QUANDO_NECESSARIO = "quando_necessario", "Quando necessário"


class Weekday(models.IntegerChoices):
    """Dia da semana ISO (1 = segunda ... 7 = domingo), como o `weekday` do Dart."""

    SEGUNDA = 1, "Segunda-feira"
    TERCA = 2, "Terça-feira"
    QUARTA = 3, "Quarta-feira"
    QUINTA = 4, "Quinta-feira"
    SEXTA = 5, "Sexta-feira"
    SABADO = 6, "Sábado"
    DOMINGO = 7, "Domingo"


class Medication(models.Model):
    """Medicamento de uma pessoa cuidada.

    `frequency` descreve a recorrência (apresentação e regras de horário); os
    horários concretos estão sempre em `MedicationSchedule` (zero, um ou
    vários) e nunca são deduzidos da frequência:
    - diariamente, 2x e 3x ao dia: horários sem dia da semana (todo dia);
      a quantidade não é imposta (2x ao dia pode ter só um horário ainda);
    - semanalmente: cada horário tem dia da semana (ex.: segunda às 08:00);
    - quando necessário: horários opcionais; sem horário, a tomada é
      registrada como dose sem horário.

    As doses tomadas ficam em `MedicationIntake`. Remover pelo app desativa
    (`is_active=False`) em vez de apagar, para não perder o histórico.
    """

    care_recipient = models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name="medications",
        db_index=False,  # coberto por `medication_recipient_active`
    )
    name = models.CharField("nome", max_length=150)
    dosage = models.CharField("dosagem", max_length=50)
    frequency = models.CharField("frequência", max_length=20, choices=MedicationFrequency.choices)
    is_active = models.BooleanField("ativo", default=True)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="cadastrado por",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "medicamento"
        verbose_name_plural = "medicamentos"
        ordering = ["created_at", "id"]
        indexes = [
            models.Index(
                fields=["care_recipient", "is_active"], name="medication_recipient_active"
            ),
        ]

    def __str__(self):
        return f"{self.name} {self.dosage}"

    @property
    def is_weekly(self):
        return self.frequency == MedicationFrequency.SEMANALMENTE


class MedicationSchedule(models.Model):
    """Horário de um medicamento.

    Sem `weekday`: todo dia (ex.: Losartana às 08:00 e às 20:00). Com
    `weekday`: só naquele dia da semana, para medicamentos "Semanalmente"
    (ex.: segunda e quinta às 08:00).
    """

    medication = models.ForeignKey(
        Medication,
        verbose_name="medicamento",
        on_delete=models.CASCADE,
        related_name="schedules",
        db_index=False,  # coberto por `schedule_unique_time`
    )
    weekday = models.PositiveSmallIntegerField(
        "dia da semana", choices=Weekday.choices, null=True, blank=True
    )
    time = models.TimeField("horário")
    created_at = models.DateTimeField("criado em", auto_now_add=True)

    class Meta:
        verbose_name = "horário"
        verbose_name_plural = "horários"
        ordering = [models.F("weekday").asc(nulls_first=True), "time"]
        constraints = [
            # Um horário não se repete no mesmo medicamento (no mesmo dia da
            # semana, para os semanais). O índice também atende "horários do
            # medicamento".
            models.UniqueConstraint(
                fields=["medication", "weekday", "time"],
                name="schedule_unique_time",
                nulls_distinct=False,
            ),
            models.CheckConstraint(
                condition=models.Q(weekday__isnull=True) | models.Q(weekday__gte=1, weekday__lte=7),
                name="schedule_weekday_range",
            ),
        ]

    def __str__(self):
        time = self.time.strftime("%H:%M")
        return f"{self.get_weekday_display()} {time}" if self.weekday else time

    def applies_to(self, day):
        """Se este horário tem dose em [day]."""
        return self.weekday is None or self.weekday == day.isoweekday()


class MedicationIntake(models.Model):
    """Uma dose tomada: medicamento + dia + horário previsto.

    - `date` é o dia da dose no fuso da pessoa cuidada.
    - `scheduled_time` guarda uma cópia do horário previsto. Assim, mudar ou
      remover os horários do medicamento não altera o histórico: a dose das
      08:00 continua "das 08:00" mesmo que o horário passe a ser 09:00.
      `None` = dose sem horário (medicamento sem horários, ex. "Quando
      necessário"), no máximo uma por dia, como o "tomado" do app.
    - `schedule` aponta para o horário de origem enquanto ele existir.
    - Desfazer "tomado" apaga o registro: a ausência de registro é "pendente".
    """

    medication = models.ForeignKey(
        Medication,
        verbose_name="medicamento",
        # Medicamentos não são apagados pela API; no admin, PROTECT impede
        # apagar um medicamento com histórico de tomadas.
        on_delete=models.PROTECT,
        related_name="intakes",
        db_index=False,  # coberto por `intake_unique_dose`
    )
    schedule = models.ForeignKey(
        MedicationSchedule,
        verbose_name="horário de origem",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="intakes",
    )
    date = models.DateField("dia da dose")
    scheduled_time = models.TimeField("horário previsto", null=True, blank=True)
    taken_at = models.DateTimeField("tomada registrada em")
    recorded_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="registrada por",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "tomada"
        verbose_name_plural = "tomadas"
        ordering = ["-date", models.F("scheduled_time").asc(nulls_first=True), "id"]
        constraints = [
            # Uma tomada por dose. `nulls_distinct=False`: também só uma
            # "dose sem horário" por dia. O índice atende medicamento+dia.
            models.UniqueConstraint(
                fields=["medication", "date", "scheduled_time"],
                name="intake_unique_dose",
                nulls_distinct=False,
            ),
        ]

    def __str__(self):
        time = self.scheduled_time.strftime("%H:%M") if self.scheduled_time else "sem horário"
        return f"{self.medication} — {self.date} {time}"
