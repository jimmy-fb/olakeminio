# PostgreSQL CDC → Apache Iceberg on MinIO using OLake

End-to-end Change Data Capture (CDC) pipeline that replicates PostgreSQL data into **Apache Iceberg** tables stored on **MinIO** (S3-compatible), with a **PostgreSQL JDBC catalog** as the Iceberg metastore — all running locally via Docker.

---

## Architecture

```
PostgreSQL (Source)                    OLake UI
  wal_level = logical        ┌──────── http://localhost:8000
  Publication: olake_pub     │
  Repl Slot:   olake_slot    │  Temporal Worker
        │                    │  (spawns sync containers)
        │  WAL / pgoutput    │         │
        └────────────────────┘         │
                                       ▼
                              Apache Iceberg Tables
                                       │
                    ┌──────────────────┴──────────────────┐
                    ▼                                      ▼
          PostgreSQL (JDBC Catalog)                MinIO (S3 Storage)
          Iceberg metadata store           s3a://warehouse/*.parquet
          localhost:5433                   localhost:19000 (API)
                                           localhost:19001 (Console)
```

| Service | Role | Host Port |
|---|---|---|
| `primary-postgres` | PostgreSQL source with WAL logical replication enabled | `5431` |
| `iceberg-postgres` | PostgreSQL JDBC catalog — stores Iceberg table metadata | `5433` |
| `minio` | MinIO S3-compatible object storage — stores Parquet data files | `19000` / `19001` |
| `olake-ui` | OLake web UI — configure sources, destinations, jobs | `8000` |
| `demo-temporal` | Temporal workflow engine used by OLake | — |
| `demo-olake-temporal-worker` | Executes OLake sync jobs via Docker socket | — |

---

## Prerequisites

- [Docker Desktop](https://docs.docker.com/get-docker/) ≥ 4.x (includes Compose V2)
- 4 GB RAM available for Docker
- Ports available: `5431`, `5433`, `8000`, `19000`, `19001`

---

## Step 1 — Install & Start OLake

Clone this repo and start all services with a single command:

```bash
git clone https://github.com/<your-org>/olakeminio.git
cd olakeminio
docker compose up -d
```

This starts:
- PostgreSQL source (WAL logical replication pre-configured)
- PostgreSQL JDBC catalog
- MinIO with a `warehouse` bucket pre-created
- OLake UI + Temporal workflow engine

Wait ~60–90 seconds for all services to become healthy, then verify:

```bash
docker compose ps
```

Expected state:

```
NAME                         STATUS
primary-postgres             healthy    ← source database
iceberg-postgres             healthy    ← JDBC catalog
minio                        healthy    ← S3 storage
demo-olake-ui                healthy    ← OLake UI (port 8000)
demo-temporal                running
demo-olake-temporal-worker   running
data-loader                  exited (0) ← one-shot seeder, expected
mc                           exited (0) ← one-shot bucket creator, expected
```

The `data-loader` container automatically creates three demo tables in the source database and sets up the CDC replication slot:

| Table | Rows | Description |
|---|---|---|
| `customers` | 10 | Customer profiles across 10 countries |
| `orders` | 24 | Purchase orders linked to customers |
| `products` | 20 | Product catalog with pricing and stock |

---

## Step 2 — Open OLake UI

Navigate to **http://localhost:8000** and log in:

| Field | Value |
|---|---|
| Username | `admin` |
| Password | `password` |

---

## Step 3 — Configure Source (PostgreSQL CDC)

1. In the left sidebar, click **Sources** → **+ Create Source**

2. Select **Postgres** as the connector type and choose the latest version (`v0.5.1`)

3. Fill in the connection details:

| Field | Value |
|---|---|
| **Source Name** | `demo-postgres` |
| **Host** | `host.docker.internal` |
| **Port** | `5431` |
| **Database** | `demo` |
| **Username** | `olake` |
| **Password** | `password` |
| **SSL Mode** | `disable` |
| **Update Method** | `CDC` |
| **Replication Slot** | `olake_slot` |
| **Publication** | `olake_pub` |

> **Why `host.docker.internal`?**  
> OLake spawns connector containers via Docker socket. These sibling containers are outside the Compose network, so they reach other services through the host. `host.docker.internal` resolves to your Mac/Linux host from inside any Docker container.

4. Click **Test Connection** — should return **SUCCEEDED**

5. Click **Create Source**

---

## Step 4 — Configure Destination (Iceberg + JDBC Catalog + MinIO)

1. In the left sidebar, click **Destinations** → **+ Create Destination**

2. Select **Apache Iceberg** as the connector type and choose the latest version (`v0.5.1`)

3. Set **Catalog Type** to **JDBC**

4. Fill in the JDBC catalog details:

| Field | Value |
|---|---|
| **Destination Name** | `demo-iceberg-minio` |
| **JDBC URL** | `jdbc:postgresql://host.docker.internal:5433/iceberg?sslmode=disable` |
| **Catalog Name** | `olake_iceberg` |
| **JDBC Username** | `iceberg` |
| **JDBC Password** | `password` |

5. Fill in the S3 / MinIO storage details:

| Field | Value |
|---|---|
| **Iceberg S3 Path (Warehouse)** | `s3a://warehouse` |
| **S3 Endpoint** | `http://host.docker.internal:19000` |
| **Use SSL for S3** | `false` (unchecked) |
| **Use Path Style for S3** | `true` (checked) |
| **AWS Access Key** | `admin` |
| **AWS Secret Key** | `password` |
| **AWS Region** | `us-east-1` |

> **MinIO path-style addressing** must be enabled (`true`) because MinIO doesn't support virtual-hosted style bucket URLs.  
> **`s3a://`** prefix is required for MinIO; the plain `s3://` scheme points to AWS S3.

6. Click **Test Connection** — should return **SUCCEEDED** (validates both JDBC and MinIO connectivity)

7. Click **Create Destination**

---

## Step 5 — Create a Job

1. In the left sidebar, click **Jobs** → **+ Create Job**

2. Fill in the job details:

| Field | Value |
|---|---|
| **Job Name** | `postgres-to-iceberg-cdc` |
| **Source** | `demo-postgres` |
| **Destination** | `demo-iceberg-minio` |
| **Frequency** | `Every 6 Hours` (or `Manual` for on-demand) |

3. Click **Next** to proceed to stream configuration

---

## Step 6 — Configure Streams

On the **Streams** page you select which tables to replicate and how.

1. Check all three streams: `customers`, `orders`, `products`

2. For each stream, configure:

| Setting | Value |
|---|---|
| **Sync Mode** | `Full Refresh + CDC` |
| **Normalization** | Enabled (toggle on) |
| **Append Mode** | Disabled (default) |

> **Full Refresh + CDC**: OLake takes a complete snapshot of the table first, then switches to CDC mode to capture only incremental changes (INSERTs, UPDATEs, DELETEs) going forward.

3. Click **Create Job**

---

## Step 7 — Run the First Sync

1. On the **Jobs** page, find `postgres-to-iceberg-cdc`

2. Click the **⋮** menu → **Sync Now**

3. The status badge changes: `Pending` → `Running` → `Completed`

4. Click **Job Logs** to see the full sync output

**What happens during the first sync:**

```
Phase 1 — Full Refresh (snapshot)
  OLake reads all rows from customers, orders, products via CTID chunking
  Writes Parquet files to MinIO: s3a://warehouse/postgres_demo_public/<table>/data/
  Registers tables in JDBC catalog (iceberg-postgres)
  Saves WAL LSN position to state

Phase 2 — CDC standby
  OLake subscribes to the pgoutput replication slot
  All future changes (INSERT / UPDATE / DELETE) are captured incrementally
```

After the sync completes, Iceberg files appear in MinIO:

```
warehouse/
└── postgres_demo_public/
    ├── customers/
    │   ├── data/         ← Parquet data files
    │   └── metadata/     ← Iceberg snapshot + manifest files
    ├── orders/
    │   ├── data/
    │   └── metadata/
    └── products/
        ├── data/
        └── metadata/
```

---

## Step 8 — Verify the Data

**Browse MinIO Console** → http://localhost:19001 (admin / password)

Navigate to the `warehouse` bucket to visually inspect Parquet and metadata files.

**Check JDBC catalog** — the Iceberg metastore Postgres records every table:

```bash
docker exec -e PGPASSWORD=password iceberg-postgres \
  psql -U iceberg -d iceberg \
  -c "SELECT catalog_name, table_namespace, table_name, metadata_location FROM iceberg_tables;"
```

Expected output:

```
 catalog_name  |   table_namespace    | table_name |      metadata_location
---------------+----------------------+------------+------------------------------
 olake_iceberg | postgres_demo_public | customers  | s3a://warehouse/.../metadata/...
 olake_iceberg | postgres_demo_public | orders     | s3a://warehouse/.../metadata/...
 olake_iceberg | postgres_demo_public | products   | s3a://warehouse/.../metadata/...
```

---

## Step 9 — Test CDC (Incremental Changes)

Insert some changes into the source PostgreSQL:

```sql
-- Connect to source Postgres
docker exec -it primary-postgres psql -U olake -d demo

-- INSERT a new customer
INSERT INTO customers (name, email, country)
VALUES ('Eve Adams', 'eve@example.com', 'Australia');

-- UPDATE an order status
UPDATE orders SET status = 'returned' WHERE id = 1;

-- DELETE a row
DELETE FROM orders WHERE id = 12;

\q
```

Then trigger another sync in OLake UI: **⋮** → **Sync Now**

OLake captures only the 3 changed rows (not all 50+ rows), writes a new Parquet file for the delta, and updates the Iceberg snapshot in the JDBC catalog. The second sync completes in ~15–20 seconds vs ~24 seconds for the full snapshot.

---

## How OLake CDC Works

```
PostgreSQL WAL Log
        │
        │  pgoutput (logical decoding plugin)
        ▼
  olake_slot (replication slot)
        │
        │  olake_pub (publication — ALL TABLES)
        ▼
  OLake Connector Container
  (olakego/source-postgres:v0.5.1)
        │
        │  Decoded change events
        ▼
  OLake Iceberg Writer
  (embedded Java Iceberg writer)
        │
        ├──→ JDBC Catalog (iceberg-postgres)
        │    Updates iceberg_tables with new metadata_location
        │
        └──→ MinIO (s3a://warehouse/)
             Appends new Parquet file for changed rows
             Creates new Iceberg snapshot + manifest
```

Every sync run:
1. Reads WAL events since last committed LSN
2. Batches decoded events by table
3. Writes a new Parquet file per table (only changed rows)
4. Commits new Iceberg snapshot
5. Updates metadata pointer in the JDBC catalog
6. Saves the new LSN to OLake state

---

## Connection Reference

### PostgreSQL Source

| Parameter | Value |
|---|---|
| Host | `host.docker.internal` |
| Port | `5431` |
| Database | `demo` |
| Username | `olake` |
| Password | `password` |
| SSL Mode | `disable` |
| Update Method | `CDC` |
| Replication Slot | `olake_slot` |
| Publication | `olake_pub` |

### Iceberg Destination (JDBC Catalog + MinIO)

| Parameter | Value |
|---|---|
| Catalog Type | `jdbc` |
| JDBC URL | `jdbc:postgresql://host.docker.internal:5433/iceberg?sslmode=disable` |
| Catalog Name | `olake_iceberg` |
| JDBC Username | `iceberg` |
| JDBC Password | `password` |
| Warehouse Path | `s3a://warehouse` |
| S3 Endpoint | `http://host.docker.internal:19000` |
| Use SSL for S3 | `false` |
| Path Style | `true` |
| AWS Access Key | `admin` |
| AWS Secret Key | `password` |
| AWS Region | `us-east-1` |

---

## Troubleshooting

**Test connection fails: "hostname resolving error for primary-postgres"**  
→ Use `host.docker.internal` as the host, not the container name. OLake worker containers are launched outside the Compose network.

**Test connection fails: "NoSuchBucket"**  
→ The `warehouse` bucket must exist. Check the `mc` container ran cleanly: `docker logs mc`

**Test connection fails: "connection refused" for JDBC catalog**  
→ Confirm `iceberg-postgres` is healthy: `docker compose ps iceberg-postgres`  
→ Use port `5433` (not `5432`) and `host.docker.internal` as host.

**Job sync status shows "Failed"**  
→ Download the logs from Jobs → ⋮ → Job Logs and check for the fatal error line.  
→ Most common cause: streams config has no valid streams — re-save the job with streams selected.

**MinIO port 9000 not binding on macOS**  
→ Docker Desktop on macOS uses port 9000 internally. This repo maps MinIO to `19000` (API) and `19001` (Console) to avoid the conflict.

**Synced rows appear duplicated in Iceberg**  
→ This is expected in append mode. With normalization enabled, OLake upserts via equality deletes, so duplicates are merged at query time by any Iceberg-compatible engine (Spark, Trino, Flink, etc.).

---

## Resources

- [OLake Documentation](https://olake.io/docs)
- [OLake GitHub](https://github.com/datazip-inc/olake)
- [PostgreSQL CDC Setup (Local)](https://olake.io/docs/connectors/postgres/setup/local)
- [Iceberg JDBC Catalog Setup](https://olake.io/docs/writers/iceberg/catalog/jdbc/)
- [Apache Iceberg](https://iceberg.apache.org/docs/latest/)
- [MinIO Documentation](https://min.io/docs/minio/container/index.html)
