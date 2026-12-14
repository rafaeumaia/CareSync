import uuid

import pytest
from django.db import IntegrityError, transaction
from django.urls import reverse

from apps.care.models import CareRecipient, CareRelationship, CareRole
from apps.care.services import create_care_recipient

pytestmark = pytest.mark.django_db

LIST = reverse("care-recipient-list")


def detail(recipient):
    return reverse("care-recipient-detail", args=[recipient.pk])


def archive(recipient):
    return reverse("care-recipient-archive", args=[recipient.pk])


def ids(response):
    return {item["id"] for item in response.json()}


# Criação --------------------------------------------------------------------


def test_14_criar_pessoa_gera_vinculo_gestor_do_criador(client_a, user_a):
    response = client_a.post(
        LIST,
        {
            "full_name": "  Maria Silva ",
            "birth_date": "1945-03-15",
            "address": "Rua das Flores, 123",
            "conditions": ["Hipertensão", " Diabetes tipo 2 ", "Hipertensão", ""],
            "medical_notes": "Alérgica a dipirona.",
        },
    )

    assert response.status_code == 201
    body = response.json()
    assert body["full_name"] == "Maria Silva"
    assert body["conditions"] == ["Hipertensão", "Diabetes tipo 2"]
    assert body["daily_water_goal_ml"] == 2000
    assert body["timezone"] == "America/Sao_Paulo"
    assert body["can_manage"] is True
    assert body["my_role"] == "familiar"  # padrão: o tipo da conta

    recipient = CareRecipient.objects.get(pk=body["id"])
    assert recipient.created_by == user_a
    relationship = CareRelationship.objects.get(care_recipient=recipient)
    assert relationship.user == user_a
    assert relationship.can_manage is True
    assert relationship.role == "familiar"


def test_criar_com_papel_explicito(client_a):
    response = client_a.post(
        LIST, {"full_name": "Maria", "birth_date": "1945-03-15", "role": "responsavel"}
    )
    assert response.status_code == 201
    assert response.json()["my_role"] == "responsavel"


def test_criar_exige_nome_e_nascimento(client_a):
    response = client_a.post(LIST, {"full_name": "  "})
    assert response.status_code == 400
    assert {"full_name", "birth_date"} <= response.json().keys()


@pytest.mark.parametrize(
    ("campo", "valor"),
    [
        ("daily_water_goal_ml", 50),
        ("daily_water_goal_ml", 50000),
        ("timezone", "Marte/Olympus"),
        ("role", "admin"),
        ("birth_date", "15/03/1945"),
    ],
)
def test_criar_valida_campos(client_a, campo, valor):
    payload = {"full_name": "Maria", "birth_date": "1945-03-15", campo: valor}
    response = client_a.post(LIST, payload)
    assert response.status_code == 400
    assert campo in response.json()


def test_criar_ignora_campos_controlados_pelo_servidor(client_a, user_b):
    response = client_a.post(
        LIST,
        {
            "full_name": "Maria",
            "birth_date": "1945-03-15",
            "id": str(uuid.uuid4()),
            "archived_at": "2020-01-01T00:00:00Z",
            "can_manage": False,
            "created_by": str(user_b.pk),
        },
    )
    assert response.status_code == 201
    recipient = CareRecipient.objects.get(pk=response.json()["id"])
    assert recipient.archived_at is None
    assert recipient.created_by.email == "ana@example.com"
    assert response.json()["can_manage"] is True


def test_exige_autenticacao(api_client, maria):
    assert api_client.get(LIST).status_code == 401
    assert api_client.post(LIST, {"full_name": "X"}).status_code == 401
    assert api_client.get(detail(maria)).status_code == 401


# Isolamento entre contas ----------------------------------------------------


def test_01_lista_de_a_nao_contem_pessoas_de_b(client_a, client_b, maria, jose):
    assert ids(client_a.get(LIST)) == {str(maria.pk)}
    assert ids(client_b.get(LIST)) == {str(jose.pk)}


def test_02_03_b_nao_ve_pessoa_de_a_e_recebe_404(client_b, maria):
    response = client_b.get(detail(maria))
    assert response.status_code == 404
    assert "Maria" not in response.content.decode()


def test_404_igual_para_inexistente_e_sem_vinculo(client_b, maria):
    sem_vinculo = client_b.get(detail(maria))
    inexistente = client_b.get(reverse("care-recipient-detail", args=[uuid.uuid4()]))
    assert sem_vinculo.status_code == inexistente.status_code == 404
    assert sem_vinculo.json() == inexistente.json()


def test_04_b_nao_consegue_patch(client_b, maria):
    response = client_b.patch(detail(maria), {"full_name": "Invadido"})
    assert response.status_code == 404
    maria.refresh_from_db()
    assert maria.full_name == "Maria Silva"


def test_05_b_nao_consegue_arquivar(client_b, maria):
    assert client_b.post(archive(maria)).status_code == 404
    maria.refresh_from_db()
    assert maria.archived_at is None


def test_id_invalido_404(client_a):
    assert client_a.get("/api/v1/care-recipients/nao-e-uuid/").status_code == 404


# Membro comum x gestor ------------------------------------------------------


def test_08_membro_comum_consegue_visualizar(client_member, maria):
    response = client_member.get(detail(maria))
    assert response.status_code == 200
    body = response.json()
    assert body["my_role"] == "profissional"
    assert body["can_manage"] is False
    assert ids(client_member.get(LIST)) == {str(maria.pk)}


def test_09_membro_sem_can_manage_nao_edita(client_member, maria):
    response = client_member.patch(detail(maria), {"full_name": "Outro Nome"})
    assert response.status_code == 403
    maria.refresh_from_db()
    assert maria.full_name == "Maria Silva"


def test_membro_sem_can_manage_nao_arquiva(client_member, maria):
    assert client_member.post(archive(maria)).status_code == 403
    maria.refresh_from_db()
    assert maria.archived_at is None


def test_10_gestor_consegue_editar(client_a, maria):
    response = client_a.patch(
        detail(maria),
        {
            "full_name": "Maria S. Silva",
            "address": "Av. Brasil, 10",
            "conditions": ["Hipertensão"],
            "medical_notes": "Nova observação",
            "daily_water_goal_ml": 1800,
        },
    )
    assert response.status_code == 200
    maria.refresh_from_db()
    assert maria.full_name == "Maria S. Silva"
    assert maria.conditions == ["Hipertensão"]
    assert maria.daily_water_goal_ml == 1800


def test_condicoes_editadas_sem_duplicidade_nem_espacos(client_a, maria):
    response = client_a.patch(
        detail(maria),
        {"conditions": ["  Artrose  ", "artrose", "Doença  de   Parkinson", " ", "ARTROSE"]},
        format="json",
    )
    assert response.status_code == 200
    assert response.json()["conditions"] == ["Artrose", "Doença de Parkinson"]


def test_condicoes_podem_ficar_vazias(client_a, maria):
    maria.conditions = ["Hipertensão"]
    maria.save()
    response = client_a.patch(detail(maria), {"conditions": []}, format="json")
    assert response.status_code == 200
    maria.refresh_from_db()
    assert maria.conditions == []


def test_condicao_longa_demais_e_recusada(client_a, maria):
    response = client_a.patch(detail(maria), {"conditions": ["x" * 101]}, format="json")
    assert response.status_code == 400
    assert "conditions" in response.json()


@pytest.mark.parametrize("goal", [249, 10001, 0, -1])
def test_meta_de_agua_fora_dos_limites_e_recusada(client_a, maria, goal):
    response = client_a.patch(detail(maria), {"daily_water_goal_ml": goal}, format="json")
    assert response.status_code == 400
    maria.refresh_from_db()
    assert maria.daily_water_goal_ml == 2000


@pytest.mark.parametrize("goal", [250, 10000])
def test_meta_de_agua_nos_limites_e_aceita(client_a, maria, goal):
    response = client_a.patch(detail(maria), {"daily_water_goal_ml": goal}, format="json")
    assert response.status_code == 200
    assert response.json()["daily_water_goal_ml"] == goal


def test_meta_de_agua_e_de_cada_pessoa(client_a, client_b, maria, jose):
    client_a.patch(detail(maria), {"daily_water_goal_ml": 1500}, format="json")
    jose.refresh_from_db()
    assert jose.daily_water_goal_ml == 2000
    # Sem vínculo com Maria, B não altera a meta dela.
    assert client_b.patch(detail(maria), {"daily_water_goal_ml": 3000}).status_code == 404
    maria.refresh_from_db()
    assert maria.daily_water_goal_ml == 1500


def test_membro_sem_gestao_nao_altera_condicoes_nem_meta(client_member, maria):
    response = client_member.patch(
        detail(maria), {"conditions": ["X"], "daily_water_goal_ml": 900}, format="json"
    )
    assert response.status_code == 403
    maria.refresh_from_db()
    assert maria.conditions == []
    assert maria.daily_water_goal_ml == 2000


def test_cadastro_com_meta_de_agua(client_a):
    response = client_a.post(
        LIST,
        {"full_name": "Ana", "birth_date": "1940-02-03", "daily_water_goal_ml": 1500},
        format="json",
    )
    assert response.status_code == 201
    assert response.json()["daily_water_goal_ml"] == 1500


def test_put_e_delete_nao_existem(client_a, maria):
    assert client_a.put(detail(maria), {"full_name": "X"}).status_code == 405
    assert client_a.delete(detail(maria)).status_code == 405
    assert CareRecipient.objects.filter(pk=maria.pk).exists()


# Arquivamento ---------------------------------------------------------------


def test_11_gestor_consegue_arquivar(client_a, maria):
    response = client_a.post(archive(maria))
    assert response.status_code == 200
    assert response.json()["is_archived"] is True
    maria.refresh_from_db()
    assert maria.archived_at is not None


def test_arquivar_duas_vezes_mantem_a_data(client_a, maria):
    first = client_a.post(archive(maria)).json()["archived_at"]
    second = client_a.post(archive(maria)).json()["archived_at"]
    assert first == second


def test_15_arquivadas_nao_aparecem_por_padrao(client_a, user_a, maria):
    other = create_care_recipient(user=user_a, full_name="Outra", birth_date="1950-01-01")
    client_a.post(archive(maria))

    assert ids(client_a.get(LIST)) == {str(other.pk)}
    assert ids(client_a.get(LIST, {"archived": "true"})) == {str(maria.pk)}
    # O detalhe da arquivada continua acessível a quem tem vínculo.
    assert client_a.get(detail(maria)).status_code == 200


def test_arquivada_nao_pode_ser_editada(client_a, maria):
    client_a.post(archive(maria))
    assert client_a.patch(detail(maria), {"full_name": "X"}).status_code == 409


def test_arquivadas_de_outra_conta_nao_aparecem(client_b, client_a, maria):
    client_a.post(archive(maria))
    assert ids(client_b.get(LIST, {"archived": "true"})) == set()


# Vínculos -------------------------------------------------------------------


def test_13_vinculo_duplicado_bloqueado_no_banco(user_a, maria):
    with pytest.raises(IntegrityError), transaction.atomic():
        CareRelationship.objects.create(user=user_a, care_recipient=maria, role=CareRole.FAMILIAR)


def test_role_pertence_ao_vinculo_e_nao_a_conta(client_b, user_b, maria):
    # B é "profissional" na conta, mas é "familiar" no vínculo com Maria.
    CareRelationship.objects.create(
        user=user_b, care_recipient=maria, role=CareRole.FAMILIAR, can_manage=False
    )
    body = client_b.get(detail(maria)).json()
    assert body["my_role"] == "familiar"
    assert body["can_manage"] is False
    # O tipo "responsavel" da conta não dá gestão nenhuma.
    user_b.user_type = "responsavel"
    user_b.save()
    assert client_b.patch(detail(maria), {"full_name": "X"}).status_code == 403
