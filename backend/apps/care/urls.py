from django.urls import path

from . import views

recipients = views.CareRecipientViewSet
contacts = views.EmergencyContactViewSet
relationships = views.CareRelationshipViewSet

urlpatterns = [
    path(
        "",
        recipients.as_view({"get": "list", "post": "create"}),
        name="care-recipient-list",
    ),
    path(
        "<uuid:pk>/",
        recipients.as_view({"get": "retrieve", "patch": "partial_update"}),
        name="care-recipient-detail",
    ),
    path(
        "<uuid:pk>/archive/",
        recipients.as_view({"post": "archive"}),
        name="care-recipient-archive",
    ),
    path(
        "<uuid:care_recipient_pk>/emergency-contacts/",
        contacts.as_view({"get": "list", "post": "create"}),
        name="emergency-contact-list",
    ),
    path(
        "<uuid:care_recipient_pk>/emergency-contacts/<int:pk>/",
        contacts.as_view({"patch": "partial_update", "delete": "destroy"}),
        name="emergency-contact-detail",
    ),
    path(
        "<uuid:care_recipient_pk>/relationships/",
        relationships.as_view({"get": "list"}),
        name="care-relationship-list",
    ),
    path(
        "<uuid:care_recipient_pk>/relationships/<int:pk>/",
        relationships.as_view({"patch": "partial_update", "delete": "destroy"}),
        name="care-relationship-detail",
    ),
]
