"""Ajudante do `setup.bat` / `start.bat` (Windows) para o ambiente de DESENVOLVIMENTO.

Roda com o Python do venv do backend, a partir de qualquer pasta:

    .venv\\Scripts\\python.exe scripts\\dev_setup.py env      # cria o .env, se faltar
    .venv\\Scripts\\python.exe scripts\\dev_setup.py db       # verifica o PostgreSQL
    .venv\\Scripts\\python.exe scripts\\dev_setup.py db --create
    .venv\\Scripts\\python.exe scripts\\dev_setup.py status   # já existe um admin?
    .venv\\Scripts\\python.exe scripts\\dev_setup.py health   # espera a API responder

Regras de segurança:
- nunca apaga, recria ou altera um banco ou usuário que já existe;
- só cria o usuário e o banco do `DATABASE_URL` quando eles não existem, e só
  num PostgreSQL local, com a senha de superusuário digitada na hora (não é
  salva em lugar nenhum);
- não muda nada no app: só lê a configuração que o Django já usa (`.env`).
"""

import argparse
import getpass
import os
import secrets
import socket
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent.parent
ENV_FILE = BACKEND_DIR / ".env"
ENV_EXAMPLE = BACKEND_DIR / ".env.example"
SECRET_PLACEHOLDER = "troque-por-uma-chave-longa-e-aleatoria"  # noqa: S105 (valor de exemplo)
LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}


def ok(msg):
    print(f"[OK] {msg}")


def warn(msg):
    print(f"[AVISO] {msg}")


def err(msg):
    print(f"[ERRO] {msg}")


def info(msg):
    print(f"       {msg}")


# .env -----------------------------------------------------------------------


def cmd_env(_args):
    if ENV_FILE.exists():
        text = ENV_FILE.read_text(encoding="utf-8")
        ok(".env já existe (mantido sem alterações).")
        if SECRET_PLACEHOLDER in text:
            warn("DJANGO_SECRET_KEY no .env ainda é o valor de exemplo; troque por uma chave.")
        if "DATABASE_URL" not in text:
            err("DATABASE_URL não está definido no .env (veja o .env.example).")
            return 1
        return 0

    if not ENV_EXAMPLE.exists():
        err(".env.example não encontrado em backend/.")
        return 1

    lines = []
    for line in ENV_EXAMPLE.read_text(encoding="utf-8").splitlines():
        if line.startswith("DJANGO_SECRET_KEY="):
            # Só caracteres [A-Za-z0-9_-]: seguros para o django-environ.
            line = f"DJANGO_SECRET_KEY={secrets.token_urlsafe(50)}"
        lines.append(line)
    ENV_FILE.write_text("\n".join(lines) + "\n", encoding="utf-8")
    ok(".env criado a partir do .env.example, com uma DJANGO_SECRET_KEY aleatória nova.")
    return 0


# PostgreSQL -------------------------------------------------------------------


def database_settings():
    """O mesmo `DATABASE_URL` que o Django usa (variável de ambiente > `.env`)."""
    import environ

    env = environ.Env()
    environ.Env.read_env(ENV_FILE, overwrite=False)
    if not env.str("DATABASE_URL", default=""):
        return None
    return env.db_url("DATABASE_URL")


def connect(db, **overrides):
    import psycopg

    params = {
        "host": db.get("HOST") or "localhost",
        "port": int(db.get("PORT") or 5432),
        "dbname": db.get("NAME"),
        "user": db.get("USER"),
        "password": db.get("PASSWORD") or None,
        "connect_timeout": 5,
    }
    params.update(overrides)
    return psycopg.connect(**params)


def port_open(host, port):
    try:
        with socket.create_connection((host, port), timeout=3):
            return True
    except OSError:
        return False


def cmd_db(args):
    import psycopg

    db = database_settings()
    if db is None:
        err("DATABASE_URL não definido (backend/.env).")
        return 1

    host = db.get("HOST") or "localhost"
    port = int(db.get("PORT") or 5432)
    name, user = db.get("NAME"), db.get("USER")
    info(f"DATABASE_URL: usuário '{user}', banco '{name}' em {host}:{port}")

    if not port_open(host, port):
        err(f"PostgreSQL não responde em {host}:{port}.")
        info("Verifique se o serviço do PostgreSQL está iniciado (services.msc).")
        return 2

    try:
        with connect(db) as conn:
            version = conn.execute("SHOW server_version").fetchone()[0]
        ok(f"Banco '{name}' acessível pelo usuário '{user}' (PostgreSQL {version}).")
        return 0
    except psycopg.OperationalError:
        pass

    if not args.create:
        err(f"Não foi possível entrar no banco '{name}' com o usuário '{user}'.")
        return 3

    if host not in LOCAL_HOSTS:
        err(f"O servidor {host} não é local; crie o usuário e o banco manualmente.")
        return 3

    print()
    info(f"O usuário '{user}' e/ou o banco '{name}' ainda não estão prontos.")
    info("Para criá-los, informe um superusuário do PostgreSQL (normalmente 'postgres')")
    info("e a senha definida na INSTALAÇÃO do PostgreSQL. A senha não é salva.")
    print()

    admin = None
    for _attempt in range(3):
        su_user = input("       Superusuário [postgres]: ").strip() or "postgres"
        su_pass = getpass.getpass(f"       Senha de '{su_user}' (não aparece ao digitar): ")
        try:
            admin = connect(db, dbname="postgres", user=su_user, password=su_pass or None)
            break
        except psycopg.OperationalError:
            err("Não foi possível entrar com esse usuário/senha. Tente novamente.")
    if admin is None:
        err("Usuário e banco não foram criados.")
        info("Alternativa manual: psql -h localhost -U postgres -f scripts/create_dev_database.sql")
        return 3

    from psycopg import sql

    # CREATE DATABASE não roda dentro de transação.
    admin.autocommit = True
    with admin:
        is_super = admin.execute("SELECT rolsuper FROM pg_roles WHERE rolname = current_user")
        if not is_super.fetchone()[0]:
            warn("Esse usuário não é superusuário; a criação pode falhar.")

        role_exists = admin.execute("SELECT 1 FROM pg_roles WHERE rolname = %s", [user]).fetchone()
        if role_exists:
            ok(f"Usuário '{user}' já existe (mantido sem alterações).")
        else:
            # CREATEDB: o pytest cria e apaga só o banco de teste `test_<nome>`.
            admin.execute(
                sql.SQL("CREATE ROLE {} WITH LOGIN PASSWORD {} CREATEDB").format(
                    sql.Identifier(user), sql.Literal(db.get("PASSWORD") or "")
                )
            )
            ok(f"Usuário '{user}' criado (LOGIN, CREATEDB).")

        db_exists = admin.execute("SELECT 1 FROM pg_database WHERE datname = %s", [name]).fetchone()
        if db_exists:
            ok(f"Banco '{name}' já existe (mantido sem alterações).")
        else:
            admin.execute(
                sql.SQL("CREATE DATABASE {} OWNER {} ENCODING 'UTF8' TEMPLATE template0").format(
                    sql.Identifier(name), sql.Identifier(user)
                )
            )
            ok(f"Banco '{name}' criado (dono '{user}', UTF8).")

    try:
        with connect(db):
            pass
    except psycopg.OperationalError:
        err(f"O usuário '{user}' existe, mas a senha do DATABASE_URL não confere.")
        info("Nada foi alterado. Ajuste a senha no DATABASE_URL do backend/.env")
        info("ou altere a senha desse usuário no PostgreSQL manualmente.")
        return 3
    ok(f"Banco '{name}' acessível pelo usuário '{user}'.")
    return 0


# Situação dos dados ------------------------------------------------------------


def cmd_status(_args):
    """Só leitura: existência de um superusuário (administrador)."""
    sys.path.insert(0, str(BACKEND_DIR))
    os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings.dev")
    import django

    django.setup()
    from django.contrib.auth import get_user_model

    has_admin = get_user_model().objects.filter(is_superuser=True).exists()
    print(f"SUPERUSER={int(has_admin)}")
    return 0


# API ----------------------------------------------------------------------------


def cmd_health(args):
    deadline = time.monotonic() + args.timeout
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(args.url, timeout=3) as resp:  # noqa: S310 (URL local fixa)
                if resp.status == 200:
                    return 0
        except (urllib.error.URLError, OSError):
            pass
        time.sleep(1)
    return 1


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("env").set_defaults(func=cmd_env)
    db = sub.add_parser("db")
    db.add_argument("--create", action="store_true")
    db.set_defaults(func=cmd_db)
    sub.add_parser("status").set_defaults(func=cmd_status)
    health = sub.add_parser("health")
    health.add_argument("--url", default="http://127.0.0.1:8000/api/v1/health/")
    health.add_argument("--timeout", type=int, default=60)
    health.set_defaults(func=cmd_health)
    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
