# Sprint 27 — QA schema read-only audit, 2026-12-04

## Scope

Project: Compra Car **Staging/QA** only. All queries were SELECT/catalog
introspection; there were **no migrations, grants, function calls with side
effects, test inserts, or canonical data writes**.

Source: the actual catalog metadata and deployed database objects queried on
2026-12-04. Re-run `S27_QA_SCHEMA_READONLY_GATE.sql` before any later test;
schema state can change.

## Gate results (6/6 pass, metadata only)

- Required columns present in review, findings, decisions, product, FIPE,
  catalog and alias tables.
- `product_specs_product_id_equipment_id_key` exists.
- RLS enabled on `agent_review_cases`, `agent_findings`,
  `agent_decision_events`, `product_specs`, `spec_field_aliases`.
- `anon` and `authenticated` have no direct INSERT/UPDATE grants on those
  write tables (confirmed using `has_table_privilege`).
- Proposed `s27_commit_spec_review` **not deployed**; feature flag must stay OFF.
- Existing `s27_operator_spec_decision` found in QA.

The audit also located `s26_commit_agent_decision`, which is
SECURITY INVOKER and executable by `service_role` only. The existing
`s27_operator_spec_decision` is SECURITY DEFINER, executable only by
`service_role`, and already supports LINK/LEARN/BOTH/REJECT for a narrower
`OPERATOR_DOCUMENT_INBOX_REVIEW` finding type. **Do not blindly duplicate
global alias authorization, normalization and collision rules in a new
operational path.** Reconcile the shared invariants and leave separate
source-evidence gates where provenance differs.

Review server actions must derive the real admin actor from the authenticated
session. The proposed new RPC takes `p_actor` as an input while being
called via a privileged service client. This design requires particular
scrutiny: prove that untrusted callers cannot invoke it with a substituted
administrator identity and that the service role cannot leak to browser code.

## Important remaining gates — NOT satisfied by this preflight

1. **Full schema compatibility:** production-structured disposable PostgreSQL
   clone including all defaults, actual triggers, FK targets, indexes,
   custom types, privileges and RLS; re-run transaction smoke against clone.
   The earlier 18-table/127-constraint test is useful but incomplete.
2. **Concurrent legacy writers:** inspect functions
   `apply_vehicle_specs_snapshot_v1`,
   `duplicate_product_model_year`,
   `s27_operator_bind_document_value`,
   `s27d_commit_ford_spec_value`,
   `s27e_auto_apply_approved_spec_alias`,
   `s27f_apply_carried_pdf_spec` and the web application's direct
   `product_specs` updates. Test cross-path conflict and lock behavior.
3. **Review-case materialization:** prove that findings, evidence hashes,
   snapshot fingerprints and case versions originate from trusted server
   computation, and that old/replayed submissions cannot apply updated
   evidence to a stale product/MY.
4. **FIPE/identities:** zero Jeep Compass rows in `catalog_mmvs`.
   Existing FIPE_DISCOVERY runs in QA: Leapmotor (3), Ford (3), GWM (2),
   Jeep (0). `agent_fipe_mapping_candidates` has 9 rows, none Jeep.
   Legacy `fipe_vehicle_models` and `fipe_reference_values` currently
   each contain zero rows, and the canonical FIPE mapping table has 4
   records total (2 confirmed, for other candidate MMVs).
   Consequently the five Jeep FIPE codes from external secondary lookup
   are **unconfirmed candidates**, not a basis for canonical write.

## Safe execution order

A. Keep `CANONICAL_SPEC_REVIEW_ENABLED=false`, PR #33 draft, no QA writes.
B. Reuse current MMV/FIPE agent discovery and independent official verification
   to resolve five Compass MY2027 targets; preserve duplicate audit for MY2026.
C. Complete a disposable full-schema test and audit cross-writer locking and
   actor trust, fixing the draft only on this feature branch.
D. Integrate the trusted import and materialize review cases with tests.
E. Ask for explicit operator approval before any migration/deploy/write in QA.

Browser Worker hosted navigation remains blocked by
`HOSTED_EGRESS_UNVERIFIED`; this metadata audit does not affect that gate.
