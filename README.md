# CareSync

**Cuidar com organização.** O CareSync é uma plataforma de apoio à gestão do
cuidado de idosos. Familiares e cuidadores usam o aplicativo para acompanhar,
num só lugar:

- 👵 **pessoas cuidadas** (perfil, condições de saúde, contatos de emergência);
- 📅 **consultas**;
- 💊 **medicamentos**, com horários e lembretes;
- 📈 **indicadores de saúde**;
- 🍽️ **alimentação** e 💧 **hidratação**;
- 📄 **relatórios** em PDF.

A conta é de quem cuida: cuidador profissional, cuidador familiar ou
responsável. **O idoso não precisa ter uma conta própria.** Ele é cadastrado
como "pessoa cuidada" dentro da conta de quem cuida.

---

## 🧰 Tecnologias

| Parte | Tecnologia | Versão usada no projeto |
| --- | --- | --- |
| App mobile (Android e iOS) | Flutter / Dart | 3.47.2 / 3.13.2 |
| API (backend) | Python | 3.14.7 |
| | Django | 5.2.19 |
| | Django REST Framework | 3.18.3 |
| Banco de dados | PostgreSQL | 18.6 |

As versões das bibliotecas estão fixadas em `backend/requirements/` (Python) e
`mobile/pubspec.lock` (Flutter).

## 📁 Estrutura

```text
CareSync/
├── backend/              API Django + Django REST Framework
│   ├── apps/             módulos (contas, pessoas cuidadas, consultas, medicamentos...)
│   ├── config/           configurações (dev, test, prod)
│   ├── requirements/     dependências Python com versões fixadas
│   ├── scripts/          ajudante do setup (dev_setup.py) e SQL opcional
│   └── .env.example      modelo de configuração local
├── mobile/               app Flutter (Android e iOS)
├── scripts/windows/      lógica do setup.bat e do start.bat (PowerShell)
├── docs/                 documentação (guia de instalação no Windows)
├── setup.bat             instala/configura o ambiente de desenvolvimento
├── start.bat             inicia a API e o app no emulador
└── README.md
```

---

## 🚀 Instalação rápida no Windows

> **Primeira vez?** Siga o
> **[📖 Guia completo de instalação no Windows](docs/INSTALL_WINDOWS.md)**,
> que vai do computador novo até o app rodando no emulador.

```bat
git clone https://github.com/rafaeumaia/CareSync.git
cd CareSync
setup.bat
```

Com um emulador Android criado (ou aberto):

```bat
start.bat
```

O que esperar:

1. **`setup.bat`** verifica Python, PostgreSQL, Git, Flutter e Android. Ele
   oferece instalar o que faltar, sempre perguntando antes e na versão do
   projeto. Depois prepara o backend, o banco, os textos legais de
   desenvolvimento e as dependências do app. Pode ser executado de novo
   sem riscos.
2. **Android Studio (manual, só na primeira vez):** conclua o assistente
   inicial, que instala o Android SDK, e crie um emulador no Device Manager.
   O guia mostra o passo a passo.
3. **`start.bat`** confere o banco, abre a API numa janela própria e roda o
   app no emulador. Se nenhum emulador estiver aberto, ele oferece abrir um
   que já exista.
4. No app, toque em **Criar conta** e depois em **Adicionar pessoa
   cuidada**.

> **Importante:** o `setup.bat` **não** atualiza programas já instalados
> (nada de `flutter upgrade`, `flutter pub upgrade` ou upgrades do WinGet).
> Ele também não apaga nem recria bancos e usuários, não altera BIOS ou
> virtualização e não mexe no PATH do sistema.

Passos que continuam manuais na primeira vez:

- [ ] **Android Studio:** concluir o assistente inicial e criar um emulador
  (AVD).
- [ ] **Senha do PostgreSQL:** só se o usuário/banco `caresync` ainda não
  existirem. Nesse caso, o setup pede a senha do superusuário `postgres`
  definida na instalação do PostgreSQL. Essa senha não é salva.
- [ ] **Licenças do Android SDK:** aceitar, se o setup perguntar.

Os **Termos de uso** e a **Política de privacidade** são exigidos pelo
cadastro. O setup os publica automaticamente em versões provisórias de
desenvolvimento, com `python manage.py seed_dev_legal`, e só quando ainda não
existe uma versão vigente. Não é preciso entrar no Django Admin para
cadastrar uma conta. Em produção, publique os textos definitivos pelo admin.

> **Ambiente de desenvolvimento:** `setup.bat` e `start.bat` preparam um
> ambiente **local de desenvolvimento**. Eles não fazem deploy de produção.

---

## 📚 Mais documentação

- [📖 Guia completo de instalação no Windows](docs/INSTALL_WINDOWS.md):
  passo a passo, execução manual, dados de demonstração e solução de
  problemas.
- [Backend](backend/README.md): comandos do Django, testes e configuração por
  ambiente.
- [Especificação do projeto](PROJECT_SPEC.md): telas, navegação e decisões de
  produto.

Os scripts ficam em `scripts/windows/` (PowerShell) e
`backend/scripts/dev_setup.py`.
