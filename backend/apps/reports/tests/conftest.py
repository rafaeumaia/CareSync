# Mesmas contas e pessoas cuidadas dos testes de `care` (A gestora de Maria,
# B gestor de José, C membro comum de Maria).
import io

from pypdf import PdfReader

from apps.care.tests.conftest import (  # noqa: F401
    client_a,
    client_b,
    client_member,
    jose,
    maria,
    member,
    user_a,
    user_b,
)


def pdf_text(content):
    """Texto de todas as páginas de um PDF."""
    reader = PdfReader(io.BytesIO(content))
    return "\n".join(page.extract_text() for page in reader.pages)


def pdf_pages(content):
    return len(PdfReader(io.BytesIO(content)).pages)
