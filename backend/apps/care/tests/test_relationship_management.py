import threading

import pytest
from django.db import connection
from django.urls import reverse

from apps.care.models import CareRelationship, CareRole
from apps.care.services import (
    LastManagerError,
    create_care_recipient,
    remove_relationship,
    update_relationship,
)

from .conftest import client_for, make_user


def relationship_url(recipient, rel):
    return reverse("care-relationship-detail", args=[recipient.pk, rel.pk])


def rel_of(user, recipient):
    return CareRelationship.objects.get(user=user, care_recipient=recipient)


@pytest.fixture
def second_manager(maria):
    """Conta D, também gestora de Maria."""
    user = make_user("dora@example.com")
    CareRelationship.objects.create(
        user=user, care_recipient=maria, role=CareRole.RESPONSAVEL, can_manage=True
    )
    return user


# PATCH: papel e gestão --------------------------------------------------------


@pytest.mark.django_db
def test_gestor_promove_membro_comum(client_a, maria, member, client_member):
    rel = rel_of(member, maria)
    response = client_a.patch(relationship_url(maria, rel), {"can_manage": True})

    assert response.status_code == 200
    assert response.json()["can_manage"] is True
    rel.refresh_from_db()
    assert rel.can_manage is True
    # O promovido passa a poder editar o perfil.
    detail = reverse("care-recipient-detail", args=[maria.pk])
    assert client_member.patch(detail, {"address": "Rua Nova, 1"}).status_code == 200


@pytest.mark.django_db
def test_gestor_rebaixa_outro_gestor_quando_existe_outro(client_a, maria, second_manager):
    rel = rel_of(second_manager, maria)
    response = client_a.patch(relationship_url(maria, rel), {"can_manage": False})

    assert response.status_code == 200
    rel.refresh_from_db()
    assert rel.can_manage is False


@pytest.mark.django_db
def test_gestor_pode_se_rebaixar_se_houver_outro(client_a, user_a, maria, second_manager):
    rel = rel_of(user_a, maria)
    assert client_a.patch(relationship_url(maria, rel), {"can_manage": False}).status_code == 200


@pytest.mark.django_db
def test_bloqueia_rebaixamento_do_ultimo_gestor(client_a, user_a, maria, member):
    rel = rel_of(user_a, maria)
    response = client_a.patch(relationship_url(maria, rel), {"can_manage": False})

    assert response.status_code == 409
    rel.refresh_from_db()
    assert rel.can_manage is True


@pytest.mark.django_db
def test_rebaixamento_bloqueado_nao_altera_o_papel(client_a, user_a, maria):
    rel = rel_of(user_a, maria)
    response = client_a.patch(
        relationship_url(maria, rel), {"can_manage": False, "role": "profissional"}
    )
    assert response.status_code == 409
    rel.refresh_from_db()
    assert rel.role == "familiar"


@pytest.mark.django_db
def test_alterar_role(client_a, maria, member):
    rel = rel_of(member, maria)
    response = client_a.patch(relationship_url(maria, rel), {"role": "familiar"})

    assert response.status_code == 200
    assert response.json()["role"] == "familiar"
    rel.refresh_from_db()
    assert rel.role == "familiar"
    assert rel.can_manage is False


@pytest.mark.django_db
def test_patch_valida_payload(client_a, maria, member):
    rel = rel_of(member, maria)
    assert client_a.patch(relationship_url(maria, rel), {}).status_code == 400
    assert client_a.patch(relationship_url(maria, rel), {"role": "admin"}).status_code == 400


@pytest.mark.django_db
def test_patch_ignora_troca_de_conta_ou_pessoa(client_a, user_b, maria, jose, member):
    rel = rel_of(member, maria)
    client_a.patch(
        relationship_url(maria, rel),
        {"role": "familiar", "user": str(user_b.pk), "care_recipient": str(jose.pk)},
    )
    rel.refresh_from_db()
    assert rel.user == member
    assert rel.care_recipient == maria


@pytest.mark.django_db
def test_membro_comum_nao_altera_outro_vinculo(client_member, user_a, maria):
    rel = rel_of(user_a, maria)
    response = client_member.patch(relationship_url(maria, rel), {"can_manage": False})
    assert response.status_code == 403
    rel.refresh_from_db()
    assert rel.can_manage is True


@pytest.mark.django_db
def test_membro_comum_nao_se_promove(client_member, member, maria):
    rel = rel_of(member, maria)
    response = client_member.patch(relationship_url(maria, rel), {"can_manage": True})
    assert response.status_code == 403
    rel.refresh_from_db()
    assert rel.can_manage is False


@pytest.mark.django_db
def test_patch_sem_vinculo_404(client_b, user_a, maria):
    rel = rel_of(user_a, maria)
    assert client_b.patch(relationship_url(maria, rel), {"role": "familiar"}).status_code == 404


@pytest.mark.django_db
def test_patch_de_vinculo_de_outra_pessoa_404(client_a, user_b, maria, jose):
    # A gerencia Maria; o vínculo de B com José não é alcançável pela URL de Maria.
    rel = rel_of(user_b, jose)
    response = client_a.patch(relationship_url(maria, rel), {"can_manage": False})
    assert response.status_code == 404
    rel.refresh_from_db()
    assert rel.can_manage is True


@pytest.mark.django_db
def test_pessoa_arquivada_pode_ficar_sem_gestor(client_a, user_a, maria):
    # A regra do último gestor vale para pessoas ativas.
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))
    rel = rel_of(user_a, maria)
    assert client_a.patch(relationship_url(maria, rel), {"can_manage": False}).status_code == 200


# DELETE: sair do próprio vínculo -----------------------------------------------


@pytest.mark.django_db
def test_membro_comum_sai_do_proprio_vinculo(client_member, member, maria):
    rel = rel_of(member, maria)
    response = client_member.delete(relationship_url(maria, rel))

    assert response.status_code == 204
    assert not CareRelationship.objects.filter(pk=rel.pk).exists()
    # Depois de sair, a pessoa deixa de existir para ele.
    assert client_member.get(reverse("care-recipient-detail", args=[maria.pk])).status_code == 404
    assert client_member.get(reverse("care-recipient-list")).json() == []


@pytest.mark.django_db
def test_gestor_sai_quando_ha_outro_gestor(client_a, user_a, maria, second_manager):
    assert client_a.delete(relationship_url(maria, rel_of(user_a, maria))).status_code == 204


@pytest.mark.django_db
def test_bloqueia_saida_do_ultimo_gestor(client_a, user_a, maria, member):
    rel = rel_of(user_a, maria)
    response = client_a.delete(relationship_url(maria, rel))

    assert response.status_code == 409
    assert CareRelationship.objects.filter(pk=rel.pk).exists()


@pytest.mark.django_db
def test_membro_nao_exclui_vinculo_de_outra_conta(client_member, user_a, maria, second_manager):
    for owner in (user_a, second_manager):
        rel = rel_of(owner, maria)
        assert client_member.delete(relationship_url(maria, rel)).status_code == 403
        assert CareRelationship.objects.filter(pk=rel.pk).exists()


@pytest.mark.django_db
def test_membro_de_outra_pessoa_nao_exclui_via_url_alheia(user_b, maria, jose, member):
    # Carla é membro comum de Maria; tenta sair do vínculo de B com José.
    rel = rel_of(user_b, jose)
    response = client_for(member).delete(relationship_url(maria, rel))
    assert response.status_code == 404
    response = client_for(member).delete(relationship_url(jose, rel))
    assert response.status_code == 404
    assert CareRelationship.objects.filter(pk=rel.pk).exists()


@pytest.mark.django_db
def test_delete_sem_vinculo_404(client_b, member, maria):
    rel = rel_of(member, maria)
    assert client_b.delete(relationship_url(maria, rel)).status_code == 404
    assert CareRelationship.objects.filter(pk=rel.pk).exists()


# Serviço: decide sobre o estado atual, não sobre uma cópia antiga ----------------


@pytest.mark.django_db
def test_servico_usa_estado_atual_do_vinculo(user_a, maria, second_manager):
    stale_a = rel_of(user_a, maria)  # cópia lida antes da mudança
    update_relationship(rel_of(second_manager, maria), can_manage=False)

    # A cópia antiga de A ainda diz can_manage=True, e A agora é o único gestor.
    with pytest.raises(LastManagerError):
        remove_relationship(stale_a)


# Concorrência ------------------------------------------------------------------


def _race(operations):
    """Roda as operações ao mesmo tempo, cada uma na sua conexão/transação."""
    barrier = threading.Barrier(len(operations))
    results = [None] * len(operations)

    def worker(index, operation):
        try:
            barrier.wait()
            operation()
            results[index] = "ok"
        except LastManagerError:
            results[index] = "bloqueado"
        finally:
            connection.close()

    threads = [threading.Thread(target=worker, args=(i, op)) for i, op in enumerate(operations)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=30)
    return results


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("rodada", range(5))
def test_dois_gestores_removendo_um_ao_outro_ao_mesmo_tempo(rodada):
    ana = make_user(f"ana{rodada}@example.com")
    dora = make_user(f"dora{rodada}@example.com")
    maria = create_care_recipient(user=ana, full_name="Maria", birth_date="1945-03-15")
    CareRelationship.objects.create(
        user=dora, care_recipient=maria, role=CareRole.RESPONSAVEL, can_manage=True
    )
    rel_ana, rel_dora = rel_of(ana, maria), rel_of(dora, maria)

    results = _race([lambda: remove_relationship(rel_ana), lambda: remove_relationship(rel_dora)])

    assert sorted(results) == ["bloqueado", "ok"]
    assert CareRelationship.objects.filter(care_recipient=maria, can_manage=True).count() == 1


@pytest.mark.django_db(transaction=True)
@pytest.mark.parametrize("rodada", range(5))
def test_rebaixar_e_remover_ao_mesmo_tempo(rodada):
    ana = make_user(f"ana{rodada}@example.com")
    dora = make_user(f"dora{rodada}@example.com")
    maria = create_care_recipient(user=ana, full_name="Maria", birth_date="1945-03-15")
    CareRelationship.objects.create(
        user=dora, care_recipient=maria, role=CareRole.RESPONSAVEL, can_manage=True
    )
    rel_ana, rel_dora = rel_of(ana, maria), rel_of(dora, maria)

    results = _race(
        [
            lambda: update_relationship(rel_ana, can_manage=False),
            lambda: remove_relationship(rel_dora),
        ]
    )

    assert sorted(results) == ["bloqueado", "ok"]
    assert CareRelationship.objects.filter(care_recipient=maria, can_manage=True).count() == 1
