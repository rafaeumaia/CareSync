-- Cria o usuário e o banco de DESENVOLVIMENTO do CareSync no PostgreSQL local.
-- Rodar uma única vez como superusuário:
--   psql -h localhost -U postgres -f scripts/create_dev_database.sql
-- A senha abaixo é só para desenvolvimento local; nunca use em produção.
-- CREATEDB permite que o pytest crie e apague o banco `test_caresync`.
CREATE ROLE caresync WITH LOGIN PASSWORD 'caresync' CREATEDB;
CREATE DATABASE caresync OWNER caresync ENCODING 'UTF8' TEMPLATE template0;
