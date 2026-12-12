#!/bin/bash
# Runs once on first `db` start (empty pgdata volume), after 01-init.sh.
# Creates the message-gateway role + database used by the `gateway` service.
# Idempotent - safe to re-run.
set -e
export PGPASSWORD="$POSTGRES_PASSWORD"
GW_USER="${GATEWAY_DB_USER:-messagegateway}"
GW_PASSWORD="${GATEWAY_DB_PASSWORD:?set GATEWAY_DB_PASSWORD in .env}"
GW_DB="${GATEWAY_DB_NAME:-messagegateway}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<EOSQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$GW_USER') THEN
    CREATE ROLE "$GW_USER" LOGIN PASSWORD '$GW_PASSWORD';
  ELSE
    ALTER ROLE "$GW_USER" WITH LOGIN PASSWORD '$GW_PASSWORD';
  END IF;
END
\$\$;
SELECT 'CREATE DATABASE "$GW_DB" OWNER "$GW_USER"' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$GW_DB')\gexec
EOSQL
