# CareSync — backend (Django + DRF + PostgreSQL)

## Primeira vez

```bash
cd backend
python -m venv .venv
.venv/Scripts/python -m pip install -r requirements/dev.txt   # Windows
# source .venv/bin/activate && pip install -r requirements/dev.txt  (macOS/Linux)
cp .env.example .env          # e troque DJANGO_SECRET_KEY
```

### PostgreSQL

Opção A, PostgreSQL instalado na máquina (uma vez, como superusuário):

```bash
psql -h localhost -U postgres -f scripts/create_dev_database.sql
```

Opção B, Docker (opcional): `docker compose up -d db`.

Nos dois casos o `.env` usa `postgres://caresync:caresync@localhost:5432/caresync`.

> **Ainda não rode `makemigrations` nem `migrate`.** A primeira migration do projeto
> só acontece depois de criado o `accounts.User` customizado (`AUTH_USER_MODEL`),
> que precisa estar em `accounts/0001_initial`.

## Dia a dia

```bash
.venv/Scripts/python manage.py runserver          # http://localhost:8000
.venv/Scripts/python -m pytest                    # testes (cria test_caresync)
.venv/Scripts/python manage.py check
.venv/Scripts/ruff check . && .venv/Scripts/ruff format --check .
```

- Health check: `GET /api/v1/health/`
- OpenAPI: `/api/v1/schema/` e Swagger em `/api/v1/docs/` (só com `API_DOCS_ENABLED=true`)
- Emulador Android acessa o computador por `http://10.0.2.2:8000`.

## Configuração por ambiente

`config/settings/base.py` (comum, lê o ambiente) e `dev.py`, `test.py`, `prod.py`.
O `manage.py` usa `dev`; o pytest usa `test`; WSGI/ASGI usam `prod`.
