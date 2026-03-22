# Assignment 1: Multi-Tenant User Directory

## Overview

A self-contained, multi-tenant user directory demonstrating three database engineering pillars:

1. **Data Modeling** — hybrid SQL (PostgreSQL) + NoSQL (Redis) schema
2. **Application-Level Sharding** — tenant-based data partitioning across database shards
3. **Primary-Replica Replication** — streaming replication with read/write query routing

Everything runs locally — no Docker, no cloud services. All database data directories and configs live inside this project folder, making it fully portable via Git or ZIP.

## Architecture

```
                         ┌──────────────┐
                         │  Python App  │
                         └──┬───┬───┬───┘
                            │   │   │
               ┌────────────┘   │   └────────────┐
               ▼                ▼                 ▼
      ┌────────────────┐  ┌─────────┐  ┌─────────────────┐
      │  Shard Router  │  │  Redis  │  │  R/W Router      │
      │  tid % 2       │  │ :6379   │  │  write → primary │
      └───┬────────┬───┘  └─────────┘  │  read  → replica │
          │        │                    └────┬────────┬────┘
     ┌────┴──┐ ┌───┴───┐            ┌──────┴──┐ ┌───┴──────┐
     │shard_0│ │shard_1│            │ Primary │ │ Replica  │
     │  (db) │ │  (db) │            │  :5440  │ │  :5441   │
     └───────┘ └───────┘            └────┬────┘ └──────────┘
          PostgreSQL Primary             │  streaming
              :5440                      └─ replication
```

## Quick Start

### Prerequisites

- **PostgreSQL 14+** (installed via Homebrew or system package)
- **Redis** (`brew install redis`)
- **Python 3.10+** with pip

### Run

```bash
./run.sh

# Or
./setup.sh                          # Initialize primary + replica + Redis
pip install -r app/requirements.txt # Install Python dependencies
cd app && python3 demo.py           # Run the demonstration
```

### Stop

```bash
./teardown.sh           # Stop all services, keep data
./teardown.sh --clean   # Stop all services and delete data/
```

## Project Structure

```
├── setup.sh                        # Initializes PG primary, replica, Redis
├── teardown.sh                     # Stops all services
├── run.sh                          # One-click: setup + demo
├── postgres/
│   ├── primary/
│   │   ├── postgresql.conf         # WAL/replication settings (appended to default)
│   │   └── pg_hba.conf             # Auth rules (incl. replication)
│   └── init.sql                    # Schema for shard_0 and shard_1
├── app/
│   ├── config.py                   # Connection parameters & shard map
│   ├── shard_router.py             # tenant_id → shard routing logic
│   ├── read_write_router.py        # Primary/replica connection routing
│   ├── session_store.py            # Redis session CRUD
│   ├── demo.py                     # End-to-end demonstration script
│   └── requirements.txt            # Python dependencies
├── data/                           # Created by setup.sh (gitignored)
│   ├── primary/                    # PostgreSQL primary data directory
│   ├── replica/                    # PostgreSQL replica data directory
│   ├── primary.log                 # Primary server log
│   ├── replica.log                 # Replica server log
│   └── redis.log                   # Redis server log
├── .gitignore
└── DOCUMENTATION.md
```

## How setup.sh Works

The setup script performs the following steps — no manual configuration needed:

1. **`initdb`** — creates a fresh PostgreSQL data directory at `data/primary/` with superuser `postgres` (password `CSE2026`)
2. **Appends** `postgres/primary/postgresql.conf` (replication settings) to the generated default config
3. **Copies** `postgres/primary/pg_hba.conf` to enable replication auth
4. **`pg_ctl start`** — launches the primary on port 5440
5. **`psql -f init.sql`** — creates `shard_0` and `shard_1` databases with full schema
6. **`pg_basebackup -R`** — clones the primary into `data/replica/`, auto-creates `standby.signal` and `primary_conninfo`
7. **`pg_ctl start`** — launches the replica on port 5441 in standby mode
8. **`redis-server`** — starts Redis on port 6379 with data in `data/`

---

## Task 1: Data Modeling

### Relational Model (PostgreSQL — ACID-Critical)

| Table              | Purpose                    | ACID Requirement                          |
|--------------------|----------------------------|-------------------------------------------|
| `tenants`          | Enterprise client registry | Referential integrity for all child tables |
| `users`            | User accounts per tenant   | Unique email constraint per tenant         |
| `billing_accounts` | One per tenant             | Atomic balance updates                     |
| `invoices`         | Monthly billing records    | Status must change atomically with payment |
| `payments`         | Payment transactions       | Must link to invoice atomically            |

**Key design decisions:**

- `tenant_id` appears in every table — it is the **shard key** and the natural partition boundary for multi-tenant data
- `billing_accounts.balance` is updated inside a transaction alongside invoice/payment writes, ensuring ACID atomicity
- `UNIQUE(tenant_id, email)` on `users` prevents duplicate accounts within a tenant without restricting across tenants

### NoSQL Model (Redis — Ephemeral, Read-Heavy)

| Key Pattern           | Value           | TTL    | Purpose             |
|-----------------------|-----------------|--------|---------------------|
| `session:{token}`     | JSON            | 30 min | User session lookup |

**Why Redis for sessions?**

Sessions are checked on every API request (read-heavy), are ephemeral (30-minute TTL), and do not require ACID guarantees. Redis handles ~100,000 reads/sec for simple key lookups — an order of magnitude faster than PostgreSQL for this access pattern. Losing a session on failure simply requires re-authentication.

---

## Task 2: Application-Level Sharding

### Strategy

```python
shard_index = tenant_id % NUM_SHARDS    # deterministic, no lookup table
database    = SHARDS[shard_index]        # "shard_0" or "shard_1"
```

### How it works

1. Every query includes `tenant_id` — there are **no cross-tenant joins**
2. The `ShardRouter` computes `tenant_id % 2` to select `shard_0` or `shard_1`
3. Both shards have **identical schemas** — only the data differs
4. The shard databases live on the same PostgreSQL instance but could be moved to separate hosts with zero code changes (only `config.py` changes)
---

## Task 3: Primary-Replica Replication

### Configuration

**Primary** (`postgres/primary/postgresql.conf` — appended to default):
```
wal_level = replica          # Write full WAL records for replication
max_wal_senders = 3          # Allow up to 3 streaming replicas
wal_keep_size = 64MB         # Retain WAL segments for slow replicas
hot_standby = on             # Allow read queries on replicas
```

**Primary** (`postgres/primary/pg_hba.conf`):
```
host  replication  all  0.0.0.0/0  md5    # Allow replication connections
```

**Replica** (created automatically by `pg_basebackup -R`):
- Clones the primary's entire data directory (including both shard databases)
- Creates `standby.signal` file to enable standby mode
- Writes `primary_conninfo` to `postgresql.auto.conf` with connection details
- Starts streaming WAL from primary automatically

### Read/Write Routing

```
WRITE operations  →  primary (port 5440)
READ  operations  →  replica (port 5441)
```

The `ReadWriteRouter` (`app/read_write_router.py`) provides:
- `get_primary_connection(dbname)` for writes
- `get_replica_connection(dbname)` for reads
- `is_replica(conn)` verifies a connection is to a standby using `pg_is_in_recovery()`

---

## Demo Output

Running `./run.sh` produces:

```
============================================================
  Multi-Tenant User Directory — Assignment 1 Demo
============================================================

============================================================
  [1/4] SHARD ROUTING
============================================================
  Inserting tenants and routing each to its shard...

- Tenant 1 (Onex) -> shard_1
- Tenant 2 (Krips) -> shard_0
- Tenant 3 (ArmSoft) -> shard_1
- Tenant 4 (SoloLearn) -> shard_0

  Shard key: tenant_id % 2
  Even IDs -> shard_0,  Odd IDs -> shard_1

============================================================
  [2/4] ACID TRANSACTIONS
============================================================
  Atomic billing: create invoice -> record payment -> update balance

  OK  Transaction COMMITTED — invoice paid, balance updated atomically
  OK  Balance after payment: $250.00

  Simulating a failed payment (triggers ROLLBACK)...

  OK  Transaction ROLLED BACK — balance unchanged
  OK  Balance after rollback: $250.00 (unchanged)

============================================================
  [3/4] READ REPLICA ROUTING
============================================================
  Waiting 2s for replication lag...

  OK  shard_0 — query ran on REPLICA (pg_is_in_recovery = true)
  SoloLearn: $0.00
  Krips: $0.00
- shard_1 query ran on REPLICA (pg_is_in_recovery=true)
  Onex: $250.00
  ArmSoft: $0.00

============================================================
  [4/4] REDIS SESSION STORE
============================================================
  OK  Session created  token=9f5527f24e98...
  OK  Session retrieved {'user_id': 1, 'tenant_id': 1, 'role': 'admin'}
  OK  Session TTL: 1800s
  OK  Session deleted   get=None

============================================================
  ALL DEMOS PASSED
============================================================
```

---

## Design Trade-offs Summary

| Decision            | Choice                 | Rationale                                             |
|---------------------|------------------------|-------------------------------------------------------|
| Shard key           | `tenant_id`            | All B2B queries are tenant-scoped; no cross-shard joins |
| Shard count         | 2                      | Minimum to demonstrate; scales by adding more shards  |
| Hash function       | `tenant_id % N`        | Deterministic; production would use consistent hashing |
| Replication         | Async streaming        | Protects primary perf; ms-lag fine for analytics      |
| Session store       | Redis                  | Ephemeral, read-heavy; no ACID needed                 |
