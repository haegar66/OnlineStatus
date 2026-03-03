#!/usr/bin/env bash
set -euo pipefail

# Creates transport artifacts so local machines can import workspace code
# even when the workspace cannot directly push to GitHub.

BRANCH="${BRANCH:-work}"
OUT_DIR="${OUT_DIR:-/tmp/onlinestatus_delivery}"
REPO_NAME="${REPO_NAME:-OnlineStatus}"

mkdir -p "$OUT_DIR"

log() { echo "[INFO] $*"; }
err() { echo "[ERROR] $*" >&2; }

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  err "Bitte im Git-Repository ausführen."
  exit 1
fi

CURRENT_BRANCH="$(git branch --show-current)"
if [[ "$CURRENT_BRANCH" != "$BRANCH" ]]; then
  log "Wechsle von '$CURRENT_BRANCH' auf '$BRANCH'"
  git checkout "$BRANCH"
fi

HEAD_SHA="$(git rev-parse --short HEAD)"
BUNDLE_PATH="$OUT_DIR/${REPO_NAME}_${BRANCH}_${HEAD_SHA}.bundle"
ZIP_PATH="$OUT_DIR/${REPO_NAME}_${BRANCH}_${HEAD_SHA}.zip"
INSTRUCTIONS_PATH="$OUT_DIR/IMPORT_ANLEITUNG_${BRANCH}_${HEAD_SHA}.txt"

log "Erzeuge Git-Bundle: $BUNDLE_PATH"
git bundle create "$BUNDLE_PATH" "$BRANCH"

log "Erzeuge ZIP ohne .git: $ZIP_PATH"
zip -r "$ZIP_PATH" . \
  -x ".git/*" \
  -x "__pycache__/*" \
  -x "*.pyc" \
  -x ".venv/*" \
  -x "*.db" \
  -x "*.sqlite" \
  -x "*.sqlite3" >/dev/null

cat > "$INSTRUCTIONS_PATH" <<TXT
OnlineStatus Transport-Artefakte
===============================
Branch : $BRANCH
Commit : $HEAD_SHA
Bundle : $BUNDLE_PATH
ZIP    : $ZIP_PATH

Empfohlener Weg (mit Historie) über Bundle:
------------------------------------------
cd ~/GitHub/OnlineStatus

# Falls Repo noch nicht existiert:
# git clone https://github.com/<user>/<repo>.git OnlineStatus

git fetch "$BUNDLE_PATH" "$BRANCH"
git checkout -B "$BRANCH" FETCH_HEAD
git push -u origin "$BRANCH"

Alternative (ohne Historie) über ZIP:
-------------------------------------
mkdir -p ~/GitHub/OnlineStatus
cd ~/GitHub/OnlineStatus
unzip "$ZIP_PATH" -d .
git add .
git commit -m "Import workspace snapshot $HEAD_SHA"
git push -u origin "$BRANCH"
TXT

log "Fertig. Dateien:"
ls -lh "$BUNDLE_PATH" "$ZIP_PATH" "$INSTRUCTIONS_PATH"
log "Öffne Anleitung: $INSTRUCTIONS_PATH"
