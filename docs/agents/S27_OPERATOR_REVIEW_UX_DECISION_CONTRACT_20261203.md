# Sprint 27 — Operator Review UX / Decision Contract (2026-12-03)

## Product decision

One review queue, one three-column detail component:
1. **Discovery:** brand, model, trim, MY and observed value, no internal codes by default.
2. **Decision:** one primary business action, search/select or editable correction **when a safe backend operation exists**, Reject; no Defer button. No action leaves the finding WAITING.
3. **Evidence:** document/source titles and clickable URLs; compact by default, scroll horizontally for long URLs, open source in new tab. Technical provenance, confidence diagnostics, internal IDs, model telemetry and history are collapsed.

A rejected finding preserves the evidence; decisions must be idempotent, auditable and source-bound. Legacy POSTPONED rows remain available in history, but no new Defer actions in main UX.

## Operator decisions and backend truth

| Domain | Proposed decision | Required data | Existing backend / status | Safe effect |
|---|---|---|---|---|
| Brand Connector | Approve or reject verified source bundle | Finding fingerprint, source URLs | `s26_decide_connector` | Activate connector atomically (not individual URL selection yet) |
| MMV_NEW (structured identity) | Create MMV | Unique identityKey from discovery, fingerprint | `s26_decide_mmv_identity` | Create/update `catalog_mmvs` with collision checks; no Product/MY |
| MMV_AMBIGUOUS | Link existing or correct/create | Existing MMV id or operator-entered commercial identity plus provenance | **Not implemented** for ambiguous case | Needs new controlled, explicit case RPC; do not send `ACCEPT` to `s26_decide_mmv_identity`, which rejects ambiguous findings |
| FIPE | Confirm or reject mapping | Candidate id, matching MY and version | `s26_decide_fipe_candidate` | Links FIPE to MMV, releases eligibility |
| Product Year | Confirm MY | Existing canonical MMV, evidence fingerprint | `s26_decide_model_year` | Apply MY |
| New Generation | Same generation / Facelift / New generation | Evidence, generation event + target MMV | Current `reviewGenerationDecisionAction` only accepts preset classification | Does NOT create MMV, Product/MY, change carryover; a later orchestrated job must implement this |
| Price | Confirm/Correct official price | MSRP/offer kind, date, source, version | Existing Price review mechanisms are not all exposed in main review detail | Must audit before enabling corrective buttons |
| Spec — Link value | Bind extracted value to existing canonical spec of exact product/MY | target spec id, verified evidence, unit, type, source scope, method/cycle | **Not implemented for operator-document run** (`SPEC_REVIEW_UNVERIFIED_RUN` from existing alias RPC) | New atomic value-review transaction, **must not create an alias** |
| Spec — Teach semantics | Confirm reusable alias | source label, exact kind/category/brand/context, vetted source | `s27_canonicalize_spec_finding` only for eligible runs; user PDFs currently not eligible | Reuse only scoped aliases; no value write |
| Spec — Create new field | Introduce genuinely new canonical concept | Complete field definition and review | Maintenance screen pending | Do not expose fake action |
| Spec — Reject | Reject source finding | fingerprint | `s27_decide_spec_finding` | No canonical mutation |

**Dangerous association:** B10 REEV 900 km WLTP represents total range with extender. It MUST NOT create an alias `autonomia elétrica combinada → autonomia total` for other cars. B10 electric Inmetro: 68 km. Car body width `DM_0002` is not tire width `EX_0003`.

## Source validity

Same MMV/generation with no evidence of model-year equipment change: keep prior verified facts applicable by carryover; only specific facelift/generation/change events alter applicability. Retire the top-level manual source-validity homologation **shortcut**, but do NOT claim the server-side carryover replacement is implemented until its evidence freshness and regression tests pass. An admin legacy source-validity workflow may remain for backwards compatibility until migration.

## FIPE links

The official site `https://veiculos.fipe.org.br/#carro` has a search by code. Do **not** invent query string parameters or deep links; when `candidate.url` is a verified official FIPE permalink, use it. Otherwise show the official lookup + one-click copy of code, and keep Parallelum source secondary. FIPE indicates it has no official API.

## UX acceptance

- Brand: human scans clickable URLs; no long text payload.
- MMV: existing structured identities have real buttons; ambiguous identities must never masquerade as approved; later searchable correction requires database-side contract.
- Generation: short classification; evidence URLs; scores collapsed.
- Specs: single line value, searchable spec; correct effects separated into Link Value vs Teach Semantics; no auto-selection or alias for uncertain types/methods.
- QA regression: preserve existing Ford, GWM, Leapmotor findings; no unsolicited production deployment; valid pending/approved/rejected counts; no duplicated decisions or aliases.

## QA implementation update — 2026-12-03

Two previously missing operator operations now have QA-only backend and UI implementations:

1. **Spec: Link value, never teach alias** — `s27_operator_bind_document_value` validates admin access, immutable source finding, exact product/trim/MY, target spec type/unit, evidence, method (WLTP / INMETRO / catalog), operator-confirmed applicability, conflicting existing value, and idempotency. Atomically writes `product_specs`, a source-specific `agent_operator_spec_value_bindings` audit record, and review receipts. It does **not** write `spec_field_aliases`. A known B10 catalog rear-tire measurement marked VALIDAR is blocked. The operator must enter unambiguous numbers (for example 1885, not 1.885).
2. **MMV ambiguous: Link existing** — `s27_operator_link_existing_mmv` verifies brand/model/version against an active BR MMV, records an immutable mapping and review receipt in `agent_operator_mmv_links`, and never creates another MMV. Options in the UI are scoped by exact brand+model. A new/edited ambiguous MMV identity remains outside this action until a separate controlled creation workflow is specified.

Both use a service-role-only RPC called from authorized server actions. SQL source with table grants and function definitions is at `docs/agents/sql/S27_OPERATOR_VALUE_MMV_BINDINGS_QA.sql`. Both functions were exercised successfully inside explicit transactions followed by ROLLBACK; validation tests also verified wrong MY measurement method, wrong MMV version, and false absent equipment against positive catalog evidence are rejected.

**Do not overclaim:** QA builds passing and DB transaction tests do not substitute for authenticated browser click QA. No real B10 spec value, MMV link, or semantically reusable alias was committed during the tests; production remains unchanged.

The original decision tree above records historical design gaps; the two actions above supersede their older "not implemented" labels. Other missing actions (create/correct ambiguous identity, teach alias for user document, generation handover, Price correction) remain pending.

## Decision update — 2026-12-03 12:00 BR

For **operator-uploaded Spec findings**, one selection and **four buttons** replace the earlier checkbox/operation split:

- **Vincular (LINK):** writes the numeric/binary spec value to the *selected product*, i.e., canonical MMV + model year. No global or brand-specific alias.
- **Aprender (LEARN):** confirms an alias with `source_context_key='GLOBAL'` for same canonical field, kind, unit and Brazilian Portuguese label. Does not write a vehicle value.
- **Ambos (BOTH):** both effects run in one Postgres transaction. Any failed global semantic guard or value validation rolls back both.
- **Rejeitar (REJECT):** records an individual rejection. No value or alias mutation.

No `Adiar` action and no checkbox to switch operation mode. The click itself is the explicit operator decision. Value and measurement method remain inputs for LINK/BOTH. A verified model-year still resolves to a product row linked to the MMV; global learning never implies a value on all MYs.

The new `s27_operator_spec_decision` RPC and GLOBAL alias unique index were applied **only in QA**; source SQL is in `docs/agents/sql/S27_OPERATOR_FOUR_ACTIONS_GLOBAL_ALIAS_QA.sql`. It uses the existing product-value RPC for LINK/BOTH and the existing immutable evidence/decision tables. Backend guards reject ambiguous global phrases (notably all autonomy expressions, including REEV 'autonomia elétrica combinada'), generic under-specified concepts, mismatched kind/unit, conflicting aliases, and unverified sources. The future Spec Inbox classifier already reads `GLOBAL` approved aliases; not all legacy agents are proven to consume global aliases, so a wider agent regression remains a separate acceptance gate.

ROLLBACK tests: LINK width 1885 mm → DM_0002, LEARN electronic parking brake → SF_0029, BOTH width, REJECT, duplicate LEARN, unsafe BOTH range 900km blocked without partial write. No persistent B10 values or global aliases were created in those tests. Production untouched.
