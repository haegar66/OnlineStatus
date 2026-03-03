# OnlineStatus (MVP)

Ein installierbares, Docker-basiertes Intranet-Tool zur manuellen Pflege von Systemstatus mit Ampellogik und Störungsverwaltung.

## Enthaltene MVP-Funktionen

- Intranet-Weboberfläche mit Übersicht (`/`) und Adminbereich (`/admin`)
- Rollenmodell (Viewer, Editor, Admin) als Basis
- Frei konfigurierbare Statusdefinitionen (Label, Farbe, Priorität)
- Systeme mit Kategorie/Gruppe
- Störungen mit Pflichtfeldern:
  - Titel
  - Beschreibung
  - Startzeit
  - erwartetes Ende oder `unbekannt`
  - betroffene Systeme
- Timeline-Updates pro Störung
- Historie der Störungen der letzten 365 Tage auf der Übersichtsseite
- Audit-Log-Tabelle für Nachvollziehbarkeit

> Hinweis: Dieses MVP enthält bewusst eine einfache Header-basierte Auth-Simulation (`X-Auth-User`) für die ersten Integrationsschritte. Für Produktivbetrieb ist ein echtes Auth-Modul (LDAP/AD/OIDC/SAML) einzuplanen.

## Architektur (erweiterbar)

- **Monolith**: FastAPI + Jinja2 (Web + API in einem Container)
- **Datenbank**: MariaDB 11
- **Orchestrierung**: Docker Compose (Ubuntu-freundlich, später Podman/OpenShift migrierbar)

## Patch-Skript (Admin-Fehler "Keine Gruppe")

Wenn du den Fix gezielt als Skript einspielen möchtest, nutze:

```bash
./scripts/apply_admin_group_fix.sh ~/GitHub/OnlineStatus
```

Das Skript patcht `app/main.py` idempotent und führt danach eine Syntaxprüfung aus.

## Update-Skripte (lokal)

Für dein lokales WSL-Setup liegen zwei Hilfsskripte im Repo:
Zusätzlich gibt es ein Sync-Skript:

- `./scripts/sync_with_github.sh [sync|hard-reset|push]`
  - `sync` (Standard): zieht Fast-Forward oder pusht lokale Commits
  - `hard-reset`: setzt lokal hart auf `origin/work` zurück
  - `push`: pusht den aktuellen lokalen Branch nach GitHub


- `./scripts/sync_workspace_to_github.sh`
  - für Umgebungen, in denen GitHub evtl. blockiert ist (z. B. Proxy)
  - prüft GitHub-Erreichbarkeit und pusht bei Erfolg
  - erstellt bei Blockade automatisch ein `.bundle` als Fallback-Transfer

- `./update1.sh`
  - holt den neuesten Stand von `origin/work`
  - wendet bei vorhandener Datei automatisch `scripts/apply_admin_group_fix.sh` an
  - baut Container neu
  - startet den Stack (`docker compose up -d`)

- `./update2.sh`
  - vergleicht lokalen Stand mit `origin/work`
  - setzt bei Abweichungen lokal hart auf GitHub-Stand zurück

> Standardpfad ist `~/GitHub/OnlineStatus`.
> Optional kannst du `REPO_DIR` und `BRANCH` als Umgebungsvariablen setzen.

## Schnellstart

```bash
docker compose up --build
```

Danach erreichbar unter:
- Dashboard: `http://localhost:8080/`
- Admin: `http://localhost:8080/admin`


## Komplett neu anfangen (Clean Reset)

Wenn du bei `Interner Serverfehler` sauber bei Null starten willst:

```bash
cd ~/GitHub/OnlineStatus
chmod +x scripts/fresh_start_rebuild.sh
./scripts/fresh_start_rebuild.sh
```

Was das Skript macht:
- Git hart auf `origin/work` setzen
- Docker Stack stoppen
- DB-Volume löschen (kompletter Datenbank-Reset)
- Images neu bauen
- Stack neu starten und `/healthz` prüfen

Optional kannst du mit Umgebungsvariablen steuern:

```bash
RESET_GIT=0 RESET_DB=0 ./scripts/fresh_start_rebuild.sh
```

## Dateien als ZIP exportieren

```bash
cd ~/GitHub/OnlineStatus
chmod +x scripts/export_project_zip.sh
./scripts/export_project_zip.sh ~/OnlineStatus_fresh.zip
```

## Standarddaten

Beim ersten Start werden Seed-Daten erzeugt:
- Tenant: `Default`
- User: `admin` (Rolle: `admin`)
- Initiale Stati: Betriebsbereit, Teilstörung, Außer Betrieb, Wartung, Unbekannt

Standardmäßig wird der Header-User `admin` verwendet, wenn kein `X-Auth-User` gesetzt ist.

## APIs/Views

- `GET /` Übersicht Systeme + Störungen
- `GET /admin` Administrationsansicht
- `POST /admin/groups` Gruppe erstellen
- `POST /admin/statuses` Statusdefinition erstellen
- `POST /admin/systems` System erstellen
- `POST /admin/incidents` Störung erstellen
- `POST /admin/incidents/{id}/updates` Timeline-Update + optional schließen
- `GET /healthz` Healthcheck

## Roadmap für Integrationen

1. **SSO/Auth**: LDAP/AD, SAML/OIDC Adapter
2. **Mandanten/Rechte**: feinere Team-Scopes und Freigabe-Workflow (Draft/Review/Publish)
3. **Mail-Automation (HCL Notes + SMTP)**:
   - Whitelist/Signaturprüfung definierter Absender
   - Parser für Betreff-/Body-Format
   - Regeln: Anlegen, Updaten, Schließen von Störungen
4. **Notes-Konnektor**:
   - Auth gegen Notes/LDAP
   - Lesen/Schreiben relevanter Notes-Daten (falls erforderlich)
5. **TLS/SSL**:
   - Reverse Proxy (Traefik/Nginx) mit Zertifikatseinbindung

## Betriebshinweise

- Für Offline-Betrieb im Unternehmensnetz geeignet (keine externen Cloud-Abhängigkeiten)
- Datenhaltung aktuell ohne Migrationsframework; für Produktion Alembic ergänzen
- Backups über MariaDB-Volume-Strategie und regelmäßige Dumps
