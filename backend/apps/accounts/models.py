import uuid

from django.contrib.auth.models import AbstractBaseUser, BaseUserManager, PermissionsMixin
from django.core.validators import RegexValidator
from django.db import models, transaction
from django.db.models.functions import Lower
from django.utils import timezone


class UserType(models.TextChoices):
    """Tipo escolhido no cadastro (onboarding).

    É só informação geral da conta: as permissões sobre cada pessoa cuidada
    virão do papel e do `can_manage` do vínculo (`CareRelationship`), nunca
    deste campo.
    """

    PROFISSIONAL = "profissional", "Cuidador profissional"
    FAMILIAR = "familiar", "Cuidador familiar"
    RESPONSAVEL = "responsavel", "Responsável"


class UserManager(BaseUserManager):
    use_in_migrations = True

    @classmethod
    def normalize_email(cls, email):
        """E-mail inteiro em minúsculas e sem espaços nas pontas.

        Assim, `Maria@Example.com` e `maria@example.com` são a mesma conta
        no cadastro, no login e no banco (ver a constraint em `User.Meta`).
        """
        return (email or "").strip().lower()

    def get_by_natural_key(self, username):
        # Usado pelo `ModelBackend` no login: e-mail sem diferenciar maiúsculas.
        return self.get(**{self.model.USERNAME_FIELD: self.normalize_email(username)})

    def _create_user(self, email, password, **extra_fields):
        email = self.normalize_email(email)
        if not email:
            raise ValueError("O e-mail é obrigatório.")
        user = self.model(email=email, **extra_fields)
        user.set_password(password)
        user.save(using=self._db)
        return user

    def create_user(self, email, password=None, **extra_fields):
        extra_fields.setdefault("is_staff", False)
        extra_fields.setdefault("is_superuser", False)
        return self._create_user(email, password, **extra_fields)

    def create_superuser(self, email, password=None, **extra_fields):
        extra_fields.setdefault("is_staff", True)
        extra_fields.setdefault("is_superuser", True)
        if extra_fields.get("is_staff") is not True:
            raise ValueError("Superusuário precisa de is_staff=True.")
        if extra_fields.get("is_superuser") is not True:
            raise ValueError("Superusuário precisa de is_superuser=True.")
        return self._create_user(email, password, **extra_fields)


phone_validator = RegexValidator(
    r"^\d{10,11}$", "Informe o telefone com DDD, só números (10 ou 11 dígitos)."
)


class User(AbstractBaseUser, PermissionsMixin):
    """Conta de cuidador ou familiar. Login por e-mail, sem username.

    A pessoa cuidada não tem conta (ver `CareRecipient`, etapa seguinte).
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    email = models.EmailField("e-mail", max_length=254, unique=True)
    full_name = models.CharField("nome completo", max_length=150)
    phone = models.CharField("telefone", max_length=11, blank=True, validators=[phone_validator])
    user_type = models.CharField(
        "tipo de usuário", max_length=20, choices=UserType.choices, blank=True
    )
    is_active = models.BooleanField("ativo", default=True)
    is_staff = models.BooleanField("acesso ao admin", default=False)
    terms_version = models.CharField("versão dos termos aceita", max_length=20, blank=True)
    terms_accepted_at = models.DateTimeField("termos aceitos em", null=True, blank=True)
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    objects = UserManager()

    USERNAME_FIELD = "email"
    EMAIL_FIELD = "email"
    REQUIRED_FIELDS = ["full_name"]

    class Meta:
        verbose_name = "usuário"
        verbose_name_plural = "usuários"
        ordering = ["email"]
        constraints = [
            # Garante no banco o que o manager já faz: dois e-mails que só
            # diferem em maiúsculas/minúsculas nunca coexistem.
            models.UniqueConstraint(Lower("email"), name="accounts_user_email_ci_unique"),
        ]

    def __str__(self):
        return self.email

    def clean(self):
        super().clean()
        self.email = self.__class__.objects.normalize_email(self.email)

    def save(self, *args, **kwargs):
        self.email = self.__class__.objects.normalize_email(self.email)
        super().save(*args, **kwargs)

    def get_full_name(self):
        return self.full_name

    def get_short_name(self):
        return self.full_name.split(" ")[0] if self.full_name else self.email


class LegalDocumentKind(models.TextChoices):
    TERMOS = "termos", "Termos de uso"
    PRIVACIDADE = "privacidade", "Política de privacidade"


class LegalDocument(models.Model):
    """Versão de um texto legal (termos de uso ou política de privacidade).

    Só uma versão por tipo pode estar ativa (vigente); é ela que o cadastro
    exige que o usuário tenha aceitado.
    """

    kind = models.CharField("tipo", max_length=20, choices=LegalDocumentKind.choices)
    version = models.CharField("versão", max_length=20)
    content = models.TextField("conteúdo")
    published_at = models.DateTimeField("publicado em", default=timezone.now)
    is_active = models.BooleanField("vigente", default=False)
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "texto legal"
        verbose_name_plural = "textos legais"
        ordering = ["kind", "-published_at"]
        constraints = [
            models.UniqueConstraint(fields=["kind", "version"], name="legal_kind_version_unique"),
            models.UniqueConstraint(
                fields=["kind"],
                condition=models.Q(is_active=True),
                name="legal_one_active_per_kind",
            ),
        ]

    def __str__(self):
        return f"{self.get_kind_display()} v{self.version}"

    def save(self, *args, **kwargs):
        # Ativar uma versão desativa a anterior do mesmo tipo, na mesma
        # transação, sem violar a constraint de "uma vigente por tipo".
        with transaction.atomic():
            if self.is_active:
                LegalDocument.objects.filter(kind=self.kind, is_active=True).exclude(
                    pk=self.pk
                ).update(is_active=False)
            super().save(*args, **kwargs)

    @classmethod
    def current(cls, kind):
        """A versão vigente do tipo, ou `None` se nenhuma estiver publicada."""
        return cls.objects.filter(kind=kind, is_active=True).first()
