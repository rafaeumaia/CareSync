from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from .models import CareRecipient, CareRelationship, CareRole, EmergencyContact


class EmergencyContactSerializer(serializers.ModelSerializer):
    class Meta:
        model = EmergencyContact
        fields = ["id", "name", "relationship", "phone", "position", "created_at", "updated_at"]
        read_only_fields = ["id", "created_at", "updated_at"]
        extra_kwargs = {"position": {"required": False}}


class CareRecipientSerializer(serializers.ModelSerializer):
    """Perfil da pessoa cuidada, com o vínculo de quem pergunta.

    `my_role` e `can_manage` descrevem o vínculo da conta autenticada, para o
    app saber o que mostrar (ex.: botão de editar perfil).
    """

    # Itens vazios são aceitos e descartados em `validate_conditions`.
    conditions = serializers.ListField(
        child=serializers.CharField(max_length=100, allow_blank=True),
        max_length=50,
        required=False,
    )
    my_role = serializers.SerializerMethodField()
    can_manage = serializers.SerializerMethodField()
    is_archived = serializers.BooleanField(read_only=True)

    class Meta:
        model = CareRecipient
        fields = [
            "id",
            "full_name",
            "birth_date",
            "address",
            "conditions",
            "medical_notes",
            "daily_water_goal_ml",
            "timezone",
            "is_archived",
            "archived_at",
            "my_role",
            "can_manage",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "archived_at", "created_at", "updated_at"]

    def _membership(self, instance):
        return self.context["memberships"].get(instance.pk)

    @extend_schema_field(serializers.ChoiceField(choices=CareRole.choices, allow_null=True))
    def get_my_role(self, instance):
        membership = self._membership(instance)
        return membership.role if membership else None

    @extend_schema_field(serializers.BooleanField())
    def get_can_manage(self, instance):
        membership = self._membership(instance)
        return bool(membership and membership.can_manage)

    def validate_full_name(self, value):
        value = value.strip()
        if not value:
            raise serializers.ValidationError("Informe o nome.")
        return value

    def validate_conditions(self, value):
        """Sem espaços sobrando, sem itens vazios e sem repetição (ignorando
        maiúsculas/minúsculas); fica a primeira grafia, na ordem enviada."""
        cleaned = []
        seen = set()
        for item in value:
            item = " ".join(item.split())
            key = item.casefold()
            if item and key not in seen:
                seen.add(key)
                cleaned.append(item)
        return cleaned


class CareRecipientCreateSerializer(CareRecipientSerializer):
    """Cadastro: os mesmos campos, mais o papel do criador no vínculo."""

    role = serializers.ChoiceField(choices=CareRole.choices, required=False, write_only=True)

    class Meta(CareRecipientSerializer.Meta):
        fields = [*CareRecipientSerializer.Meta.fields, "role"]
        extra_kwargs = {"birth_date": {"required": True, "allow_null": False}}


class RelationshipUserSerializer(serializers.Serializer):
    id = serializers.UUIDField(read_only=True)
    full_name = serializers.CharField(read_only=True)
    email = serializers.EmailField(read_only=True)


class CareRelationshipSerializer(serializers.ModelSerializer):
    user = RelationshipUserSerializer(read_only=True)

    class Meta:
        model = CareRelationship
        fields = ["id", "user", "role", "can_manage", "created_at"]
        read_only_fields = fields


class CareRelationshipUpdateSerializer(serializers.Serializer):
    """Campos que um gestor pode alterar num vínculo."""

    role = serializers.ChoiceField(choices=CareRole.choices, required=False)
    can_manage = serializers.BooleanField(required=False)

    def validate(self, attrs):
        if not attrs:
            raise serializers.ValidationError("Informe role e/ou can_manage.")
        return attrs
