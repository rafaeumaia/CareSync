import json

from django.http import FileResponse
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (
    OpenApiExample,
    OpenApiResponse,
    extend_schema,
    extend_schema_view,
)
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import IsAuthenticated
from rest_framework.renderers import BaseRenderer, JSONRenderer
from rest_framework.response import Response

from apps.care.permissions import IsCareRecipientMember
from apps.care.views import CareRecipientScopedMixin

from .models import Report
from .serializers import ReportCreateSerializer, ReportSerializer
from .services import generate_report

NOT_FOUND = OpenApiResponse(
    description="Pessoa cuidada sem vínculo com a conta, ou relatório de outra pessoa."
)


class PDFRenderer(BaseRenderer):
    """Aceita `Accept: application/pdf` no download; erros saem em JSON."""

    media_type = "application/pdf"
    format = "pdf"
    charset = None

    def render(self, data, accepted_media_type=None, renderer_context=None):
        if isinstance(data, bytes | bytearray):
            return data
        return json.dumps(data).encode()


@extend_schema_view(
    list=extend_schema(
        summary="Histórico de relatórios",
        description="Relatórios já gerados da pessoa, mais recentes primeiro. Qualquer vínculo; "
        "também para pessoa arquivada.",
        responses={200: ReportSerializer(many=True), 404: NOT_FOUND},
    ),
    retrieve=extend_schema(
        summary="Ver relatório", responses={200: ReportSerializer, 404: NOT_FOUND}
    ),
    create=extend_schema(
        summary="Gerar relatório (PDF)",
        description=(
            "Gera no servidor um PDF com os registros do período e guarda no histórico. "
            "`from`/`to` são dias locais da pessoa cuidada (fuso dela), inclusivos; período de "
            "até `REPORT_MAX_DAYS` dias (padrão 366). `sections` padrão: todas. O PDF guardado "
            "não muda depois (um relatório novo mostra os dados novos). Só reúne o que foi "
            "registrado: sem interpretação, diagnóstico ou recomendação. Pessoa arquivada "
            "também pode ter relatório gerado (é só consolidação, não altera o cuidado)."
        ),
        request=ReportCreateSerializer,
        responses={
            201: ReportSerializer,
            400: OpenApiResponse(description="Período ou seções inválidos."),
            404: NOT_FOUND,
        },
        examples=[
            OpenApiExample(
                "Novembro inteiro",
                request_only=True,
                value={"from": "2026-11-01", "to": "2026-11-30"},
            ),
            OpenApiExample(
                "Só saúde",
                request_only=True,
                value={
                    "from": "2026-11-01",
                    "to": "2026-11-30",
                    "sections": ["indicadores", "consultas", "medicamentos"],
                },
            ),
        ],
    ),
)
class ReportViewSet(
    CareRecipientScopedMixin,
    mixins.ListModelMixin,
    mixins.RetrieveModelMixin,
    mixins.CreateModelMixin,
    viewsets.GenericViewSet,
):
    """Relatórios de uma pessoa cuidada. Sem edição nem exclusão: o histórico
    é imutável."""

    serializer_class = ReportSerializer
    permission_classes = [IsAuthenticated, IsCareRecipientMember]

    def get_renderers(self):
        # O download aceita `Accept: application/pdf` (as rotas são mapeadas
        # à mão, então o `renderer_classes` do `@action` não seria aplicado).
        if self.action == "download":
            return [PDFRenderer(), JSONRenderer()]
        return super().get_renderers()

    def get_queryset(self):
        # Só relatórios da pessoa da URL, cujo vínculo já foi verificado.
        return Report.objects.filter(care_recipient=self.care_recipient).select_related(
            "generated_by"
        )

    def create(self, request, *args, **kwargs):
        payload = ReportCreateSerializer(data=request.data)
        payload.is_valid(raise_exception=True)
        params = payload.validated_data
        report = generate_report(
            self.care_recipient,
            params["from"],
            params["to"],
            params["sections"],
            user=request.user,
        )
        output = ReportSerializer(report, context=self.get_serializer_context())
        return Response(output.data, status=status.HTTP_201_CREATED)

    @extend_schema(
        summary="Baixar o PDF",
        description="O arquivo guardado na geração (`Content-Type: application/pdf`, como "
        "anexo). Exige autenticação e vínculo com a pessoa; o id do relatório sozinho não "
        "dá acesso.",
        responses={(200, "application/pdf"): OpenApiTypes.BINARY, 404: NOT_FOUND},
    )
    @action(detail=True, methods=["get"])
    def download(self, request, *args, **kwargs):
        report = self.get_object()
        response = FileResponse(
            report.file.open("rb"),
            as_attachment=True,
            filename=report.download_name,
            content_type="application/pdf",
        )
        response["Cache-Control"] = "private, no-store"
        return response
