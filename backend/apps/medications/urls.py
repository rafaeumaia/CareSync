from django.urls import path

from . import views

medications = views.MedicationViewSet
schedules = views.MedicationScheduleViewSet
intakes = views.MedicationIntakeViewSet

PREFIX = "<uuid:care_recipient_pk>/medications/"
MEDICATION = PREFIX + "<int:medication_pk>/"

urlpatterns = [
    path(PREFIX, medications.as_view({"get": "list", "post": "create"}), name="medication-list"),
    path(PREFIX + "today/", medications.as_view({"get": "today"}), name="medication-today"),
    path(
        PREFIX + "<int:pk>/",
        medications.as_view({"get": "retrieve", "patch": "partial_update", "delete": "destroy"}),
        name="medication-detail",
    ),
    path(
        MEDICATION + "schedules/",
        schedules.as_view({"get": "list", "post": "create"}),
        name="medication-schedule-list",
    ),
    path(
        MEDICATION + "schedules/<int:pk>/",
        schedules.as_view({"delete": "destroy"}),
        name="medication-schedule-detail",
    ),
    path(
        MEDICATION + "intakes/",
        intakes.as_view({"get": "list", "post": "create"}),
        name="medication-intake-list",
    ),
    path(
        MEDICATION + "intakes/<int:pk>/",
        intakes.as_view({"delete": "destroy"}),
        name="medication-intake-detail",
    ),
]

me_urlpatterns = [
    path("medications/", views.MeMedicationListView.as_view(), name="me-medication-list"),
]
