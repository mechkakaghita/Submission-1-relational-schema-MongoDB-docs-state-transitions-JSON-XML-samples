-- =============================================================================
-- Data Kickoff - Individual Capstone Project (Submission 1)
-- Industrial Maintenance Intervention Management System
-- PostgreSQL 15+ Relational Schema
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- Utility trigger function to maintain updated_at timestamps
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- -----------------------------------------------------------------------------
-- 1. Sites (Industrial plants / facilities)
-- -----------------------------------------------------------------------------
CREATE TABLE sites (
    site_id         BIGSERIAL PRIMARY KEY,
    site_code       VARCHAR(32) NOT NULL UNIQUE,
    name            VARCHAR(150) NOT NULL,
    city            VARCHAR(100) NOT NULL,
    country         VARCHAR(100) NOT NULL DEFAULT 'Morocco',
    address         TEXT,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_site_code_format CHECK (site_code ~ '^[A-Z0-9_-]{2,32}$')
);

CREATE TRIGGER trg_sites_updated_at
    BEFORE UPDATE ON sites
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 2. Equipment (Industrial assets located at a specific site)
-- -----------------------------------------------------------------------------
CREATE TABLE equipment (
    equipment_id    BIGSERIAL PRIMARY KEY,
    site_id         BIGINT NOT NULL REFERENCES sites(site_id) ON DELETE RESTRICT,
    asset_tag       VARCHAR(50) NOT NULL UNIQUE,
    name            VARCHAR(150) NOT NULL,
    category        VARCHAR(80) NOT NULL,
    manufacturer    VARCHAR(100),
    model           VARCHAR(100),
    serial_number   VARCHAR(100),
    status          VARCHAR(30) NOT NULL DEFAULT 'OPERATIONAL',
    installed_at    DATE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_equipment_site_pair UNIQUE (site_id, equipment_id),
    CONSTRAINT chk_equipment_status CHECK (
        status IN ('OPERATIONAL', 'UNDER_MAINTENANCE', 'OUT_OF_SERVICE', 'DECOMMISSIONED')
    )
);

CREATE INDEX idx_equipment_site_status ON equipment(site_id, status);
CREATE INDEX idx_equipment_category ON equipment(category);

CREATE TRIGGER trg_equipment_updated_at
    BEFORE UPDATE ON equipment
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 3. Technicians (Maintenance engineers & operators)
-- -----------------------------------------------------------------------------
CREATE TABLE technicians (
    technician_id   BIGSERIAL PRIMARY KEY,
    employee_code   VARCHAR(32) NOT NULL UNIQUE,
    full_name       VARCHAR(150) NOT NULL,
    email           VARCHAR(180) NOT NULL UNIQUE,
    phone           VARCHAR(40),
    specialty       VARCHAR(80) NOT NULL,
    primary_site_id BIGINT REFERENCES sites(site_id) ON DELETE SET NULL,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_technicians_site_active ON technicians(primary_site_id, is_active);
CREATE INDEX idx_technicians_specialty ON technicians(specialty);

CREATE TRIGGER trg_technicians_updated_at
    BEFORE UPDATE ON technicians
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 4. Spare Parts Catalog (Populated / updated idempotently via JSON catalog)
-- -----------------------------------------------------------------------------
CREATE TABLE spare_parts (
    part_id         BIGSERIAL PRIMARY KEY,
    part_sku        VARCHAR(50) NOT NULL UNIQUE,
    name            VARCHAR(150) NOT NULL,
    description     TEXT,
    category        VARCHAR(80) NOT NULL,
    unit_of_measure VARCHAR(20) NOT NULL DEFAULT 'UNIT',
    unit_cost       NUMERIC(12, 2) NOT NULL,
    reorder_level   INTEGER NOT NULL DEFAULT 5,
    supplier_name   VARCHAR(150),
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_spare_parts_sku CHECK (part_sku ~ '^[A-Z0-9_-]{3,50}$'),
    CONSTRAINT chk_spare_parts_cost CHECK (unit_cost >= 0),
    CONSTRAINT chk_spare_parts_reorder CHECK (reorder_level >= 0),
    CONSTRAINT chk_spare_parts_uom CHECK (
        unit_of_measure IN ('UNIT', 'KG', 'LITER', 'METER', 'BOX', 'SET')
    )
);

CREATE INDEX idx_spare_parts_category ON spare_parts(category);

CREATE TRIGGER trg_spare_parts_updated_at
    BEFORE UPDATE ON spare_parts
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 5. Site Stock Levels (Physical & reserved quantities per site and part)
--    Invariant: 0 <= quantity_reserved <= quantity_on_hand
--    Available stock = quantity_on_hand - quantity_reserved
-- -----------------------------------------------------------------------------
CREATE TABLE stock_levels (
    stock_id            BIGSERIAL PRIMARY KEY,
    site_id             BIGINT NOT NULL REFERENCES sites(site_id) ON DELETE RESTRICT,
    part_id             BIGINT NOT NULL REFERENCES spare_parts(part_id) ON DELETE RESTRICT,
    quantity_on_hand    INTEGER NOT NULL DEFAULT 0,
    quantity_reserved   INTEGER NOT NULL DEFAULT 0,
    bin_location        VARCHAR(50),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_stock_site_part UNIQUE (site_id, part_id),
    CONSTRAINT chk_stock_on_hand CHECK (quantity_on_hand >= 0),
    CONSTRAINT chk_stock_reserved CHECK (quantity_reserved >= 0),
    CONSTRAINT chk_stock_reserved_lte_on_hand CHECK (quantity_reserved <= quantity_on_hand)
);

CREATE INDEX idx_stock_levels_part ON stock_levels(part_id);

CREATE TRIGGER trg_stock_levels_updated_at
    BEFORE UPDATE ON stock_levels
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 6. Maintenance Interventions (Core lifecycle entity)
--    Composite FK (site_id, equipment_id) guarantees equipment belongs to site.
--    external_request_id guarantees idempotent XML import without duplicates.
-- -----------------------------------------------------------------------------
CREATE TABLE interventions (
    intervention_id         BIGSERIAL PRIMARY KEY,
    intervention_ref        VARCHAR(40) NOT NULL UNIQUE,
    external_request_id     VARCHAR(80) UNIQUE,
    site_id                 BIGINT NOT NULL REFERENCES sites(site_id) ON DELETE RESTRICT,
    equipment_id            BIGINT NOT NULL,
    assigned_technician_id  BIGINT REFERENCES technicians(technician_id) ON DELETE RESTRICT,
    title                   VARCHAR(200) NOT NULL,
    description             TEXT NOT NULL,
    intervention_type       VARCHAR(20) NOT NULL,
    priority                VARCHAR(20) NOT NULL DEFAULT 'MEDIUM',
    status                  VARCHAR(20) NOT NULL DEFAULT 'DRAFT',
    scheduled_start         TIMESTAMPTZ,
    scheduled_end           TIMESTAMPTZ,
    started_at              TIMESTAMPTZ,
    completed_at            TIMESTAMPTZ,
    closed_at               TIMESTAMPTZ,
    cancelled_at            TIMESTAMPTZ,
    cancellation_reason     TEXT,
    mongo_report_id         VARCHAR(64),
    report_sync_status      VARCHAR(20) NOT NULL DEFAULT 'NONE',
    version                 INTEGER NOT NULL DEFAULT 1,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_intervention_site_equipment
        FOREIGN KEY (site_id, equipment_id) REFERENCES equipment(site_id, equipment_id)
        ON DELETE RESTRICT,
    CONSTRAINT chk_intervention_type CHECK (
        intervention_type IN ('PREVENTIVE', 'CORRECTIVE', 'INSPECTION', 'EMERGENCY')
    ),
    CONSTRAINT chk_intervention_priority CHECK (
        priority IN ('LOW', 'MEDIUM', 'HIGH', 'CRITICAL')
    ),
    CONSTRAINT chk_intervention_status CHECK (
        status IN (
            'DRAFT', 'OPEN', 'ASSIGNED', 'PARTS_RESERVED',
            'IN_PROGRESS', 'COMPLETED', 'CLOSED', 'CANCELLED'
        )
    ),
    CONSTRAINT chk_intervention_report_sync CHECK (
        report_sync_status IN ('NONE', 'PENDING', 'SYNCED', 'FAILED')
    ),
    CONSTRAINT chk_intervention_schedule_window CHECK (
        scheduled_end IS NULL OR scheduled_start IS NULL OR scheduled_end >= scheduled_start
    ),
    CONSTRAINT chk_intervention_cancel_reason CHECK (
        status <> 'CANCELLED' OR (cancellation_reason IS NOT NULL AND LENGTH(TRIM(cancellation_reason)) > 0)
    ),
    CONSTRAINT chk_intervention_closed_report CHECK (
        status <> 'CLOSED' OR (mongo_report_id IS NOT NULL AND report_sync_status = 'SYNCED')
    )
);

CREATE INDEX idx_interventions_status_priority_sched
    ON interventions(status, priority, scheduled_start);
CREATE INDEX idx_interventions_site_equipment
    ON interventions(site_id, equipment_id);
CREATE INDEX idx_interventions_technician_status
    ON interventions(assigned_technician_id, status);
CREATE INDEX idx_interventions_active_site
    ON interventions(site_id, status)
    WHERE status NOT IN ('CLOSED', 'CANCELLED');

CREATE TRIGGER trg_interventions_updated_at
    BEFORE UPDATE ON interventions
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 7. Intervention Spare Part Reservations & Consumption
--    All-or-nothing reservation rule enforced in application transaction:
--    if any requested part cannot be fully reserved, the transaction rolls back.
-- -----------------------------------------------------------------------------
CREATE TABLE intervention_parts (
    intervention_part_id    BIGSERIAL PRIMARY KEY,
    intervention_id         BIGINT NOT NULL REFERENCES interventions(intervention_id) ON DELETE CASCADE,
    part_id                 BIGINT NOT NULL REFERENCES spare_parts(part_id) ON DELETE RESTRICT,
    quantity_requested      INTEGER NOT NULL,
    quantity_reserved       INTEGER NOT NULL DEFAULT 0,
    quantity_consumed       INTEGER NOT NULL DEFAULT 0,
    reservation_status      VARCHAR(20) NOT NULL DEFAULT 'REQUESTED',
    reserved_at             TIMESTAMPTZ,
    consumed_at             TIMESTAMPTZ,
    released_at             TIMESTAMPTZ,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_intervention_part UNIQUE (intervention_id, part_id),
    CONSTRAINT chk_ip_qty_requested CHECK (quantity_requested > 0),
    CONSTRAINT chk_ip_qty_reserved CHECK (quantity_reserved >= 0 AND quantity_reserved <= quantity_requested),
    CONSTRAINT chk_ip_qty_consumed CHECK (quantity_consumed >= 0 AND quantity_consumed <= quantity_requested),
    CONSTRAINT chk_ip_status CHECK (
        reservation_status IN ('REQUESTED', 'RESERVED', 'CONSUMED', 'RELEASED', 'REJECTED')
    ),
    CONSTRAINT chk_ip_reserved_consistency CHECK (
        (reservation_status = 'RESERVED' AND quantity_reserved = quantity_requested)
        OR (reservation_status <> 'RESERVED' AND quantity_reserved = 0)
    )
);

CREATE INDEX idx_intervention_parts_part ON intervention_parts(part_id, reservation_status);

CREATE TRIGGER trg_intervention_parts_updated_at
    BEFORE UPDATE ON intervention_parts
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 8. Intervention Status Audit Trail
-- -----------------------------------------------------------------------------
CREATE TABLE intervention_status_history (
    history_id      BIGSERIAL PRIMARY KEY,
    intervention_id BIGINT NOT NULL REFERENCES interventions(intervention_id) ON DELETE CASCADE,
    from_status     VARCHAR(20),
    to_status       VARCHAR(20) NOT NULL,
    changed_by      VARCHAR(100) NOT NULL,
    reason          TEXT,
    changed_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_ish_to_status CHECK (
        to_status IN (
            'DRAFT', 'OPEN', 'ASSIGNED', 'PARTS_RESERVED',
            'IN_PROGRESS', 'COMPLETED', 'CLOSED', 'CANCELLED'
        )
    )
);

CREATE INDEX idx_ish_intervention_time
    ON intervention_status_history(intervention_id, changed_at DESC);

-- -----------------------------------------------------------------------------
-- 9. Import Logs (Idempotency & audit report for JSON/XML file imports)
-- -----------------------------------------------------------------------------
CREATE TABLE import_logs (
    import_id       BIGSERIAL PRIMARY KEY,
    import_type     VARCHAR(20) NOT NULL,
    file_name       VARCHAR(255) NOT NULL,
    file_hash       CHAR(64) NOT NULL,
    status          VARCHAR(20) NOT NULL,
    total_records   INTEGER NOT NULL DEFAULT 0,
    inserted_count  INTEGER NOT NULL DEFAULT 0,
    updated_count   INTEGER NOT NULL DEFAULT 0,
    skipped_count   INTEGER NOT NULL DEFAULT 0,
    error_count     INTEGER NOT NULL DEFAULT 0,
    report_details  JSONB NOT NULL DEFAULT '{}'::jsonb,
    imported_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_import_type_hash UNIQUE (import_type, file_hash),
    CONSTRAINT chk_import_type CHECK (import_type IN ('JSON_CATALOG', 'XML_REQUESTS')),
    CONSTRAINT chk_import_status CHECK (status IN ('SUCCESS', 'PARTIAL', 'FAILED', 'DUPLICATE_SKIPPED'))
);

CREATE INDEX idx_import_logs_report_gin ON import_logs USING GIN (report_details);

-- -----------------------------------------------------------------------------
-- 10. Transactional Outbox (Cross-database recovery: PostgreSQL <-> MongoDB)
-- -----------------------------------------------------------------------------
CREATE TABLE sync_outbox (
    outbox_id       BIGSERIAL PRIMARY KEY,
    aggregate_type  VARCHAR(40) NOT NULL,
    aggregate_id    BIGINT NOT NULL,
    operation       VARCHAR(40) NOT NULL,
    payload         JSONB NOT NULL,
    status          VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    retry_count     INTEGER NOT NULL DEFAULT 0,
    last_error      TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    processed_at    TIMESTAMPTZ,
    CONSTRAINT chk_outbox_status CHECK (status IN ('PENDING', 'PROCESSING', 'COMPLETED', 'FAILED')),
    CONSTRAINT chk_outbox_retry CHECK (retry_count >= 0)
);

CREATE INDEX idx_sync_outbox_pending
    ON sync_outbox(status, created_at)
    WHERE status IN ('PENDING', 'FAILED');

COMMIT;
