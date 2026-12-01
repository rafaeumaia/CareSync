import pytest
from django.contrib.admin.sites import site
from django.test import RequestFactory
from django.urls import reverse

from apps.accounts.models import User
from apps.care.models import CareRelationship, CareRole, EmergencyContact
from apps.care.services import LastManagerError, remove_relationship

from .conftest import make_user

pytestmark = pytest.mark.django_db


def contacts(recipient):
    return reverse("emergency-contact-list", args=[recipient.pk])


def contact(recipient, contact_id):
    return reverse("emergency-contact-detail", args=[recipient.pk, contact_id])


def relationships(recipient):
    return reverse("care-relationship-list", args=[recipient.pk])


def relationship(recipient, rel):
    return reverse("care-relationship-detail", args=[recipient.pk, rel.pk])


def manager_rel(user, recipient):
    return CareRelationship.objects.get(user=user, care_recipient=recipient)


# Contatos de emergência ------------------------------------------------------


def test_criar_contato(client_a, maria):
    response = client_a.post(
        contacts(maria), {"name": "João Silva", "relationship": "Filho", "phone": "11987654321"}
    )
    assert response.status_code == 201
    body = response.json()
    assert body["name"] == "João Silva"
    assert body["position"] == 0
    assert EmergencyContact.objects.get(pk=body["id"]).care_recipient == maria


def test_contatos_ordenados_por_position(client_a, maria):
    for name in ["Primeiro", "Segundo", "Terceiro"]:
        client_a.post(contacts(maria), {"name": name, "phone": "11987654321"})
    terceiro = EmergencyContact.objects.get(name="Terceiro")
    assert terceiro.position == 2

    client_a.patch(contact(maria, terceiro.pk), {"position": 0})
    EmergencyContact.objects.filter(name="Primeiro").update(position=1)
    EmergencyContact.objects.filter(name="Segundo").update(position=2)

    names = [c["name"] for c in client_a.get(contacts(maria)).json()]
    assert names == ["Terceiro", "Primeiro", "Segundo"]


def test_editar_contato(client_a, maria):
    created = client_a.post(contacts(maria), {"name": "João", "phone": "11987654321"}).json()
    response = client_a.patch(contact(maria, created["id"]), {"phone": "21912345678"})
    assert response.status_code == 200
    assert EmergencyContact.objects.get(pk=created["id"]).phone == "21912345678"


def test_excluir_contato(client_a, maria):
    created = client_a.post(contacts(maria), {"name": "João", "phone": "11987654321"}).json()
    assert client_a.delete(contact(maria, created["id"])).status_code == 204
    assert not EmergencyContact.objects.filter(pk=created["id"]).exists()


def test_valida_telefone_do_contato(client_a, maria):
    response = client_a.post(contacts(maria), {"name": "João", "phone": "(11) 9876"})
    assert response.status_code == 400
    assert "phone" in response.json()


def test_06_sem_vinculo_nao_acessa_contatos(client_a, client_b, maria):
    created = client_a.post(contacts(maria), {"name": "João", "phone": "11987654321"}).json()

    assert client_b.get(contacts(maria)).status_code == 404
    assert client_b.post(contacts(maria), {"name": "X", "phone": "11987654321"}).status_code == 404
    assert client_b.patch(contact(maria, created["id"]), {"name": "X"}).status_code == 404
    assert client_b.delete(contact(maria, created["id"])).status_code == 404
    assert EmergencyContact.objects.get(pk=created["id"]).name == "João"


def test_contato_de_outra_pessoa_pela_url_errada(client_a, client_b, maria, jose):
    # B gerencia José, mas tenta mexer num contato de Maria usando a URL de José.
    created = client_a.post(contacts(maria), {"name": "João", "phone": "11987654321"}).json()
    assert client_b.patch(contact(jose, created["id"]), {"name": "X"}).status_code == 404
    assert client_b.delete(contact(jose, created["id"])).status_code == 404


def test_membro_comum_ve_mas_nao_altera_contatos(client_a, client_member, maria):
    created = client_a.post(contacts(maria), {"name": "João", "phone": "11987654321"}).json()

    assert client_member.get(contacts(maria)).status_code == 200
    assert (
        client_member.post(contacts(maria), {"name": "X", "phone": "11987654321"}).status_code
        == 403
    )
    assert client_member.patch(contact(maria, created["id"]), {"name": "X"}).status_code == 403
    assert client_member.delete(contact(maria, created["id"])).status_code == 403


def test_contatos_de_arquivada_sao_somente_leitura(client_a, maria):
    created = client_a.post(contacts(maria), {"name": "João", "phone": "11987654321"}).json()
    client_a.post(reverse("care-recipient-archive", args=[maria.pk]))

    assert client_a.get(contacts(maria)).status_code == 200
    assert client_a.post(contacts(maria), {"name": "X", "phone": "11987654321"}).status_code == 409
    assert client_a.delete(contact(maria, created["id"])).status_code == 409


# Vínculos ---------------------------------------------------------------------


def test_gestor_lista_vinculos(client_a, maria, member):
    response = client_a.get(relationships(maria))
    assert response.status_code == 200
    body = response.json()
    assert {item["user"]["email"] for item in body} == {"ana@example.com", "carla@example.com"}
    assert set(body[0]) == {"id", "user", "role", "can_manage", "created_at"}
    assert set(body[0]["user"]) == {"id", "full_name", "email"}


def test_07_sem_vinculo_nao_acessa_vinculos(client_b, user_a, maria):
    assert client_b.get(relationships(maria)).status_code == 404
    rel = manager_rel(user_a, maria)
    assert client_b.delete(relationship(maria, rel)).status_code == 404
    assert CareRelationship.objects.filter(pk=rel.pk).exists()


def test_membro_comum_nao_ve_nem_remove_vinculos(client_member, user_a, maria):
    assert client_member.get(relationships(maria)).status_code == 403
    rel = manager_rel(user_a, maria)
    assert client_member.delete(relationship(maria, rel)).status_code == 403


def test_gestor_remove_vinculo_comum(client_a, maria, member):
    rel = manager_rel(member, maria)
    assert client_a.delete(relationship(maria, rel)).status_code == 204
    assert not CareRelationship.objects.filter(pk=rel.pk).exists()


def test_12_nao_remove_o_ultimo_gestor(client_a, user_a, maria, member):
    rel = manager_rel(user_a, maria)
    response = client_a.delete(relationship(maria, rel))

    assert response.status_code == 409
    assert CareRelationship.objects.filter(pk=rel.pk).exists()


def test_remove_gestor_quando_existe_outro(client_a, user_a, maria):
    other = make_user("dora@example.com")
    CareRelationship.objects.create(
        user=other, care_recipient=maria, role=CareRole.RESPONSAVEL, can_manage=True
    )
    rel = manager_rel(user_a, maria)
    assert client_a.delete(relationship(maria, rel)).status_code == 204


def test_vinculo_de_outra_pessoa_pela_url_errada(client_b, user_a, maria, jose):
    rel = manager_rel(user_a, maria)
    assert client_b.delete(relationship(jose, rel)).status_code == 404
    assert CareRelationship.objects.filter(pk=rel.pk).exists()


def test_servico_protege_ultimo_gestor(user_a, maria):
    with pytest.raises(LastManagerError):
        remove_relationship(manager_rel(user_a, maria))


# Admin: mesma proteção do último gestor -----------------------------------------


def _admin_request():
    admin_user = User.objects.create_superuser(
        email="admin@example.com", password="Cuidado!Seguro2026", full_name="Admin"
    )
    request = RequestFactory().get("/")
    request.user = admin_user
    return request


def test_admin_protege_exclusao_do_ultimo_gestor(user_a, maria):
    model_admin = site._registry[CareRelationship]
    rel = manager_rel(user_a, maria)
    *_, protected = model_admin.get_deleted_objects([rel], _admin_request())
    assert protected


def test_admin_impede_rebaixar_o_ultimo_gestor(user_a, maria):
    model_admin = site._registry[CareRelationship]
    rel = manager_rel(user_a, maria)
    form_class = model_admin.get_form(_admin_request(), rel)
    form = form_class(
        instance=rel,
        data={
            "user": user_a.pk,
            "care_recipient": maria.pk,
            "role": CareRole.FAMILIAR,
            "can_manage": False,
        },
    )
    assert not form.is_valid()


def test_admin_nao_exclui_pessoa_cuidada(maria):
    from apps.care.models import CareRecipient

    model_admin = site._registry[CareRecipient]
    assert model_admin.has_delete_permission(_admin_request(), maria) is False
