"""Seleção dos dados do relatório e geração do registro com o PDF.

Só consolida o que já foi registrado no período; nada é estimado,
interpretado ou classificado.
"""

import dataclasses
import datetime
import hashlib
import logging
import zoneinfo
from collections import OrderedDict
from decimal import ROUND_HALF_UP, Decimal

from django.core.files.base import ContentFile
from django.db import transaction
from django.utils import timezone

from apps.appointments.models import Appointment
from apps.health.models import HealthIndicator, IndicatorType
from apps.medications.models import Medication, MedicationIntake
from apps.nutrition.models import FoodRecord, HydrationRecord

from .models import Report, ReportSection

logger = logging.getLogger(__name__)


@dataclasses.dataclass(frozen=True)
class Stats:
    """Mínima, máxima e média de uma série de valores (média com 2 casas)."""

    minimum: Decimal
    maximum: Decimal
    average: Decimal

    @classmethod
    def of(cls, values):
        values = list(values)
        average = (sum(values, Decimal(0)) / len(values)).quantize(
            Decimal("0.01"), rounding=ROUND_HALF_UP
        )
        return cls(min(values), max(values), average)


@dataclasses.dataclass(frozen=True)
class IndicatorSummary:
    """Resumo de um tipo de indicador no período, só com as medições dele.

    `latest` é a medição mais recente por `measured_at`. Na pressão,
    `systolic` e `diastolic` são calculadas separadamente; nos outros tipos,
    `value`. Só estatística descritiva: nada é classificado ou interpretado.
    """

    type: str
    count: int
    latest: HealthIndicator
    value: Stats | None = None
    systolic: Stats | None = None
    diastolic: Stats | None = None


def summarize_indicators(indicators):
    """Um resumo por tipo com medições, na ordem dos tipos do app."""
    summaries = []
    for kind in IndicatorType.values:
        items = [i for i in indicators if i.type == kind]
        if not items:
            continue
        latest = max(items, key=lambda i: (i.measured_at, i.pk))
        if kind == IndicatorType.PRESSURE:
            summaries.append(
                IndicatorSummary(
                    type=kind,
                    count=len(items),
                    latest=latest,
                    systolic=Stats.of(i.systolic for i in items),
                    diastolic=Stats.of(i.diastolic for i in items),
                )
            )
        else:
            summaries.append(
                IndicatorSummary(
                    type=kind,
                    count=len(items),
                    latest=latest,
                    value=Stats.of(i.value for i in items),
                )
            )
    return summaries


@dataclasses.dataclass
class ReportData:
    """Tudo que o PDF mostra, já filtrado pela pessoa e pelo período."""

    recipient_name: str
    timezone: zoneinfo.ZoneInfo
    period_start: datetime.date
    period_end: datetime.date
    sections: list
    generated_at: datetime.datetime
    generated_by: str
    appointments: list = dataclasses.field(default_factory=list)
    medications: list = dataclasses.field(default_factory=list)
    intakes: list = dataclasses.field(default_factory=list)
    indicators: list = dataclasses.field(default_factory=list)
    indicator_summaries: list = dataclasses.field(default_factory=list)
    food_records: list = dataclasses.field(default_factory=list)
    hydration_days: list = dataclasses.field(default_factory=list)
    water_goal_ml: int = 0

    @property
    def is_empty(self):
        return not any(
            (
                self.appointments,
                self.medications,
                self.intakes,
                self.indicators,
                self.food_records,
                self.hydration_days,
            )
        )


def local_bounds(start, end, tz):
    """Instantes de 00:00 de [start] até antes de 00:00 do dia seguinte a
    [end], no fuso [tz]."""
    first = datetime.datetime.combine(start, datetime.time.min, tzinfo=tz)
    after = datetime.datetime.combine(
        end + datetime.timedelta(days=1), datetime.time.min, tzinfo=tz
    )
    return first, after


def collect(care_recipient, start, end, sections, *, generated_by, generated_at):
    """Os dados de [sections] entre [start] e [end] (dias locais da pessoa)."""
    tz = zoneinfo.ZoneInfo(care_recipient.timezone)
    first, after = local_bounds(start, end, tz)
    data = ReportData(
        recipient_name=care_recipient.full_name,
        timezone=tz,
        period_start=start,
        period_end=end,
        sections=[s for s in ReportSection.values if s in sections],
        generated_at=generated_at,
        generated_by=generated_by.full_name if generated_by else "",
        water_goal_ml=care_recipient.daily_water_goal_ml,
    )

    if ReportSection.CONSULTAS in sections:
        data.appointments = list(
            Appointment.objects.filter(
                care_recipient=care_recipient, date__gte=start, date__lte=end
            ).order_by("date", "time", "id")
        )

    if ReportSection.MEDICAMENTOS in sections:
        intakes = list(
            MedicationIntake.objects.filter(
                medication__care_recipient=care_recipient, date__gte=start, date__lte=end
            )
            .select_related("medication", "recorded_by")
            .order_by("date", "scheduled_time", "id")
        )
        with_intakes = {i.medication_id for i in intakes}
        # Medicamentos ativos e os que tiveram tomadas no período (mesmo
        # desativados depois).
        data.medications = [
            m
            for m in Medication.objects.filter(care_recipient=care_recipient)
            .prefetch_related("schedules")
            .order_by("name", "id")
            if m.is_active or m.pk in with_intakes
        ]
        data.intakes = intakes

    if ReportSection.INDICADORES in sections:
        data.indicators = list(
            HealthIndicator.objects.filter(
                care_recipient=care_recipient, measured_at__gte=first, measured_at__lt=after
            ).order_by("measured_at", "id")
        )
        data.indicator_summaries = summarize_indicators(data.indicators)

    if ReportSection.ALIMENTACAO in sections:
        data.food_records = list(
            FoodRecord.objects.filter(
                care_recipient=care_recipient, date__gte=start, date__lte=end
            ).order_by("date", "time", "id")
        )

    if ReportSection.HIDRATACAO in sections:
        totals = OrderedDict()
        for record in HydrationRecord.objects.filter(
            care_recipient=care_recipient, recorded_at__gte=first, recorded_at__lt=after
        ).order_by("recorded_at"):
            day = record.recorded_at.astimezone(tz).date()
            totals[day] = totals.get(day, 0) + record.amount_ml
        data.hydration_days = list(totals.items())

    return data


@transaction.atomic
def generate_report(care_recipient, start, end, sections, *, user):
    """Gera o PDF, guarda no storage configurado e cria o `Report`."""
    from .pdf import render_pdf  # import local: ReportLab só ao gerar

    generated_at = timezone.now()
    data = collect(
        care_recipient, start, end, sections, generated_by=user, generated_at=generated_at
    )
    content = render_pdf(data)
    report = Report(
        care_recipient=care_recipient,
        period_start=start,
        period_end=end,
        sections=data.sections,
        generated_by=user,
        generated_at=generated_at,
        file_size=len(content),
        sha256=hashlib.sha256(content).hexdigest(),
    )
    report.file.save("relatorio.pdf", ContentFile(content), save=False)
    try:
        report.save()
    except Exception:
        # Sem registro no banco, o arquivo ficaria órfão no storage.
        report.file.delete(save=False)
        raise
    return report


def can_delete_report(report, membership):
    """Quem gerencia a pessoa exclui qualquer relatório dela; os demais
    vínculos, só os que eles mesmos geraram."""
    return membership.can_manage or report.generated_by_id == membership.user_id


def _delete_stored_file(storage, name):
    try:
        storage.delete(name)
    except Exception:
        # O registro já não existe: o arquivo ficou órfão no storage. Ele
        # não é acessível (o download exige o registro) e pode ser removido
        # por uma limpeza posterior. Só o nome interno vai para o log.
        logger.warning("Relatório excluído, mas o PDF não foi removido: %s", name)


def delete_report(report):
    """Exclui o relatório: o registro e o PDF guardado. Nada além dele é
    apagado (consultas, medicamentos, indicadores e alimentação usados na
    geração continuam).

    O registro sai primeiro, numa transação; o arquivo só é apagado depois
    do commit. Se o banco falhar, o arquivo continua (o relatório segue
    íntegro). Se o storage falhar depois, sobra só um arquivo órfão, nunca um
    registro apontando para um PDF que não existe.
    """
    storage, name = report.file.storage, report.file.name
    with transaction.atomic():
        report.delete()
        transaction.on_commit(lambda: _delete_stored_file(storage, name))
