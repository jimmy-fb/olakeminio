#!/usr/bin/env bash
# Insert CDC test rows into the source PostgreSQL database
# Run this AFTER the OLake job has started its first full sync

set -euo pipefail

PG_CONTAINER="primary-postgres"
PSQL="docker exec -e PGPASSWORD=password $PG_CONTAINER psql -U olake -d demo"

echo ""
echo "========================================================"
echo " CDC TEST: Inserting change events into source Postgres"
echo "========================================================"
echo ""

# ---- INSERT new customer ----
echo ">> INSERT: new customer (Eve Adams)"
$PSQL -c "
  INSERT INTO customers (name, email, country)
  VALUES ('Eve Adams', 'eve@example.com', 'Australia')
  RETURNING id, name, email, country;
"

# ---- INSERT new order ----
echo ""
echo ">> INSERT: new order for Eve Adams"
$PSQL -c "
  INSERT INTO orders (customer_id, product, amount, status)
  SELECT id, 'Smart Watch', 199.99, 'pending'
  FROM customers WHERE email = 'eve@example.com'
  RETURNING id, customer_id, product, amount, status;
"

# ---- UPDATE existing order status ----
echo ""
echo ">> UPDATE: Mark order #1 as 'returned'"
$PSQL -c "
  UPDATE orders SET status = 'returned', ordered_at = NOW()
  WHERE id = 1
  RETURNING id, product, status;
"

# ---- UPDATE product stock ----
echo ""
echo ">> UPDATE: Reduce Laptop Pro stock by 2"
$PSQL -c "
  UPDATE products SET stock = stock - 2
  WHERE name = 'Laptop Pro 15'
  RETURNING id, name, stock;
"

# ---- INSERT a batch of new orders ----
echo ""
echo ">> INSERT BATCH: 3 new bulk orders"
$PSQL -c "
  INSERT INTO orders (customer_id, product, amount, status) VALUES
    (3, 'Laptop Pro 15',    1299.99, 'processing'),
    (5, '4K Monitor',        399.99, 'pending'),
    (7, 'External SSD 1TB', 109.99,  'shipped')
  RETURNING id, customer_id, product, amount, status;
"

# ---- DELETE an order ----
echo ""
echo ">> DELETE: Remove order #12 (duplicate)"
$PSQL -c "
  DELETE FROM orders WHERE id = 12
  RETURNING id, product, status;
"

echo ""
echo "========================================================"
echo " CDC TEST DONE"
echo " 6 change events fired:  3 INSERTs, 2 UPDATEs, 1 DELETE"
echo " Go to OLake UI → Jobs → [your job] → Sync Now"
echo " Then run:  make verify"
echo "========================================================"
echo ""
