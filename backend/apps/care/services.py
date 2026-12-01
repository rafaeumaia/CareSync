"""Regras de negócio de pessoas cuidadas e vínculos (usadas pela API e pelo admin)."""

from django.db import transaction
from django.utils import timezone

from .models import CareRecipient, CareRelationship, CareRole

LAST_MANAGER_MESSAGE = "A pessoa cuidada precisa ter pelo menos um vínculo com permissão de gestão."


class LastManagerError(Exception):
    """Operação deixaria uma pessoa cuidada ativa sem nenhum gestor."""


def default_role_for(user):
    """Papel inicial do criador: o tipo escolhido no cadastro da conta.

    Só um valor padrão para o vínculo; o tipo da conta nunca é usado para
    autorizar nada.
    """
    return user.user_type if user.user_type in CareRole.values else CareRole.FAMILIAR


@transaction.atomic
def create_care_recipient(*, user, role=None, **fields):
    """Cria a pessoa e, na mesma transação, o vínculo do criador como gestor."""
    recipient = CareRecipient.objects.create(created_by=user, **fields)
    CareRelationship.objects.create(
        user=user,
        care_recipient=recipient,
        role=role or default_role_for(user),
        can_manage=True,
    )
    return recipient


def _lock(care_recipient_id):
    # Trava a pessoa para serializar operações concorrentes sobre os gestores
    # (dois gestores removendo um ao outro ao mesmo tempo).
    return CareRecipient.objects.select_for_update().get(pk=care_recipient_id)


def _other_managers(relationship):
    return (
        CareRelationship.objects.filter(
            care_recipient_id=relationship.care_recipient_id, can_manage=True
        )
        .exclude(pk=relationship.pk)
        .exists()
    )


def ensure_not_last_manager(relationship):
    """Erro se tirar a gestão deste vínculo deixar a pessoa ativa sem gestor."""
    if not relationship.can_manage:
        return
    recipient = CareRecipient.objects.only("archived_at").get(pk=relationship.care_recipient_id)
    if recipient.archived_at is None and not _other_managers(relationship):
        raise LastManagerError(LAST_MANAGER_MESSAGE)


def _locked(relationship):
    """Trava a pessoa e relê o vínculo, para decidir sobre o estado atual.

    Com a pessoa travada, operações concorrentes sobre os vínculos dela
    (remover, rebaixar) ficam em fila; cada uma vê o resultado da anterior.
    """
    _lock(relationship.care_recipient_id)
    return CareRelationship.objects.get(pk=relationship.pk)


@transaction.atomic
def remove_relationship(relationship):
    current = _locked(relationship)
    ensure_not_last_manager(current)
    current.delete()


@transaction.atomic
def update_relationship(relationship, *, role=None, can_manage=None):
    """Altera papel e/ou gestão, sem deixar a pessoa ativa sem gestor."""
    current = _locked(relationship)
    if can_manage is False:
        ensure_not_last_manager(current)
    if role is not None:
        current.role = role
    if can_manage is not None:
        current.can_manage = can_manage
    current.save(update_fields=["role", "can_manage", "updated_at"])
    return current


@transaction.atomic
def archive_care_recipient(care_recipient):
    recipient = _lock(care_recipient.pk)
    if recipient.archived_at is None:
        recipient.archived_at = timezone.now()
        recipient.save(update_fields=["archived_at", "updated_at"])
    return recipient
