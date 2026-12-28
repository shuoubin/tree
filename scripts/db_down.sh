#!/bin/bash
# Stop the PostgreSQL container. Data in /Users/ldh/data/tree is kept.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export SHUZHI_PG_DATA="${SHUZHI_PG_DATA:-/Users/ldh/data/tree}"
docker compose -f "$ROOT/docker-compose.yml" down
