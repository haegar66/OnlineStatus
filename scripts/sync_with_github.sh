#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${REPO_DIR:-$HOME/GitHub/OnlineStatus}"
BRANCH="${BRANCH:-work}"
MODE="${1:-sync}"

if [[ ! -d "$REPO_DIR/.git" ]]; then
  echo "[ERROR] Kein Git-Repository gefunden unter: $REPO_DIR" >&2
  exit 1
fi

cd "$REPO_DIR"

echo "[INFO] Repo: $REPO_DIR"
echo "[INFO] Branch: $BRANCH"

if ! git remote get-url origin >/dev/null 2>&1; then
  echo "[ERROR] Remote 'origin' ist nicht gesetzt."
  echo "[HINWEIS] Setzen mit: git remote add origin https://github.com/<user>/<repo>.git"
  exit 2
fi

git fetch origin
git checkout "$BRANCH"

LOCAL_HEAD="$(git rev-parse --short HEAD)"
REMOTE_HEAD="$(git rev-parse --short "origin/$BRANCH")"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "[ERROR] Lokale uncommitted Änderungen vorhanden."
  echo "[HINWEIS] Erst committen/stashen oder MODE 'hard-reset' nutzen."
  git status --short
  exit 3
fi

case "$MODE" in
  sync)
    if git merge-base --is-ancestor HEAD "origin/$BRANCH"; then
      if [[ "$LOCAL_HEAD" != "$REMOTE_HEAD" ]]; then
        echo "[INFO] Lokal ist hinter GitHub -> Fast-Forward Pull"
        git pull --ff-only origin "$BRANCH"
      else
        echo "[INFO] Lokal bereits auf GitHub-Stand"
      fi
    elif git merge-base --is-ancestor "origin/$BRANCH" HEAD; then
      echo "[INFO] Lokal ist vor GitHub -> Push"
      git push -u origin "$BRANCH"
    else
      echo "[ERROR] Lokal und Remote sind diverged."
      echo "[HINWEIS] Nutze: $0 hard-reset   (verwirft lokale Commits)"
      exit 4
    fi
    ;;
  hard-reset)
    echo "[WARN] Hard reset auf origin/$BRANCH"
    git reset --hard "origin/$BRANCH"
    git clean -fd
    ;;
  push)
    echo "[INFO] Push nach GitHub"
    git push -u origin "$BRANCH"
    ;;
  *)
    echo "[ERROR] Unbekannter Modus: $MODE"
    echo "[USAGE] $0 [sync|hard-reset|push]"
    exit 5
    ;;
esac

echo "[INFO] Finaler Stand"
echo "  local : $(git rev-parse --short HEAD)"
echo "  remote: $(git rev-parse --short "origin/$BRANCH")"
git status -sb
