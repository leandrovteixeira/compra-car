# Sprint 27 — QA: Evidence-backed spend settlement

This migration extends the job-ledger contract from `9fa5bf31`. **QA only**; it does not alter production budgets, reservations, or settlement policy.

## What is implemented

- `qa_agent_spend_evidence`: one immutable evidence record per reconciled reservation; includes kind, external reference, URI, operator attestation when applicable, and confirmed amount.
- `qa_agent_spend_settle_with_evidence`: service-only atomic settlement with an attributable evidence reference; idempotent for an identical replay, rejects conflicts and overages. It delegates the actual budget update to the existing `agent_spend_reconcile`.
- `qa_agent_spend_unresolved`: service-only read-only inbox for UNKNOWN reservations, joined to job/run usage where an explicit key exists.
- Estimates remain only in `agent_ai_usage_events`. An estimate alone is never settlement evidence.

## Evidence contract

The caller **must verify evidence externally before invoking settlement**. A provider reference/URI must identify a genuine usage/billing statement attributable to this job; the database checks shape/uniqueness but cannot itself authenticate the provider document. `PROVEN_NOT_SENT` requires a documented positive pre-dispatch proof; lack of receipt or a timeout is not proof of zero consumption. A zero-cost provider confirmation requires a URI. Manual attestation must identify an operator. Costs higher than reserved are rejected for separate overage review.

## QA validation completed

Two SQL transaction fixtures were executed and rolled back, checking: 0.04 USD settlement of 2 USD reserve; correctly retained 0.04 USD committed; identical replay idempotency; conflicting replay rejection; invalid zero without provider proof rejected; and zero with a documented never-sent reference fully releases the fixture reservation. Neither fixture persists any rows.

## Still necessary before full autonomous operation

- Implement a trusted provider/invoice collector that verifies provider-origin evidence and attributes it to the correct request/job before calling settlement.
- Integrate a reconciliation queue/worker and Flight Control operator view; this migration only exposes read-only pending records.
- Validate true provider timeout and reconciliation paths end-to-end.
- Determine aging/financial exposure policy for unresolved UNKNOWN across budget days as part of Sprint 28's global daily ledger. Never silently auto-expire or release them.
- The worker does not automatically invoke this settlement RPC. Existing UNKNOWN reservations remain unchanged.

As of the first post-migration QA query, 12 UNKNOWN reservations were present (11 historical plus the Honda test), with zero new evidence settlements.
