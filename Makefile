# ============================================================
# OLake CDC Demo — PostgreSQL → Iceberg on MinIO (JDBC Catalog)
# ============================================================

.PHONY: up down logs status seed cdc-test verify clean help

# -------------------------------------------------------
help:
	@echo ""
	@echo "  OLake CDC Demo — Step-by-step commands"
	@echo "  ======================================="
	@echo ""
	@echo "  make up          Step 1: Start all Docker services"
	@echo "  make status      Step 2: Check all containers are healthy"
	@echo "  make logs-loader Step 3: Confirm demo data was seeded"
	@echo "  make cdc-test    Step 4: Insert CDC rows into source Postgres"
	@echo "  make cdc-stream  Step 5: Continuously watch CDC inserts (Ctrl-C to stop)"
	@echo "  make verify      Step 6: Verify Iceberg files in MinIO"
	@echo "  make psql-src    Open psql shell on source Postgres"
	@echo "  make psql-cat    Open psql shell on JDBC catalog Postgres"
	@echo "  make logs        Tail all container logs"
	@echo "  make down        Tear down all containers"
	@echo "  make clean       Tear down + remove all volumes"
	@echo ""
	@echo "  OLake UI  →  http://localhost:8000   (admin / password)"
	@echo "  MinIO UI  →  http://localhost:19001   (admin / password)"
	@echo ""

# -------------------------------------------------------
up:
	@echo "========================================================"
	@echo " STEP 1: Starting all services..."
	@echo "========================================================"
	mkdir -p olake-data
	docker compose up -d --remove-orphans
	@echo ""
	@echo "Waiting for critical services to become healthy..."
	@bash scripts/wait-healthy.sh
	@echo ""
	@echo "All services are up!"
	@echo "  OLake UI  →  http://localhost:8000   (admin / password)"
	@echo "  MinIO UI  →  http://localhost:19001   (admin / password)"

# -------------------------------------------------------
status:
	@echo "========================================================"
	@echo " STEP 2: Container status"
	@echo "========================================================"
	docker compose ps

# -------------------------------------------------------
logs-loader:
	@echo "========================================================"
	@echo " STEP 3: Data-loader logs (confirms demo data seeded)"
	@echo "========================================================"
	docker logs data-loader 2>&1 || docker compose logs data-loader 2>&1 || echo "(data-loader container may have already exited — that is expected)"

# -------------------------------------------------------
cdc-test:
	@echo "========================================================"
	@echo " STEP 4: Inserting CDC test rows into source Postgres"
	@echo "========================================================"
	@bash scripts/cdc-test.sh

# -------------------------------------------------------
cdc-stream:
	@echo "========================================================"
	@echo " STEP 5: Streaming CDC inserts every 5s (Ctrl-C to stop)"
	@echo "========================================================"
	@bash scripts/cdc-stream.sh

# -------------------------------------------------------
verify:
	@echo "========================================================"
	@echo " STEP 6: Verifying Iceberg files in MinIO warehouse"
	@echo "========================================================"
	@bash scripts/verify-minio.sh

# -------------------------------------------------------
psql-src:
	@echo "Connecting to source Postgres (demo db)..."
	docker exec -it primary-postgres psql -U olake -d demo

psql-cat:
	@echo "Connecting to JDBC catalog Postgres (iceberg db)..."
	docker exec -it iceberg-postgres psql -U iceberg -d iceberg

# -------------------------------------------------------
logs:
	docker compose logs -f --tail=50

logs-olake:
	docker logs demo-olake-ui -f --tail=50

logs-worker:
	docker logs demo-olake-temporal-worker -f --tail=50

# -------------------------------------------------------
down:
	docker compose down --remove-orphans

clean:
	docker compose down --remove-orphans -v
	rm -rf olake-data
