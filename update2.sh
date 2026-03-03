#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/GitHub/OnlineStatus}"
BRANCH="${BRANCH:-work}"

if [[ ! -d "$REPO_DIR/.git" ]]; then
  echo "[ERROR] Kein Git-Repository gefunden unter: $REPO_DIR" >&2
  exit 1
fi

cd "$REPO_DIR"

echo "[INFO] Vergleiche lokalen Stand mit origin/$BRANCH ..."
git fetch origin

LOCAL_HEAD="$(git rev-parse --short HEAD)"
REMOTE_HEAD="$(git rev-parse --short "origin/$BRANCH")"

if [[ "$LOCAL_HEAD" == "$REMOTE_HEAD" ]] && [[ -z "$(git status --porcelain)" ]]; then
  echo "[OK] Lokal ist bereits synchron mit origin/$BRANCH (Commit $LOCAL_HEAD)."
  exit 0
fi

echo "[WARN] Unterschiede erkannt."
echo "       Lokal:  $LOCAL_HEAD"
echo "       Remote: $REMOTE_HEAD"

echo "[INFO] Unterschiede (Name-Status):"
git diff --name-status "origin/$BRANCH"...HEAD || true

echo "[INFO] Setze lokales Repo exakt auf origin/$BRANCH zurück ..."
git checkout "$BRANCH"
git reset --hard "origin/$BRANCH"
git clean -fd

echo "[DONE] Lokale Dateien sind jetzt mit GitHub synchron."
