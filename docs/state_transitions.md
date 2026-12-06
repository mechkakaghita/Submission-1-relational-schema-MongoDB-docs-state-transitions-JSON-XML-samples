# Intervention Lifecycle & State Transitions

This document defines the finite state machine for a maintenance intervention (`interventions.status`), including guards, transactional side effects across **PostgreSQL** and **MongoDB**, concurrency controls, and forbidden transitions.

## 1. State Diagram

```mermaid
stateDiagram-v2
    [*] --> DRAFT : Manual creation or Draft XML import
    [*] --> OPEN : Validated urgent XML request

    DRAFT --> OPEN : Submit / Validate
    DRAFT --> CANCELLED : Cancel

    OPEN --> ASSIGNED : Assign active technician
    OPEN --> CANCELLED : Cancel

    ASSIGNED --> PARTS_RESERVED : Reserve all required parts (atomic)
    ASSIGNED --> IN_PROGRESS : Start work (if zero parts requested)
    ASSIGNED --> OPEN : Unassign technician
    ASSIGNED --> CANCELLED : Cancel

    PARTS_RESERVED --> IN_PROGRESS : Start work on site
    PARTS_RESERVED --> CANCELLED : Cancel & release reserved stock

    IN_PROGRESS --> COMPLETED : Finish field work & record consumption
    IN_PROGRESS --> CANCELLED : Abort work & release unused reserved stock

    COMPLETED --> CLOSED : Finalize MongoDB report & confirm sync
    CLOSED --> [*]
    CANCELLED --> [*]
```

## 2. State Definitions

| State | Description | Terminal? |
| :--- | :--- | :---: |
| `DRAFT` | Initial incomplete request; equipment/parts may still be edited. | No |
| `OPEN` | Validated maintenance request awaiting technician assignment. | No |
| `ASSIGNED` | Active technician assigned; parts may now be requested and reserved. | No |
| `PARTS_RESERVED` | All requested spare parts are atomically reserved in `stock_levels`. | No |
| `IN_PROGRESS` | Technician has started work on site (`started_at` set, equipment marked `UNDER_MAINTENANCE`). | No |
| `COMPLETED` | Field work finished (`completed_at` set); actual consumed parts deducted from physical stock. | No |
| `CLOSED` | Intervention report is finalized in MongoDB (`report_sync_status = 'SYNCED'`) and audited. | **Yes** |
| `CANCELLED` | Intervention cancelled with mandatory `cancellation_reason`; all reserved parts released. | **Yes** |

## 3. Transition Table & Side Effects

| From | To | Action / Trigger | Preconditions (Guards) | PostgreSQL & MongoDB Side Effects |
| :--- | :--- | :--- | :--- | :--- |
| `[*]` | `DRAFT` | Create draft | Valid `site_id`, matching `equipment(site_id, equipment_id)`. | Insert `interventions`; log `DRAFT` in `intervention_status_history`. |
| `[*]` | `OPEN` | Import validated XML request | Valid against XSD; `external_request_id` not yet present. | Insert `interventions`; insert requested `intervention_parts` (`REQUESTED`); log `OPEN`. |
| `DRAFT` | `OPEN` | `submit()` | Required `title`, `description`, `intervention_type`, `priority` present. | Update `status = 'OPEN'`, `version += 1`; log history. |
| `ASSIGNED` | `OPEN` | `unassign()` | No parts currently in `RESERVED` status. | Set `assigned_technician_id = NULL`, `status = 'OPEN'`; log history. |
| `OPEN` | `ASSIGNED` | `assign(technician_id)` | Technician exists and `is_active = TRUE`. | Set `assigned_technician_id`, `status = 'ASSIGNED'`, `version += 1`; log history. |
| `ASSIGNED` | `PARTS_RESERVED` | `reserve_parts()` | At least 1 requested part; **every** requested part satisfies `(quantity_on_hand - quantity_reserved) >= quantity_requested` at `site_id`. | Lock `stock_levels` rows (`SELECT ... FOR UPDATE` ordered by `part_id` to prevent deadlocks). Increment `quantity_reserved`; set `intervention_parts.reservation_status = 'RESERVED'`; update `status = 'PARTS_RESERVED'`. **If any single part fails, `ROLLBACK` entire transaction (no partial reservation).** |
| `ASSIGNED` | `IN_PROGRESS` | `start_work()` | Zero rows in `intervention_parts` (no parts needed). | Set `started_at = NOW()`, `equipment.status = 'UNDER_MAINTENANCE'`, `status = 'IN_PROGRESS'`. |
| `PARTS_RESERVED` | `IN_PROGRESS` | `start_work()` | All `intervention_parts` are `RESERVED`. | Set `started_at = NOW()`, `equipment.status = 'UNDER_MAINTENANCE'`, `status = 'IN_PROGRESS'`. |
| `IN_PROGRESS` | `COMPLETED` | `complete_work(consumed_map)` | For every reserved part: `0 <= qty_consumed <= quantity_reserved`. | Lock `stock_levels` & `intervention_parts`. Deduct `qty_consumed` from `stock_levels.quantity_on_hand`; deduct `quantity_reserved` from `stock_levels.quantity_reserved` (unused units automatically return to available stock); set `intervention_parts.reservation_status = 'CONSUMED'`, `quantity_reserved = 0`, `quantity_consumed = qty_consumed`. Restore `equipment.status = 'OPERATIONAL'` (unless escalated). Set `completed_at = NOW()`. |
| `COMPLETED` | `CLOSED` | `close_intervention(report)` | Report passes MongoDB validation; `safety_checks_passed` evaluated. | **Cross-DB recovery pattern:** Write `sync_outbox` (`PENDING`) + set `report_sync_status = 'PENDING'` in PG; upsert finalized doc in MongoDB `intervention_reports` (idempotent via unique `intervention_id`); update PG `mongo_report_id`, `report_sync_status = 'SYNCED'`, `status = 'CLOSED'`, `closed_at = NOW()`, and `sync_outbox.status = 'COMPLETED'`. |
| `DRAFT`, `OPEN`, `ASSIGNED`, `PARTS_RESERVED`, `IN_PROGRESS` | `CANCELLED` | `cancel(reason)` | `TRIM(reason)` is non-empty; intervention is not `COMPLETED`, `CLOSED`, or `CANCELLED`. | Lock `stock_levels` & `intervention_parts`. For any `RESERVED` rows, subtract `quantity_reserved` from `stock_levels.quantity_reserved` and set `reservation_status = 'RELEASED'`, `quantity_reserved = 0`, `released_at = NOW()`. If `equipment.status = 'UNDER_MAINTENANCE'` and no other active intervention holds it, restore `OPERATIONAL`. Set `status = 'CANCELLED'`, `cancelled_at = NOW()`. |

## 4. Key Integrity & Concurrency Rules

1. **Rejecting Partial Reservations (Week 3 Test Scenario):**
   - If an intervention requests `[Part A: 2, Part B: 5]` and `Part A` has 10 available while `Part B` only has 3 available, the database transaction **must fail and roll back completely**. `Part A` must **not** remain reserved (`stock_levels.quantity_reserved` unchanged, `intervention.status` stays `ASSIGNED`).
2. **Deadlock Prevention:**
   - Whenever locking multiple `stock_levels` rows during reservation, consumption, or cancellation, always acquire `SELECT ... FOR UPDATE` in ascending order of `part_id`.
3. **Optimistic Concurrency on Intervention State:**
   - Every transition increments `interventions.version` and checks `WHERE intervention_id = :id AND status = :expected_status AND version = :expected_version`. Concurrent transitions receive a `409 Conflict` rather than silently overwriting state.
4. **PostgreSQL ↔ MongoDB Failure Recovery:**
   - If MongoDB is unreachable during `close_intervention()`, the `sync_outbox` row remains `PENDING` (or `FAILED` with `last_error`) and `interventions.report_sync_status` is set to `FAILED`, keeping the intervention in `COMPLETED` until a recovery worker (or retry endpoint) replays the outbox entry idempotently into MongoDB and transitions the intervention to `CLOSED`.
