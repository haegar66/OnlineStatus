#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/GitHub/OnlineStatus}"
BRANCH="${BRANCH:-work}"

if [[ ! -d "$REPO_DIR/.git" ]]; then
  echo "[ERROR] Kein Git-Repository gefunden unter: $REPO_DIR" >&2
  exit 1
fi

cd "$REPO_DIR"

echo "[INFO] Aktualisiere Code auf origin/$BRANCH ..."
git fetch origin
git checkout "$BRANCH"
git reset --hard "origin/$BRANCH"
git clean -fd


if [[ -x "./scripts/apply_admin_group_fix.sh" ]]; then
  echo "[INFO] Wende optionalen Admin-Fix an ..."
  ./scripts/apply_admin_group_fix.sh "$REPO_DIR" || true
fi

echo "[INFO] Stoppe laufende Container ..."
docker compose down

echo "[INFO] Baue Images neu ..."
docker compose build --no-cache

echo "[INFO] Starte Stack ..."
docker compose up -d

echo "[INFO] Status:"
docker compose ps

echo "[INFO] Web-Logs (letzte 80 Zeilen):"
docker compose logs --tail=80 web

echo "[DONE] Update + Start abgeschlossen."
