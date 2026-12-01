import uuid

from django.conf import settings
from django.contrib.postgres.fields import ArrayField
from django.db import models
from django.utils import timezone

from apps.care.models import CareRecipient


class ReportSection(models.TextChoices):
    """As seções do relatório, as mesmas do app (`SecaoRelatorio`)."""

    INDICADORES = "indicadores", "Indicadores de saúde"
    CONSULTAS = "consultas", "Consultas"
    MEDICAMENTOS = "medicamentos", "Medicamentos"
    ALIMENTACAO = "alimentacao", "Alimentação"
    HIDRATACAO = "hidratacao", "Hidratação"


def report_file_path(report, filename):
    # Nome imprevisível; o acesso é sempre pelo endpoint autorizado, nunca
    # por este caminho.
    return f"reports/{report.care_recipient_id}/{uuid.uuid4().hex}.pdf"


class Report(models.Model):
    """Um relatório gerado: o PDF daquele momento e os metadados mínimos.

    Os dados não são copiados para o banco: o PDF guardado é a cópia
    imutável. Alterar depois uma consulta ou um indicador não muda este
    relatório; um relatório novo mostra os dados novos. `sha256` permite
    conferir que o arquivo não mudou.
    """

    care_recipient = models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name="reports",
        db_index=False,  # coberto por `report_recipient_generated`
    )
    period_start = models.DateField("início do período")
    period_end = models.DateField("fim do período")
    sections = ArrayField(
        models.CharField(max_length=20, choices=ReportSection.choices),
        verbose_name="seções",
        size=len(ReportSection.values),
    )
    generated_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="gerado por",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )
    generated_at = models.DateTimeField("gerado em", default=timezone.now)
    file = models.FileField("arquivo", upload_to=report_file_path, max_length=255)
    file_size = models.PositiveIntegerField("tamanho (bytes)")
    sha256 = models.CharField("SHA-256 do arquivo", max_length=64)

    class Meta:
        verbose_name = "relatório"
        verbose_name_plural = "relatórios"
        ordering = ["-generated_at", "-id"]
        indexes = [
            models.Index(
                fields=["care_recipient", "-generated_at"], name="report_recipient_generated"
            ),
        ]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(period_end__gte=models.F("period_start")),
                name="report_period_valid",
            ),
        ]

    def __str__(self):
        return f"{self.care_recipient} {self.period_start} a {self.period_end}"

    @property
    def download_name(self):
        """Nome sugerido no download (só ASCII, para o Content-Disposition)."""
        return f"caresync-relatorio-{self.period_start}-a-{self.period_end}.pdf"
