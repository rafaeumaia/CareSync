import datetime
import zoneinfo

from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (
    OpenApiExample,
    OpenApiParameter,
    OpenApiResponse,
    extend_schema,
    extend_schema_view,
)
from rest_framework import viewsets
from rest_framework.permissions import IsAuthenticated

from apps.care.permissions import IsCareRecipientMember
from apps.care.views import CareRecipientScopedMixin

from .models import HealthIndicator, IndicatorType
from .serializers import HealthIndicatorFilterSerializer, HealthIndicatorSerializer

INVALID = OpenApiResponse(description="Dados ou filtros inválidos.")
NOT_FOUND = OpenApiResponse(
    description="Pessoa cuidada sem vínculo com a conta, ou medição de outra pessoa."
)
ARCHIVED = OpenApiResponse(description="Pessoa cuidada arquivada: somente leitura.")

TYPES_DESCRIPTION = (
    "Tipos e unidades: `pressure` (mmHg; `systolic` e `diastolic`), `glucose` (mg/dL), "
    "`temperature` (°C) e `weight` (kg) — esses três com `value`. Valores maiores que zero, "
    "com até 2 casas decimais. Sem faixas de normalidade nem interpretação clínica."
)

CREATE_EXAMPLES = [
    OpenApiExample(
        "Pressão arterial",
        request_only=True,
        value={
            "type": "pressure",
            "measured_at": "2026-12-01T08:30:00-03:00",
            "systolic": 126,
            "diastolic": 80,
        },
    ),
    OpenApiExample(
        "Glicemia",
        request_only=True,
        value={"type": "glucose", "measured_at": "2026-12-01T07:00:00-03:00", "value": 109},
    ),
    OpenApiExample(
        "Temperatura",
        request_only=True,
        value={"type": "temperature", "measured_at": "2026-12-01T14:00:00-03:00", "value": 36.5},
    ),
    OpenApiExample(
        "Peso",
        request_only=True,
        value={"type": "weight", "measured_at": "2026-12-01T09:00:00-03:00", "value": 68.4},
    ),
]


@extend_schema_view(
    list=extend_schema(
        summary="Listar medições",
        description=(
            "Qualquer conta com vínculo. Mais recentes primeiro (para gráficos, inverta a "
            "ordem). `from`/`to` são dias no fuso horário da pessoa cuidada; os períodos de "
            "7/30/90 dias do app são `from = hoje − (dias − 1)` e `to = hoje`. " + TYPES_DESCRIPTION
        ),
        parameters=[
            OpenApiParameter("type", str, enum=IndicatorType.values, description="Tipo."),
            OpenApiParameter("from", OpenApiTypes.DATE, description="Dia inicial (inclusivo)."),
            OpenApiParameter("to", OpenApiTypes.DATE, description="Dia final (inclusivo)."),
        ],
        responses={200: HealthIndicatorSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Registrar medição",
        description="Qualquer conta com vínculo. " + TYPES_DESCRIPTION,
        examples=CREATE_EXAMPLES,
        responses={201: HealthIndicatorSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    retrieve=extend_schema(
        summary="Ver medição", responses={200: HealthIndicatorSerializer, 404: NOT_FOUND}
    ),
    partial_update=extend_schema(
        summary="Editar medição",
        description="Valores e data/hora. O tipo não pode ser alterado.",
        responses={200: HealthIndicatorSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    destroy=extend_schema(
        summary="Excluir medição", responses={204: None, 404: NOT_FOUND, 409: ARCHIVED}
    ),
)
class HealthIndicatorViewSet(CareRecipientScopedMixin, viewsets.ModelViewSet):
    """Medições de indicadores de saúde (operação de cuidado: qualquer vínculo)."""

    serializer_class = HealthIndicatorSerializer
    permission_classes = [IsAuthenticated, IsCareRecipientMember]
    http_method_names = ["get", "post", "patch", "delete", "head", "options"]

    def get_queryset(self):
        # Só as medições da pessoa da URL, cujo vínculo já foi verificado.
        queryset = HealthIndicator.objects.filter(
            care_recipient=self.care_recipient
        ).select_related("recorded_by")
        if self.action != "list":
            return queryset

        filters = HealthIndicatorFilterSerializer(data=self.request.query_params)
        filters.is_valid(raise_exception=True)
        params = filters.validated_data
        if "type" in params:
            queryset = queryset.filter(type=params["type"])
        # Dias no fuso da pessoa: de 00:00 de `from` até antes de 00:00 do
        # dia seguinte a `to`.
        tz = zoneinfo.ZoneInfo(self.care_recipient.timezone)
        if "from" in params:
            start = datetime.datetime.combine(params["from"], datetime.time.min, tzinfo=tz)
            queryset = queryset.filter(measured_at__gte=start)
        if "to" in params:
            end = datetime.datetime.combine(
                params["to"] + datetime.timedelta(days=1), datetime.time.min, tzinfo=tz
            )
            queryset = queryset.filter(measured_at__lt=end)
        return queryset

    def perform_create(self, serializer):
        self.ensure_not_archived()
        serializer.save(care_recipient=self.care_recipient, recorded_by=self.request.user)

    def perform_update(self, serializer):
        self.ensure_not_archived()
        serializer.save()

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        instance.delete()
