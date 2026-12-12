# CareSync

App de apoio a cuidadores e familiares: `backend/` (Django + DRF + PostgreSQL)
e `mobile/` (Flutter, Android e iOS).

## Rodar no Windows (ambiente de desenvolvimento)

1. Clone ou baixe o projeto e abra a pasta.
2. Execute **`setup.bat`** (duplo clique ou no terminal). Ele verifica tudo,
   oferece instalar o que faltar (sempre perguntando e na versão do projeto)
   e prepara backend, banco e app. Pode ser executado de novo sem riscos.
3. Abra um emulador Android (Android Studio > Device Manager), ou deixe o
   `start.bat` abrir um já criado.
4. Execute **`start.bat`**: inicia a API numa janela própria e roda o app.

Versões usadas pelo projeto:

| Ferramenta | Versão |
| --- | --- |
| Python | 3.14.7 |
| Django / DRF | 5.2.19 / 3.18.3 (`backend/requirements/`) |
| PostgreSQL | 18.6 |
| Flutter / Dart | 3.47.2 / 3.13.2 (`mobile/pubspec.lock`) |

O que o `setup.bat` **não** faz: atualizar programas já instalados
(`flutter upgrade`, `pub upgrade`, upgrades do WinGet), apagar ou recriar
bancos e usuários, alterar BIOS/virtualização ou o PATH do sistema.

Passos que continuam manuais na primeira vez:

- **Android Studio**: concluir o assistente inicial (baixa o Android SDK) e
  criar um emulador (AVD) no Device Manager.
- **Senha do PostgreSQL**: se o usuário/banco `caresync` ainda não existirem,
  o setup pede a senha do superusuário `postgres` definida na instalação
  (não é salva).

Os Termos de uso e a Política de privacidade (exigidos pelo cadastro) são
publicados automaticamente pelo setup em versões provisórias de
desenvolvimento (`python manage.py seed_dev_legal`), só se ainda não houver
uma versão vigente. Para produção, publique os textos definitivos pelo admin.

Detalhes do backend: `backend/README.md`. Os scripts ficam em
`scripts/windows/` (PowerShell) e `backend/scripts/dev_setup.py`.
