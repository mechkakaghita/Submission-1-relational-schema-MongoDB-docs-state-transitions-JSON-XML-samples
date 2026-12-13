import hashlib
import json
from pathlib import Path
from lxml import etree
import jsonschema
from psycopg.types.json import Jsonb

from app.db import BASE_DIR, get_connection

XML_NS = {"m": "https://indgroup.ma/schemas/maintenance-requests"}


def _sha256(raw_bytes: bytes) -> str:
    return hashlib.sha256(raw_bytes).hexdigest()


def _record_import_log(cur, import_type: str, file_name: str, file_hash: str, report: dict):
    cur.execute(
        """
        INSERT INTO import_logs (
            import_type, file_name, file_hash, status,
            total_records, inserted_count, updated_count, skipped_count, error_count, report_details
        ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
        ON CONFLICT (import_type, file_hash) DO NOTHING
        RETURNING import_id;
        """,
        (
            import_type,
            file_name,
            file_hash,
            report["status"],
            report["total_records"],
            report["inserted_count"],
            report["updated_count"],
            report["skipped_count"],
            report["error_count"],
            Jsonb({"errors": report["errors"]}),
        ),
    )


def import_json_catalog(raw_bytes: bytes, file_name: str = "upload.json") -> dict:
    """Validate and idempotently import a JSON spare-parts catalog."""
    file_hash = _sha256(raw_bytes)
    report = {
        "import_type": "JSON_CATALOG",
        "file_name": file_name,
        "status": "FAILED",
        "total_records": 0,
        "inserted_count": 0,
        "updated_count": 0,
        "skipped_count": 0,
        "error_count": 0,
        "errors": [],
    }

    try:
        payload = json.loads(raw_bytes.decode("utf-8"))
        schema = json.loads((BASE_DIR / "schemas" / "parts_catalog.schema.json").read_text(encoding="utf-8"))
        jsonschema.validate(instance=payload, schema=schema)
    except (UnicodeDecodeError, json.JSONDecodeError, jsonschema.ValidationError) as exc:
        report["error_count"] = 1
        report["errors"].append(f"Schema validation error: {exc.message if hasattr(exc, 'message') else exc}")
        return report

    parts = payload.get("parts", [])
    report["total_records"] = len(parts)

    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT import_id FROM import_logs WHERE import_type = 'JSON_CATALOG' AND file_hash = %s;",
                (file_hash,),
            )
            if cur.fetchone():
                report["status"] = "DUPLICATE_SKIPPED"
                report["skipped_count"] = len(parts)
                return report

            for part in parts:
                cur.execute(
                    """
                    INSERT INTO spare_parts (
                        part_sku, name, description, category, unit_of_measure,
                        unit_cost, reorder_level, supplier_name, is_active
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
                    ON CONFLICT (part_sku) DO UPDATE SET
                        name = EXCLUDED.name,
                        description = EXCLUDED.description,
                        category = EXCLUDED.category,
                        unit_of_measure = EXCLUDED.unit_of_measure,
                        unit_cost = EXCLUDED.unit_cost,
                        reorder_level = EXCLUDED.reorder_level,
                        supplier_name = EXCLUDED.supplier_name,
                        is_active = EXCLUDED.is_active
                    RETURNING part_id, (xmax = 0) AS is_insert;
                    """,
                    (
                        part["part_sku"],
                        part["name"],
                        part.get("description"),
                        part["category"],
                        part["unit_of_measure"],
                        part["unit_cost"],
                        part["reorder_level"],
                        part.get("supplier_name"),
                        part.get("is_active", True),
                    ),
                )
                row = cur.fetchone()
                part_id = row["part_id"]
                if row["is_insert"]:
                    report["inserted_count"] += 1
                else:
                    report["updated_count"] += 1

                for st in part.get("site_stock", []):
                    cur.execute("SELECT site_id FROM sites WHERE site_code = %s;", (st["site_code"],))
                    site_row = cur.fetchone()
                    if not site_row:
                        report["error_count"] += 1
                        report["errors"].append(f"Unknown site_code '{st['site_code']}' for {part['part_sku']}")
                        continue
                    cur.execute(
                        """
                        INSERT INTO stock_levels (site_id, part_id, quantity_on_hand, bin_location)
                        VALUES (%s, %s, %s, %s)
                        ON CONFLICT (site_id, part_id) DO UPDATE SET
                            quantity_on_hand = GREATEST(stock_levels.quantity_reserved, EXCLUDED.quantity_on_hand),
                            bin_location = COALESCE(EXCLUDED.bin_location, stock_levels.bin_location);
                        """,
                        (site_row["site_id"], part_id, st["quantity_on_hand"], st.get("bin_location")),
                    )

            report["status"] = "PARTIAL" if report["error_count"] > 0 else "SUCCESS"
            _record_import_log(cur, "JSON_CATALOG", file_name, file_hash, report)
        conn.commit()

    return report


def import_xml_requests(raw_bytes: bytes, file_name: str = "upload.xml") -> dict:
    """Validate and idempotently import XML maintenance requests."""
    file_hash = _sha256(raw_bytes)
    report = {
        "import_type": "XML_REQUESTS",
        "file_name": file_name,
        "status": "FAILED",
        "total_records": 0,
        "inserted_count": 0,
        "updated_count": 0,
        "skipped_count": 0,
        "error_count": 0,
        "errors": [],
    }

    try:
        xsd_doc = etree.parse(str(BASE_DIR / "schemas" / "maintenance_requests.xsd"))
        schema = etree.XMLSchema(xsd_doc)
        xml_doc = etree.fromstring(raw_bytes)
        schema.assertValid(xml_doc)
    except (etree.XMLSyntaxError, etree.DocumentInvalid) as exc:
        report["error_count"] = 1
        report["errors"].append(f"XSD validation error: {exc}")
        return report

    requests = xml_doc.findall("m:request", XML_NS)
    report["total_records"] = len(requests)

    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                "SELECT import_id FROM import_logs WHERE import_type = 'XML_REQUESTS' AND file_hash = %s;",
                (file_hash,),
            )
            if cur.fetchone():
                report["status"] = "DUPLICATE_SKIPPED"
                report["skipped_count"] = len(requests)
                return report

            for req in requests:
                ext_id = req.findtext("m:externalRequestId", namespaces=XML_NS)
                site_code = req.findtext("m:siteCode", namespaces=XML_NS)
                asset_tag = req.findtext("m:assetTag", namespaces=XML_NS)

                cur.execute(
                    """
                    SELECT e.equipment_id, e.site_id
                    FROM equipment e
                    JOIN sites s ON s.site_id = e.site_id
                    WHERE s.site_code = %s AND e.asset_tag = %s;
                    """,
                    (site_code, asset_tag),
                )
                eq = cur.fetchone()
                if not eq:
                    report["error_count"] += 1
                    report["errors"].append(f"{ext_id}: unknown site/equipment ({site_code}/{asset_tag})")
                    continue

                cur.execute("SELECT nextval('interventions_intervention_id_seq') AS seq_id;")
                seq_id = cur.fetchone()["seq_id"]
                ref = f"INT-2026-{seq_id:04d}"

                cur.execute(
                    """
                    INSERT INTO interventions (
                        intervention_id, intervention_ref, external_request_id,
                        site_id, equipment_id, title, description,
                        intervention_type, priority, status, scheduled_start, scheduled_end
                    ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, 'OPEN', %s, %s)
                    ON CONFLICT (external_request_id) DO NOTHING
                    RETURNING intervention_id;
                    """,
                    (
                        seq_id,
                        ref,
                        ext_id,
                        eq["site_id"],
                        eq["equipment_id"],
                        req.findtext("m:title", namespaces=XML_NS),
                        req.findtext("m:description", namespaces=XML_NS),
                        req.findtext("m:interventionType", namespaces=XML_NS),
                        req.findtext("m:priority", namespaces=XML_NS),
                        req.findtext("m:scheduledStart", namespaces=XML_NS),
                        req.findtext("m:scheduledEnd", namespaces=XML_NS),
                    ),
                )
                inserted = cur.fetchone()
                if not inserted:
                    report["skipped_count"] += 1
                    continue

                report["inserted_count"] += 1
                cur.execute(
                    """
                    INSERT INTO intervention_status_history (intervention_id, from_status, to_status, changed_by, reason)
                    VALUES (%s, NULL, 'OPEN', 'xml-importer', %s);
                    """,
                    (seq_id, f"Imported from XML request {ext_id}"),
                )

                for part_el in req.findall("m:requestedParts/m:part", XML_NS):
                    sku = part_el.findtext("m:partSku", namespaces=XML_NS)
                    qty = int(part_el.findtext("m:quantity", namespaces=XML_NS))
                    cur.execute("SELECT part_id FROM spare_parts WHERE part_sku = %s;", (sku,))
                    part_row = cur.fetchone()
                    if not part_row:
                        report["error_count"] += 1
                        report["errors"].append(f"{ext_id}: unknown partSku '{sku}'")
                        continue
                    cur.execute(
                        """
                        INSERT INTO intervention_parts (intervention_id, part_id, quantity_requested, reservation_status)
                        VALUES (%s, %s, %s, 'REQUESTED')
                        ON CONFLICT (intervention_id, part_id) DO NOTHING;
                        """,
                        (seq_id, part_row["part_id"], qty),
                    )

            report["status"] = "PARTIAL" if report["error_count"] > 0 else "SUCCESS"
            _record_import_log(cur, "XML_REQUESTS", file_name, file_hash, report)
        conn.commit()

    return report
