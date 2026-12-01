"""Desenho do PDF do relatório (ReportLab), a partir de `ReportData`.

A4 retrato; cabeçalho "CareSync" e rodapé com a data de geração e "Página x
de y" em todas as páginas; tabelas que continuam na página seguinte
repetindo o cabeçalho. Textos digitados pelos usuários são escapados.
Nenhum valor é interpretado ou classificado.
"""

import io
from decimal import Decimal
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfgen import canvas
from reportlab.platypus import (
    KeepTogether,
    Paragraph,
    SimpleDocTemplate,
    Spacer,
    Table,
    TableStyle,
)

from apps.appointments.models import AppointmentStatus
from apps.health.models import INDICATOR_UNITS, IndicatorType
from apps.medications.models import MedicationFrequency
from apps.nutrition.models import MealType

from .models import ReportSection

PRIMARY = colors.HexColor("#2F80ED")
TEXT = colors.HexColor("#1F2937")
MUTED = colors.HexColor("#6B7280")
BORDER = colors.HexColor("#E5E7EB")
TINT = colors.HexColor("#EEF4FD")
EMPTY_PERIOD = "Nenhum registro no período."

MARGIN = 18 * mm
WIDTH = A4[0] - 2 * MARGIN

_base = ParagraphStyle("base", fontName="Helvetica", fontSize=9.5, leading=13, textColor=TEXT)
STYLES = {
    "title": ParagraphStyle(
        "title", parent=_base, fontName="Helvetica-Bold", fontSize=17, leading=22
    ),
    "section": ParagraphStyle(
        "section",
        parent=_base,
        fontName="Helvetica-Bold",
        fontSize=12.5,
        leading=16,
        textColor=PRIMARY,
        spaceBefore=6,
        spaceAfter=4,
    ),
    "subtitle": ParagraphStyle(
        "subtitle", parent=_base, fontName="Helvetica-Bold", fontSize=10, spaceBefore=4
    ),
    "body": _base,
    "muted": ParagraphStyle("muted", parent=_base, textColor=MUTED),
    "cell": ParagraphStyle("cell", parent=_base, fontSize=8.5, leading=11, alignment=TA_LEFT),
    "head": ParagraphStyle(
        "head", parent=_base, fontName="Helvetica-Bold", fontSize=8.5, leading=11
    ),
}

WEEKDAY_SHORT = {1: "Seg", 2: "Ter", 3: "Qua", 4: "Qui", 5: "Sex", 6: "Sáb", 7: "Dom"}


def _date(value):
    return value.strftime("%d/%m/%Y")


def _time(value):
    return value.strftime("%H:%M") if value else "—"


def _local(value, tz):
    local = value.astimezone(tz)
    return f"{_date(local)} {local.strftime('%H:%M')}"


def _number(value):
    """Até 2 casas, sem zeros à direita (como o app: "36.5", "109")."""
    text = f"{Decimal(value):.2f}".rstrip("0").rstrip(".")
    return text


def _p(text, style="cell"):
    return Paragraph(escape(str(text)) if text not in (None, "") else "—", STYLES[style])


def _table(headers, rows, widths):
    data = [[Paragraph(escape(h), STYLES["head"]) for h in headers]]
    data += [[_p(cell) for cell in row] for row in rows]
    table = Table(data, colWidths=[w * WIDTH for w in widths], repeatRows=1)
    table.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, 0), TINT),
                ("LINEBELOW", (0, 0), (-1, -1), 0.4, BORDER),
                ("VALIGN", (0, 0), (-1, -1), "TOP"),
                ("LEFTPADDING", (0, 0), (-1, -1), 5),
                ("RIGHTPADDING", (0, 0), (-1, -1), 5),
                ("TOPPADDING", (0, 0), (-1, -1), 4),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
            ]
        )
    )
    return table


def _section(title, content):
    """Título da seção junto do começo do conteúdo (não fica sozinho no pé
    da página)."""
    heading = Paragraph(escape(title), STYLES["section"])
    first, *rest = content or [_p(EMPTY_PERIOD, "muted")]
    return [KeepTogether([heading, first]), *rest, Spacer(1, 6)]


# Seções ------------------------------------------------------------------------------


def _measurement(item):
    unit = INDICATOR_UNITS[item.type]
    if item.type == IndicatorType.PRESSURE:
        return f"{_number(item.systolic)}/{_number(item.diastolic)} {unit}"
    return f"{_number(item.value)} {unit}"


def _stat(summary, attr):
    """Uma estatística do resumo; na pressão, "sistólica/diastólica"."""
    unit = INDICATOR_UNITS[summary.type]
    if summary.type == IndicatorType.PRESSURE:
        systolic = getattr(summary.systolic, attr)
        diastolic = getattr(summary.diastolic, attr)
        return f"{_number(systolic)}/{_number(diastolic)} {unit}"
    return f"{_number(getattr(summary.value, attr))} {unit}"


def _indicators(data):
    if not data.indicators:
        return []
    summary = _table(
        ["Indicador", "Última", "Data da última", "Mínima", "Máxima", "Média", "Medições"],
        [
            [
                IndicatorType(s.type).label,
                _measurement(s.latest),
                _local(s.latest.measured_at, data.timezone),
                _stat(s, "minimum"),
                _stat(s, "maximum"),
                _stat(s, "average"),
                str(s.count),
            ]
            for s in data.indicator_summaries
        ],
        [0.15, 0.14, 0.16, 0.13, 0.13, 0.19, 0.10],
    )
    details = _table(
        ["Data e hora", "Indicador", "Valor"],
        [
            [_local(i.measured_at, data.timezone), IndicatorType(i.type).label, _measurement(i)]
            for i in data.indicators
        ],
        [0.3, 0.35, 0.35],
    )
    return [
        Paragraph("Resumo do período", STYLES["subtitle"]),
        summary,
        Spacer(1, 6),
        Paragraph("Medições", STYLES["subtitle"]),
        details,
    ]


def _appointments(data):
    if not data.appointments:
        return []
    rows = [
        [
            _date(a.date),
            _time(a.time),
            a.doctor,
            a.specialty,
            AppointmentStatus(a.status).label,
        ]
        for a in data.appointments
    ]
    return [
        _table(
            ["Data", "Horário", "Médico", "Especialidade", "Situação"],
            rows,
            [0.15, 0.11, 0.3, 0.26, 0.18],
        )
    ]


def _schedules(medication):
    items = []
    for s in medication.schedules.all():
        time = s.time.strftime("%H:%M")
        items.append(f"{WEEKDAY_SHORT[s.weekday]} {time}" if s.weekday else time)
    return ", ".join(items) or "Sem horário fixo"


def _medications(data):
    if not data.medications and not data.intakes:
        return []
    content = [
        Paragraph("Medicamentos cadastrados", STYLES["subtitle"]),
        _table(
            ["Medicamento", "Dosagem", "Frequência", "Horários", "Situação"],
            [
                [
                    m.name,
                    m.dosage,
                    MedicationFrequency(m.frequency).label,
                    _schedules(m),
                    "Ativo" if m.is_active else "Desativado",
                ]
                for m in data.medications
            ],
            [0.24, 0.14, 0.18, 0.28, 0.16],
        ),
        Spacer(1, 6),
        Paragraph("Tomadas registradas no período", STYLES["subtitle"]),
    ]
    if data.intakes:
        content.append(
            _table(
                ["Data", "Horário previsto", "Medicamento", "Registrada em"],
                [
                    [
                        _date(i.date),
                        _time(i.scheduled_time) if i.scheduled_time else "Sem horário",
                        f"{i.medication.name} {i.medication.dosage}",
                        _local(i.taken_at, data.timezone),
                    ]
                    for i in data.intakes
                ],
                [0.16, 0.18, 0.38, 0.28],
            )
        )
    else:
        content.append(_p("Nenhuma tomada registrada no período.", "muted"))
    return content


def _food(data):
    if not data.food_records:
        return []
    rows = [
        [
            _date(r.date),
            _time(r.time),
            r.name,
            MealType(r.meal_type).label if r.meal_type else "—",
        ]
        for r in data.food_records
    ]
    return [_table(["Data", "Horário", "Refeição", "Tipo"], rows, [0.16, 0.12, 0.47, 0.25])]


def _hydration(data):
    if not data.hydration_days:
        return []
    return [
        _p(f"Meta diária atual: {data.water_goal_ml} ml", "muted"),
        Spacer(1, 3),
        _table(
            ["Data", "Total ingerido", "Meta diária"],
            [
                [_date(day), f"{total} ml", f"{data.water_goal_ml} ml"]
                for day, total in data.hydration_days
            ],
            [0.3, 0.35, 0.35],
        ),
    ]


SECTIONS = {
    ReportSection.INDICADORES: _indicators,
    ReportSection.CONSULTAS: _appointments,
    ReportSection.MEDICAMENTOS: _medications,
    ReportSection.ALIMENTACAO: _food,
    ReportSection.HIDRATACAO: _hydration,
}


# Página ------------------------------------------------------------------------------


def _numbered_canvas(generated_label):
    class NumberedCanvas(canvas.Canvas):
        """Desenha cabeçalho e rodapé depois de saber o total de páginas."""

        def __init__(self, *args, **kwargs):
            super().__init__(*args, **kwargs)
            self._pages = []

        def showPage(self):  # noqa: N802 (API do ReportLab)
            self._pages.append(dict(self.__dict__))
            self._startPage()

        def save(self):
            total = len(self._pages)
            for state in self._pages:
                self.__dict__.update(state)
                self._decorate(total)
                super().showPage()
            super().save()

        def _decorate(self, total):
            width, height = A4
            self.setFillColor(PRIMARY)
            self.setFont("Helvetica-Bold", 13)
            self.drawString(MARGIN, height - 12 * mm, "CareSync")
            self.setFillColor(MUTED)
            self.setFont("Helvetica", 8.5)
            self.drawRightString(width - MARGIN, height - 12 * mm, "Relatório de cuidados")
            self.setStrokeColor(BORDER)
            self.setLineWidth(0.6)
            self.line(MARGIN, height - 14.5 * mm, width - MARGIN, height - 14.5 * mm)
            self.line(MARGIN, 13 * mm, width - MARGIN, 13 * mm)
            self.drawString(MARGIN, 9 * mm, generated_label)
            self.drawRightString(width - MARGIN, 9 * mm, f"Página {self._pageNumber} de {total}")

    return NumberedCanvas


def render_pdf(data):
    """Bytes do PDF de [data]."""
    buffer = io.BytesIO()
    generated = _local(data.generated_at, data.timezone).replace(" ", " às ")
    doc = SimpleDocTemplate(
        buffer,
        pagesize=A4,
        leftMargin=MARGIN,
        rightMargin=MARGIN,
        topMargin=22 * mm,
        bottomMargin=20 * mm,
        title=f"Relatório de cuidados — {data.recipient_name}",
        author="CareSync",
        subject=f"{_date(data.period_start)} a {_date(data.period_end)}",
    )
    labels = dict(ReportSection.choices)
    identification = [
        ["Pessoa cuidada", data.recipient_name],
        ["Período", f"{_date(data.period_start)} a {_date(data.period_end)}"],
        ["Gerado em", generated],
    ]
    if data.generated_by:
        identification.append(["Gerado por", data.generated_by])
    identification.append(["Conteúdo", ", ".join(labels[s] for s in data.sections)])
    info = Table(
        [[_p(k, "head"), _p(v, "body")] for k, v in identification],
        colWidths=[0.22 * WIDTH, 0.78 * WIDTH],
    )
    info.setStyle(
        TableStyle(
            [
                ("BACKGROUND", (0, 0), (-1, -1), TINT),
                ("VALIGN", (0, 0), (-1, -1), "TOP"),
                ("LEFTPADDING", (0, 0), (-1, -1), 8),
                ("TOPPADDING", (0, 0), (-1, -1), 4),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
            ]
        )
    )

    story = [Paragraph("Relatório de cuidados", STYLES["title"]), Spacer(1, 6), info]
    story.append(Spacer(1, 4))
    story.append(
        _p(
            "Este relatório apenas reúne os registros feitos no CareSync no período; "
            "não contém interpretação, diagnóstico ou recomendação.",
            "muted",
        )
    )
    story.append(Spacer(1, 10))
    if data.is_empty:
        story.append(_p("Nenhum registro no período selecionado.", "body"))
        story.append(Spacer(1, 6))
    for section in data.sections:
        story += _section(labels[section], SECTIONS[section](data))

    doc.build(story, canvasmaker=_numbered_canvas(f"Gerado pelo CareSync em {generated}"))
    return buffer.getvalue()
