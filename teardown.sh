#!/bin/bash
# ============================================================
# teardown.sh — Stop all services and optionally clean data
# ============================================================
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
DATA_DIR="$PROJECT_DIR/data"
PG_BIN="$(pg_config --bindir 2>/dev/null || echo /opt/homebrew/bin)"

echo "==> Stopping PostgreSQL primary..."
"$PG_BIN/pg_ctl" -D "$DATA_DIR/primary" stop -m fast 2>/dev/null && echo "    Stopped." || echo "    Not running."

echo "==> Stopping PostgreSQL replica..."
"$PG_BIN/pg_ctl" -D "$DATA_DIR/replica" stop -m fast 2>/dev/null && echo "    Stopped." || echo "    Not running."

echo "==> Stopping Redis..."
redis-cli -p 6379 shutdown 2>/dev/null && echo "    Stopped." || echo "    Not running."

if [ "$1" = "--clean" ]; then
    echo "==> Removing data directory..."
    rm -rf "$DATA_DIR"
    echo "    Cleaned."
fi

echo "==> Done."
