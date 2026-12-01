from django.db import transaction
from django.db.models import Max
from drf_spectacular.utils import OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import APIException, PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from .models import CareRecipient, CareRelationship, EmergencyContact
from .permissions import CanManageCareRecipient, IsCareRecipientMember, get_membership
from .serializers import (
    CareRecipientCreateSerializer,
    CareRecipientSerializer,
    CareRelationshipSerializer,
    CareRelationshipUpdateSerializer,
    EmergencyContactSerializer,
)
from .services import (
    LastManagerError,
    archive_care_recipient,
    create_care_recipient,
    remove_relationship,
    update_relationship,
)


class Conflict(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_detail = "A operação conflita com o estado atual do recurso."
    default_code = "conflict"


ARCHIVED_MESSAGE = "Pessoa cuidada arquivada não pode ser alterada."


class CareRecipientScopedMixin:
    """Views aninhadas em `/care-recipients/{care_recipient_pk}/...`."""

    care_recipient_url_kwarg = "care_recipient_pk"

    @property
    def membership(self):
        return get_membership(self.request, self)

    @property
    def care_recipient(self):
        return self.membership.care_recipient

    def ensure_not_archived(self):
        if self.care_recipient.is_archived:
            raise Conflict(ARCHIVED_MESSAGE)


@extend_schema_view(
    list=extend_schema(
        parameters=[
            OpenApiParameter(
                "archived",
                bool,
                description="`true` lista só as arquivadas; padrão: só as ativas.",
            )
        ]
    ),
    create=extend_schema(request=CareRecipientCreateSerializer, responses=CareRecipientSerializer),
)
class CareRecipientViewSet(
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.RetrieveModelMixin,
    mixins.UpdateModelMixin,
    viewsets.GenericViewSet,
):
    """Pessoas cuidadas da conta autenticada.

    Não há exclusão física: remover pelo app é arquivar (`/archive/`).
    """

    serializer_class = CareRecipientSerializer
    care_recipient_url_kwarg = "pk"
    http_method_names = ["get", "post", "patch", "head", "options"]

    def get_permissions(self):
        if self.action in ("partial_update", "update", "archive"):
            return [IsAuthenticated(), CanManageCareRecipient()]
        if self.action == "retrieve":
            return [IsAuthenticated(), IsCareRecipientMember()]
        return [IsAuthenticated()]

    def get_serializer_class(self):
        if self.action == "create":
            return CareRecipientCreateSerializer
        return CareRecipientSerializer

    def get_queryset(self):
        # Sempre a partir dos vínculos da conta.
        queryset = CareRecipient.objects.for_user(self.request.user)
        if self.action == "list":
            archived = self.request.query_params.get("archived", "").lower()
            queryset = queryset.archived() if archived == "true" else queryset.active()
        return queryset

    def get_object(self):
        # O vínculo já foi verificado pela permissão (404 sem vínculo).
        obj = get_membership(self.request, self).care_recipient
        self.check_object_permissions(self.request, obj)
        return obj

    def get_serializer_context(self):
        context = super().get_serializer_context()
        context["memberships"] = {
            rel.care_recipient_id: rel
            for rel in CareRelationship.objects.filter(user=self.request.user)
        }
        return context

    def perform_create(self, serializer):
        data = dict(serializer.validated_data)
        role = data.pop("role", None)
        serializer.instance = create_care_recipient(user=self.request.user, role=role, **data)

    def create(self, request, *args, **kwargs):
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        self.perform_create(serializer)
        output = CareRecipientSerializer(serializer.instance, context=self.get_serializer_context())
        return Response(output.data, status=status.HTTP_201_CREATED)

    def perform_update(self, serializer):
        if serializer.instance.is_archived:
            raise Conflict(ARCHIVED_MESSAGE)
        serializer.save()

    @extend_schema(request=None, responses=CareRecipientSerializer)
    @action(detail=True, methods=["post"])
    def archive(self, request, pk=None):
        """Arquiva a pessoa (some da lista padrão; os dados são mantidos)."""
        recipient = archive_care_recipient(self.get_object())
        return Response(self.get_serializer(recipient).data)


class EmergencyContactViewSet(
    CareRecipientScopedMixin,
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.UpdateModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    """Contatos de emergência: qualquer membro vê; só quem gerencia altera."""

    serializer_class = EmergencyContactSerializer
    http_method_names = ["get", "post", "patch", "delete", "head", "options"]

    def get_permissions(self):
        if self.request.method in ("GET", "HEAD", "OPTIONS"):
            return [IsAuthenticated(), IsCareRecipientMember()]
        return [IsAuthenticated(), CanManageCareRecipient()]

    def get_queryset(self):
        return EmergencyContact.objects.filter(care_recipient=self.care_recipient)

    @transaction.atomic
    def perform_create(self, serializer):
        self.ensure_not_archived()
        position = serializer.validated_data.get("position")
        if position is None:
            last = self.get_queryset().aggregate(last=Max("position"))["last"]
            position = 0 if last is None else last + 1
        serializer.save(care_recipient=self.care_recipient, position=position)

    def perform_update(self, serializer):
        self.ensure_not_archived()
        serializer.save()

    def perform_destroy(self, instance):
        self.ensure_not_archived()
        instance.delete()


class CareRelationshipViewSet(
    CareRecipientScopedMixin,
    mixins.ListModelMixin,
    mixins.DestroyModelMixin,
    viewsets.GenericViewSet,
):
    """Quem cuida da pessoa.

    - Listar e alterar papel/gestão: só quem gerencia.
    - Remover: quem gerencia remove qualquer vínculo; um membro comum só o
      próprio (sair). Em todos os casos, a pessoa ativa nunca fica sem gestor.

    Convites para novas contas ficam para uma etapa futura.
    """

    serializer_class = CareRelationshipSerializer

    def get_permissions(self):
        if self.action == "destroy":
            # A regra "só o próprio vínculo" de quem não gerencia fica em `destroy`.
            return [IsAuthenticated(), IsCareRecipientMember()]
        return [IsAuthenticated(), CanManageCareRecipient()]

    def get_queryset(self):
        return CareRelationship.objects.filter(care_recipient=self.care_recipient).select_related(
            "user"
        )

    @extend_schema(
        request=CareRelationshipUpdateSerializer,
        responses={200: CareRelationshipSerializer, 409: None},
    )
    def partial_update(self, request, *args, **kwargs):
        relationship = self.get_object()
        serializer = CareRelationshipUpdateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        try:
            updated = update_relationship(relationship, **serializer.validated_data)
        except LastManagerError as error:
            raise Conflict(str(error)) from error
        return Response(self.get_serializer(updated).data)

    @extend_schema(responses={204: None, 403: None, 409: None})
    def destroy(self, request, *args, **kwargs):
        relationship = self.get_object()
        if relationship.user_id != request.user.pk and not self.membership.can_manage:
            raise PermissionDenied("Você só pode remover o seu próprio vínculo.")
        try:
            remove_relationship(relationship)
        except LastManagerError as error:
            raise Conflict(str(error)) from error
        return Response(status=status.HTTP_204_NO_CONTENT)
