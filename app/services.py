from app.db import get_connection


def get_reference_data() -> dict:
    """Fetch active sites, equipment, and technicians for UI dropdowns."""
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT site_id, site_code, name FROM sites WHERE is_active = TRUE ORDER BY site_code;")
            sites = cur.fetchall()
            cur.execute(
                "SELECT equipment_id, site_id, asset_tag, name, status FROM equipment ORDER BY asset_tag;"
            )
            equipment = cur.fetchall()
            cur.execute(
                "SELECT technician_id, employee_code, full_name, specialty FROM technicians WHERE is_active = TRUE ORDER BY full_name;"
            )
            technicians = cur.fetchall()
    return {"sites": sites, "equipment": equipment, "technicians": technicians}


def search_interventions(filters: dict) -> list[dict]:
    """Parameterized multi-criteria search across interventions, sites, equipment, and technicians."""
    clauses = ["1=1"]
    params = []

    if filters.get("status"):
        clauses.append("i.status = %s")
        params.append(filters["status"])
    if filters.get("priority"):
        clauses.append("i.priority = %s")
        params.append(filters["priority"])
    if filters.get("site_id"):
        clauses.append("i.site_id = %s")
        params.append(int(filters["site_id"]))
    if filters.get("intervention_type"):
        clauses.append("i.intervention_type = %s")
        params.append(filters["intervention_type"])
    if filters.get("q"):
        like = f"%{filters['q'].strip()}%"
        clauses.append(
            "(i.intervention_ref ILIKE %s OR i.title ILIKE %s OR e.asset_tag ILIKE %s OR COALESCE(t.full_name, '') ILIKE %s)"
        )
        params.extend([like, like, like, like])

    sql = f"""
        SELECT
            i.intervention_id,
            i.intervention_ref,
            i.title,
            i.intervention_type,
            i.priority,
            i.status,
            i.scheduled_start,
            i.created_at,
            s.site_code,
            s.name AS site_name,
            e.asset_tag,
            e.name AS equipment_name,
            t.full_name AS technician_name
        FROM interventions i
        JOIN sites s ON s.site_id = i.site_id
        JOIN equipment e ON e.equipment_id = i.equipment_id
        LEFT JOIN technicians t ON t.technician_id = i.assigned_technician_id
        WHERE {' AND '.join(clauses)}
        ORDER BY i.created_at DESC, i.intervention_id DESC;
    """
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            return cur.fetchall()


def create_intervention(data: dict) -> dict:
    """Create a new intervention and record its initial status in history."""
    tech_id = int(data["assigned_technician_id"]) if data.get("assigned_technician_id") else None
    initial_status = "ASSIGNED" if tech_id else "OPEN"

    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT nextval('interventions_intervention_id_seq') AS seq_id;")
            seq_id = cur.fetchone()["seq_id"]
            ref = f"INT-2026-{seq_id:04d}"

            cur.execute(
                """
                INSERT INTO interventions (
                    intervention_id, intervention_ref, site_id, equipment_id,
                    assigned_technician_id, title, description,
                    intervention_type, priority, status, scheduled_start, scheduled_end
                ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
                RETURNING intervention_id, intervention_ref, status;
                """,
                (
                    seq_id,
                    ref,
                    int(data["site_id"]),
                    int(data["equipment_id"]),
                    tech_id,
                    data["title"].strip(),
                    data["description"].strip(),
                    data["intervention_type"],
                    data["priority"],
                    initial_status,
                    data.get("scheduled_start") or None,
                    data.get("scheduled_end") or None,
                ),
            )
            created = cur.fetchone()
            cur.execute(
                """
                INSERT INTO intervention_status_history (intervention_id, from_status, to_status, changed_by, reason)
                VALUES (%s, NULL, %s, 'web-ui', 'Created via web interface');
                """,
                (seq_id, initial_status),
            )
        conn.commit()
    return created


def get_recent_import_logs(limit: int = 10) -> list[dict]:
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT import_id, import_type, file_name, status,
                       total_records, inserted_count, updated_count, skipped_count, error_count, imported_at
                FROM import_logs
                ORDER BY imported_at DESC
                LIMIT %s;
                """,
                (limit,),
            )
            return cur.fetchall()
