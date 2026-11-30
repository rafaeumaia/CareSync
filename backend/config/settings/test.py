"""Testes automatizados (pytest-django cria e apaga o banco `test_<nome>`)."""

from .base import *  # noqa: F403

DEBUG = False
ALLOWED_HOSTS = ["testserver", "localhost"]
API_DOCS_ENABLED = True

# Arquivos dos testes numa pasta temporária, nunca na `media/` de desenvolvimento.
import tempfile  # noqa: E402

MEDIA_ROOT = tempfile.mkdtemp(prefix="caresync-test-media-")
