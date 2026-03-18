#!/usr/bin/env bash
# Continuously insert rows into source Postgres every 5 seconds
# Simulates a live CDC workload — Ctrl-C to stop

set -euo pipefail

PG_CONTAINER="primary-postgres"
PSQL="docker exec -e PGPASSWORD=password $PG_CONTAINER psql -U olake -d demo"
COUNTER=1

echo ""
echo "========================================================"
echo " CDC STREAM: Live inserts every 5 seconds (Ctrl-C to stop)"
echo "========================================================"
echo ""

trap 'echo ""; echo "Stopped after $((COUNTER - 1)) inserts."; exit 0' INT

while true; do
  TS=$(date +"%Y-%m-%d %H:%M:%S")
  $PSQL -c "
    INSERT INTO orders (customer_id, product, amount, status)
    SELECT (floor(random() * 10) + 1)::int,
           'Stream Item #${COUNTER}',
           round((random() * 500 + 10)::numeric, 2),
           'pending'
    RETURNING id, customer_id, product, amount, status;
  " 2>&1 | tail -4
  echo "  [${TS}] insert #${COUNTER}"
  COUNTER=$((COUNTER + 1))
  sleep 5
done
