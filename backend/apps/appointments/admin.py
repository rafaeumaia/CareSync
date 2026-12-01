from django.contrib import admin

from .models import Appointment


@admin.register(Appointment)
class AppointmentAdmin(admin.ModelAdmin):
    list_display = ["date", "time", "doctor", "specialty", "status", "care_recipient"]
    list_filter = ["status", "date"]
    search_fields = ["doctor", "specialty", "care_recipient__full_name"]
    autocomplete_fields = ["care_recipient"]
    readonly_fields = ["created_by", "created_at", "updated_at"]
    date_hierarchy = "date"
