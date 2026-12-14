from django.conf import settings
from django.urls import reverse
from rest_framework import serializers

from apps.core.serializers import AuthorSerializer, LocalDayField

from .models import Report, ReportSection
from .services import can_delete_report


class ReportCreateSerializer(serializers.Serializer):
    """Pedido de relatório: dias locais da pessoa cuidada, inclusivos."""

    # `from` é palavra reservada em Python; o campo é renomeado em `get_fields`.
    from_ = LocalDayField(help_text="Primeiro dia (AAAA-MM-DD), inclusivo.")
    to = LocalDayField(help_text="Último dia (AAAA-MM-DD), inclusivo.")
    sections = serializers.ListField(
        child=serializers.ChoiceField(choices=ReportSection.choices),
        required=False,
        allow_empty=False,
        help_text="Seções do relatório; padrão: todas.",
    )

    def get_fields(self):
        fields = super().get_fields()
        fields["from"] = fields.pop("from_")
        return fields

    def validate_sections(self, value):
        return [s for s in ReportSection.values if s in value]  # ordem fixa, sem repetição

    def validate(self, attrs):
        start, end = attrs["from"], attrs["to"]
        if start > end:
            raise serializers.ValidationError({"from": "A data inicial é posterior à final."})
        # Limite técnico: a geração é síncrona, dentro da requisição.
        max_days = settings.REPORT_MAX_DAYS
        if (end - start).days + 1 > max_days:
            raise serializers.ValidationError(
                {"to": f"O período pode ter no máximo {max_days} dias."}
            )
        attrs.setdefault("sections", list(ReportSection.values))
        return attrs


class ReportSerializer(serializers.ModelSerializer):
    """Um relatório do histórico. O PDF é baixado por `download_url`, que
    exige autenticação e vínculo com a pessoa cuidada."""

    generated_by = AuthorSerializer(read_only=True)
    download_url = serializers.SerializerMethodField()

    class Meta:
        model = Report
        fields = [
            "id",
            "period_start",
            "period_end",
            "sections",
            "generated_at",
            "generated_by",
            "file_size",
            "sha256",
            "download_url",
            "can_delete",
        ]
        read_only_fields = fields

    can_delete = serializers.SerializerMethodField()

    def get_can_delete(self, report) -> bool:
        """Se a conta autenticada pode excluir este relatório (quem gerencia
        a pessoa, ou quem gerou o relatório)."""
        membership = self.context.get("membership")
        return bool(membership and can_delete_report(report, membership))

    def get_download_url(self, report) -> str:
        path = reverse("report-download", args=[report.care_recipient_id, report.pk])
        request = self.context.get("request")
        return request.build_absolute_uri(path) if request else path
