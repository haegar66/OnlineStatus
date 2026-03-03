#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${1:-$HOME/GitHub/OnlineStatus}"
TARGET_FILE="$REPO_DIR/app/main.py"

if [[ ! -f "$TARGET_FILE" ]]; then
  echo "[ERROR] Datei nicht gefunden: $TARGET_FILE" >&2
  echo "[INFO] Aufruf: $0 /pfad/zum/OnlineStatus-Repo" >&2
  exit 1
fi

python3 - "$TARGET_FILE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")

already_patched = (
    'group_id: str = Form("")' in text
    and 'normalized_group_id = int(group_id) if group_id else None' in text
    and 'group_id=normalized_group_id' in text
)

if already_patched:
    print("[INFO] Patch ist bereits vorhanden. Keine Änderung nötig.")
    sys.exit(0)

old = '''def create_system(
    request: Request,
    name: str = Form(...),
    description: str = Form(""),
    group_id: int = Form(None),
    status_id: int = Form(...),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin")
    db.add(
        ManagedSystem(
            tenant_id=actor.tenant_id,
            name=name,
            description=description,
            group_id=group_id,
            status_id=status_id,
        )
    )
'''

new = '''def create_system(
    request: Request,
    name: str = Form(...),
    description: str = Form(""),
    group_id: str = Form(""),
    status_id: int = Form(...),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    normalized_group_id = int(group_id) if group_id else None

    db.add(
        ManagedSystem(
            tenant_id=actor.tenant_id,
            name=name,
            description=description,
            group_id=normalized_group_id,
            status_id=status_id,
        )
    )
'''

if old not in text:
    print("[ERROR] Erwarteter Codeblock wurde nicht gefunden. Patch wurde NICHT angewendet.")
    sys.exit(2)

path.write_text(text.replace(old, new), encoding="utf-8")
print("[OK] Patch erfolgreich angewendet:", path)
PY

echo "[INFO] Syntaxprüfung..."
python3 -m py_compile "$TARGET_FILE"

echo "[DONE] Fertig. Nächste Schritte im Repo:"
echo "  git add app/main.py"
echo "  git commit -m 'Fix admin system creation when no group is selected'"
echo "  git push"
