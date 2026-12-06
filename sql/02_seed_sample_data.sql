-- =============================================================================
-- Data Kickoff - Submission 1
-- Sample Seed Data aligned with MongoDB documents, JSON catalog, and XML requests
-- =============================================================================

BEGIN;

INSERT INTO sites (site_code, name, city, country, address) VALUES
    ('CASA-IND-01', 'Casablanca Main Assembly Plant', 'Casablanca', 'Morocco', 'Zone Industrielle Ain Sebaa, Lot 14'),
    ('JORF-CHM-02', 'Jorf Lasfar Chemical Terminal', 'El Jadida', 'Morocco', 'Parc Industriel Jorf Lasfar, Quai 3');

INSERT INTO equipment (site_id, asset_tag, name, category, manufacturer, model, serial_number, status, installed_at) VALUES
    (1, 'EQ-CMP-101', 'Rotary Screw Compressor C1', 'COMPRESSOR', 'Atlas Copco', 'GA-90', 'AC-2022-88412', 'OPERATIONAL', '2022-03-15'),
    (1, 'EQ-CNV-102', 'Packaging Line Conveyor B2', 'CONVEYOR', 'Siemens', 'SIMOGEAR-40', 'SM-2023-44109', 'UNDER_MAINTENANCE', '2023-07-01'),
    (2, 'EQ-PMP-201', 'Centrifugal Acid Pump P4', 'PUMP', 'Grundfos', 'CRN-45', 'GF-2021-19034', 'UNDER_MAINTENANCE', '2021-11-20');

INSERT INTO technicians (employee_code, full_name, email, phone, specialty, primary_site_id) VALUES
    ('TECH-001', 'Youssef El Amrani', 'y.elamrani@indgroup.ma', '+212661112233', 'ELECTROMECHANICAL', 1),
    ('TECH-002', 'Salma Benali', 's.benali@indgroup.ma', '+212662223344', 'HYDRAULICS', 2);

INSERT INTO spare_parts (part_sku, name, description, category, unit_of_measure, unit_cost, reorder_level, supplier_name) VALUES
    ('PART-BRG-6205', 'SKF 6205-2RS Deep Groove Ball Bearing', 'Sealed deep groove ball bearing 25x52x15mm', 'BEARINGS', 'UNIT', 185.00, 10, 'SKF Maroc'),
    ('PART-FLT-OIL09', 'High-Pressure Hydraulic Oil Filter', '10-micron spin-on hydraulic oil filter cartridge', 'FILTERS', 'UNIT', 420.00, 5, 'Parker Hannifin'),
    ('PART-SEAL-VIT80', 'Viton Mechanical Shaft Seal 80mm', 'Chemical-resistant Viton shaft seal for acid pumps', 'SEALS', 'UNIT', 950.00, 4, 'John Crane'),
    ('PART-BELT-HTD14', 'HTD 14M Timing Belt 1890mm', 'Heavy-duty rubber synchronous conveyor drive belt', 'BELTS', 'UNIT', 680.00, 4, 'Gates Industrial'),
    ('PART-LUB-SYN20', 'Synthetic Compressor Oil ISO VG 46', 'High-temperature rotary compressor lubricant', 'LUBRICANTS', 'LITER', 145.00, 20, 'TotalEnergies');

INSERT INTO stock_levels (site_id, part_id, quantity_on_hand, quantity_reserved, bin_location) VALUES
    (1, 1, 24, 2, 'A1-R02'),
    (1, 2, 10, 0, 'A2-R01'),
    (1, 4, 6,  1, 'B1-R04'),
    (1, 5, 45, 0, 'C1-TANK'),
    (2, 1, 12, 0, 'J1-R01'),
    (2, 3, 5,  1, 'J2-R03');

INSERT INTO interventions (
    intervention_ref, external_request_id, site_id, equipment_id, assigned_technician_id,
    title, description, intervention_type, priority, status,
    scheduled_start, scheduled_end, started_at, completed_at, closed_at,
    mongo_report_id, report_sync_status, version
) VALUES
    (
        'INT-2026-0001', 'XML-REQ-2026-0098', 1, 1, 1,
        'Quarterly oil & filter preventive maintenance on Compressor C1',
        'Replace hydraulic oil filter and top up synthetic compressor lubricant per OEM 2000h schedule.',
        'PREVENTIVE', 'MEDIUM', 'CLOSED',
        '2026-12-01 08:00:00+01', '2026-12-01 12:00:00+01',
        '2026-12-01 08:15:00+01', '2026-12-01 11:10:00+01', '2026-12-01 11:30:00+01',
        '67531a10f1a2b3c4d5e60001', 'SYNCED', 5
    ),
    (
        'INT-2026-0002', 'XML-REQ-2026-0099', 2, 3, 2,
        'Mechanical seal leak repair on Centrifugal Acid Pump P4',
        'Minor acid weeping observed near shaft housing during morning shift inspection.',
        'CORRECTIVE', 'CRITICAL', 'IN_PROGRESS',
        '2026-12-04 07:30:00+01', '2026-12-04 13:30:00+01',
        '2026-12-04 08:00:00+01', NULL, NULL,
        '67531a10f1a2b3c4d5e60002', 'PENDING', 4
    ),
    (
        'INT-2026-0003', NULL, 1, 2, 1,
        'Drive belt and bearing replacement on Packaging Line Conveyor B2',
        'Abnormal vibration at drive pulley; replace timing belt and two pillow-block bearings.',
        'CORRECTIVE', 'HIGH', 'PARTS_RESERVED',
        '2026-12-05 09:00:00+01', '2026-12-05 14:00:00+01',
        NULL, NULL, NULL,
        NULL, 'NONE', 3
    );

INSERT INTO intervention_parts (
    intervention_id, part_id, quantity_requested, quantity_reserved, quantity_consumed,
    reservation_status, reserved_at, consumed_at
) VALUES
    (1, 2, 1, 0, 1, 'CONSUMED', '2026-11-30 16:00:00+01', '2026-12-01 11:10:00+01'),
    (1, 5, 10, 0, 8, 'CONSUMED', '2026-11-30 16:00:00+01', '2026-12-01 11:10:00+01'),
    (2, 3, 1, 1, 0, 'RESERVED', '2026-12-03 18:10:00+01', NULL),
    (3, 1, 2, 2, 0, 'RESERVED', '2026-12-04 10:00:00+01', NULL),
    (3, 4, 1, 1, 0, 'RESERVED', '2026-12-04 10:00:00+01', NULL);

INSERT INTO intervention_status_history (intervention_id, from_status, to_status, changed_by, reason, changed_at) VALUES
    (1, NULL, 'DRAFT', 'system', 'Imported from XML request XML-REQ-2026-0098', '2026-11-30 14:00:00+01'),
    (1, 'DRAFT', 'OPEN', 'planner@indgroup.ma', 'Validated preventive schedule', '2026-11-30 14:15:00+01'),
    (1, 'OPEN', 'ASSIGNED', 'planner@indgroup.ma', 'Assigned to Youssef El Amrani', '2026-11-30 15:00:00+01'),
    (1, 'ASSIGNED', 'PARTS_RESERVED', 'planner@indgroup.ma', 'All requested parts reserved at CASA-IND-01', '2026-11-30 16:00:00+01'),
    (1, 'PARTS_RESERVED', 'IN_PROGRESS', 'y.elamrani@indgroup.ma', 'Work started on site', '2026-12-01 08:15:00+01'),
    (1, 'IN_PROGRESS', 'COMPLETED', 'y.elamrani@indgroup.ma', 'Maintenance finished and tested', '2026-12-01 11:10:00+01'),
    (1, 'COMPLETED', 'CLOSED', 'supervisor@indgroup.ma', 'Report synced to MongoDB and stock finalized', '2026-12-01 11:30:00+01'),
    (2, NULL, 'OPEN', 'system', 'Urgent corrective request XML-REQ-2026-0099', '2026-12-03 17:45:00+01'),
    (2, 'OPEN', 'ASSIGNED', 'planner@indgroup.ma', 'Assigned to Salma Benali', '2026-12-03 18:00:00+01'),
    (2, 'ASSIGNED', 'PARTS_RESERVED', 'planner@indgroup.ma', 'Shaft seal reserved at JORF-CHM-02', '2026-12-03 18:10:00+01'),
    (2, 'PARTS_RESERVED', 'IN_PROGRESS', 's.benali@indgroup.ma', 'Pump isolated and disassembly started', '2026-12-04 08:00:00+01');

COMMIT;
