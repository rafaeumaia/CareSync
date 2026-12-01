from django.contrib.auth import get_user_model, password_validation
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import serializers
from rest_framework.exceptions import AuthenticationFailed
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer, TokenRefreshSerializer

from .models import LegalDocument, LegalDocumentKind, UserType, phone_validator

User = get_user_model()

EMAIL_ALREADY_REGISTERED = "Este e-mail já está cadastrado."


def _validate_password(password, user):
    """Validadores de senha do Django (`AUTH_PASSWORD_VALIDATORS`)."""
    try:
        password_validation.validate_password(password, user=user)
    except DjangoValidationError as error:
        raise serializers.ValidationError(list(error.messages)) from error


class UserSerializer(serializers.ModelSerializer):
    """Dados da própria conta. Nunca inclui senha, hash ou campos de admin."""

    class Meta:
        model = User
        fields = [
            "id",
            "email",
            "full_name",
            "phone",
            "user_type",
            "terms_version",
            "terms_accepted_at",
            "created_at",
            "updated_at",
        ]
        # Só nome, telefone e tipo são editáveis pela própria conta. Trocar o
        # e-mail exige verificação, que fica para a etapa de e-mail.
        read_only_fields = [
            "id",
            "email",
            "terms_version",
            "terms_accepted_at",
            "created_at",
            "updated_at",
        ]
        extra_kwargs = {"user_type": {"allow_blank": False}}


class RegisterSerializer(serializers.Serializer):
    full_name = serializers.CharField(max_length=150)
    email = serializers.EmailField(max_length=254)
    phone = serializers.CharField(
        max_length=11, required=False, allow_blank=True, validators=[phone_validator]
    )
    user_type = serializers.ChoiceField(choices=UserType.choices)
    password = serializers.CharField(write_only=True, trim_whitespace=False)
    accepted_terms = serializers.BooleanField(write_only=True)
    terms_version = serializers.CharField(write_only=True, max_length=20)

    def validate_email(self, value):
        email = User.objects.normalize_email(value)
        if User.objects.filter(email=email).exists():
            raise serializers.ValidationError(EMAIL_ALREADY_REGISTERED, code="email_taken")
        return email

    def validate_accepted_terms(self, value):
        if value is not True:
            raise serializers.ValidationError(
                "É preciso aceitar os termos de uso para criar a conta.", code="terms_required"
            )
        return value

    def validate_terms_version(self, value):
        current = LegalDocument.current(LegalDocumentKind.TERMOS)
        if current is None:
            raise serializers.ValidationError(
                "Os termos de uso não estão disponíveis no momento.", code="terms_unavailable"
            )
        if value != current.version:
            raise serializers.ValidationError(
                "Os termos de uso foram atualizados. Leia e aceite a versão vigente.",
                code="terms_outdated",
            )
        return value

    def validate(self, attrs):
        candidate = User(email=attrs["email"], full_name=attrs["full_name"])
        try:
            _validate_password(attrs["password"], candidate)
        except serializers.ValidationError as error:
            raise serializers.ValidationError({"password": error.detail}) from error
        return attrs

    def create(self, validated_data):
        try:
            with transaction.atomic():
                return User.objects.create_user(
                    email=validated_data["email"],
                    password=validated_data["password"],
                    full_name=validated_data["full_name"],
                    phone=validated_data.get("phone", ""),
                    user_type=validated_data["user_type"],
                    terms_version=validated_data["terms_version"],
                    # O momento do aceite é sempre o do servidor.
                    terms_accepted_at=timezone.now(),
                )
        except IntegrityError as error:
            # Dois cadastros simultâneos com o mesmo e-mail.
            raise serializers.ValidationError({"email": [EMAIL_ALREADY_REGISTERED]}) from error

    def to_representation(self, instance):
        return UserSerializer(instance).data


class LoginSerializer(TokenObtainPairSerializer):
    """Login por e-mail (sem diferenciar maiúsculas) e senha.

    A mesma mensagem para e-mail inexistente, senha errada ou conta inativa,
    para não revelar quais e-mails têm conta.
    """

    default_error_messages = {"no_active_account": "E-mail ou senha inválidos."}

    def validate(self, attrs):
        attrs[self.username_field] = User.objects.normalize_email(attrs[self.username_field])
        return super().validate(attrs)


class RefreshSerializer(TokenRefreshSerializer):
    """Refresh oficial do SimpleJWT (rotação, blacklist, conta inativa).

    Única diferença: na 5.5.1, um refresh de conta apagada deixa escapar
    `User.DoesNotExist` (erro 500); aqui vira 401. A troca de senha é coberta
    pela blacklist de todos os refresh da conta (`ChangePasswordView`).
    """

    default_error_messages = {"no_active_account": "Sessão inválida. Entre novamente."}

    def validate(self, attrs):
        try:
            return super().validate(attrs)
        except User.DoesNotExist as error:
            raise AuthenticationFailed(
                self.error_messages["no_active_account"], "no_active_account"
            ) from error


class TokenPairSerializer(serializers.Serializer):
    access = serializers.CharField(read_only=True)
    refresh = serializers.CharField(read_only=True)


class LogoutSerializer(serializers.Serializer):
    refresh = serializers.CharField()


class ChangePasswordSerializer(serializers.Serializer):
    current_password = serializers.CharField(write_only=True, trim_whitespace=False)
    new_password = serializers.CharField(write_only=True, trim_whitespace=False)

    def validate_current_password(self, value):
        if not self.context["request"].user.check_password(value):
            raise serializers.ValidationError("Senha atual incorreta.", code="wrong_password")
        return value

    def validate_new_password(self, value):
        _validate_password(value, self.context["request"].user)
        return value


class LegalDocumentSerializer(serializers.ModelSerializer):
    class Meta:
        model = LegalDocument
        fields = ["kind", "version", "content", "published_at"]
