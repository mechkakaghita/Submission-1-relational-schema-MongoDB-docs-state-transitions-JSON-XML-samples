// =============================================================================
// Data Kickoff - Submission 1
// MongoDB Collection Schema Validation & Indexes for `intervention_reports`
// Usage: mongosh maintenance_db mongodb/init_mongodb.js
// =============================================================================

db.createCollection("intervention_reports", {
  validator: {
    $jsonSchema: {
      bsonType: "object",
      required: [
        "schema_version",
        "intervention_id",
        "intervention_ref",
        "report_status",
        "site",
        "equipment",
        "technician",
        "execution_summary",
        "diagnostics",
        "checklist",
        "parts_used"
      ],
      properties: {
        schema_version: { bsonType: "string" },
        intervention_id: { bsonType: ["int", "long"] },
        intervention_ref: { bsonType: "string" },
        report_status: { enum: ["DRAFT", "FINALIZED"] },
        site: {
          bsonType: "object",
          required: ["site_id", "site_code", "name"],
          properties: {
            site_id: { bsonType: ["int", "long"] },
            site_code: { bsonType: "string" },
            name: { bsonType: "string" }
          }
        },
        equipment: {
          bsonType: "object",
          required: ["equipment_id", "asset_tag", "category"],
          properties: {
            equipment_id: { bsonType: ["int", "long"] },
            asset_tag: { bsonType: "string" },
            category: { bsonType: "string" }
          }
        },
        technician: {
          bsonType: "object",
          required: ["technician_id", "employee_code", "full_name"],
          properties: {
            technician_id: { bsonType: ["int", "long"] },
            employee_code: { bsonType: "string" },
            full_name: { bsonType: "string" }
          }
        },
        execution_summary: {
          bsonType: "object",
          required: ["outcome", "safety_checks_passed"],
          properties: {
            outcome: { enum: ["PENDING", "RESOLVED", "PARTIAL", "ESCALATED"] },
            safety_checks_passed: { bsonType: "bool" }
          }
        },
        diagnostics: {
          bsonType: "object",
          required: ["fault_codes", "measurements"],
          properties: {
            fault_codes: {
              bsonType: "array",
              items: { bsonType: "string" }
            },
            measurements: {
              bsonType: "array",
              items: {
                bsonType: "object",
                required: ["parameter", "value", "unit", "within_spec"],
                properties: {
                  parameter: { bsonType: "string" },
                  value: { bsonType: ["double", "int", "long"] },
                  unit: { bsonType: "string" },
                  within_spec: { bsonType: "bool" }
                }
              }
            }
          }
        },
        checklist: { bsonType: "array" },
        parts_used: { bsonType: "array" }
      }
    }
  },
  validationLevel: "moderate",
  validationAction: "error"
});

// 1. 1-to-1 link integrity with PostgreSQL interventions table
db.intervention_reports.createIndex(
  { intervention_id: 1 },
  { unique: true, name: "uq_report_pg_intervention_id" }
);

db.intervention_reports.createIndex(
  { intervention_ref: 1 },
  { unique: true, name: "uq_report_intervention_ref" }
);

// 2. Nested field indexes for fast analytical & diagnostic queries
// Query example: find all reports mentioning fault code "ERR-SEAL-LEAK-01"
db.intervention_reports.createIndex(
  { "diagnostics.fault_codes": 1 },
  { name: "idx_reports_fault_codes" }
);

// Query example: find reports with out-of-spec sensor/manual measurements
db.intervention_reports.createIndex(
  { "diagnostics.measurements.within_spec": 1, "diagnostics.measurements.parameter": 1 },
  { name: "idx_reports_measurements_spec" }
);

// Query example: filter by equipment asset_tag and execution outcome
db.intervention_reports.createIndex(
  { "equipment.asset_tag": 1, "execution_summary.outcome": 1 },
  { name: "idx_reports_equipment_outcome" }
);

// Query example: technician report history
db.intervention_reports.createIndex(
  { "technician.technician_id": 1, "report_status": 1, "updated_at": -1 },
  { name: "idx_reports_technician_status" }
);
