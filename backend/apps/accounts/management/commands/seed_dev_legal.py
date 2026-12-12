"""Publica Termos de uso e Política de privacidade de DESENVOLVIMENTO.

    python manage.py seed_dev_legal

Sem uma versão vigente dos termos, o cadastro de contas fica bloqueado; num
banco novo de desenvolvimento, este comando publica textos provisórios para o
app poder ser usado sem passar pelo Django Admin.

- Só roda com DEBUG ativo (settings de desenvolvimento): nunca publica textos
  provisórios em produção.
- Idempotente: um tipo que já tem versão vigente é mantido como está.
- Nunca apaga nem edita documentos. Se a versão de desenvolvimento já existir
  desativada e nenhuma outra estiver vigente, ela é reativada.
"""

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from apps.accounts.models import LegalDocument, LegalDocumentKind

DEV_VERSION = "dev-1.0"

_AVISO = (
    "AVISO: este é um texto provisório do ambiente de DESENVOLVIMENTO do CareSync, "
    "um projeto acadêmico de demonstração. Ele não tem validade jurídica e deve ser "
    "substituído pelo texto definitivo antes de qualquer uso real do aplicativo."
)

DEV_CONTENT = {
    LegalDocumentKind.TERMOS: (
        "Termos de uso do CareSync (versão de desenvolvimento)\n\n"
        f"{_AVISO}\n\n"
        "1. O CareSync ajuda cuidadores e familiares a organizar o cuidado de uma "
        "pessoa: consultas, medicamentos, indicadores de saúde, alimentação e "
        "relatórios.\n"
        "2. Nesta versão de demonstração, use apenas dados fictícios. Não cadastre "
        "informações reais de saúde de nenhuma pessoa.\n"
        "3. O aplicativo não substitui orientação médica ou profissional de saúde.\n"
        "4. O ambiente de demonstração pode ser apagado ou reiniciado a qualquer "
        "momento, sem aviso."
    ),
    LegalDocumentKind.PRIVACIDADE: (
        "Política de privacidade do CareSync (versão de desenvolvimento)\n\n"
        f"{_AVISO}\n\n"
        "1. Os dados informados ficam no servidor de desenvolvimento em que o "
        "CareSync está rodando e servem apenas para demonstrar o aplicativo.\n"
        "2. Use apenas dados fictícios: não cadastre dados pessoais ou de saúde "
        "reais.\n"
        "3. Os dados não são compartilhados com terceiros e podem ser apagados a "
        "qualquer momento, junto com o ambiente de demonstração."
    ),
}


class Command(BaseCommand):
    help = (
        "Publica Termos de uso e Política de privacidade provisórios de desenvolvimento, "
        "só para os tipos que ainda não têm versão vigente."
    )

    def handle(self, *args, **options):
        if not settings.DEBUG:
            raise CommandError(
                "seed_dev_legal só roda em desenvolvimento (DEBUG ativo). "
                "Em produção, publique os textos definitivos pelo Django Admin."
            )

        for kind in LegalDocumentKind:
            with transaction.atomic():
                self._ensure(kind)

    def _ensure(self, kind):
        label = kind.label
        current = LegalDocument.current(kind)
        if current is not None:
            self.stdout.write(f"{label}: já configurado (versão vigente {current.version}).")
            return

        existing = LegalDocument.objects.filter(kind=kind, version=DEV_VERSION).first()
        if existing is not None:
            existing.is_active = True
            existing.save(update_fields=["is_active", "updated_at"])
            self.stdout.write(f"{label}: versão {DEV_VERSION} reativada.")
            return

        LegalDocument.objects.create(
            kind=kind, version=DEV_VERSION, content=DEV_CONTENT[kind], is_active=True
        )
        self.stdout.write(f"{label}: versão {DEV_VERSION} publicada (desenvolvimento).")
