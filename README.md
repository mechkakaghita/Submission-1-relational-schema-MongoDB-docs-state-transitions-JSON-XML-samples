# Industrial Maintenance Intervention Management System — Submission 1

**Course:** Data Kickoff (December 2026)  
**Deliverable:** Submission 1 — Relational schema, sample MongoDB documents, state transitions, and sample JSON & XML files with validation schemas.

---

## 1. Repository Structure (Submission 1)

| Artifact | Path | Purpose |
| :--- | :--- | :--- |
| PostgreSQL DDL | [sql/01_schema.sql](sql/01_schema.sql) | Tables, primary/foreign keys, `CHECK` invariants, triggers, and B-tree/partial/GIN indexes. |
| Sample Relational Seed | [sql/02_seed_sample_data.sql](sql/02_seed_sample_data.sql) | Consistent sample sites, equipment, technicians, spare parts, stock levels, and interventions. |
| MongoDB Sample Reports | [mongodb/sample_intervention_reports.json](mongodb/sample_intervention_reports.json) | Rich nested documents (`FINALIZED` and `DRAFT`) linked to PostgreSQL via `intervention_id`. |
| MongoDB Schema & Indexes | [mongodb/init_mongodb.js](mongodb/init_mongodb.js) | `$jsonSchema` validator + unique and nested-field indexes (`diagnostics.fault_codes`, `diagnostics.measurements.within_spec`, etc.). |
| State Machine Spec | [docs/state_transitions.md](docs/state_transitions.md) | Lifecycle states, transition guards, atomic reservation/release rules, and cross-DB closure recovery. |
| JSON Schema (Catalog) | [schemas/parts_catalog.schema.json](schemas/parts_catalog.schema.json) | Draft-07 JSON Schema for validating spare-parts catalog imports. |
| Sample JSON Catalog | [data/sample_parts_catalog.json](data/sample_parts_catalog.json) | Valid spare-parts catalog payload matching the PostgreSQL seed data. |
| XML Schema (Requests) | [schemas/maintenance_requests.xsd](schemas/maintenance_requests.xsd) | W3C XSD 1.0 schema for incoming maintenance intervention requests. |
| Sample XML Requests | [data/sample_maintenance_requests.xml](data/sample_maintenance_requests.xml) | Valid XML batch with idempotency keys (`externalRequestId`) and part requirements. |

---

## 2. Relational Schema Overview (PostgreSQL)

```mermaid
erDiagram
    sites ||--o{ equipment : "hosts"
    sites ||--o{ technicians : "primary_site"
    sites ||--o{ stock_levels : "stores"
    sites ||--o{ interventions : "site"
    equipment ||--o{ interventions : "targets"
    technicians ||--o{ interventions : "assigned_to"
    spare_parts ||--o{ stock_levels : "tracked_at"
    interventions ||--o{ intervention_parts : "requires"
    spare_parts ||--o{ intervention_parts : "part"
    interventions ||--o{ intervention_status_history : "audits"

    sites {
        bigint site_id PK
        varchar site_code UK
        varchar name
        varchar city
    }
    equipment {
        bigint equipment_id PK
        bigint site_id FK
        varchar asset_tag UK
        varchar category
        varchar status
    }
    technicians {
        bigint technician_id PK
        varchar employee_code UK
        varchar full_name
        varchar specialty
    }
    spare_parts {
        bigint part_id PK
        varchar part_sku UK
        varchar unit_of_measure
        numeric unit_cost
    }
    stock_levels {
        bigint stock_id PK
        bigint site_id FK
        bigint part_id FK
        int quantity_on_hand
        int quantity_reserved
    }
    interventions {
        bigint intervention_id PK
        varchar intervention_ref UK
        varchar external_request_id UK
        bigint site_id FK
        bigint equipment_id FK
        bigint assigned_technician_id FK
        varchar status
        varchar priority
        varchar mongo_report_id
        varchar report_sync_status
        int version
    }
    intervention_parts {
        bigint intervention_part_id PK
        bigint intervention_id FK
        bigint part_id FK
        int quantity_requested
        int quantity_reserved
        int quantity_consumed
        varchar reservation_status
    }
    import_logs {
        bigint import_id PK
        varchar import_type
        char file_hash
        varchar status
        jsonb report_details
    }
    sync_outbox {
        bigint outbox_id PK
        varchar aggregate_type
        bigint aggregate_id
        varchar operation
        jsonb payload
        varchar status
    }
```

### Key Design Decisions
- **Cross-table site integrity:** `equipment` exposes `UNIQUE (site_id, equipment_id)` and `interventions` references `(site_id, equipment_id)` via a composite foreign key, making it impossible at the database level to attach equipment from Site A to an intervention at Site B.
- **Stock invariants:** `stock_levels` enforces `0 <= quantity_reserved <= quantity_on_hand`, so available stock (`quantity_on_hand - quantity_reserved`) can never become negative.
- **Idempotent imports:** `interventions.external_request_id` (`UNIQUE`) and `import_logs(import_type, file_hash)` (`UNIQUE`) prevent duplicate records when JSON or XML files are replayed.
- **Cross-database failure recovery:** `sync_outbox` and `interventions.report_sync_status` implement a transactional outbox pattern between PostgreSQL and MongoDB so partial failures during intervention closure can be safely retried without corrupting state.

---

## 3. PostgreSQL ↔ MongoDB Linking & Indexing

- **Relational-to-Document Link:** Each document in MongoDB `intervention_reports` stores `intervention_id` (matching `interventions.intervention_id`) and `intervention_ref` with unique indexes. PostgreSQL stores `mongo_report_id` and `report_sync_status` on `interventions`.
- **Nested-Field Indexing:** `mongodb/init_mongodb.js` defines indexes on `diagnostics.fault_codes` (multikey index), `diagnostics.measurements.within_spec` + `parameter`, `equipment.asset_tag` + `execution_summary.outcome`, and `technician.technician_id` + `report_status`.
