#!/bin/bash
# Runs once on first `db` start (empty pgdata volume). Creates the default
# tenant database; the tenants database ($POSTGRES_DB) is auto-created by
# the postgres image itself. Idempotent - safe to re-run.
set -e
export PGPASSWORD="$POSTGRES_PASSWORD"
TENANT_DEFAULT_DB="${FINERACT_DEFAULT_TENANTDB_NAME:-fineract_default}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<EOSQL
SELECT 'CREATE DATABASE "$TENANT_DEFAULT_DB"' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$TENANT_DEFAULT_DB')\gexec
EOSQL
