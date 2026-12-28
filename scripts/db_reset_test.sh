#!/bin/bash
# Clear ONLY the test/demo database. The user database "shuzhi" is never touched.
set -euo pipefail
docker exec shuzhi-postgres psql -X -q -v ON_ERROR_STOP=1 -U shuzhi -d shuzhi_test -c "DELETE FROM tree_state;"
echo "Cleared test database shuzhi_test (user database shuzhi untouched)."
