from django.urls import path

from .views import AppointmentViewSet

urlpatterns = [
    path(
        "<uuid:care_recipient_pk>/appointments/",
        AppointmentViewSet.as_view({"get": "list", "post": "create"}),
        name="appointment-list",
    ),
    path(
        "<uuid:care_recipient_pk>/appointments/<int:pk>/",
        AppointmentViewSet.as_view(
            {"get": "retrieve", "patch": "partial_update", "delete": "destroy"}
        ),
        name="appointment-detail",
    ),
]
