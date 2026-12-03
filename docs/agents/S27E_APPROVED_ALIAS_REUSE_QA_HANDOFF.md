# S27E — Approved Alias Reuse: QA handoff
Validation date: 2026-12-01. Scope: Compra Car QA (not Production).

## Policy
An approved scoped alias may resolve a source label without repeated vocabulary review, but it never establishes a vehicle's equipment value.
For each product and MY, the processor independently verifies canonical MMV identity, manufacturer PDF+MY-specific HTML corroboration, source hashes, equipment availability, numeric type and units. Never copy values from a sibling vehicle. Optional, ambiguous, geometry-clipped, cross-brand/category, and scale-option-unresolved findings remain reviewable.

## Implementation
- `packages/core/src/agents/spec-approved-alias-reuse.ts`: pure fail-closed per-product planner.
- `scripts/agents/ford-xls-approved-alias-reuse-preview.ts`: zero-LLM QA dry-run of 107 prior source claims.
- `docs/agents/S27E_APPROVED_ALIAS_AUTO_APPLY_QA.sql`: service-role-only atomic per-vehicle persistence (observation, selection, product_specs, alias-decision provenance audit).
- `docs/agents/S27E_APPROVED_ALIAS_QUEUE_TRIGGER_QA.sql`: queue an auto-alias job when a verified auto finding is inserted; unique active-job fence.
- `docs/agents/S27E_SOURCE_TO_AUTO_ALIAS_STAGE_QA.sql`: route approved safe aliases to auto findings and unknown mappings to review; duplicate source rows preserved.
- `scripts/agents/agent-job-worker.ts`: zero-cost preview and approved-alias auto job routes, QA feature gate, safe receipt journal. Latest deployment commit: `81575658dbd777be20882b7a78ece129bff6628f`.

## Verified QA results
- CI: S27 supervised integration checks and Sprint 27 Spec Agent checks green for the deployed commit.
- Original paid evidence run: 107 source claims, 42 corroborated, 54 PDF-only, 11 ambiguous.
- Existing manually committed values: Bluetooth `CO_0007` present; multimedia `CO_0019` 10 inch; product ID 1236.
- Preview run `4fd61140-b17b-4405-aff0-fcfe70fdee42`: 107, 2 already applied, 1 initially auto-eligible (Torque).
- Torque `PW_0012` has displayed unit kgfm while storage unit Nm. Added both pure and atomic guards `CANONICAL_DISPLAY_UNIT_CONFLICT`; confirmed DB rejects auto-apply.
- Source staging replay `f66796aa-3396-479b-a0b8-afab775c17ef`: completed; 42 existing cases preserved without duplication, 3 aliases recognized.
- Guarded preview `554a4a32-4b2d-4b7c-99ae-9cbe4fd19737`: 107 claims, 0 new auto-eligible, 2 already applied, 105 require independent review/source gates.
- Approved Bluetooth worker replay `7ac0baa1-b4ac-4f40-a206-bb08b4b715e4`: completed, `SKIP_REVIEW_ALREADY_RESOLVED`.
- In transaction rollback simulations, both binary and numeric approved aliases returned `AUTO_APPLIED` and correct per-product values. Rollback confirmed no changed product values or artificial findings.
- QA live data after these checks: 2 product specs, 40 waiting cases, 2 approved cases, 0 committed auto reuses, Ford SPEC budget USD 0.110769 reserved (USD 2 cap). No paid calls in S27E.

## Remaining boundary before scaled autonomy
The current Ford PDF/HTML source collector and preview are still pinned to the Ranger XLS product 1236. The approved-alias resolver, atomic writer, trigger and routing contract are reusable, but **a second commercially distinct vehicle/version with its own verified source run has not yet been demonstrated end-to-end**.
Before expanding to more Ford versions or automakers: generalize version-specific collector identity binding; run a two-version QA regression (same alias, different numeric values); verify canonical category labels/units; reconcile UNKNOWN Brand/MMV budgets; integrate the same rules with S28 orchestration Flight Control.
