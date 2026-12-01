from django.urls import path

from .views import DashboardTodayView

urlpatterns = [
    path("<uuid:care_recipient_pk>/today/", DashboardTodayView.as_view(), name="dashboard-today"),
]
