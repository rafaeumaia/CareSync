"""Produção: tudo vem do ambiente; nada inseguro por padrão.

Variáveis obrigatórias: `DJANGO_SECRET_KEY`, `DJANGO_ALLOWED_HOSTS` e
`DATABASE_URL` (ver `.env.example`). Sem elas, o servidor não sobe.
"""

from .base import *  # noqa: F403
from .base import env

DEBUG = False
ALLOWED_HOSTS = env.list("DJANGO_ALLOWED_HOSTS")  # obrigatório

# Origens HTTPS aceitas nos formulários com CSRF (só o admin; a API usa JWT,
# sem cookies). Necessário quando o admin é acessado por um domínio
# diferente do host da requisição, ex.: atrás de proxy.
CSRF_TRUSTED_ORIGINS = env.list("DJANGO_CSRF_TRUSTED_ORIGINS", default=[])

# HTTPS. Atrás de proxy/load balancer que termina o TLS, o proxy informa o
# esquema original em `X-Forwarded-Proto`. Só ligue se o proxy SEMPRE
# define (ou sobrescreve) esse cabeçalho; senão um cliente poderia forjá-lo.
if env.bool("DJANGO_BEHIND_TLS_PROXY", default=True):
    SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
SECURE_SSL_REDIRECT = env.bool("DJANGO_SECURE_SSL_REDIRECT", default=True)

# HSTS: o navegador passa a exigir HTTPS no domínio. `preload` (lista dos
# navegadores) é difícil de desfazer: só ative com o domínio definitivo.
SECURE_HSTS_SECONDS = env.int("DJANGO_SECURE_HSTS_SECONDS", default=60 * 60 * 24 * 365)
SECURE_HSTS_INCLUDE_SUBDOMAINS = env.bool("DJANGO_SECURE_HSTS_INCLUDE_SUBDOMAINS", default=True)
SECURE_HSTS_PRELOAD = env.bool("DJANGO_SECURE_HSTS_PRELOAD", default=False)
if not SECURE_HSTS_PRELOAD:
    # Decisão consciente (acima), não esquecimento: o `check --deploy` não avisa.
    SILENCED_SYSTEM_CHECKS = ["security.W021"]

SECURE_CONTENT_TYPE_NOSNIFF = True
SECURE_REFERRER_POLICY = "same-origin"
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True
X_FRAME_OPTIONS = "DENY"

# CORS: não há `django-cors-headers`. O app móvel não precisa de CORS (não
# é navegador); sem os cabeçalhos, nenhum site de outra origem lê a API.

# Documentação da API desligada, a menos que liberada explicitamente.
API_DOCS_ENABLED = env.bool("API_DOCS_ENABLED", default=False)

# Relatórios em PDF: o storage "default" (base.py) grava em `DJANGO_MEDIA_ROOT`,
# que em produção precisa ser um volume PERSISTENTE e privado (nunca servido
# por URL pública; o download é só pelo endpoint autenticado). Para um
# storage compatível com S3: instalar `django-storages[s3]` e trocar o alias
# "default" aqui, por exemplo:
# STORAGES["default"] = {
#     "BACKEND": "storages.backends.s3.S3Storage",
#     "OPTIONS": {"bucket_name": env("STORAGE_BUCKET"), "default_acl": "private",
#                 "querystring_auth": True},
# }
