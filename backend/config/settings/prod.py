"""Produção: tudo vem do ambiente; nada inseguro por padrão."""

from .base import *  # noqa: F403
from .base import env

DEBUG = False
ALLOWED_HOSTS = env.list("DJANGO_ALLOWED_HOSTS")  # obrigatório

# HTTPS atrás de proxy/load balancer.
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
SECURE_SSL_REDIRECT = env.bool("DJANGO_SECURE_SSL_REDIRECT", default=True)
SECURE_HSTS_SECONDS = env.int("DJANGO_SECURE_HSTS_SECONDS", default=60 * 60 * 24 * 365)
SECURE_HSTS_INCLUDE_SUBDOMAINS = True
SECURE_HSTS_PRELOAD = True
SECURE_CONTENT_TYPE_NOSNIFF = True
SECURE_REFERRER_POLICY = "same-origin"
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True
X_FRAME_OPTIONS = "DENY"

# Documentação da API desligada, a menos que liberada explicitamente.
API_DOCS_ENABLED = env.bool("API_DOCS_ENABLED", default=False)

# Storage compatível com S3: ao escolher o fornecedor, instalar
# `django-storages[s3]` e trocar o alias "default" aqui, por exemplo:
# STORAGES["default"] = {
#     "BACKEND": "storages.backends.s3.S3Storage",
#     "OPTIONS": {"bucket_name": env("STORAGE_BUCKET"), "default_acl": "private",
#                 "querystring_auth": True},
# }
