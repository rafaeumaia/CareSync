"""Configuração comum a todos os ambientes do backend do CareSync.

Valores sensíveis e dependentes do ambiente vêm de variáveis de ambiente (ou
de um arquivo `.env` na raiz de `backend/`, nunca versionado). Cada ambiente
(`dev`, `test`, `prod`) importa este módulo e ajusta o que for preciso.
"""

from datetime import timedelta
from pathlib import Path

import environ

BASE_DIR = Path(__file__).resolve().parent.parent.parent

env = environ.Env()
environ.Env.read_env(BASE_DIR / ".env", overwrite=False)

SECRET_KEY = env("DJANGO_SECRET_KEY")
DEBUG = env.bool("DJANGO_DEBUG", default=False)
ALLOWED_HOSTS = env.list("DJANGO_ALLOWED_HOSTS", default=[])

# Aplicações ----------------------------------------------------------------
DJANGO_APPS = [
    "django.contrib.admin",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "django.contrib.messages",
    "django.contrib.staticfiles",
]
THIRD_PARTY_APPS = [
    "rest_framework",
    "rest_framework_simplejwt",
    "rest_framework_simplejwt.token_blacklist",
    "drf_spectacular",
]
LOCAL_APPS = [
    "apps.core",
    "apps.accounts",
    "apps.care",
    "apps.appointments",
    "apps.medications",
    "apps.health",
    "apps.nutrition",
    "apps.dashboard",
    "apps.reports",
]
INSTALLED_APPS = DJANGO_APPS + THIRD_PARTY_APPS + LOCAL_APPS

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"
ADMIN_URL = env("DJANGO_ADMIN_URL", default="admin/")
WSGI_APPLICATION = "config.wsgi.application"
ASGI_APPLICATION = "config.asgi.application"

TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ],
        },
    },
]

# Banco de dados (PostgreSQL) -----------------------------------------------
#
# Ex.: DATABASE_URL=postgres://caresync:senha@localhost:5432/caresync
DATABASES = {"default": env.db("DATABASE_URL")}
DATABASES["default"]["CONN_MAX_AGE"] = env.int("DATABASE_CONN_MAX_AGE", default=60)
DATABASES["default"]["CONN_HEALTH_CHECKS"] = True
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# Contas e senhas ------------------------------------------------------------
#
# Definido antes da primeira migration do projeto (`accounts/0001_initial`).
AUTH_USER_MODEL = "accounts.User"

# Argon2 como hasher preferencial; os demais só verificam hashes antigos.
PASSWORD_HASHERS = [
    "django.contrib.auth.hashers.Argon2PasswordHasher",
    "django.contrib.auth.hashers.PBKDF2PasswordHasher",
    "django.contrib.auth.hashers.PBKDF2SHA1PasswordHasher",
    "django.contrib.auth.hashers.ScryptPasswordHasher",
]

# Mínimo de 8 caracteres, a mesma regra do cadastro no app.
AUTH_PASSWORD_VALIDATORS = [
    {"NAME": "django.contrib.auth.password_validation.UserAttributeSimilarityValidator"},
    {
        "NAME": "django.contrib.auth.password_validation.MinimumLengthValidator",
        "OPTIONS": {"min_length": 8},
    },
    {"NAME": "django.contrib.auth.password_validation.CommonPasswordValidator"},
    {"NAME": "django.contrib.auth.password_validation.NumericPasswordValidator"},
]

# Internacionalização --------------------------------------------------------
LANGUAGE_CODE = "pt-br"
TIME_ZONE = "America/Sao_Paulo"
USE_I18N = True
USE_TZ = True  # datas gravadas em UTC no banco

# Arquivos -------------------------------------------------------------------
#
# Arquivos enviados (ex.: PDFs de relatórios, numa etapa futura) ficam em
# armazenamento privado: em desenvolvimento, uma pasta local fora de qualquer
# URL pública; em produção, um storage compatível com S3, trocado só aqui
# (alias "default"), sem mudar o código das features.
STATIC_URL = "static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
MEDIA_ROOT = Path(env("DJANGO_MEDIA_ROOT", default=str(BASE_DIR / "media")))
STORAGES = {
    "default": {"BACKEND": "django.core.files.storage.FileSystemStorage"},
    "staticfiles": {
        "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage",
    },
}

# Relatórios: período máximo de um relatório, em dias. A geração do PDF é
# síncrona (dentro da requisição); o limite evita requisições longas demais.
REPORT_MAX_DAYS = env.int("REPORT_MAX_DAYS", default=366)

# Django REST Framework -------------------------------------------------------
#
# Seguro por padrão: tudo exige autenticação (JWT), salvo o que for liberado
# explicitamente (health check, textos legais, cadastro, login e refresh).
REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": [
        "rest_framework_simplejwt.authentication.JWTAuthentication",
    ],
    "DEFAULT_PERMISSION_CLASSES": [
        "rest_framework.permissions.IsAuthenticated",
    ],
    "DEFAULT_RENDERER_CLASSES": [
        "rest_framework.renderers.JSONRenderer",
    ],
    "DEFAULT_PARSER_CLASSES": [
        "rest_framework.parsers.JSONParser",
    ],
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    "TEST_REQUEST_DEFAULT_FORMAT": "json",
    # Limite de tentativas nas rotas sensíveis (`throttle_scope` de cada view).
    "DEFAULT_THROTTLE_CLASSES": ["rest_framework.throttling.ScopedRateThrottle"],
    "DEFAULT_THROTTLE_RATES": {
        "auth_login": env("THROTTLE_AUTH_LOGIN", default="10/min"),
        "auth_register": env("THROTTLE_AUTH_REGISTER", default="10/hour"),
        "auth_refresh": env("THROTTLE_AUTH_REFRESH", default="30/min"),
        "auth_password": env("THROTTLE_AUTH_PASSWORD", default="5/min"),
    },
    # Atrás de proxy/load balancer, quantos proxies confiáveis existem para
    # identificar o IP real do cliente no throttling.
    "NUM_PROXIES": env.int("DJANGO_NUM_PROXIES", default=None),
}

# JWT (djangorestframework-simplejwt) -------------------------------------------
#
# - access curto (15 min) e refresh de 14 dias, trocado a cada uso;
# - o refresh usado vai para a blacklist (rotação) e o logout também usa a
#   blacklist;
# - `CHECK_REVOKE_TOKEN`: o token carrega uma marca da senha; trocar a senha
#   invalida na hora os tokens emitidos antes.
SIMPLE_JWT = {
    "ACCESS_TOKEN_LIFETIME": timedelta(minutes=env.int("JWT_ACCESS_MINUTES", default=15)),
    "REFRESH_TOKEN_LIFETIME": timedelta(days=env.int("JWT_REFRESH_DAYS", default=14)),
    "ROTATE_REFRESH_TOKENS": True,
    "BLACKLIST_AFTER_ROTATION": True,
    "UPDATE_LAST_LOGIN": True,
    "ALGORITHM": "HS256",
    "SIGNING_KEY": env("JWT_SIGNING_KEY", default=SECRET_KEY),
    "AUTH_HEADER_TYPES": ("Bearer",),
    "USER_ID_FIELD": "id",
    "USER_ID_CLAIM": "user_id",
    "CHECK_REVOKE_TOKEN": True,
    "TOKEN_OBTAIN_SERIALIZER": "apps.accounts.serializers.LoginSerializer",
    "TOKEN_REFRESH_SERIALIZER": "apps.accounts.serializers.RefreshSerializer",
}

# OpenAPI (drf-spectacular) ----------------------------------------------------
API_DOCS_ENABLED = env.bool("API_DOCS_ENABLED", default=False)
SPECTACULAR_SETTINGS = {
    "TITLE": "CareSync API",
    "DESCRIPTION": "API do CareSync: contas de cuidadores e familiares, "
    "pessoas cuidadas e os dados de cuidado de cada uma.",
    "VERSION": "1.0.0",
    "SERVE_INCLUDE_SCHEMA": False,
    "SCHEMA_PATH_PREFIX": r"/api/v1",
    "COMPONENT_SPLIT_REQUEST": True,
    # Tipo da conta (onboarding) e papel no vinculo tem os mesmos valores.
    "ENUM_NAME_OVERRIDES": {"CareRoleEnum": "apps.care.models.CareRole.choices"},
}

# Logs -----------------------------------------------------------------------
#
# Só no console, sem corpo de requisições: dados de saúde e credenciais nunca
# devem ir para os logs.
LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {
        "simple": {"format": "{levelname} {asctime} {name} {message}", "style": "{"},
    },
    "handlers": {
        "console": {"class": "logging.StreamHandler", "formatter": "simple"},
    },
    "root": {"handlers": ["console"], "level": env("DJANGO_LOG_LEVEL", default="INFO")},
}
