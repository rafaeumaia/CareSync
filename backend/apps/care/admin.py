from django import forms
from django.contrib import admin

from .models import CareRecipient, CareRelationship, EmergencyContact
from .services import LAST_MANAGER_MESSAGE, LastManagerError, ensure_not_last_manager


class EmergencyContactInline(admin.TabularInline):
    model = EmergencyContact
    extra = 0
    fields = ["position", "name", "relationship", "phone"]


class CareRelationshipReadOnlyInline(admin.TabularInline):
    """Vínculos só para consulta; criar/alterar/remover em "Vínculos de cuidado"."""

    model = CareRelationship
    extra = 0
    fields = ["user", "role", "can_manage", "created_at"]
    readonly_fields = fields
    can_delete = False
    show_change_link = True

    def has_add_permission(self, request, obj=None):
        return False


@admin.register(CareRecipient)
class CareRecipientAdmin(admin.ModelAdmin):
    list_display = ["full_name", "birth_date", "archived_at", "created_at"]
    list_filter = [("archived_at", admin.EmptyFieldListFilter)]
    search_fields = ["full_name"]
    readonly_fields = ["id", "created_by", "created_at", "updated_at"]
    inlines = [CareRelationshipReadOnlyInline, EmergencyContactInline]

    def has_delete_permission(self, request, obj=None):
        # Sem exclusão física comum: remover é arquivar. Exclusão definitiva
        # (pedido do titular) terá um fluxo próprio.
        return False


class CareRelationshipForm(forms.ModelForm):
    class Meta:
        model = CareRelationship
        fields = ["user", "care_recipient", "role", "can_manage"]

    def clean(self):
        cleaned = super().clean()
        instance = self.instance
        losing_management = (
            instance.pk is not None
            and CareRelationship.objects.filter(pk=instance.pk, can_manage=True).exists()
            and (
                not cleaned.get("can_manage")
                or cleaned.get("care_recipient") != instance.care_recipient
            )
        )
        if losing_management:
            original = CareRelationship.objects.get(pk=instance.pk)
            try:
                ensure_not_last_manager(original)
            except LastManagerError as error:
                raise forms.ValidationError(str(error)) from error
        return cleaned


@admin.register(CareRelationship)
class CareRelationshipAdmin(admin.ModelAdmin):
    form = CareRelationshipForm
    list_display = ["user", "care_recipient", "role", "can_manage", "created_at"]
    list_filter = ["role", "can_manage"]
    search_fields = ["user__email", "user__full_name", "care_recipient__full_name"]
    autocomplete_fields = ["user", "care_recipient"]

    def get_deleted_objects(self, objs, request):
        # Remover o último gestor de uma pessoa ativa aparece como "protegido",
        # e o admin recusa a exclusão (individual ou em lote).
        deleted, counts, perms_needed, protected = super().get_deleted_objects(objs, request)
        objs = list(objs)
        ids = {obj.pk for obj in objs}
        for obj in objs:
            if not obj.can_manage or obj.care_recipient.is_archived:
                continue
            others = (
                CareRelationship.objects.filter(
                    care_recipient_id=obj.care_recipient_id, can_manage=True
                )
                .exclude(pk__in=ids)
                .exists()
            )
            if not others:
                protected = [*protected, f"{obj} — {LAST_MANAGER_MESSAGE}"]
        return deleted, counts, perms_needed, protected


@admin.register(EmergencyContact)
class EmergencyContactAdmin(admin.ModelAdmin):
    list_display = ["name", "relationship", "phone", "care_recipient", "position"]
    search_fields = ["name", "care_recipient__full_name"]
    autocomplete_fields = ["care_recipient"]
