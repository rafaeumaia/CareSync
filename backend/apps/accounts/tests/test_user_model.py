import pytest
from django.contrib.auth import authenticate
from django.contrib.auth.hashers import identify_hasher
from django.db import IntegrityError, transaction

from apps.accounts.models import LegalDocument, LegalDocumentKind, User

pytestmark = pytest.mark.django_db


def test_create_user():
    user = User.objects.create_user(
        email="joao@example.com", password="Cuidado!Seguro2026", full_name="João Silva"
    )

    assert user.pk is not None
    assert user.is_active
    assert not user.is_staff
    assert not user.is_superuser
    assert not hasattr(user, "username")
    assert User.USERNAME_FIELD == "email"


def test_create_user_exige_email():
    with pytest.raises(ValueError):
        User.objects.create_user(email="", password="x", full_name="Sem E-mail")


def test_create_superuser():
    admin = User.objects.create_superuser(
        email="admin@example.com", password="Cuidado!Seguro2026", full_name="Admin"
    )

    assert admin.is_staff
    assert admin.is_superuser


def test_create_superuser_recusa_flags_falsas():
    with pytest.raises(ValueError):
        User.objects.create_superuser(
            email="a@example.com", password="x", full_name="A", is_staff=False
        )


def test_id_e_uuid():
    user = User.objects.create_user(email="a@example.com", password="x", full_name="A")
    assert len(str(user.pk)) == 36


def test_senha_armazenada_com_hash_argon2():
    user = User.objects.create_user(
        email="a@example.com", password="Cuidado!Seguro2026", full_name="A"
    )
    user.refresh_from_db()

    assert user.password != "Cuidado!Seguro2026"
    assert "Cuidado!Seguro2026" not in user.password
    assert user.password.startswith("argon2")
    assert identify_hasher(user.password).algorithm == "argon2"
    assert user.check_password("Cuidado!Seguro2026")


def test_email_normalizado():
    user = User.objects.create_user(
        email="  Maria.Souza@Example.COM ", password="x", full_name="Maria"
    )
    assert user.email == "maria.souza@example.com"


def test_email_normalizado_tambem_no_save():
    user = User.objects.create_user(email="a@example.com", password="x", full_name="A")
    user.email = "Outro@Example.com"
    user.save()
    user.refresh_from_db()
    assert user.email == "outro@example.com"


def test_emails_equivalentes_nao_coexistem_pelo_manager():
    User.objects.create_user(email="maria@example.com", password="x", full_name="Maria")
    with pytest.raises(IntegrityError), transaction.atomic():
        User.objects.create_user(email="MARIA@example.com", password="x", full_name="Outra")


def test_emails_equivalentes_nao_coexistem_no_banco():
    # Burla o normalizador (update direto no banco): a constraint de
    # Lower(email) ainda impede a duplicata.
    User.objects.create_user(email="maria@example.com", password="x", full_name="Maria")
    other = User.objects.create_user(email="outra@example.com", password="x", full_name="Outra")
    with pytest.raises(IntegrityError), transaction.atomic():
        User.objects.filter(pk=other.pk).update(email="Maria@Example.com")


def test_authenticate_sem_diferenciar_maiusculas():
    User.objects.create_user(
        email="maria@example.com", password="Cuidado!Seguro2026", full_name="Maria"
    )
    user = authenticate(username="MARIA@Example.com", password="Cuidado!Seguro2026")
    assert user is not None


def test_apenas_uma_versao_vigente_por_tipo():
    v1 = LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="1.0", content="v1", is_active=True
    )
    v2 = LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="2.0", content="v2", is_active=True
    )
    v1.refresh_from_db()

    assert not v1.is_active
    assert LegalDocument.current(LegalDocumentKind.TERMOS) == v2


def test_constraint_uma_vigente_por_tipo_no_banco():
    LegalDocument.objects.create(
        kind=LegalDocumentKind.TERMOS, version="1.0", content="v1", is_active=True
    )
    v2 = LegalDocument.objects.create(kind=LegalDocumentKind.TERMOS, version="2.0", content="v2")
    with pytest.raises(IntegrityError), transaction.atomic():
        LegalDocument.objects.filter(pk=v2.pk).update(is_active=True)
