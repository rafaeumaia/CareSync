from zoneinfo import ZoneInfo

from django.utils import timezone
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (
    OpenApiParameter,
    OpenApiResponse,
    extend_schema,
    extend_schema_view,
)
from rest_framework import viewsets
from rest_framework.permissions import IsAuthenticated

from apps.care.permissions import IsCareRecipientMember
from apps.care.views import CareRecipientScopedMixin

from .models import Appointment, AppointmentStatus
from .serializers import AppointmentFilterSerializer, AppointmentSerializer

NOT_FOUND = OpenApiResponse(
    description="Pessoa cuidada sem vínculo com a conta, ou consulta de outra pessoa."
)
INVALID = OpenApiResponse(description="Dados ou filtros inválidos.")
ARCHIVED = OpenApiResponse(description="Pessoa cuidada arquivada: consultas são só leitura.")

LIST_PARAMETERS = [
    OpenApiParameter("from", OpenApiTypes.DATE, description="Data inicial (inclusiva)."),
    OpenApiParameter("to", OpenApiTypes.DATE, description="Data final (inclusiva)."),
    OpenApiParameter("status", str, enum=AppointmentStatus.values, description="Situação."),
    OpenApiParameter(
        "upcoming",
        bool,
        description=(
            "`true`: consultas de hoje em diante (aba Próximas); `false`: anteriores a hoje "
            '(aba Passadas). "Hoje" é calculado no fuso horário da pessoa cuidada.'
        ),
    ),
]


@extend_schema_view(
    list=extend_schema(
        summary="Listar consultas",
        description="Qualquer conta com vínculo. Ordenadas por data e horário.",
        parameters=LIST_PARAMETERS,
        responses={200: AppointmentSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Cadastrar consulta",
        description="Qualquer conta com vínculo.",
        responses={201: AppointmentSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    retrieve=extend_schema(
        summary="Ver consulta", responses={200: AppointmentSerializer, 404: NOT_FOUND}
    ),
    partial_update=extend_schema(
        summary="Editar consulta",
        responses={200: AppointmentSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    destroy=extend_schema(
        summary="Excluir consulta", responses={204: None, 404: NOT_FOUND, 409: ARCHIVED}
    ),
)
class AppointmentViewSet(CareRecipientScopedMixin, viewsets.ModelViewSet):
    """Consultas de uma pessoa cuidada.

    Registrar consultas é operação de cuidado: qualquer vínculo pode listar,
    ver, cadastrar, editar e excluir (`can_manage` não é exigido).
    """

    serializer_class = AppointmentSerializer
    permission_classes = [IsAuthenticated, IsCareRecipientMember]
    http_method_names = ["get", "post", "patch", "delete", "head", "options"]

    def get_queryset(self):
        # Só as consultas da pessoa da URL, cujo vínculo já foi verificado.
        queryset = Appointment.objects.filter(care_recipient=self.care_recipient).select_related(
            "created_by"
        )
        if self.action != "list":
            return queryset

        filters = AppointmentFilterSerializer(data=self.request.query_params)
        filters.is_valid(raise_exception=True)
        params = filters.validated_data
        if "from" in params:
            queryset = queryset.filter(date__gte=params["from"])
        if "to" in params:
            queryset = queryset.filter(date__lte=params["to"])
        if "status" in params:
            queryset = queryset.filter(status=params["status"])
        if params.get("upcoming") is not None:
            today = self.today()
            queryset = (
                queryset.filter(date__gte=today)
                if params["upcoming"]
                else queryset.filter(date__lt=today)
            )
        return queryset

    def today(self):
        """Hoje no fuso da pessoa cuidada (não no do servidor)."""
        return timezone.localdate(timezone=ZoneInfo(self.care_recipient.timezone))

    def perform_create(self, serializer):
        self.ensure_not_archived()
        serializer.save(care_recipient=self.care_recipient, created_by=self.request.user)

    def perform_update(self, serializer):
        self.ensure_not_archived()
        serializer.save()

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        instance.delete()
