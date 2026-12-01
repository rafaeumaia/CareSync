from django.urls import path

from .views import HealthIndicatorViewSet

urlpatterns = [
    path(
        "<uuid:care_recipient_pk>/indicators/",
        HealthIndicatorViewSet.as_view({"get": "list", "post": "create"}),
        name="indicator-list",
    ),
    path(
        "<uuid:care_recipient_pk>/indicators/<int:pk>/",
        HealthIndicatorViewSet.as_view(
            {"get": "retrieve", "patch": "partial_update", "delete": "destroy"}
        ),
        name="indicator-detail",
    ),
]
