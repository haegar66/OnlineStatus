#!/usr/bin/env bash
set -euo pipefail

BRANCH="${BRANCH:-work}"
REMOTE_NAME="${REMOTE_NAME:-origin}"
REMOTE_URL="${REMOTE_URL:-https://github.com/haegar66/OnlineStatus.git}"
BUNDLE_PATH="${BUNDLE_PATH:-/tmp/onlinestatus_${BRANCH}.bundle}"

info() { echo "[INFO] $*"; }
warn() { echo "[WARN] $*"; }
err() { echo "[ERROR] $*" >&2; }

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  err "Dieses Skript muss innerhalb eines Git-Repositories ausgeführt werden."
  exit 1
fi

CURRENT_BRANCH="$(git branch --show-current)"
if [[ "$CURRENT_BRANCH" != "$BRANCH" ]]; then
  info "Wechsle auf Branch '$BRANCH' (aktuell: '$CURRENT_BRANCH')"
  git checkout "$BRANCH"
fi

if ! git remote get-url "$REMOTE_NAME" >/dev/null 2>&1; then
  info "Remote '$REMOTE_NAME' wird auf $REMOTE_URL gesetzt"
  git remote add "$REMOTE_NAME" "$REMOTE_URL"
else
  info "Remote '$REMOTE_NAME' vorhanden: $(git remote get-url "$REMOTE_NAME")"
fi

info "Versuche GitHub zu erreichen (git ls-remote) ..."
set +e
git ls-remote "$REMOTE_NAME" >/tmp/sync_ws_lsremote.out 2>/tmp/sync_ws_lsremote.err
LSREMOTE_RC=$?
set -e

if [[ $LSREMOTE_RC -ne 0 ]]; then
  warn "GitHub ist aus dieser Umgebung nicht erreichbar."
  warn "Fehlerausgabe:"
  cat /tmp/sync_ws_lsremote.err >&2

  info "Erzeuge Fallback-Bundle: $BUNDLE_PATH"
  git bundle create "$BUNDLE_PATH" "$BRANCH"
  info "Bundle erzeugt. Dieses Bundle lokal importieren mit:"
  echo "  git clone <repo-url> OnlineStatus || true"
  echo "  cd OnlineStatus"
  echo "  git pull"
  echo "  git fetch $BUNDLE_PATH $BRANCH"
  echo "  git checkout -B $BRANCH FETCH_HEAD"
  echo "  git push -u $REMOTE_NAME $BRANCH"
  exit 2
fi

info "GitHub erreichbar. Hole Remote-Stand ..."
git fetch "$REMOTE_NAME"

LOCAL_HEAD="$(git rev-parse --short HEAD)"
REMOTE_HEAD="$(git rev-parse --short "$REMOTE_NAME/$BRANCH" 2>/dev/null || echo "<none>")"
info "Lokaler Stand: $LOCAL_HEAD"
info "Remote-Stand: $REMOTE_HEAD"

if [[ -n "$(git status --porcelain)" ]]; then
  err "Uncommitted Änderungen vorhanden. Bitte erst committen oder staschen."
  git status --short
  exit 3
fi

info "Push nach GitHub ..."
git push -u "$REMOTE_NAME" "$BRANCH"
info "Synchronisation erfolgreich."
