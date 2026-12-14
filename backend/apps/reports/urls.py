from django.urls import path

from .views import ReportViewSet

PREFIX = "<uuid:care_recipient_pk>/reports/"

urlpatterns = [
    path(PREFIX, ReportViewSet.as_view({"get": "list", "post": "create"}), name="report-list"),
    path(
        PREFIX + "<int:pk>/",
        ReportViewSet.as_view({"get": "retrieve", "delete": "destroy"}),
        name="report-detail",
    ),
    path(
        PREFIX + "<int:pk>/download/",
        ReportViewSet.as_view({"get": "download"}),
        name="report-download",
    ),
]
