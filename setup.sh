#!/bin/bash
# ============================================================
# setup.sh — Initialize PostgreSQL primary + replica + Redis
# All data stored under ./data/ (self-contained, portable)
# ============================================================
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DATA_DIR="$PROJECT_DIR/data"
PRIMARY_DATA="$DATA_DIR/primary"
REPLICA_DATA="$DATA_DIR/replica"
PRIMARY_PORT=5440
REPLICA_PORT=5441
REDIS_PORT=6379
DB_USER="postgres"
DB_PASS="CSE2026"

# Locate PostgreSQL binaries
PG_BIN="$(pg_config --bindir 2>/dev/null || echo /opt/homebrew/bin)"
echo "==> PostgreSQL binaries: $PG_BIN"

# ── Teardown any previous run ────────────────────────────────
echo "==> Stopping previous instances (if any)..."
"$PG_BIN/pg_ctl" -D "$PRIMARY_DATA" stop -m fast 2>/dev/null || true
"$PG_BIN/pg_ctl" -D "$REPLICA_DATA" stop -m fast 2>/dev/null || true
redis-cli -p $REDIS_PORT shutdown 2>/dev/null || true
rm -rf "$DATA_DIR"
mkdir -p "$DATA_DIR"

# ── Check ports ──────────────────────────────────────────────
for PORT in $PRIMARY_PORT $REPLICA_PORT $REDIS_PORT; do
    if lsof -i :$PORT -sTCP:LISTEN >/dev/null 2>&1; then
        echo "ERROR: Port $PORT is already in use."
        echo "  Stop the service on that port and re-run this script."
        echo "  Common fix: brew services stop postgresql@14"
        exit 1
    fi
done

# ── Initialize primary ──────────────────────────────────────
echo "==> Initializing primary data directory..."
"$PG_BIN/initdb" \
    -D "$PRIMARY_DATA" \
    -U "$DB_USER" \
    --no-locale \
    --encoding=UTF8 \
    --auth-local=trust \
    --auth-host=md5 \
    --pwfile=<(echo "$DB_PASS") \
    > "$DATA_DIR/initdb.log" 2>&1

# Append replication config to the default postgresql.conf
echo "" >> "$PRIMARY_DATA/postgresql.conf"
cat "$PROJECT_DIR/postgres/primary/postgresql.conf" >> "$PRIMARY_DATA/postgresql.conf"

# Replace pg_hba.conf with ours (allows replication connections)
cp "$PROJECT_DIR/postgres/primary/pg_hba.conf" "$PRIMARY_DATA/pg_hba.conf"

# ── Start primary ────────────────────────────────────────────
echo "==> Starting primary on port $PRIMARY_PORT..."
"$PG_BIN/pg_ctl" \
    -D "$PRIMARY_DATA" \
    -l "$DATA_DIR/primary.log" \
    -o "-p $PRIMARY_PORT" \
    start

# Wait for primary to accept connections
until "$PG_BIN/pg_isready" -p $PRIMARY_PORT -U "$DB_USER" -q 2>/dev/null; do
    sleep 1
done
echo "==> Primary is ready."

# ── Create shard databases and schema ────────────────────────
echo "==> Creating shard databases and schema..."
"$PG_BIN/psql" -p $PRIMARY_PORT -U "$DB_USER" -d postgres \
    -f "$PROJECT_DIR/postgres/init.sql" \
    > "$DATA_DIR/init.log" 2>&1
echo "==> Schema created on shard_0 and shard_1."

# ── Create replica via pg_basebackup ────────────────────────
echo "==> Creating replica via pg_basebackup..."
PGPASSWORD="$DB_PASS" "$PG_BIN/pg_basebackup" \
    -h localhost \
    -p $PRIMARY_PORT \
    -U "$DB_USER" \
    -D "$REPLICA_DATA" \
    -Fp -Xs -R \
    > "$DATA_DIR/basebackup.log" 2>&1
echo "==> Replica data directory created with standby.signal."

# ── Start replica ────────────────────────────────────────────
echo "==> Starting replica on port $REPLICA_PORT..."
"$PG_BIN/pg_ctl" \
    -D "$REPLICA_DATA" \
    -l "$DATA_DIR/replica.log" \
    -o "-p $REPLICA_PORT" \
    start

until "$PG_BIN/pg_isready" -p $REPLICA_PORT -U "$DB_USER" -q 2>/dev/null; do
    sleep 1
done
echo "==> Replica is ready (standby mode)."

# ── Verify replication ───────────────────────────────────────
echo "==> Verifying replication..."
"$PG_BIN/psql" -p $PRIMARY_PORT -U "$DB_USER" -d postgres -c \
    "SELECT client_addr, state, sent_lsn, replay_lsn FROM pg_stat_replication;"

# ── Start Redis ──────────────────────────────────────────────
echo "==> Starting Redis on port $REDIS_PORT..."
redis-server \
    --daemonize yes \
    --port $REDIS_PORT \
    --dir "$DATA_DIR" \
    --dbfilename redis.rdb \
    --logfile "$DATA_DIR/redis.log"
echo "==> Redis is ready."

# ── Done ─────────────────────────────────────────────────────
echo ""
echo "============================================================"
echo "  All services running (data stored in ./data/)"
echo "  Primary:  localhost:$PRIMARY_PORT"
echo "  Replica:  localhost:$REPLICA_PORT"
echo "  Redis:    localhost:$REDIS_PORT"
echo "============================================================"
