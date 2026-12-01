import datetime

from django.db import IntegrityError, transaction
from django.shortcuts import get_object_or_404
from django.utils import timezone
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (
    OpenApiExample,
    OpenApiParameter,
    OpenApiResponse,
    extend_schema,
    extend_schema_view,
)
from rest_framework import generics, mixins, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from apps.care.permissions import IsCareRecipientMember
from apps.care.views import CareRecipientScopedMixin, Conflict
from apps.core.serializers import filter_date_range

from .models import Medication, MedicationIntake, MedicationSchedule
from .serializers import (
    MedicationCreateSerializer,
    MedicationIntakeCreateSerializer,
    MedicationIntakeFilterSerializer,
    MedicationIntakeSerializer,
    MedicationScheduleSerializer,
    MedicationSerializer,
    MeMedicationSerializer,
    TodaySerializer,
    schedule_weekday_error,
)

INVALID = OpenApiResponse(description="Dados ou filtros inválidos.")
NOT_FOUND = OpenApiResponse(
    description="Pessoa cuidada sem vínculo com a conta, ou item de outra pessoa/medicamento."
)
ARCHIVED = OpenApiResponse(description="Pessoa cuidada arquivada: somente leitura.")
INACTIVE = OpenApiResponse(
    description="Pessoa cuidada arquivada, ou medicamento desativado (não aceita tomadas)."
)

ACTIVE_PARAMETER = OpenApiParameter(
    "active",
    bool,
    description="`true` (padrão): só ativos; `false`: só os desativados.",
)


class ActiveFilterSerializer(serializers.Serializer):
    active = serializers.BooleanField(required=False, default=True)


def filter_active(queryset, query_params):
    params = ActiveFilterSerializer(data=query_params)
    params.is_valid(raise_exception=True)
    return queryset.filter(is_active=params.validated_data["active"])


class MedicationScopedMixin(CareRecipientScopedMixin):
    """Views aninhadas em `.../medications/{medication_pk}/...`.

    O medicamento é buscado entre os da pessoa da URL (já autorizada); de
    outra pessoa ou inexistente → 404.
    """

    medication_url_kwarg = "medication_pk"

    @property
    def medication(self):
        if not hasattr(self, "_medication"):
            self._medication = get_object_or_404(
                Medication.objects.filter(care_recipient=self.care_recipient),
                pk=self.kwargs[self.medication_url_kwarg],
            )
        return self._medication


# Medicamentos -------------------------------------------------------------------


@extend_schema_view(
    list=extend_schema(
        summary="Listar medicamentos",
        description="Qualquer conta com vínculo. Inclui os horários, ordenados.",
        parameters=[ACTIVE_PARAMETER],
        responses={200: MedicationSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Cadastrar medicamento",
        description="Qualquer conta com vínculo. `schedules` define os horários iniciais.",
        request=MedicationCreateSerializer,
        responses={201: MedicationSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
        examples=[
            OpenApiExample(
                "Losartana duas vezes ao dia",
                request_only=True,
                value={
                    "name": "Losartana",
                    "dosage": "50mg",
                    "frequency": "2x_dia",
                    "schedules": [{"time": "08:00"}, {"time": "20:00"}],
                },
            ),
            OpenApiExample(
                "Semanal: segunda e quinta às 08h",
                request_only=True,
                value={
                    "name": "Alendronato",
                    "dosage": "70mg",
                    "frequency": "semanalmente",
                    "schedules": [{"weekday": 1, "time": "08:00"}, {"weekday": 4, "time": "08:00"}],
                },
            ),
            OpenApiExample(
                "Quando necessário, sem horário fixo",
                request_only=True,
                value={"name": "Paracetamol", "dosage": "750mg", "frequency": "quando_necessario"},
            ),
        ],
    ),
    retrieve=extend_schema(
        summary="Ver medicamento", responses={200: MedicationSerializer, 404: NOT_FOUND}
    ),
    partial_update=extend_schema(
        summary="Editar medicamento",
        description="Nome, dosagem, frequência e `is_active` (reativar). Horários: `schedules/`.",
        responses={200: MedicationSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    destroy=extend_schema(
        summary="Desativar medicamento",
        description=(
            "Não apaga: marca `is_active=false`, preservando horários e histórico de tomadas. "
            "Sai da lista padrão e dos lembretes; pode ser reativado com PATCH."
        ),
        responses={204: None, 404: NOT_FOUND, 409: ARCHIVED},
    ),
)
class MedicationViewSet(CareRecipientScopedMixin, viewsets.ModelViewSet):
    """Medicamentos de uma pessoa cuidada (operação de cuidado: qualquer vínculo)."""

    serializer_class = MedicationSerializer
    permission_classes = [IsAuthenticated, IsCareRecipientMember]
    http_method_names = ["get", "post", "patch", "delete", "head", "options"]

    def get_queryset(self):
        queryset = (
            Medication.objects.filter(care_recipient=self.care_recipient)
            .select_related("created_by")
            .prefetch_related("schedules")
        )
        if self.action == "list":
            queryset = filter_active(queryset, self.request.query_params)
        return queryset

    def get_serializer_class(self):
        if self.action == "create":
            return MedicationCreateSerializer
        return MedicationSerializer

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        self.ensure_not_archived()
        data = dict(serializer.validated_data)
        schedules = data.pop("schedules", [])
        with transaction.atomic():
            medication = Medication.objects.create(
                care_recipient=self.care_recipient, created_by=request.user, **data
            )
            MedicationSchedule.objects.bulk_create(
                [MedicationSchedule(medication=medication, **item) for item in schedules]
            )
        medication = self.get_queryset().get(pk=medication.pk)
        return Response(MedicationSerializer(medication).data, status=status.HTTP_201_CREATED)

    def perform_update(self, serializer):
        self.ensure_not_archived()
        serializer.save()

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        if instance.is_active:
            instance.is_active = False
            instance.save(update_fields=["is_active", "updated_at"])

    @extend_schema(
        summary="Doses de hoje",
        description=(
            "Para cada medicamento ativo, as doses de hoje (uma por horário que vale hoje: "
            "todos os diários e os semanais do dia da semana; uma dose sem horário para "
            "medicamentos sem horários) com `taken` e o registro da tomada. Semanal fora do "
            "dia: `doses` vazio. "
            '"Hoje" é calculado no fuso horário da pessoa cuidada. Tomadas de hoje de '
            "horários já removidos continuam aparecendo."
        ),
        responses={200: TodaySerializer, 404: NOT_FOUND},
    )
    @action(detail=False, methods=["get"])
    def today(self, request, *args, **kwargs):
        today = self.care_recipient.today()
        medications = list(
            Medication.objects.filter(care_recipient=self.care_recipient, is_active=True)
            .prefetch_related("schedules")
            .order_by("created_at", "id")
        )
        intakes = MedicationIntake.objects.filter(
            medication__in=medications, date=today
        ).select_related("recorded_by")
        by_dose = {(i.medication_id, i.scheduled_time): i for i in intakes}

        result = []
        for medication in medications:
            doses = []
            schedules = list(medication.schedules.all())
            for schedule in schedules:
                if not schedule.applies_to(today):  # semanal em outro dia
                    continue
                intake = by_dose.pop((medication.pk, schedule.time), None)
                doses.append({"schedule": schedule.pk, "time": schedule.time, "intake": intake})
            if not schedules:  # ex.: "Quando necessário" sem horário fixo
                intake = by_dose.pop((medication.pk, None), None)
                doses.append({"schedule": None, "time": None, "intake": intake})
            # Tomadas de hoje sem horário correspondente (horário removido ou
            # dose sem horário registrada): continuam visíveis.
            for (medication_id, time), intake in list(by_dose.items()):
                if medication_id == medication.pk:
                    doses.append({"schedule": intake.schedule_id, "time": time, "intake": intake})
                    del by_dose[(medication_id, time)]
            # Sem horário primeiro; depois por horário.
            doses.sort(key=lambda d: (d["time"] is not None, d["time"] or datetime.time.min))
            for dose in doses:
                dose["taken"] = dose["intake"] is not None
            result.append(
                {
                    "id": medication.pk,
                    "name": medication.name,
                    "dosage": medication.dosage,
                    "frequency": medication.frequency,
                    "doses": doses,
                }
            )
        return Response(TodaySerializer({"date": today, "medications": result}).data)


# Horários -----------------------------------------------------------------------


@extend_schema_view(
    list=extend_schema(
        summary="Listar horários do medicamento",
        responses={200: MedicationScheduleSerializer(many=True), 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Adicionar horário",
        description=(
            "Horário repetido no mesmo medicamento → 400. Semanal exige `weekday` "
            "(1 = segunda ... 7 = domingo); as demais frequências não aceitam `weekday`."
        ),
        responses={201: MedicationScheduleSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
        examples=[
            OpenApiExample("Todo dia às 20h", request_only=True, value={"time": "20:00"}),
            OpenApiExample(
                "Semanal: segunda às 08h", request_only=True, value={"weekday": 1, "time": "08:00"}
            ),
        ],
    ),
    destroy=extend_schema(
        summary="Remover horário",
        description="O histórico de tomadas desse horário é mantido (com o horário previsto).",
        responses={204: None, 404: NOT_FOUND, 409: ARCHIVED},
    ),
)
class MedicationScheduleViewSet(
    MedicationScopedMixin,
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    serializer_class = MedicationScheduleSerializer
    permission_classes = [IsAuthenticated, IsCareRecipientMember]

    def get_queryset(self):
        return MedicationSchedule.objects.filter(medication=self.medication)

    def perform_create(self, serializer):
        self.ensure_not_archived()
        weekday = serializer.validated_data.get("weekday")
        error = schedule_weekday_error(self.medication.frequency, weekday)
        if error:
            raise serializers.ValidationError({"weekday": [error]})
        duplicate = serializers.ValidationError(
            {"time": ["Este horário já existe para o medicamento."]}
        )
        same = self.get_queryset().filter(time=serializer.validated_data["time"], weekday=weekday)
        if same.exists():
            raise duplicate
        try:
            with transaction.atomic():
                serializer.save(medication=self.medication)
        except IntegrityError as error:  # cadastro simultâneo do mesmo horário
            raise duplicate from error

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        instance.delete()


# Tomadas ------------------------------------------------------------------------


@extend_schema_view(
    list=extend_schema(
        summary="Histórico de tomadas do medicamento",
        description="Mais recentes primeiro. Datas são dias da dose no fuso da pessoa.",
        parameters=[
            OpenApiParameter("date", OpenApiTypes.DATE, description="Um dia específico."),
            OpenApiParameter("from", OpenApiTypes.DATE, description="Data inicial (inclusiva)."),
            OpenApiParameter("to", OpenApiTypes.DATE, description="Data final (inclusiva)."),
        ],
        responses={200: MedicationIntakeSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Marcar dose como tomada",
        description=(
            "Idempotente: se a dose (medicamento + dia + horário previsto) já foi marcada, "
            "devolve o registro existente com 200, sem duplicar; registro novo → 201. "
            "`taken_at` e `recorded_by` são definidos pelo servidor."
        ),
        request=MedicationIntakeCreateSerializer,
        responses={
            200: MedicationIntakeSerializer,
            201: MedicationIntakeSerializer,
            400: INVALID,
            404: NOT_FOUND,
            409: INACTIVE,
        },
        examples=[
            OpenApiExample("Dose de hoje do horário 12", request_only=True, value={"schedule": 12}),
            OpenApiExample(
                "Dose de ontem (registro atrasado)",
                request_only=True,
                value={"schedule": 12, "date": "2026-11-30"},
            ),
            OpenApiExample("Dose sem horário de hoje", request_only=True, value={}),
        ],
    ),
    destroy=extend_schema(
        summary="Desfazer tomada",
        description="Apaga o registro: a dose volta a ser pendente. Repetir → 404.",
        responses={204: None, 404: NOT_FOUND, 409: ARCHIVED},
    ),
)
class MedicationIntakeViewSet(
    MedicationScopedMixin,
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    serializer_class = MedicationIntakeSerializer
    permission_classes = [IsAuthenticated, IsCareRecipientMember]

    def get_queryset(self):
        queryset = MedicationIntake.objects.filter(medication=self.medication).select_related(
            "recorded_by"
        )
        if self.action == "list":
            filters = MedicationIntakeFilterSerializer(data=self.request.query_params)
            filters.is_valid(raise_exception=True)
            params = filters.validated_data
            queryset = filter_date_range(queryset, params)
            if "date" in params:
                queryset = queryset.filter(date=params["date"])
        return queryset

    def create(self, request, *args, **kwargs):
        payload = MedicationIntakeCreateSerializer(data=request.data)
        payload.is_valid(raise_exception=True)
        self.ensure_not_archived()
        medication = self.medication
        if not medication.is_active:
            raise Conflict("Medicamento desativado não aceita novas tomadas.")

        schedule = None
        schedule_id = payload.validated_data.get("schedule")
        if schedule_id is not None:
            schedule = medication.schedules.filter(pk=schedule_id).first()
            if schedule is None:
                raise serializers.ValidationError(
                    {"schedule": ["Horário não encontrado neste medicamento."]}
                )
        today = self.care_recipient.today()
        day = payload.validated_data.get("date", today)
        if day > today:
            raise serializers.ValidationError(
                {"date": ["Não é possível marcar como tomada uma dose de um dia futuro."]}
            )
        if schedule is not None and not schedule.applies_to(day):
            raise serializers.ValidationError(
                {"schedule": ["Este horário é de outro dia da semana."]}
            )

        # A constraint `intake_unique_dose` garante uma tomada por dose; com
        # duas requisições simultâneas, get_or_create devolve a já criada.
        intake, created = MedicationIntake.objects.get_or_create(
            medication=medication,
            date=day,
            scheduled_time=schedule.time if schedule else None,
            defaults={
                "schedule": schedule,
                "taken_at": timezone.now(),
                "recorded_by": request.user,
            },
        )
        return Response(
            MedicationIntakeSerializer(intake).data,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        instance.delete()


# Conta: medicamentos de todas as pessoas ------------------------------------------


@extend_schema(
    summary="Medicamentos de todas as minhas pessoas cuidadas",
    description=(
        "Para sincronizar os lembretes locais do app: medicamentos de todas as pessoas "
        "cuidadas ativas (não arquivadas) com as quais a conta tem vínculo, com os horários. "
        "Não substitui as rotas por pessoa cuidada."
    ),
    parameters=[ACTIVE_PARAMETER],
    responses={200: MeMedicationSerializer(many=True), 400: INVALID},
)
class MeMedicationListView(generics.ListAPIView):
    serializer_class = MeMedicationSerializer
    permission_classes = [IsAuthenticated]

    def get_queryset(self):
        queryset = (
            Medication.objects.filter(
                care_recipient__relationships__user=self.request.user,
                care_recipient__archived_at__isnull=True,
            )
            .select_related("care_recipient")
            .prefetch_related("schedules")
            .order_by("care_recipient__full_name", "created_at", "id")
        )
        return filter_active(queryset, self.request.query_params)
