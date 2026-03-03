#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/GitHub/OnlineStatus}"
OUT_FILE="${1:-$HOME/OnlineStatus_fresh.zip}"

if [[ ! -d "$REPO_DIR" ]]; then
  echo "[ERROR] REPO_DIR existiert nicht: $REPO_DIR" >&2
  exit 1
fi

cd "$REPO_DIR"

zip -r "$OUT_FILE" . \
  -x ".git/*" \
  -x "__pycache__/*" \
  -x "*.pyc" \
  -x ".venv/*" \
  -x "*.db" \
  -x "*.sqlite" \
  -x "*.sqlite3"

echo "[INFO] ZIP erstellt: $OUT_FILE"
