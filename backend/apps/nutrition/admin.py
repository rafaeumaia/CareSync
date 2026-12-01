from django.contrib import admin

from .models import FoodRecord, HydrationRecord, MealPlanItem


@admin.register(MealPlanItem)
class MealPlanItemAdmin(admin.ModelAdmin):
    list_display = ["name", "meal_type", "time", "position", "is_active", "care_recipient"]
    list_filter = ["meal_type", "is_active"]
    search_fields = ["name", "care_recipient__full_name"]
    autocomplete_fields = ["care_recipient"]
    readonly_fields = ["created_by", "created_at", "updated_at"]


@admin.register(FoodRecord)
class FoodRecordAdmin(admin.ModelAdmin):
    list_display = ["date", "time", "name", "meal_type", "care_recipient"]
    list_filter = ["meal_type", "date"]
    search_fields = ["name", "care_recipient__full_name"]
    raw_id_fields = ["care_recipient", "meal_plan_item", "recorded_by"]
    readonly_fields = ["created_at", "updated_at"]
    date_hierarchy = "date"


@admin.register(HydrationRecord)
class HydrationRecordAdmin(admin.ModelAdmin):
    list_display = ["recorded_at", "amount_ml", "care_recipient"]
    search_fields = ["care_recipient__full_name"]
    raw_id_fields = ["care_recipient", "recorded_by"]
    readonly_fields = ["created_at", "updated_at"]
    date_hierarchy = "recorded_at"
