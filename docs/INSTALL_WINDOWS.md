# Instalação do CareSync no Windows

Este guia leva você de um **computador novo** até o **CareSync rodando num
emulador Android**, usando os scripts `setup.bat` e `start.bat` do projeto.

> **Este processo prepara um ambiente de desenvolvimento local.** Ele não é
> um deploy de produção (veja [Desenvolvimento x produção](#-desenvolvimento-x-produção)).

```text
Baixar o projeto
       ↓
Executar setup.bat
       ↓
Configurar Android Studio
       ↓
Criar emulador Android
       ↓
Executar start.bat
       ↓
Criar conta
       ↓
CareSync funcionando
```

## Sumário

1. [Antes de começar](#-antes-de-começar)
2. [Baixar o projeto](#-baixar-o-projeto)
3. [Executar o setup.bat](#️-executar-o-setupbat)
4. [O que o setup faz](#-o-que-o-setup-faz)
5. [Programas ausentes](#-programas-ausentes)
6. [PostgreSQL](#️-postgresql)
7. [Configurando o Android Studio pela primeira vez](#-configurando-o-android-studio-pela-primeira-vez)
8. [Licenças do Android](#-licenças-do-android)
9. [Iniciando o sistema](#️-iniciando-o-sistema)
10. [Primeiro acesso](#-primeiro-acesso)
11. [Dados de demonstração (opcional)](#-dados-de-demonstração-opcional)
12. [Executando sem start.bat](#-executando-sem-startbat)
13. [VS Code](#-vs-code)
14. [Como saber que deu certo?](#-como-saber-que-deu-certo)
15. [Solução de problemas](#️-solução-de-problemas)
16. [Desenvolvimento x produção](#-desenvolvimento-x-produção)

---

## ✅ Antes de começar

| Requisito | Detalhe |
| --- | --- |
| Sistema | Windows 10 ou 11, **64 bits** |
| Espaço livre | ~10 GB (Flutter, Android SDK e emulador). O setup avisa se houver menos. |
| Internet | Para baixar programas e dependências |
| Virtualização | Ativada na BIOS (VT-x/AMD-V), necessária para o emulador Android |
| WinGet | Recomendado. Já vem no Windows 10/11 atualizado ("Instalador de Aplicativo" da Microsoft Store). Sem ele, o que faltar precisa ser instalado manualmente. |

Programas usados pelo projeto (o setup verifica todos):

| Programa | Versão do projeto | Para quê |
| --- | --- | --- |
| Git | qualquer versão recente | baixar o projeto; o Flutter também depende dele |
| Python | 3.14.7 | executar a API (Django) |
| PostgreSQL | 18.6 | banco de dados da API |
| Flutter / Dart | 3.47.2 / 3.13.2 | compilar e executar o app |
| Android Studio | atual | Android SDK, emulador e o Java (JDK) usado pelo Flutter |

Você **não** precisa instalar tudo isso antes. O `setup.bat` verifica cada
item e oferece instalar o que faltar (veja [Programas ausentes](#-programas-ausentes)).

---

## 📥 Baixar o projeto

Com o Git instalado, abra o **Prompt de Comando** (ou o Terminal do Windows)
na pasta onde quer guardar o projeto:

```bat
git clone https://github.com/rafaeumaia/CareSync.git
cd CareSync
```

Sem o Git, use **Code > Download ZIP** na página do GitHub e extraia o
arquivo. O Git ainda será necessário depois, porque o Flutter depende dele.
O setup oferece instalá-lo.

> **Dica:** prefira uma pasta com caminho curto e sem caracteres especiais
> (por exemplo, `C:\projetos\CareSync`).

---

## ⚙️ Executar o setup.bat

Na pasta do projeto, dê **duplo clique em `setup.bat`** ou execute no
terminal:

```bat
setup.bat
```

O setup mostra cada verificação de forma clara:

```text
=== Python ===
[OK] Python 3.14.7 (...)
```

- `[OK]`: está tudo certo.
- `[AVISO]`: funciona, mas merece atenção (por exemplo, uma versão diferente
  da usada pelo projeto).
- `[ERRO]`: precisa ser resolvido. O setup explica o que fazer.

Ao final aparece um **Resumo** com todos os avisos e erros e os **próximos
passos**. Com duplo clique, a janela espera uma tecla antes de fechar.

> **Pode executar quantas vezes quiser.** O que já está pronto é mantido. O
> caminho normal é: rodar o setup, resolver o que ele apontar e rodar de novo.

---

## 🔍 O que o setup faz

O `setup.bat` chama `scripts/windows/setup.ps1`, que executa as etapas
abaixo, nesta ordem.

### Verificações do computador

| Componente | O que o setup faz | Pode instalar? |
| --- | --- | --- |
| Windows | Confere se é 64 bits e o espaço livre em disco | — |
| WinGet | Verifica se está disponível | — |
| Git | Verifica | ✅ Pergunta e instala pelo WinGet (versão estável atual) |
| Python | Procura Python 3.14, e depois qualquer outro | ✅ Pergunta e instala **exatamente o 3.14.7** pelo WinGet |
| PostgreSQL (`psql`) | Procura no PATH e nas pastas padrão de instalação | ✅ Pergunta e abre o instalador **18.6** pelo WinGet (modo interativo) |
| Serviço do PostgreSQL | Verifica se está em execução | Pergunta se deve iniciá-lo, caso esteja parado (pode exigir administrador) |
| Flutter | Procura no PATH e em pastas comuns, e lê a versão | ✅ Pergunta e baixa o **arquivo oficial do Flutter 3.47.2**, conferido por SHA-256, em `C:\src\flutter` |
| Android Studio | Verifica | ✅ Pergunta e abre o instalador pelo WinGet (modo interativo) |
| Android SDK | Verifica (`ANDROID_HOME`, `ANDROID_SDK_ROOT` ou a pasta padrão) | ❌ Instalado pelo assistente do Android Studio |
| Java (JDK) | Verifica (`JAVA_HOME`, JDK do Android Studio ou PATH) | ❌ O Flutter usa o JDK que vem com o Android Studio |
| `adb` | Verifica (Android SDK Platform-Tools) | ❌ Vem com o Android SDK |
| Command-line Tools | Verifica (necessárias para aceitar licenças) | ❌ Instaladas pelo SDK Manager do Android Studio |
| Emuladores (AVD) | Lista os emuladores criados | ❌ Criados no Android Studio |

### Preparação do projeto

| Etapa | O que acontece |
| --- | --- |
| Ambiente virtual Python | Cria `backend\.venv` **só se não existir**. Uma pasta existente nunca é recriada. |
| Dependências do backend | `pip install -r requirements.txt` com as versões fixadas do projeto. O pip não é atualizado. |
| `backend\.env` | Se não existir, é copiado de `backend\.env.example` com uma `DJANGO_SECRET_KEY` aleatória nova. Um `.env` existente **nunca** é alterado. |
| Banco PostgreSQL | Testa a conexão do `DATABASE_URL`. Se o usuário ou o banco não existirem, oferece criá-los (veja [PostgreSQL](#️-postgresql)). |
| Migrations | `manage.py migrate` cria e atualiza as tabelas. |
| Termos de uso e Política de privacidade | `manage.py seed_dev_legal` publica versões **de desenvolvimento**, só se ainda não houver uma vigente. |
| Administrador do Django | Se não existir, **pergunta** se você quer criar um (opcional; não é necessário para usar o app). |
| Dependências do app | `flutter pub get --enforce-lockfile` usa exatamente as versões do `mobile/pubspec.lock` e nunca o altera. |
| Flutter Doctor | Mostra o resultado de `flutter doctor` e, se houver licenças pendentes, oferece aceitá-las. |
| Aparelhos | Lista os emuladores/aparelhos Android conectados (`flutter devices` e `adb devices`). |

---

## 📦 Programas ausentes

Quando um programa está ausente, o setup:

1. mostra `[ERRO]` (ou `[AVISO]`) explicando o que falta e qual versão o
   projeto usa;
2. se o WinGet estiver disponível, **pergunta** se deve instalar,
   esperando `S` ou `N` (Enter vazio = não);
3. se você recusar, ou se não houver WinGet, mostra o link de download e
   segue com as outras etapas que não dependem daquele programa.

Regras que o setup sempre segue:

- **Nunca substitui, remove ou atualiza** versões já instaladas. Se você tem
  outro Python, por exemplo o 3.13, o 3.14.7 é instalado **ao lado** dele,
  e só se você aceitar.
- **Nunca instala "a versão mais nova" por acaso.** Python e PostgreSQL são
  instalados na versão exata do projeto. O Flutter é baixado na versão exata
  3.47.2, do arquivo oficial, com conferência do SHA-256.
- **Nunca executa** `flutter upgrade`, `flutter pub upgrade` ou upgrades do
  WinGet.
- Se o Flutter instalado for de outra versão (com Dart 3.13.2 ou mais novo),
  o setup mostra um `[AVISO]` e continua sem mudar nada. Se for antigo
  demais para o app, mostra `[ERRO]` e explica como instalar o 3.47.2.
- Se o Flutter estiver fora do PATH, o setup **pergunta** se deve adicionar
  a pasta `bin` ao PATH **do seu usuário**. O PATH do sistema não é alterado.

> **Observação:** depois de instalar um programa, feche a janela e execute o
> `setup.bat` de novo, se o próprio setup pedir. Alguns programas só aparecem
> no PATH em um terminal novo.

---

## 🗄️ PostgreSQL

O **PostgreSQL** é o banco de dados onde a API do CareSync guarda contas,
pessoas cuidadas, medicamentos e todos os outros dados.

### Instalação

Se o PostgreSQL não for encontrado, o setup oferece instalar a versão 18.6
pelo WinGet. O **instalador oficial abre em modo interativo**:

- defina uma senha para o superusuário **`postgres`** e **guarde-a**;
- mantenha a porta padrão **5432**;
- os demais itens podem ficar no padrão.

> Alternativa com Docker: dentro de `backend\`, `docker compose up -d db`
> sobe um PostgreSQL 18 com as mesmas credenciais do `.env.example`.

### Usuário e banco do CareSync

A API se conecta usando o `DATABASE_URL` do arquivo `backend\.env`. O valor
de exemplo, copiado do `.env.example`, é:

```text
DATABASE_URL=postgres://caresync:caresync@localhost:5432/caresync
```

Ou seja: usuário `caresync`, senha `caresync`, banco `caresync`, no
PostgreSQL local.

> **Importante:** essas são **credenciais de desenvolvimento**, públicas no
> repositório e válidas só para o seu computador. Nunca use esses valores em
> um servidor real. Em produção, as credenciais são definidas no ambiente do
> servidor e não ficam no repositório.

### O que o setup faz com o banco

1. Testa a conexão com o `DATABASE_URL`. Se funcionar, mostra
   `[OK] Banco 'caresync' acessível...` e segue.
2. Se o PostgreSQL não responder, avisa que o serviço pode estar parado.
3. Se o usuário ou o banco ainda não existirem (situação normal numa
   instalação nova), o setup **pede um superusuário do PostgreSQL**
   (normalmente `postgres`) e **a senha definida na instalação**:
   - a senha **não aparece** enquanto você digita;
   - a senha **não é salva** em lugar nenhum;
   - são permitidas 3 tentativas;
   - isso só acontece com PostgreSQL local (`localhost`).
4. Com essa permissão, cria **somente o que falta**:
   - o usuário `caresync` (com permissão de login e `CREATEDB`, usada pelos
     testes automatizados);
   - o banco `caresync` (UTF-8, dono `caresync`).

Garantias:

- ❌ Nenhum banco é apagado ou recriado (não há `DROP DATABASE`).
- ❌ Um usuário que já existe não é alterado. Se a senha dele for diferente
  da senha do `.env`, o setup avisa e para, sem mudar nada (veja
  [Banco de dados não conecta](#banco-de-dados-não-conecta)).

---

## 📱 Configurando o Android Studio pela primeira vez

Esta é a principal etapa manual. O Android Studio instala o **Android SDK**,
o **emulador** e o **Java (JDK)** que o Flutter usa para compilar o app.

> Os nomes de menus e botões abaixo correspondem às versões recentes do
> Android Studio e **podem variar um pouco** de uma versão para outra.

### 1. Instalar

Se o Android Studio não estiver instalado, o `setup.bat` oferece instalar
pelo WinGet. Também é possível baixá-lo em
<https://developer.android.com/studio>.

### 2. Concluir o assistente inicial

1. Abra o **Android Studio**.
2. Se perguntar sobre importar configurações, escolha não importar.
3. No assistente de configuração (**Setup Wizard**), clique em **Next**.
4. Em **Install Type**, escolha **Standard**.
5. Na tela de licenças, aceite cada uma (**Accept**) e clique em **Finish**.
6. Aguarde o download dos componentes (Android SDK, Platform-Tools,
   Emulator). Pode levar vários minutos.
7. Ao terminar, aparece a tela de boas-vindas (**Welcome to Android Studio**).

### 3. Instalar as Command-line Tools

Elas são usadas para aceitar as licenças pelo terminal (`flutter doctor
--android-licenses`). Se o setup avisar que estão ausentes:

1. Na tela de boas-vindas: **More Actions > SDK Manager**. Com um projeto
   aberto: **Settings > Languages & Frameworks > Android SDK**.
2. Abra a aba **SDK Tools**.
3. Marque **Android SDK Command-line Tools (latest)** e clique em **Apply**.

### 4. Criar um emulador (AVD)

1. Na tela de boas-vindas: **More Actions > Virtual Device Manager**. Com um
   projeto aberto: **View > Tool Windows > Device Manager**.
2. Clique em **+** / **Create Virtual Device**.
3. Na categoria **Phone**, escolha um aparelho **Pixel** (qualquer modelo
   recente) e clique em **Next**.
4. Escolha uma **imagem de sistema** (system image):
   - prefira uma versão **recente** do Android, com arquitetura **x86_64**
     (a recomendada pelo Android Studio);
   - o app exige no mínimo **Android 7.0 (API 24)**, então qualquer imagem
     recente serve;
   - se a imagem tiver um ícone de download, clique nele e aguarde.
5. Clique em **Next** e depois em **Finish**.

> **Observação:** o SDK de compilação que o projeto usa (definido pelo
> Flutter na configuração Android do app) é baixado automaticamente pelo
> Gradle na primeira compilação, desde que as licenças estejam aceitas. Não é
> preciso escolher a mesma versão para o emulador.

### 5. Iniciar o emulador

No **Device Manager**, clique no botão **▶ (Start)** ao lado do emulador. A
primeira inicialização é mais lenta.

Você também pode deixar o emulador fechado: o `start.bat` oferece abrir um
emulador já criado.

Depois de configurar o Android Studio, **execute o `setup.bat` de novo**. Ele
deve mostrar `[OK]` para Android SDK, `adb` e o emulador criado.

---

## 📜 Licenças do Android

O Android SDK exige que você aceite licenças de uso. Se houver licenças
pendentes, o `setup.bat` mostra:

```text
[AVISO] Há licenças do Android SDK não aceitas (o build pode falhar ao baixar componentes).
Revisar e aceitar as licenças agora (responda "y" a cada uma)? [S/N]
```

Responda `S` e depois `y` para cada licença.

Para fazer isso manualmente, num terminal novo:

```bat
flutter doctor --android-licenses
```

E confira:

```bat
flutter doctor
```

> Se aparecer um erro dizendo que as **cmdline-tools** estão ausentes,
> instale-as antes (veja
> [Instalar as Command-line Tools](#3-instalar-as-command-line-tools)).

---

## ▶️ Iniciando o sistema

Depois do setup, e de preferência com o emulador aberto, execute:

```bat
start.bat
```

O que o `start.bat` faz (`scripts/windows/start.ps1`):

1. **Confere a instalação.** Se `backend\.venv`, `backend\.env` ou o Flutter
   estiverem faltando, pede para executar o `setup.bat`.
2. **Verifica o banco** do `DATABASE_URL`. Se o PostgreSQL não responder e o
   serviço estiver parado, pergunta se deve iniciá-lo.
3. **Verifica as migrations.** Se houver migrations pendentes (por exemplo,
   depois de atualizar o código), pergunta se deve aplicá-las.
4. **Inicia a API Django** numa **janela separada**, chamada
   **"CareSync - API"** (`manage.py runserver 8000`), e espera ela responder
   em `http://127.0.0.1:8000/api/v1/health/`. Se a API já estiver rodando, ela
   é reaproveitada.
5. **Encontra o dispositivo Android:**
   - usa o emulador/aparelho já conectado (se houver mais de um, pergunta qual);
   - se não houver nenhum, oferece **abrir um emulador já criado** e espera
     o Android terminar de iniciar.
6. **Configura a URL da API:**
   - no **emulador**, o app já usa por padrão `http://10.0.2.2:8000/api/v1/`;
   - num **celular físico** (USB), executa `adb reverse tcp:8000 tcp:8000` e
     passa `API_BASE_URL=http://127.0.0.1:8000/api/v1/` ao app.
7. **Roda o app** com `flutter run` **na janela do próprio start.bat**. A
   primeira compilação leva alguns minutos.

As janelas ficam assim:

| Janela | Conteúdo |
| --- | --- |
| **CareSync - API** | Logs do Django (requisições, erros). Feche-a para parar a API. |
| **start.bat** | Logs do Flutter. Teclas: `r` = hot reload, `R` = hot restart, `q` = encerrar o app. |

Ao sair do app com `q`, a API continua rodando na janela dela.

---

## 👤 Primeiro acesso

Fluxo completo numa máquina nova:

1. `setup.bat`
2. Android Studio: assistente inicial e criação do emulador
3. `start.bat`
4. O CareSync abre no emulador
5. **Criar conta**
6. **Adicionar pessoa cuidada**
7. Usar as funcionalidades

### Criar a conta

1. Passe pelas telas de apresentação (ou toque em **Pular**).
2. Na tela de login, toque em **Criar conta**.
3. **Passo 1 de 2:** escolha o perfil: **Cuidador Profissional**,
   **Cuidador Familiar** ou **Responsável**.
4. **Passo 2 de 2:** preencha nome, e-mail, telefone (com DDD) e senha
   (mínimo de 8 caracteres). Marque **Aceito os termos de uso e política de
   privacidade**. Os links abrem cada texto.
5. Toque em **Cadastrar** e depois em **Ir para o login**.
6. Entre com o e-mail e a senha.

### Cadastrar a pessoa cuidada

Com a conta criada, toque em **Adicionar pessoa cuidada** e informe os dados
do idoso. Ele **não precisa ter conta**. A partir daí, consultas,
medicamentos, indicadores, alimentação, hidratação e relatórios ficam
vinculados a essa pessoa.

### Termos de uso e Política de privacidade

O cadastro exige uma versão vigente dos Termos de uso. O setup já os prepara
com:

```bat
cd backend
.venv\Scripts\python.exe manage.py seed_dev_legal
```

Por isso **não é preciso entrar no Django Admin** só para o cadastro
funcionar. O comando:

- publica os Termos e a Política somente se ainda não houver versão vigente
  (versão `dev-1.0`);
- nunca apaga nem altera textos já publicados;
- só roda em desenvolvimento (`DEBUG` ativo).

> **Importante:** esses textos são **provisórios, para desenvolvimento
> acadêmico/demonstração**. Eles não têm validade jurídica e não substituem
> documentos legais de produção.

---

## 🎭 Dados de demonstração (opcional)

Para apresentações, o comando `seed_demo` cria uma **pessoa cuidada fictícia**
("Maria da Silva Santos") com consultas, medicamentos, tomadas, indicadores,
alimentação, hidratação e contatos de emergência.

1. Crie sua conta pelo app primeiro. O comando **não cria usuários**.
2. Na pasta do projeto:

```bat
cd backend
.venv\Scripts\python.exe manage.py seed_demo --email seu-email@exemplo.com
```

Use o e-mail da conta que você criou.

- É **opcional**.
- Todos os nomes, telefones e valores são **inventados**. Não os confunda
  com dados reais.
- Pode ser executado de novo: ele recria apenas os dados de cuidado da pessoa
  de demonstração. Outras pessoas cuidadas da conta não são tocadas, e
  relatórios já gerados são mantidos.

---

## 🔧 Executando sem start.bat

Para entender o que acontece por baixo, ou rodar cada parte separadamente.
Pressupõe que o `setup.bat` já foi executado uma vez.

### Backend (API)

Num terminal, na pasta do projeto:

```bat
cd backend
.venv\Scripts\python.exe manage.py runserver
```

A API fica em `http://127.0.0.1:8000`. É o mesmo que o `start.bat` faz.

> **Por que não `0.0.0.0`?** No emulador, o endereço `10.0.2.2` aponta para o
> `127.0.0.1` do seu computador, então `runserver` já basta. Usar
> `runserver 0.0.0.0:8000` expõe a API para a rede local e **não** é
> necessário para o emulador.

Outros comandos úteis (dentro de `backend\`):

```bat
.venv\Scripts\python.exe manage.py migrate
.venv\Scripts\python.exe manage.py createsuperuser
.venv\Scripts\python.exe -m pytest
```

Mais detalhes em [backend/README.md](../backend/README.md).

### App (Flutter)

Com a API rodando e o emulador aberto, em **outro** terminal:

```bat
cd mobile
flutter run
```

O app usa por padrão `http://10.0.2.2:8000/api/v1/`, então o comando acima
equivale a:

```bat
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1/
```

Com mais de um aparelho conectado, escolha o alvo com `-d`, por exemplo
`flutter run -d emulator-5554` (`flutter devices` lista os IDs).

> **Por que `10.0.2.2` e não `localhost`?** Dentro do emulador, `localhost` é
> o próprio emulador (o "celular"), não o seu computador. O emulador Android
> reserva o endereço especial `10.0.2.2` para chegar ao computador onde ele
> está rodando.

**Celular físico via USB:** redirecione a porta e informe a URL, como faz o
`start.bat`. O `adb` costuma não estar no PATH; ele fica em
`%LOCALAPPDATA%\Android\Sdk\platform-tools\`:

```bat
adb reverse tcp:8000 tcp:8000
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1/
```

---

## 🧩 VS Code

Ao abrir a pasta do projeto no VS Code, ele mostra a opção **Install
Recommended Extensions**, com base em `.vscode/extensions.json`:

| Extensão | ID | Uso |
| --- | --- | --- |
| Python | `ms-python.python` | backend |
| Pylance | `ms-python.vscode-pylance` | backend (análise de código) |
| Ruff | `charliermarsh.ruff` | backend (lint/formatação, regras de `backend/pyproject.toml`) |
| Dart | `Dart-Code.dart-code` | app |
| Flutter | `Dart-Code.flutter` | app |

São **recomendadas, não obrigatórias**: `setup.bat` e `start.bat` funcionam
sem VS Code e sem essas extensões.

---

## 🩺 Como saber que deu certo?

| O que verificar | Como |
| --- | --- |
| **Setup** | O **Resumo** no fim do `setup.bat` não tem itens `[ERRO]`. |
| **Banco** | O setup/start mostra `[OK] Banco 'caresync' acessível pelo usuário 'caresync'`. Para conferir avulso: `backend\.venv\Scripts\python.exe backend\scripts\dev_setup.py db` (na pasta do projeto). |
| **API** | Abra <http://127.0.0.1:8000/api/v1/health/> no navegador. A resposta deve ser `{"status":"ok","database":"ok"}`. Se vier `"database":"unavailable"`, a API está no ar, mas sem acesso ao banco. |
| **Emulador** | `flutter devices` lista o emulador (ex.: `emulator-5554`). Também: `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe devices` mostra o aparelho como `device`. |
| **Flutter** | A janela do `start.bat` mostra `Flutter run key commands.` e o app abre no emulador. |
| **Cadastro** | Os links dos termos e da política abrem o texto, e **Cadastrar** conclui com a mensagem de sucesso. |

---

## 🛠️ Solução de problemas

### `Python não encontrado`

**Motivo:** o Python não está instalado, ou só existe o atalho da Microsoft
Store, que o setup ignora.

**Solução:** aceite a instalação do Python 3.14.7 quando o setup perguntar.
Sem WinGet, instale o
[Python 3.14.7 (64 bits)](https://www.python.org/downloads/release/python-3147/)
e execute o `setup.bat` de novo.

### `Flutter não encontrado`

**Motivo:** o Flutter não está instalado, ou está numa pasta que o setup não
conhece.

**Solução:** aceite o download do Flutter 3.47.2 oferecido pelo setup. Ele
instala em `C:\src\flutter` e precisa do Git. Para instalar manualmente,
baixe a versão **3.47.2** em <https://docs.flutter.dev/install/archive>
(Windows, stable), extraia em `C:\src\flutter` e adicione `C:\src\flutter\bin`
ao PATH. **Não use `flutter upgrade`**, porque ele mudaria a versão.

### `PostgreSQL não encontrado`

**Motivo:** o PostgreSQL não está instalado.

**Solução:** aceite a instalação do PostgreSQL 18.6 pelo setup (instalador
interativo; guarde a senha do `postgres`). Também é possível instalar
manualmente em <https://www.postgresql.org/download/windows/> ou usar o
Docker (`docker compose up -d db` dentro de `backend\`).

### Banco de dados não conecta

Veja a mensagem exibida:

- **`PostgreSQL não responde em localhost:5432`:** o serviço está parado.
  Aceite iniciá-lo quando o setup/start perguntar, ou abra `services.msc`
  como administrador e inicie o serviço `postgresql-x64-18`.
- **`Não foi possível entrar no banco 'caresync'...`:** o usuário ou o banco
  ainda não existem. Execute o `setup.bat` e informe a senha do `postgres`
  quando pedida.
- **`O usuário 'caresync' existe, mas a senha do DATABASE_URL não confere`:**
  o usuário já existia com outra senha. Ajuste a senha no `DATABASE_URL` do
  arquivo `backend\.env` para a senha real desse usuário. O setup não altera
  usuários existentes.

### Nenhum dispositivo Android encontrado

**Motivo:** nenhum emulador aberto e nenhum emulador criado.

**Solução:** crie um emulador no Android Studio (veja
[Criar um emulador](#4-criar-um-emulador-avd)) e execute o `start.bat`. Ele
oferece abrir o emulador. Num celular físico, ative a **Depuração USB** nas
opções de desenvolvedor.

### `Android licenses not accepted`

**Motivo:** as licenças do Android SDK ainda não foram aceitas.

**Solução:** responda `S` quando o setup oferecer, ou execute
`flutter doctor --android-licenses` e responda `y` a cada licença. Se faltar
o componente cmdline-tools, instale-o pelo SDK Manager (veja
[Instalar as Command-line Tools](#3-instalar-as-command-line-tools)).

### `flutter doctor` apresenta erro

Para o CareSync importam apenas **Flutter** e **Android toolchain**. Itens
como **Visual Studio** (apps Windows), **Chrome** (web) ou Xcode (iOS) podem
ser ignorados. Para ver detalhes:

```bat
flutter doctor -v
```

### `start.bat` pede para executar `setup.bat`

**Motivo:** falta `backend\.venv`, `backend\.env` ou o Flutter.

**Solução:** execute o `setup.bat` e resolva os itens `[ERRO]` do resumo.

### Porta 8000 já está em uso

**Motivo:** outro programa está usando a porta 8000, ou uma API do CareSync
que não responde corretamente (por exemplo, sem acesso ao banco).

**Solução:** feche a janela "CareSync - API" antiga, se houver. Para
descobrir qual programa ocupa a porta:

```bat
netstat -ano | findstr :8000
```

O último número da linha é o **PID**. Encerre esse processo pelo Gerenciador
de Tarefas (aba **Detalhes**), se for seguro.

### Emulador Android não inicia

**Motivo:** quase sempre é a virtualização desativada.

**Solução:**

- ative a virtualização (**Intel VT-x** ou **AMD-V/SVM**) na BIOS/UEFI do
  computador;
- no Windows, abra **Ativar ou desativar recursos do Windows** e ative a
  **Plataforma do Hipervisor do Windows** (reinicie depois);
- confira se há espaço em disco e memória livres.

Os scripts **não alteram** BIOS, Hyper-V ou virtualização.

### API não conecta no emulador

**Motivo:** a API não está rodando, ou o app aponta para outro endereço.

**Solução:**

1. Confira a janela "CareSync - API" e abra
   <http://127.0.0.1:8000/api/v1/health/> no navegador do computador.
2. No emulador, a URL correta é `http://10.0.2.2:8000/api/v1/` (o padrão do
   app). Não use `localhost` no emulador.
3. Num celular físico, use o `start.bat` (ele configura `adb reverse`) ou
   siga [Executando sem start.bat](#app-flutter).

### Windows bloqueou o arquivo .bat

**Motivo:** o Windows SmartScreen pode mostrar **"O Windows protegeu o
computador"** para arquivos baixados da internet.

**Solução:** confirme que o projeto veio do repositório oficial e clique em
**Mais informações > Executar assim mesmo**. Se baixou o ZIP, você também
pode, antes de extrair, clicar com o botão direito no `.zip`, abrir
**Propriedades**, marcar **Desbloquear** e clicar em **OK**. Não desative o
SmartScreen.

### PowerShell bloqueado por política corporativa

**Motivo:** os `.bat` executam os scripts PowerShell com
`-ExecutionPolicy Bypass`, que vale **somente para aquele processo**. Em
computadores gerenciados por empresa ou escola, uma política de grupo pode
impedir isso.

**Solução:** veja as políticas aplicadas:

```bat
powershell -NoProfile -Command "Get-ExecutionPolicy -List"
```

Se `MachinePolicy` ou `UserPolicy` estiverem definidas, fale com o suporte de
TI ou use um computador pessoal. Também é possível seguir
[Executando sem start.bat](#-executando-sem-startbat) e preparar o ambiente
manualmente ([backend/README.md](../backend/README.md)). **Não tente burlar**
políticas de segurança da organização.

---

## 🏭 Desenvolvimento x produção

> **Este processo prepara um ambiente de desenvolvimento local.**

- Não é um deploy de produção.
- Os Termos de uso e a Política de privacidade criados automaticamente são
  **de desenvolvimento** (versão `dev-1.0`). Eles não substituem documentos
  jurídicos reais.
- `manage.py runserver` é o **servidor de desenvolvimento** do Django e não
  deve ser usado em produção.
- As credenciais do `.env.example` (`caresync`/`caresync`) são só para uso
  local.
- Publicar o aplicativo exige outra configuração: servidor de produção,
  HTTPS, variáveis de ambiente seguras e build de release do app. As
  variáveis de produção estão descritas em `backend/.env.example`.

---

[⬅ Voltar ao README](../README.md)
