from django.contrib import admin

from .models import HealthIndicator


@admin.register(HealthIndicator)
class HealthIndicatorAdmin(admin.ModelAdmin):
    list_display = ["type", "measured_at", "value", "systolic", "diastolic", "care_recipient"]
    list_filter = ["type"]
    search_fields = ["care_recipient__full_name"]
    autocomplete_fields = ["care_recipient"]
    readonly_fields = ["recorded_by", "created_at", "updated_at"]
    date_hierarchy = "measured_at"
