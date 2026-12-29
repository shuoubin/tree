#!/bin/bash
# Start the local PostgreSQL container for 树枝.
# Data is bind-mounted at /Users/ldh/data/tree (override with SHUZHI_PG_DATA).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export SHUZHI_PG_DATA="${SHUZHI_PG_DATA:-/Users/ldh/data/tree}"

mkdir -p "$SHUZHI_PG_DATA"

if ! docker info >/dev/null 2>&1; then
  if [[ -d "/Applications/Docker.app" ]]; then
    echo "==> Docker daemon not running; starting Docker Desktop in background..."
    open -g -j -a Docker || true
    for _ in $(seq 1 45); do
      if docker info >/dev/null 2>&1; then
        break
      fi
      sleep 1
    done
  fi
fi

echo "==> PostgreSQL data directory: $SHUZHI_PG_DATA"
docker compose -f "$ROOT/docker-compose.yml" up -d

echo "==> Waiting for PostgreSQL initialization (user DB + test DB)..."
for _ in $(seq 1 60); do
  if docker exec shuzhi-postgres psql -X -q -U shuzhi -d shuzhi -c "SELECT 1" >/dev/null 2>&1 \
     && docker exec shuzhi-postgres psql -X -q -U shuzhi -d shuzhi_test -c "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
docker exec shuzhi-postgres psql -X -q -U shuzhi -d shuzhi -c "SELECT 1" >/dev/null

# Init scripts only run on first initialization; keep the test DB creation idempotent.
docker exec -i shuzhi-postgres psql -X -q -v ON_ERROR_STOP=1 -U shuzhi -d shuzhi <<'SQL'
SELECT 'CREATE DATABASE shuzhi_test OWNER shuzhi'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'shuzhi_test')\gexec
SQL

# Apply the schema to both databases (user data and test/demo data stay separate).
for db in shuzhi shuzhi_test; do
  docker exec -i shuzhi-postgres psql -X -q -v ON_ERROR_STOP=1 -U shuzhi -d "$db" -f - < "$ROOT/docker/schema.sql"
done

echo "==> Ready: container=shuzhi-postgres  user_db=shuzhi  test_db=shuzhi_test"
