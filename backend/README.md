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

```bash
.venv/Scripts/python manage.py migrate
.venv/Scripts/python manage.py createsuperuser   # opcional: acesso ao /admin/
```

O cadastro exige uma versão vigente dos termos de uso. Em desenvolvimento,
`.venv/Scripts/python manage.py seed_dev_legal` publica Termos e Política de
privacidade provisórios (só os que faltarem; recusa rodar sem DEBUG). Em
produção, publique os textos definitivos no admin (Textos legais → marcado
como vigente).

## Dia a dia

```bash
.venv/Scripts/python manage.py runserver          # http://localhost:8000
.venv/Scripts/python -m pytest                    # testes (cria test_caresync)
.venv/Scripts/python manage.py check
.venv/Scripts/ruff check . && .venv/Scripts/ruff format --check .
```

- Health check: `GET /api/v1/health/`
- Autenticação: `/api/v1/auth/` (register, login, refresh, logout, me, change-password)
- Textos legais: `GET /api/v1/legal/termos/` e `/api/v1/legal/privacidade/`
- Admin: `/admin/`
- OpenAPI: `/api/v1/schema/` e Swagger em `/api/v1/docs/` (só com `API_DOCS_ENABLED=true`)
- Emulador Android acessa o computador por `http://10.0.2.2:8000`.

## Configuração por ambiente

`config/settings/base.py` (comum, lê o ambiente) e `dev.py`, `test.py`, `prod.py`.
O `manage.py` usa `dev`; o pytest usa `test`; WSGI/ASGI usam `prod`.
