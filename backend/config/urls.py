"""Rotas raiz do backend. Toda a API fica sob `/api/v1/`."""

from django.conf import settings
from django.contrib import admin
from django.urls import include, path
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView

from apps.accounts.urls import auth_urlpatterns, legal_urlpatterns
from apps.medications.urls import me_urlpatterns

api_v1 = [
    path("", include("apps.core.urls")),
    path("auth/", include(auth_urlpatterns)),
    path("legal/", include(legal_urlpatterns)),
    path("care-recipients/", include("apps.care.urls")),
    path("care-recipients/", include("apps.appointments.urls")),
    path("care-recipients/", include("apps.medications.urls")),
    path("care-recipients/", include("apps.health.urls")),
    path("care-recipients/", include("apps.nutrition.urls")),
    path("care-recipients/", include("apps.dashboard.urls")),
    path("care-recipients/", include("apps.reports.urls")),
    path("me/", include(me_urlpatterns)),
]

if settings.API_DOCS_ENABLED:
    api_v1 += [
        path("schema/", SpectacularAPIView.as_view(), name="schema"),
        path("docs/", SpectacularSwaggerView.as_view(url_name="schema"), name="docs"),
    ]

urlpatterns = [
    path("api/v1/", include(api_v1)),
    path(settings.ADMIN_URL, admin.site.urls),
]
