from django.contrib import admin

from .models import Report


@admin.register(Report)
class ReportAdmin(admin.ModelAdmin):
    """Somente leitura: o histórico de relatórios é imutável."""

    list_display = ["care_recipient", "period_start", "period_end", "generated_at", "generated_by"]
    search_fields = ["care_recipient__full_name"]
    date_hierarchy = "generated_at"

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False
