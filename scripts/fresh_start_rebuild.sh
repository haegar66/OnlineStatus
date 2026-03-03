#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/GitHub/OnlineStatus}"
BRANCH="${BRANCH:-work}"
RESET_GIT="${RESET_GIT:-1}"          # 1 = hard reset on origin/branch
RESET_DB="${RESET_DB:-1}"            # 1 = remove docker volumes (DB reset)
REBUILD="${REBUILD:-1}"              # 1 = docker compose build --no-cache
START_STACK="${START_STACK:-1}"      # 1 = docker compose up -d
WAIT_HEALTH="${WAIT_HEALTH:-1}"      # 1 = wait for /healthz

log() { echo "[INFO] $*"; }
warn() { echo "[WARN] $*"; }
err() { echo "[ERROR] $*" >&2; }

if [[ ! -d "$REPO_DIR/.git" ]]; then
  err "Kein Git-Repository gefunden unter: $REPO_DIR"
  exit 1
fi

cd "$REPO_DIR"

log "Repo: $REPO_DIR"
log "Branch: $BRANCH"

if [[ "$RESET_GIT" == "1" ]]; then
  if ! git remote get-url origin >/dev/null 2>&1; then
    err "Remote 'origin' fehlt. Bitte zuerst setzen: git remote add origin <repo-url>"
    exit 2
  fi

  log "Git-Sync (hard reset auf origin/$BRANCH)"
  git fetch origin
  git checkout "$BRANCH"
  git reset --hard "origin/$BRANCH"
  git clean -fd
else
  warn "RESET_GIT=0 -> Git-Dateien bleiben unverändert"
fi

if [[ "$RESET_DB" == "1" ]]; then
  log "Docker-Stack inkl. Volumes stoppen/entfernen (DB wird komplett zurückgesetzt)"
  docker compose down -v --remove-orphans || true
else
  log "Docker-Stack ohne Volume-Löschung stoppen"
  docker compose down --remove-orphans || true
fi

if [[ "$REBUILD" == "1" ]]; then
  log "Container neu bauen"
  docker compose build --no-cache
fi

if [[ "$START_STACK" == "1" ]]; then
  log "Stack starten"
  docker compose up -d
  docker compose ps

  if [[ "$WAIT_HEALTH" == "1" ]]; then
    log "Warte auf Healthcheck: http://localhost:8080/healthz"
    for i in {1..30}; do
      if curl -fsS http://localhost:8080/healthz >/dev/null 2>&1; then
        log "Healthcheck OK"
        break
      fi
      sleep 2
      if [[ "$i" == "30" ]]; then
        err "Healthcheck nicht erfolgreich. Letzte Logs:"
        docker compose logs --tail=120 web || true
        docker compose logs --tail=120 db || true
        exit 3
      fi
    done
  fi
fi

log "Fertig. Zugang: http://localhost:8080/  und  /admin"
