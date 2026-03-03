from datetime import datetime, timedelta
import time
from fastapi import FastAPI, Depends, Request, Form, HTTPException
from fastapi.responses import HTMLResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from sqlalchemy.orm import Session
from sqlalchemy import select
from sqlalchemy.exc import OperationalError
from passlib.context import CryptContext

from .database import Base, engine, get_db
from .models import (
    Tenant,
    User,
    StatusDefinition,
    SystemGroup,
    ManagedSystem,
    Incident,
    IncidentSystem,
    IncidentUpdate,
    AuditLog,
)

app = FastAPI(title="OnlineStatus")
app.mount("/static", StaticFiles(directory="app/static"), name="static")
templates = Jinja2Templates(directory="app/templates")
pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")


@app.on_event("startup")
def startup() -> None:
    retries = 20
    delay_seconds = 2

    last_error: Exception | None = None
    for _ in range(retries):
        try:
            Base.metadata.create_all(bind=engine)
            with next(get_db()) as db:
                seed_defaults(db)
            return
        except OperationalError as exc:
            last_error = exc
            time.sleep(delay_seconds)

    if last_error:
        raise last_error


def seed_defaults(db: Session) -> None:
    tenant = db.scalar(select(Tenant).where(Tenant.name == "Default"))
    if tenant:
        return

    tenant = Tenant(name="Default")
    db.add(tenant)
    db.flush()

    admin = User(
        username="admin",
        password_hash=pwd_context.hash("admin123"),
        role="admin",
        tenant_id=tenant.id,
    )
    db.add(admin)

    statuses = [
        ("operational", "Betriebsbereit", "#2E7D32", 4),
        ("degraded", "Teilstörung", "#F9A825", 3),
        ("down", "Außer Betrieb", "#C62828", 1),
        ("maintenance", "Wartung", "#1565C0", 2),
        ("unknown", "Unbekannt", "#616161", 0),
    ]
    for key, label, color, priority in statuses:
        db.add(
            StatusDefinition(
                tenant_id=tenant.id,
                key=key,
                label=label,
                color_hex=color,
                priority=priority,
            )
        )

    db.commit()


def get_actor(request: Request, db: Session) -> User:
    username = request.headers.get("X-Auth-User", "admin")
    user = db.scalar(select(User).where(User.username == username))
    if not user:
        raise HTTPException(status_code=401, detail="Unknown user")
    return user


def require_role(actor: User, *roles: str) -> None:
    if actor.role not in roles:
        raise HTTPException(status_code=403, detail="Insufficient permissions")


def write_audit(db: Session, actor: User, action: str, details: str = "") -> None:
    db.add(
        AuditLog(
            tenant_id=actor.tenant_id,
            actor=actor.username,
            action=action,
            details=details,
        )
    )
    db.commit()


def parse_optional_datetime(value: str) -> datetime | None:
    value = (value or "").strip()
    return datetime.fromisoformat(value) if value else None


@app.get("/", response_class=HTMLResponse)
def dashboard(request: Request, db: Session = Depends(get_db)):
    tenant = db.scalar(select(Tenant).where(Tenant.name == "Default"))
    systems = db.scalars(select(ManagedSystem).where(ManagedSystem.tenant_id == tenant.id)).all()
    incidents = db.scalars(
        select(Incident)
        .where(Incident.tenant_id == tenant.id)
        .where(Incident.started_at >= datetime.utcnow() - timedelta(days=365))
        .order_by(Incident.started_at.desc())
    ).all()
    statuses = {s.id: s for s in db.scalars(select(StatusDefinition).where(StatusDefinition.tenant_id == tenant.id)).all()}
    groups = {g.id: g for g in db.scalars(select(SystemGroup).where(SystemGroup.tenant_id == tenant.id)).all()}

    incident_ids = [incident.id for incident in incidents]
    incident_systems_map: dict[int, list[str]] = {incident_id: [] for incident_id in incident_ids}
    incident_updates_map: dict[int, list[IncidentUpdate]] = {incident_id: [] for incident_id in incident_ids}

    if incident_ids:
        all_systems = {
            system.id: system.name
            for system in db.scalars(select(ManagedSystem).where(ManagedSystem.tenant_id == tenant.id)).all()
        }

        incident_system_rows = db.scalars(
            select(IncidentSystem).where(IncidentSystem.incident_id.in_(incident_ids))
        ).all()
        for row in incident_system_rows:
            system_name = all_systems.get(row.system_id)
            if system_name:
                incident_systems_map[row.incident_id].append(system_name)

        incident_update_rows = db.scalars(
            select(IncidentUpdate)
            .where(IncidentUpdate.incident_id.in_(incident_ids))
            .order_by(IncidentUpdate.created_at.asc())
        ).all()
        for update in incident_update_rows:
            incident_updates_map[update.incident_id].append(update)

    grouped_map: dict[int | None, list[ManagedSystem]] = {}
    for system in systems:
        grouped_map.setdefault(system.group_id, []).append(system)

    grouped_systems = []
    for group_id, systems_in_group in grouped_map.items():
        group_name = groups[group_id].name if group_id in groups else "Ohne Kategorie"
        grouped_systems.append(
            {
                "group_name": group_name,
                "systems": sorted(systems_in_group, key=lambda item: item.name.lower()),
            }
        )

    grouped_systems.sort(key=lambda item: (item["group_name"] == "Ohne Kategorie", item["group_name"].lower()))

    return templates.TemplateResponse(
        "dashboard.html",
        {
            "request": request,
            "grouped_systems": grouped_systems,
            "statuses": statuses,
            "incidents": incidents,
            "incident_systems_map": incident_systems_map,
            "incident_updates_map": incident_updates_map,
        },
    )


@app.get("/admin", response_class=HTMLResponse)
def admin_panel(request: Request, db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin", "editor")

    tenant_id = actor.tenant_id
    groups = db.scalars(select(SystemGroup).where(SystemGroup.tenant_id == tenant_id)).all()
    statuses = db.scalars(select(StatusDefinition).where(StatusDefinition.tenant_id == tenant_id)).all()
    systems = db.scalars(select(ManagedSystem).where(ManagedSystem.tenant_id == tenant_id)).all()
    incidents = db.scalars(select(Incident).where(Incident.tenant_id == tenant_id).order_by(Incident.started_at.desc())).all()

    incident_system_ids_map: dict[int, set[int]] = {}
    if incidents:
        incident_ids = [incident.id for incident in incidents]
        incident_links = db.scalars(select(IncidentSystem).where(IncidentSystem.incident_id.in_(incident_ids))).all()
        for link in incident_links:
            incident_system_ids_map.setdefault(link.incident_id, set()).add(link.system_id)

    return templates.TemplateResponse(
        "admin.html",
        {
            "request": request,
            "actor": actor,
            "groups": groups,
            "statuses": statuses,
            "systems": systems,
            "incidents": incidents,
            "incident_system_ids_map": incident_system_ids_map,
        },
    )


@app.post("/admin/groups")
def create_group(request: Request, name: str = Form(...), db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin")
    db.add(SystemGroup(tenant_id=actor.tenant_id, name=name))
    db.commit()
    write_audit(db, actor, "group.create", name)
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/statuses")
def create_status(
    request: Request,
    key: str = Form(...),
    label: str = Form(...),
    color_hex: str = Form(...),
    priority: int = Form(...),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin")
    db.add(
        StatusDefinition(
            tenant_id=actor.tenant_id,
            key=key,
            label=label,
            color_hex=color_hex,
            priority=priority,
        )
    )
    db.commit()
    write_audit(db, actor, "status.create", f"{key}:{label}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/systems")
def create_system(
    request: Request,
    name: str = Form(...),
    description: str = Form(""),
    group_id: str = Form(""),
    status_id: int = Form(...),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    try:
        normalized_group_id = int(group_id) if group_id else None
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="Ungültige Gruppe") from exc

    db.add(
        ManagedSystem(
            tenant_id=actor.tenant_id,
            name=name,
            description=description,
            group_id=normalized_group_id,
            status_id=status_id,
        )
    )
    db.commit()
    write_audit(db, actor, "system.create", name)
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/incidents")
def create_incident(
    request: Request,
    title: str = Form(...),
    description: str = Form(...),
    started_at: str = Form(...),
    expected_end: str = Form(""),
    expected_end_unknown: bool = Form(False),
    systems: list[int] = Form(default=[]),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin", "editor")

    incident = Incident(
        tenant_id=actor.tenant_id,
        title=title,
        description=description,
        started_at=datetime.fromisoformat(started_at),
        expected_end=parse_optional_datetime(expected_end),
        expected_end_unknown=expected_end_unknown,
    )
    db.add(incident)
    db.flush()

    for system_id in systems:
        db.add(IncidentSystem(incident_id=incident.id, system_id=system_id))

    db.add(IncidentUpdate(incident_id=incident.id, message="Störung eröffnet"))
    db.commit()
    write_audit(db, actor, "incident.create", title)
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/incidents/{incident_id}/updates")
def add_incident_update(
    incident_id: int,
    request: Request,
    message: str = Form(...),
    close_incident: bool = Form(False),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin", "editor")

    incident = db.get(Incident, incident_id)
    if not incident:
        raise HTTPException(status_code=404, detail="Incident not found")

    db.add(IncidentUpdate(incident_id=incident.id, message=message))
    if close_incident:
        incident.closed_at = datetime.utcnow()
    db.commit()
    write_audit(db, actor, "incident.update", f"#{incident_id}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/groups/{group_id}/edit")
def edit_group(group_id: int, request: Request, name: str = Form(...), db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    group = db.get(SystemGroup, group_id)
    if not group or group.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="Group not found")

    group.name = name.strip()
    db.commit()
    write_audit(db, actor, "group.edit", f"#{group_id}:{group.name}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/groups/{group_id}/delete")
def delete_group(group_id: int, request: Request, db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    group = db.get(SystemGroup, group_id)
    if not group or group.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="Group not found")

    has_systems = db.scalar(select(ManagedSystem).where(ManagedSystem.group_id == group_id).limit(1))
    if has_systems:
        raise HTTPException(status_code=400, detail="Gruppe ist noch Systemen zugewiesen")

    db.delete(group)
    db.commit()
    write_audit(db, actor, "group.delete", f"#{group_id}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/statuses/{status_id}/edit")
def edit_status(
    status_id: int,
    request: Request,
    key: str = Form(...),
    label: str = Form(...),
    color_hex: str = Form(...),
    priority: int = Form(...),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    status = db.get(StatusDefinition, status_id)
    if not status or status.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="Status not found")

    status.key = key.strip()
    status.label = label.strip()
    status.color_hex = color_hex
    status.priority = priority
    db.commit()
    write_audit(db, actor, "status.edit", f"#{status_id}:{status.key}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/statuses/{status_id}/delete")
def delete_status(status_id: int, request: Request, db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    status = db.get(StatusDefinition, status_id)
    if not status or status.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="Status not found")

    has_systems = db.scalar(select(ManagedSystem).where(ManagedSystem.status_id == status_id).limit(1))
    if has_systems:
        raise HTTPException(status_code=400, detail="Status wird noch von Systemen verwendet")

    db.delete(status)
    db.commit()
    write_audit(db, actor, "status.delete", f"#{status_id}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/systems/{system_id}/edit")
def edit_system(
    system_id: int,
    request: Request,
    name: str = Form(...),
    description: str = Form(""),
    group_id: str = Form(""),
    status_id: int = Form(...),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    system = db.get(ManagedSystem, system_id)
    if not system or system.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="System not found")

    try:
        normalized_group_id = int(group_id) if group_id else None
    except ValueError as exc:
        raise HTTPException(status_code=400, detail="Ungültige Gruppe") from exc

    system.name = name.strip()
    system.description = description.strip()
    system.group_id = normalized_group_id
    system.status_id = status_id
    db.commit()
    write_audit(db, actor, "system.edit", f"#{system_id}:{system.name}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/systems/{system_id}/delete")
def delete_system(system_id: int, request: Request, db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin")

    system = db.get(ManagedSystem, system_id)
    if not system or system.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="System not found")

    links = db.scalars(select(IncidentSystem).where(IncidentSystem.system_id == system_id)).all()
    for link in links:
        db.delete(link)
    db.delete(system)
    db.commit()
    write_audit(db, actor, "system.delete", f"#{system_id}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/incidents/{incident_id}/edit")
def edit_incident(
    incident_id: int,
    request: Request,
    title: str = Form(...),
    description: str = Form(...),
    started_at: str = Form(...),
    expected_end: str = Form(""),
    expected_end_unknown: bool = Form(False),
    systems: list[int] = Form(default=[]),
    close_incident: bool = Form(False),
    db: Session = Depends(get_db),
):
    actor = get_actor(request, db)
    require_role(actor, "admin", "editor")

    incident = db.get(Incident, incident_id)
    if not incident or incident.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="Incident not found")

    incident.title = title.strip()
    incident.description = description.strip()
    incident.started_at = datetime.fromisoformat(started_at)
    incident.expected_end = parse_optional_datetime(expected_end)
    incident.expected_end_unknown = expected_end_unknown
    incident.closed_at = datetime.utcnow() if close_incident else None

    old_links = db.scalars(select(IncidentSystem).where(IncidentSystem.incident_id == incident_id)).all()
    for link in old_links:
        db.delete(link)
    for system_id in systems:
        db.add(IncidentSystem(incident_id=incident_id, system_id=system_id))

    db.commit()
    write_audit(db, actor, "incident.edit", f"#{incident_id}:{incident.title}")
    return RedirectResponse("/admin", status_code=303)


@app.post("/admin/incidents/{incident_id}/delete")
def delete_incident(incident_id: int, request: Request, db: Session = Depends(get_db)):
    actor = get_actor(request, db)
    require_role(actor, "admin", "editor")

    incident = db.get(Incident, incident_id)
    if not incident or incident.tenant_id != actor.tenant_id:
        raise HTTPException(status_code=404, detail="Incident not found")

    updates = db.scalars(select(IncidentUpdate).where(IncidentUpdate.incident_id == incident_id)).all()
    links = db.scalars(select(IncidentSystem).where(IncidentSystem.incident_id == incident_id)).all()
    for row in updates + links:
        db.delete(row)
    db.delete(incident)
    db.commit()
    write_audit(db, actor, "incident.delete", f"#{incident_id}")
    return RedirectResponse("/admin", status_code=303)


@app.get("/healthz")
def healthcheck():
    return {"status": "ok"}
