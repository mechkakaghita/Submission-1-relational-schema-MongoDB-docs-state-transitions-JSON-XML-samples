# Project Structure & File Guide (Submission 1)

**Course:** Data Kickoff — Master Data / Data Engineering  
**Project:** Industrial Maintenance Intervention Management System

---

## 1. `sql/` — Relational Database (PostgreSQL)

PostgreSQL stores **structured, transactional data** where strict rules and relationships matter.

- **`01_schema.sql`**  
  Creates the 10 tables (`sites`, `equipment`, `technicians`, `spare_parts`, `stock_levels`, `interventions`, `intervention_parts`, `intervention_status_history`, `import_logs`, `sync_outbox`), their primary/foreign keys, business rules (e.g., reserved stock can never exceed stock on hand), and indexes for fast searching.
- **`02_seed_sample_data.sql`**  
  Inserts realistic sample data (2 industrial sites, 3 machines, 2 technicians, 5 spare parts, stock levels, and 3 interventions) so you can test queries right away.

---

## 2. `mongodb/` — Document Database (MongoDB)

MongoDB stores **flexible, nested documents**—ideal for detailed technician reports that don't fit neatly into flat SQL tables.

- **`sample_intervention_reports.json`**  
  Two example intervention reports (`FINALIZED` and `DRAFT`) linked to PostgreSQL via `intervention_id`. Each report contains nested sections like `execution_summary`, `diagnostics` (fault codes + sensor measurements), `checklist`, and `parts_used`.
- **`init_mongodb.js`**  
  Sets up the `intervention_reports` collection in MongoDB with a `$jsonSchema` validator (to enforce required fields) and indexes on nested fields (like `diagnostics.fault_codes`) for fast queries.

---

## 3. `schemas/` — Validation Rules for Incoming Files

Before importing external files into the database, the app checks that they follow the exact expected format.

- **`parts_catalog.schema.json`**  
  A **JSON Schema** that defines the rules for spare-parts catalog files (required fields, valid units like `UNIT` or `LITER`, non-negative prices).
- **`maintenance_requests.xsd`**  
  An **XML Schema (XSD)** that defines the rules for incoming maintenance request files (valid priorities like `CRITICAL`, positive part quantities, and a unique `externalRequestId` to prevent duplicates).

---

## 4. `data/` — Sample Import Files

Example files that match the schemas above, used to test importing data without creating duplicates.

- **`sample_parts_catalog.json`**  
  Sample spare-parts catalog (5 parts + initial warehouse stock).
- **`sample_maintenance_requests.xml`**  
  Sample batch of 3 maintenance requests ready to be imported.

---

## 5. `docs/` — Documentation & Visuals

- **`state_transitions.md`**  
  Explains the **8-state lifecycle** of an intervention (`DRAFT → OPEN → ASSIGNED → PARTS_RESERVED → IN_PROGRESS → COMPLETED → CLOSED` or `CANCELLED`), including rules like "reject partial stock reservations" and "release reserved stock if cancelled."
- **`submission_1_preview.html`**  
  A standalone web page you can open in any browser to visually see the ER diagram, state machine, and sample data summary.

---

## 6. Root Files

- **`README.md`**  
  Project overview, ER diagram, and key design decisions.
- **`.gitignore`**  
  Tells Git to ignore `.venv/` (your local Python environment) and temporary Python cache files so they aren't uploaded to your repository.
