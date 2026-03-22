#!/bin/bash
# ============================================================
# run.sh — One-click: setup infrastructure + run demo
# ============================================================
set -e

cd "$(dirname "$0")"

echo "==> Step 1/3: Setting up infrastructure..."
./setup.sh

echo ""
echo "==> Step 2/3: Installing Python dependencies..."
pip install -r app/requirements.txt -q

echo ""
echo "==> Step 3/3: Running demo..."
cd app
python3 demo.py
