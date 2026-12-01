from django.contrib import admin

from .models import Medication, MedicationIntake, MedicationSchedule


class MedicationScheduleInline(admin.TabularInline):
    model = MedicationSchedule
    extra = 0
    fields = ["time"]


@admin.register(Medication)
class MedicationAdmin(admin.ModelAdmin):
    list_display = ["name", "dosage", "frequency", "is_active", "care_recipient"]
    list_filter = ["is_active", "frequency"]
    search_fields = ["name", "care_recipient__full_name"]
    autocomplete_fields = ["care_recipient"]
    readonly_fields = ["created_by", "created_at", "updated_at"]
    inlines = [MedicationScheduleInline]


@admin.register(MedicationIntake)
class MedicationIntakeAdmin(admin.ModelAdmin):
    list_display = ["medication", "date", "scheduled_time", "taken_at", "recorded_by"]
    list_filter = ["date"]
    search_fields = ["medication__name", "medication__care_recipient__full_name"]
    readonly_fields = ["created_at", "updated_at"]
    raw_id_fields = ["medication", "schedule", "recorded_by"]
    date_hierarchy = "date"
