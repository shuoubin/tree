#!/bin/bash
# Open a psql shell in the local 树枝 PostgreSQL container.
# Usage: scripts/db_psql.sh            -> user database "shuzhi"
#        scripts/db_psql.sh shuzhi_test -> test/demo database
set -euo pipefail
DB="${1:-shuzhi}"
exec docker exec -it shuzhi-postgres psql -U shuzhi -d "$DB"
