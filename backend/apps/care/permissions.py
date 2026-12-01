"""Permissões por pessoa cuidada, reutilizáveis por todas as features clínicas.

Toda view sob `/care-recipients/{id}/...` declara em `care_recipient_url_kwarg`
o nome do parâmetro da URL com o id da pessoa. O vínculo é buscado SEMPRE a
partir dos vínculos da conta autenticada (`user.care_relationships`), nunca
pelo id solto: sem vínculo, a resposta é 404, como se a pessoa não existisse.
"""

from django.core.exceptions import ValidationError
from rest_framework.exceptions import NotFound
from rest_framework.permissions import BasePermission

from .models import CareRelationship


def get_membership(request, view):
    """Vínculo da conta com a pessoa da URL (guardado na view), ou 404."""
    cached = getattr(view, "_care_membership", None)
    if cached is not None:
        return cached
    care_recipient_id = view.kwargs.get(view.care_recipient_url_kwarg)
    try:
        membership = (
            CareRelationship.objects.select_related("care_recipient")
            .filter(user=request.user, care_recipient_id=care_recipient_id)
            .first()
        )
    except ValidationError:  # id que não é UUID
        membership = None
    if membership is None:
        raise NotFound
    view._care_membership = membership
    return membership


class IsCareRecipientMember(BasePermission):
    """Exige vínculo com a pessoa cuidada da URL; sem vínculo → 404."""

    def has_permission(self, request, view):
        if not (request.user and request.user.is_authenticated):
            return False
        get_membership(request, view)
        return True


class CanManageCareRecipient(IsCareRecipientMember):
    """Exige vínculo com `can_manage`. Sem vínculo → 404; membro comum → 403."""

    message = "Somente quem gerencia esta pessoa cuidada pode fazer esta alteração."

    def has_permission(self, request, view):
        if not super().has_permission(request, view):
            return False
        return get_membership(request, view).can_manage
