from django.urls import path

from . import views

PREFIX = "<uuid:care_recipient_pk>/nutrition/"
LIST = {"get": "list", "post": "create"}
DETAIL = {"get": "retrieve", "patch": "partial_update", "delete": "destroy"}

urlpatterns = [
    path(PREFIX + "today/", views.NutritionTodayView.as_view(), name="nutrition-today"),
    path(PREFIX + "meal-plan/", views.MealPlanItemViewSet.as_view(LIST), name="meal-plan-list"),
    path(
        PREFIX + "meal-plan/<int:pk>/",
        views.MealPlanItemViewSet.as_view(DETAIL),
        name="meal-plan-detail",
    ),
    path(PREFIX + "food-records/", views.FoodRecordViewSet.as_view(LIST), name="food-record-list"),
    path(
        PREFIX + "food-records/<int:pk>/",
        views.FoodRecordViewSet.as_view(DETAIL),
        name="food-record-detail",
    ),
    path(PREFIX + "hydration/", views.HydrationRecordViewSet.as_view(LIST), name="hydration-list"),
    path(
        PREFIX + "hydration/<int:pk>/",
        views.HydrationRecordViewSet.as_view(DETAIL),
        name="hydration-detail",
    ),
]
