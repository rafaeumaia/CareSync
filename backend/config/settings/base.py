"""Configuração comum a todos os ambientes do backend do CareSync.

Valores sensíveis e dependentes do ambiente vêm de variáveis de ambiente (ou
de um arquivo `.env` na raiz de `backend/`, nunca versionado). Cada ambiente
(`dev`, `test`, `prod`) importa este módulo e ajusta o que for preciso.
"""

from pathlib import Path

import environ

BASE_DIR = Path(__file__).resolve().parent.parent.parent

env = environ.Env()
environ.Env.read_env(BASE_DIR / ".env", overwrite=False)

SECRET_KEY = env("DJANGO_SECRET_KEY")
DEBUG = env.bool("DJANGO_DEBUG", default=False)
ALLOWED_HOSTS = env.list("DJANGO_ALLOWED_HOSTS", default=[])

# Aplicações ----------------------------------------------------------------
#
# IMPORTANTE: nenhuma migration deve ser aplicada antes de existir o
# `accounts.User` customizado (`AUTH_USER_MODEL`), criado na próxima etapa em
# `accounts/0001_initial`. Só então rodar `makemigrations` e `migrate` pela
# primeira vez; trocar o modelo de usuário com o banco já migrado não é
# suportado pelo Django.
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
    "drf_spectacular",
]
LOCAL_APPS = [
    "apps.core",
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

# Django REST Framework -------------------------------------------------------
#
# Seguro por padrão: tudo exige autenticação, salvo o que for liberado
# explicitamente (ex.: health check). Enquanto não há autenticação (JWT entra
# na etapa de contas), nenhuma requisição é autenticada.
REST_FRAMEWORK = {
    "DEFAULT_AUTHENTICATION_CLASSES": [],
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
