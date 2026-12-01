from django.db import transaction
from django.http import Http404
from drf_spectacular.utils import OpenApiResponse, extend_schema
from rest_framework import generics, status
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.settings import api_settings as jwt_settings
from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken, OutstandingToken
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.views import TokenObtainPairView, TokenRefreshView

from .models import LegalDocument, LegalDocumentKind
from .serializers import (
    ChangePasswordSerializer,
    LegalDocumentSerializer,
    LogoutSerializer,
    RegisterSerializer,
    TokenPairSerializer,
    UserSerializer,
)


class RegisterView(generics.CreateAPIView):
    """Cria uma conta. Não autentica: o app leva ao login depois do cadastro."""

    serializer_class = RegisterSerializer
    permission_classes = [AllowAny]
    authentication_classes = []
    throttle_scope = "auth_register"

    @extend_schema(responses={201: UserSerializer})
    def post(self, request, *args, **kwargs):
        return super().post(request, *args, **kwargs)


class LoginView(TokenObtainPairView):
    """E-mail e senha → par de tokens (access e refresh)."""

    authentication_classes = []
    throttle_scope = "auth_login"


class RefreshView(TokenRefreshView):
    """Troca o refresh por um novo par; o refresh usado vai para a blacklist."""

    authentication_classes = []
    throttle_scope = "auth_refresh"


class LogoutView(APIView):
    """Invalida o refresh token da sessão (blacklist).

    O access token, de curta duração, deixa de ser usado pelo app e expira
    sozinho em até 15 minutos.
    """

    permission_classes = [IsAuthenticated]
    serializer_class = LogoutSerializer

    @extend_schema(
        request=LogoutSerializer,
        responses={
            204: OpenApiResponse(description="Sessão encerrada."),
            400: OpenApiResponse(description="Refresh token inválido ou já encerrado."),
        },
    )
    def post(self, request):
        serializer = LogoutSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        invalid = Response(
            {"detail": "Token inválido ou já encerrado.", "code": "token_not_valid"},
            status=status.HTTP_400_BAD_REQUEST,
        )
        try:
            token = RefreshToken(serializer.validated_data["refresh"])
        except TokenError:
            return invalid
        # Só a própria sessão: nunca encerrar a de outra conta.
        if str(token.payload.get(jwt_settings.USER_ID_CLAIM)) != str(request.user.pk):
            return invalid
        token.blacklist()
        return Response(status=status.HTTP_204_NO_CONTENT)


class MeView(generics.RetrieveUpdateAPIView):
    """Dados da conta autenticada (GET) e edição parcial (PATCH)."""

    serializer_class = UserSerializer
    permission_classes = [IsAuthenticated]
    http_method_names = ["get", "patch", "head", "options"]

    def get_object(self):
        return self.request.user


class ChangePasswordView(APIView):
    """Troca a senha e encerra todas as sessões anteriores.

    - Access tokens antigos param de valer na hora (`CHECK_REVOKE_TOKEN`: o
      token carrega uma marca da senha, que muda).
    - Todos os refresh tokens da conta vão para a blacklist.
    - A resposta traz um par novo, para o aparelho atual continuar logado.
    """

    permission_classes = [IsAuthenticated]
    serializer_class = ChangePasswordSerializer
    throttle_scope = "auth_password"

    @extend_schema(request=ChangePasswordSerializer, responses={200: TokenPairSerializer})
    def post(self, request):
        serializer = ChangePasswordSerializer(data=request.data, context={"request": request})
        serializer.is_valid(raise_exception=True)
        user = request.user
        with transaction.atomic():
            user.set_password(serializer.validated_data["new_password"])
            user.save(update_fields=["password", "updated_at"])
            outstanding = OutstandingToken.objects.filter(user=user, blacklistedtoken__isnull=True)
            BlacklistedToken.objects.bulk_create(
                [BlacklistedToken(token=token) for token in outstanding],
                ignore_conflicts=True,
            )
        refresh = RefreshToken.for_user(user)
        return Response({"access": str(refresh.access_token), "refresh": str(refresh)})


class LegalDocumentView(generics.RetrieveAPIView):
    """Versão vigente dos termos de uso ou da política de privacidade."""

    serializer_class = LegalDocumentSerializer
    permission_classes = [AllowAny]
    authentication_classes = []

    def get_object(self):
        kind = self.kwargs["kind"]
        document = LegalDocument.current(kind) if kind in LegalDocumentKind.values else None
        if document is None:
            raise Http404
        return document
