import datetime
import zoneinfo

from django.db import IntegrityError, transaction
from django.utils import timezone
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import (
    OpenApiExample,
    OpenApiParameter,
    OpenApiResponse,
    extend_schema,
    extend_schema_view,
)
from rest_framework import status, viewsets
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.care.permissions import IsCareRecipientMember
from apps.care.views import CareRecipientScopedMixin
from apps.core.serializers import filter_date_range, filter_local_day_range

from .models import FoodRecord, HydrationRecord, MealPlanItem, MealType
from .serializers import (
    ActiveFilterSerializer,
    DayFilterSerializer,
    FoodRecordSerializer,
    HydrationRecordSerializer,
    MealPlanItemSerializer,
    NutritionTodaySerializer,
)

INVALID = OpenApiResponse(description="Dados ou filtros inválidos.")
NOT_FOUND = OpenApiResponse(
    description="Pessoa cuidada sem vínculo com a conta, ou registro de outra pessoa."
)
ARCHIVED = OpenApiResponse(description="Pessoa cuidada arquivada: somente leitura.")
MEAL_TYPES = ", ".join(f"`{value}` ({label})" for value, label in MealType.choices)

DAY_PARAMETERS = [
    OpenApiParameter("date", OpenApiTypes.DATE, description="Um dia específico."),
    OpenApiParameter("from", OpenApiTypes.DATE, description="Dia inicial (inclusivo)."),
    OpenApiParameter("to", OpenApiTypes.DATE, description="Dia final (inclusivo)."),
]


def _validated(serializer_class, query_params):
    filters = serializer_class(data=query_params)
    filters.is_valid(raise_exception=True)
    return filters.validated_data


class NutritionScopedMixin(CareRecipientScopedMixin):
    """Operações de cuidado: qualquer vínculo lê e escreve; pessoa arquivada
    é somente leitura (409)."""

    permission_classes = [IsAuthenticated, IsCareRecipientMember]
    http_method_names = ["get", "post", "patch", "delete", "head", "options"]

    def get_serializer_context(self):
        context = super().get_serializer_context()
        if "care_recipient_pk" in self.kwargs:
            context["care_recipient"] = self.care_recipient
        return context

    def perform_create(self, serializer):
        self.ensure_not_archived()
        serializer.save(care_recipient=self.care_recipient, **self.author_fields())

    def perform_update(self, serializer):
        self.ensure_not_archived()
        serializer.save()

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        instance.delete()


# Planejamento ---------------------------------------------------------------------


@extend_schema_view(
    list=extend_schema(
        summary="Listar refeições planejadas",
        description="Refeições que se repetem todo dia, na ordem (`position`, horário). "
        f"Tipos: {MEAL_TYPES}.",
        parameters=[
            OpenApiParameter(
                "active", bool, description="`true` (padrão): só ativas; `false`: desativadas."
            )
        ],
        responses={200: MealPlanItemSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Adicionar refeição planejada",
        description=f"Tipos: {MEAL_TYPES}. Sem `position`, entra no fim.",
        examples=[
            OpenApiExample(
                "Almoço",
                request_only=True,
                value={
                    "meal_type": "almoco",
                    "name": "Almoço",
                    "time": "12:00",
                    "description": "Arroz + feijão + frango + salada",
                },
            )
        ],
        responses={201: MealPlanItemSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    retrieve=extend_schema(
        summary="Ver refeição planejada", responses={200: MealPlanItemSerializer, 404: NOT_FOUND}
    ),
    partial_update=extend_schema(
        summary="Editar refeição planejada",
        description="Não altera os registros já feitos (eles guardam uma cópia). "
        "`is_active=false` tira do dia sem excluir.",
        responses={200: MealPlanItemSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    destroy=extend_schema(
        summary="Excluir refeição planejada",
        description="Os registros já feitos a partir dela continuam, com `meal_plan_item` vazio.",
        responses={204: None, 404: NOT_FOUND, 409: ARCHIVED},
    ),
)
class MealPlanItemViewSet(NutritionScopedMixin, viewsets.ModelViewSet):
    serializer_class = MealPlanItemSerializer

    def get_queryset(self):
        queryset = MealPlanItem.objects.filter(care_recipient=self.care_recipient).select_related(
            "created_by"
        )
        if self.action == "list":
            params = _validated(ActiveFilterSerializer, self.request.query_params)
            queryset = queryset.filter(is_active=params["active"])
        return queryset

    def author_fields(self):
        return {"created_by": self.request.user}

    def perform_create(self, serializer):
        if serializer.validated_data.get("position") is None:
            last = (
                MealPlanItem.objects.filter(care_recipient=self.care_recipient)
                .order_by("-position")
                .values_list("position", flat=True)
                .first()
            )
            serializer.validated_data["position"] = 0 if last is None else last + 1
        super().perform_create(serializer)


# Registros de refeição ----------------------------------------------------------------


@extend_schema_view(
    list=extend_schema(
        summary="Histórico de refeições",
        description="Mais recentes primeiro. `date`/`from`/`to` são dias no fuso da pessoa.",
        parameters=DAY_PARAMETERS,
        responses={200: FoodRecordSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Registrar refeição",
        description=(
            'Com `meal_plan_item`: confirma a refeição planejada ("Confirmar refeição"), '
            "copiando nome, tipo, horário e descrição do plano. Idempotente: se já foi "
            "confirmada naquele dia, devolve o registro existente (200). Sem "
            "`meal_plan_item`: refeição avulsa, com `name` obrigatório. `date` padrão: hoje "
            f"no fuso da pessoa; não pode ser futuro. Tipos: {MEAL_TYPES}."
        ),
        examples=[
            OpenApiExample(
                "Confirmar o almoço planejado", request_only=True, value={"meal_plan_item": 3}
            ),
            OpenApiExample(
                "Refeição avulsa",
                request_only=True,
                value={
                    "name": "Lanche da tarde",
                    "time": "16:30",
                    "description": "Banana com aveia",
                },
            ),
        ],
        responses={
            200: FoodRecordSerializer,
            201: FoodRecordSerializer,
            400: INVALID,
            404: NOT_FOUND,
            409: ARCHIVED,
        },
    ),
    retrieve=extend_schema(
        summary="Ver registro de refeição", responses={200: FoodRecordSerializer, 404: NOT_FOUND}
    ),
    partial_update=extend_schema(
        summary="Editar registro de refeição",
        description="Dia, horário, tipo, nome e descrição. O item do plano não muda.",
        responses={200: FoodRecordSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    destroy=extend_schema(
        summary="Excluir registro (desfazer confirmação)",
        responses={204: None, 404: NOT_FOUND, 409: ARCHIVED},
    ),
)
class FoodRecordViewSet(NutritionScopedMixin, viewsets.ModelViewSet):
    serializer_class = FoodRecordSerializer

    def get_queryset(self):
        queryset = FoodRecord.objects.filter(care_recipient=self.care_recipient).select_related(
            "recorded_by"
        )
        if self.action == "list":
            params = _validated(DayFilterSerializer, self.request.query_params)
            queryset = filter_date_range(queryset, params)
            if "date" in params:
                queryset = queryset.filter(date=params["date"])
        return queryset

    def author_fields(self):
        return {"recorded_by": self.request.user}

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        self.ensure_not_archived()
        data = serializer.validated_data
        data.setdefault("date", self.care_recipient.today())
        item = data.get("meal_plan_item")
        if item is not None:
            # Confirmar de novo no mesmo dia devolve o registro existente; a
            # constraint `foodrecord_unique_plan_day` cobre pedidos simultâneos.
            existing = FoodRecord.objects.filter(meal_plan_item=item, date=data["date"]).first()
            if existing is None:
                try:
                    with transaction.atomic():
                        self.perform_create(serializer)
                except IntegrityError:
                    existing = FoodRecord.objects.get(meal_plan_item=item, date=data["date"])
            if existing is not None:
                return Response(self.get_serializer(existing).data, status=status.HTTP_200_OK)
        else:
            self.perform_create(serializer)
        return Response(serializer.data, status=status.HTTP_201_CREATED)


# Hidratação -------------------------------------------------------------------------


@extend_schema_view(
    list=extend_schema(
        summary="Histórico de hidratação",
        description="Mais recentes primeiro. `date`/`from`/`to` são dias no fuso da pessoa.",
        parameters=DAY_PARAMETERS,
        responses={200: HydrationRecordSerializer(many=True), 400: INVALID, 404: NOT_FOUND},
    ),
    create=extend_schema(
        summary="Registrar água",
        description="`recorded_at` padrão: agora. O total do dia e a meta estão em `today/`.",
        examples=[OpenApiExample("Um copo (200 ml)", request_only=True, value={"amount_ml": 200})],
        responses={201: HydrationRecordSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    retrieve=extend_schema(
        summary="Ver registro de água", responses={200: HydrationRecordSerializer, 404: NOT_FOUND}
    ),
    partial_update=extend_schema(
        summary="Editar registro de água",
        responses={200: HydrationRecordSerializer, 400: INVALID, 404: NOT_FOUND, 409: ARCHIVED},
    ),
    destroy=extend_schema(
        summary="Excluir registro de água", responses={204: None, 404: NOT_FOUND, 409: ARCHIVED}
    ),
)
class HydrationRecordViewSet(NutritionScopedMixin, viewsets.ModelViewSet):
    serializer_class = HydrationRecordSerializer

    def get_queryset(self):
        queryset = HydrationRecord.objects.filter(
            care_recipient=self.care_recipient
        ).select_related("recorded_by")
        if self.action == "list":
            params = _validated(DayFilterSerializer, self.request.query_params)
            tz = zoneinfo.ZoneInfo(self.care_recipient.timezone)
            queryset = filter_local_day_range(queryset, params, "recorded_at", tz)
        return queryset

    def author_fields(self):
        return {"recorded_by": self.request.user}

    def perform_create(self, serializer):
        serializer.validated_data.setdefault("recorded_at", timezone.now())
        super().perform_create(serializer)


# Hoje ---------------------------------------------------------------------------------


class NutritionTodayView(CareRecipientScopedMixin, APIView):
    """Tudo que a tela de Alimentação mostra para hoje, numa chamada."""

    permission_classes = [IsAuthenticated, IsCareRecipientMember]

    @extend_schema(
        summary="Alimentação e hidratação de hoje",
        description=(
            '"Hoje" é o dia no fuso horário da pessoa cuidada. `meals`: as refeições '
            "planejadas ativas, cada uma com `completed` e o registro do dia. "
            "`other_food_records`: refeições de hoje fora do plano ativo. `hydration`: meta "
            "(`daily_water_goal_ml` da pessoa), total de hoje, quanto falta (nunca negativo) "
            "e o percentual (limitado a 100). Sem interpretação nutricional."
        ),
        responses={200: NutritionTodaySerializer, 404: NOT_FOUND},
    )
    def get(self, request, *args, **kwargs):
        recipient = self.care_recipient
        today = recipient.today()
        tz = zoneinfo.ZoneInfo(recipient.timezone)
        start = datetime.datetime.combine(today, datetime.time.min, tzinfo=tz)

        plan = list(MealPlanItem.objects.filter(care_recipient=recipient, is_active=True))
        records = list(
            FoodRecord.objects.filter(care_recipient=recipient, date=today).select_related(
                "recorded_by"
            )
        )
        by_item = {r.meal_plan_item_id: r for r in records if r.meal_plan_item_id}
        plan_ids = {item.pk for item in plan}
        meals = [
            {
                "plan_item": item,
                "completed": item.pk in by_item,
                "food_record": by_item.get(item.pk),
            }
            for item in plan
        ]
        others = [r for r in records if r.meal_plan_item_id not in plan_ids]

        water = list(
            HydrationRecord.objects.filter(
                care_recipient=recipient,
                recorded_at__gte=start,
                recorded_at__lt=start + datetime.timedelta(days=1),
            ).select_related("recorded_by")
        )
        goal = recipient.daily_water_goal_ml
        consumed = sum(r.amount_ml for r in water)
        hydration = {
            "goal_ml": goal,
            "consumed_ml": consumed,
            "remaining_ml": max(goal - consumed, 0),
            # Meio para cima, como o `.round()` do app (62,5% → 63%), até 100.
            "progress_percent": min((consumed * 200 + goal) // (2 * goal), 100) if goal else 0,
            "records": water,
        }
        data = {"date": today, "meals": meals, "other_food_records": others, "hydration": hydration}
        return Response(NutritionTodaySerializer(data, context={"care_recipient": recipient}).data)
