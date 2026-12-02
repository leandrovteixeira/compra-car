# Sprint 27F — Spec Validity & Carry-over implementation handoff

Verified: 2026-12-02. **QA only**, no Production promotion.

## Policy
A manufacturer source with a verified starting MY applies to the **same canonical MMV and source section** in future model years while generation/change monitoring covers each target MY. No arbitrary validity from PDF URL or publication year. Stop inheritance for a confirmed or pending new generation, facelift, version reconfiguration, or spec-specific override (only matching spec). Respect existing confirmed product values; never copy a sibling MMV/trim's value. Canonical alias and unit validation are independent from source validity. Source evidence has separate source hash, scope, provenance and review.

## Data model / code
- `packages/core/src/agents/spec-validity-carryover-policy.ts`: pure evaluation with no side effects. Regression `packages/core/test/spec-validity-carryover-policy.test.ts`.
- `docs/agents/S27F_SPEC_VALIDITY_CARRYOVER_QA.sql`: verified source epoch, monitoring horizon, per-spec/generation change ledger and service-only source validity resolver. Also recognizes real Generation Agent `GENERATION_CHANGE_REVIEW` findings as blocking (pending or accepted), ignores rejected cases and QA fixtures.
- `docs/agents/S27F_SPEC_CARRYOVER_ATOMIC_QA.sql`: service-only atomic per-product source carryover, observation `inherited_from_model_year`, confirmed selection, value, decision/provenance audit; rejects technical six-column rows when using five-column equipment authority, conflicts, missing aliases, wrong units.
- `docs/agents/S27F_CARRYOVER_BATCH_ORCHESTRATION_QA.sql`: service-only 107-row guarded batch + auto-enqueue when source epoch is approved; dry-run and idempotency.
- `docs/agents/S27F_SOURCE_VALIDITY_CANDIDATE_QA.sql`: stage one source-scope case, no implicit MY2025 inference.
- `docs/agents/S27F_SOURCE_VALIDITY_DECISION_QA.sql`: secure, authenticated ADMIN/MASTER approve/reject/postpone, atomic review + policy transition, audit, job enqueued upon verification.
- `scripts/agents/agent-job-worker.ts`: QA-only zero-LLM source carryover job route.
- QA UX `/admin/agents/spec-source-validity` on `qa/s27d-spec-value-review-20261106`: one-time source approval and explanation, linked from Reviews.

## Live QA baseline and status
- Ford XLS MY2027 product 1236, spec 193 Bluetooth present and 208 multimedia 10 inch already confirmed.
- Last source fusion `599e66c8-b63f-45bc-a20e-696ded9fc4aa`: 107 rows, 58 PDF/HTML corroborated, 40 PDF-only, 9 ambiguous.
- Candidate source scope ID `c086c7db-995c-4c46-9a57-7586104aca83`: `PENDING`, MY2027→MY2027, `EQUIPMENT_5_COL` only; dedicated review case ID `4e10b612-f7ab-452a-a490-6b8673699cc0`. No source validity marked verified before QA source approval.
- Source document hash `91149acd80cdfaea7b58fb2de87b294290498bcb3b8e63f69ee4556f234251cb`; source document `f0ecbdc6-a85a-4c1f-b1ab-ac6d9d05c50d`.
- Baseline MY2027 comes from version-specific Ford HTML, **not** path `2025` of generic PDF. Carry-over to MY2028+ requires verified generation monitoring through that target MY.
- Both Railway QA worker and web deploy SUCCESS; core CI 2/2 green.
- Service smoke run `2a7c8a09-7e35-4ce5-81f1-8a35862ae091`: completed; returns `SOURCE_ATTESTATION_REQUIRED`, mutated=false when no approved scope.
- SQL test transaction with synthetic 2025-valid source and 2027 confirmed spec override: Bluetooth eligible, multimedia blocked; rollback.
- SQL test transaction with synthetic approved source and whole 107 rows: batch applies two matched source values (Torque and handbrake), two previous values recognized, 94 canonical mappings pending, 9 blocked; rollback.
- SQL test with synthetic pending Ford facelift from Generation Agent: `GENERATION_FINDING_REVALIDATION_REQUIRED`; rollback.
- After tests: two preexisting Ranger specs, one pending source scope, 0 approved scopes, 0 real carryover applications, 0 change ledger rows, spec budget USD 0.110769 reserved of USD 2 cap. No paid calls.

## Important next boundaries
1. Operator validates the single source scope in QA. Source approval will cause service worker to apply **only** exact approved aliases where typed values are safe; it does not bulk approve unknown specs. Continue canonical review for mappings still missing.
2. MY2025/MY2026 validity of this generic Ford PDF has NOT been attested. Source applicability can be extended backward only with separate manufacturer evidence. Never infer from URL path year.
3. The technical six-column PDF matrix needs a separate source scope; MY2027 HTML direct numeric values should be staged with explicit provenance, not marked two-source corroborated.
4. Generalize XLS-specific source adapter and web review workflow across brands/trims. Continue 2-version different-value test before promoting to Production.
