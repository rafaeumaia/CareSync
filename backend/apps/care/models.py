import uuid
import zoneinfo

from django.conf import settings
from django.contrib.postgres.fields import ArrayField
from django.core.exceptions import ValidationError
from django.core.validators import MaxValueValidator, MinValueValidator, RegexValidator
from django.db import models
from django.utils import timezone as django_timezone


def validate_timezone(value):
    if value not in zoneinfo.available_timezones():
        raise ValidationError("Fuso horário inválido.")


phone_validator = RegexValidator(
    r"^\d{10,11}$", "Informe o telefone com DDD, só números (10 ou 11 dígitos)."
)


class CareRole(models.TextChoices):
    """Papel de uma conta em relação a uma pessoa cuidada (pertence ao vínculo)."""

    PROFISSIONAL = "profissional", "Cuidador profissional"
    FAMILIAR = "familiar", "Cuidador familiar"
    RESPONSAVEL = "responsavel", "Responsável"


class CareRecipientQuerySet(models.QuerySet):
    def for_user(self, user):
        """Somente as pessoas com as quais a conta tem vínculo."""
        return self.filter(relationships__user=user)

    def active(self):
        return self.filter(archived_at__isnull=True)

    def archived(self):
        return self.filter(archived_at__isnull=False)


class CareRecipient(models.Model):
    """Pessoa cuidada (idoso/paciente). Não tem login, senha nem conta.

    O acesso a ela e a todos os seus dados passa sempre pelos vínculos
    (`CareRelationship`). Remoção pelo app é arquivamento (`archived_at`).
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    full_name = models.CharField("nome completo", max_length=150)
    birth_date = models.DateField("data de nascimento", null=True, blank=True)
    address = models.CharField("endereço", max_length=255, blank=True)
    conditions = ArrayField(
        models.CharField(max_length=100),
        verbose_name="condições de saúde",
        default=list,
        blank=True,
        size=50,
    )
    medical_notes = models.TextField("observações médicas", blank=True)
    daily_water_goal_ml = models.PositiveIntegerField(
        "meta diária de água (ml)",
        default=2000,
        validators=[MinValueValidator(250), MaxValueValidator(10000)],
    )
    timezone = models.CharField(
        "fuso horário",
        max_length=64,
        default="America/Sao_Paulo",
        validators=[validate_timezone],
    )
    archived_at = models.DateTimeField("arquivada em", null=True, blank=True)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="cadastrada por",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
    )
    created_at = models.DateTimeField("criada em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizada em", auto_now=True)

    objects = CareRecipientQuerySet.as_manager()

    class Meta:
        verbose_name = "pessoa cuidada"
        verbose_name_plural = "pessoas cuidadas"
        ordering = ["full_name"]
        constraints = [
            models.CheckConstraint(
                condition=models.Q(daily_water_goal_ml__gte=250)
                & models.Q(daily_water_goal_ml__lte=10000),
                name="care_recipient_water_goal_range",
            ),
        ]

    def __str__(self):
        return self.full_name

    @property
    def is_archived(self):
        return self.archived_at is not None

    def today(self):
        """O dia de hoje no fuso horário da pessoa (não no do servidor)."""
        return django_timezone.localdate(timezone=zoneinfo.ZoneInfo(self.timezone))


class CareRelationship(models.Model):
    """Vínculo entre uma conta e uma pessoa cuidada.

    É a única fonte de autorização sobre a pessoa: qualquer vínculo permite
    ver e registrar dados de cuidado; `can_manage` permite também editar o
    perfil, gerenciar vínculos e arquivar. O `role` é deste vínculo (a mesma
    conta pode ter papéis diferentes com pessoas diferentes).
    """

    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        verbose_name="conta",
        on_delete=models.CASCADE,
        related_name="care_relationships",
    )
    care_recipient = models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name="relationships",
    )
    role = models.CharField("papel", max_length=20, choices=CareRole.choices)
    can_manage = models.BooleanField("pode gerenciar", default=False)
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "vínculo de cuidado"
        verbose_name_plural = "vínculos de cuidado"
        ordering = ["created_at"]
        constraints = [
            models.UniqueConstraint(
                fields=["user", "care_recipient"], name="care_relationship_unique_pair"
            ),
        ]

    def __str__(self):
        return f"{self.user} → {self.care_recipient} ({self.get_role_display()})"


class EmergencyContact(models.Model):
    care_recipient = models.ForeignKey(
        CareRecipient,
        verbose_name="pessoa cuidada",
        on_delete=models.CASCADE,
        related_name="emergency_contacts",
    )
    name = models.CharField("nome", max_length=150)
    relationship = models.CharField("parentesco", max_length=50, blank=True)
    phone = models.CharField("telefone", max_length=11, validators=[phone_validator])
    position = models.PositiveSmallIntegerField("ordem", default=0)
    created_at = models.DateTimeField("criado em", auto_now_add=True)
    updated_at = models.DateTimeField("atualizado em", auto_now=True)

    class Meta:
        verbose_name = "contato de emergência"
        verbose_name_plural = "contatos de emergência"
        ordering = ["position", "created_at"]
        indexes = [
            models.Index(fields=["care_recipient", "position"], name="emergency_contact_order"),
        ]

    def __str__(self):
        return self.name
