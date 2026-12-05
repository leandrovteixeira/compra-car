# Sprint 27 — MMV review integration and shared alias guard

Continuation: [Persistent queue and authenticated execution](S27_PERSISTENT_REVIEW_ACCEPTANCE.md) records the subsequent implementation and full-schema/Auth validation. The remaining-gate section below describes the 9289c319 checkpoint, not the current local milestone.

Checkpoint: `beda9ad6`. Local validation: 2026-12-05 (America/Sao_Paulo).

## Compass review bridge

`compass-mmv-review.ts` consumes the five ambiguous findings and a trusted export of open cases. Market/brand/model/MVS/MY form the queue scope, independently of the run and evidence snapshot. Equivalent later snapshots reuse the existing case ID. Multiple open cases, changed propulsion/powertrain/transmission/drivetrain, future observations and older evidence block promotion. The default source freshness window is seven days; it is a conservative local policy, not manufacturer certification.

Run identity now includes capture timestamps. The original logical fingerprint remains stable per MVS/MY; a separate hash covers the complete immutable source entry. The individual-review projection requires that exact snapshot and an explicit operator reason. It produces one identity in the existing `STAGE_MMV_IDENTITIES` contract, checked against `mmvApplyEligibility`. Reviewed findings and their evidence receive distinct deterministic IDs; ambiguous source findings are preserved.

The offline acceptance simulation checks the active canonical UUID and its market, label, powertrain and propulsion before producing a targeted FIPE preview with `allowPaidMy=false`. This is a pure simulation: it does not invoke `s26_decide_mmv_identity`, the FIPE dispatcher, a repository or a real job. It does not confirm any FIPE code, MY/product, predecessor equivalence, or optional-package coverage.

The existing capture CLI accepts an optional fourth argument: a server-exported queue snapshot `{capturedAt, openCases:[{caseId,entry}]}`. With it, the output includes `reviewPlan`; snapshots older than 24 hours are refused. Without it, the output is only the original dry-run bundle, with `reviewPlan:null`; no cross-snapshot deduplication is claimed. Output uses exclusive file creation. Queue entries without the required MVS/MY evidence fail closed and require manual reconciliation; older legacy findings must not silently be treated as identity matches.

```powershell
pnpm --filter @compra-car/agents exec tsx configurator/configurator-compass-mmv-discovery.ts $capture $identities $newOutput $openQueue
```

## Shared SQL policy (review-only drafts)

Install order in a disposable database: shared guard, canonical review draft, operator bind draft, operator decision draft. These files are intentionally outside migrations and were not installed in QA.

- Both RPCs normalize accents, case, whitespace and punctuation through the same function.
- The advisory lock and conflict check cover the conceptual global phrase, across categories, value types and locales. This conservative scope can reject a legitimate homonym; it requires explicit policy review rather than automatic learning.
- Comparisons normalize historical labels and keys without rewriting existing aliases. Same-target learning reuses a confirmed alias. Divergent global targets abort.
- A trigger protects INSERT/UPDATE through other alias writers. Historical conflicting rows remain a preflight blocker; the trigger does not repair them.
- Both entry RPCs and the nested document binder use the shared active admin/master check, with a profile row lock. `auth.uid()` must equal the actor argument. Missing/mismatched actor claims fail before mutation.
- EXECUTE remains service-role-only. A normal unbound service credential cannot satisfy the actor gate. A supported actor-bound invocation design and verification of signed claim provenance are **PENDENTE**; no adapter or token-minting mechanism was added. Local `set_config` is a test fixture, never an application authentication mechanism.
- Missing document eligibility fields fail closed. Operator alias receipts record the action, target, value, method and actor; changed selections cannot replay an earlier approval. Existing receipts without that selection also fail closed.
- LEARN never links a vehicle. BOTH retains transactional rollback, including the nested document-value binding.

## Executed checks

Environment: Windows, Node 24.18.0, pnpm 10.34.5. The repository requests Node 22; repeat under that supported runtime before release.

| Check | Result |
| --- | --- |
| `pnpm lint` | FAIL: six existing core errors; touched TS/MJS files pass targeted ESLint |
| `pnpm typecheck` | PASS, all nine tasks |
| `pnpm test` | FAIL: core 10 failed / 1,415 passed; dependent suites stop at core |
| `pnpm format:check` | FAIL: 367 remaining files; touched TS/MJS/workflow/new report pass targeted Prettier |
| `pnpm build` | PASS; existing Next warnings |
| Configurator regression | 120 passed, seven skipped, 26 files passed / one skipped |
| Disposable PostgreSQL 17 | PASS: canonical actions/replay/conflict/rollback; real adapted operator RPC and binder; cross-RPC concurrent same/divergent targets; actor mismatch; master authorization; changed-selection replay; LEARN isolation; injected BOTH failure rollback; missing JSON; authenticated EXECUTE denial; direct-writer trigger |

The initial sandboxed test/build attempts failed with subprocess `EPERM`; both were rerun with local subprocess permission. The results above are from those reruns. The Docker test uses a unique container with `--network none`, no exposed ports, and removes only its own container.

An independent worktree at unchanged `beda9ad6` reproduced the same ten failing core tests and the initial 368 format failures. Formatting the touched CI workflow reduced the final count to 367; no unrelated formatting was applied. Core source/tests are unchanged by this work. These local counts differ from the previous notebook's 13 failures / 996 format files; that historical result was not reclassified as fixed.

The existing Node 22 configurator validation workflow now also runs the disposable SQL compatibility/concurrency harness. It has no QA credentials, migration or deployment step.

The first CI run (47511005970) passed configurator tests, synthetic Chromium, brand fixtures and typecheck, then exposed a cold-start race in the new SQL harness: the temporary initdb Unix-socket server was mistaken for the final server. Readiness now requires loopback TCP inside the network-isolated container, with a bounded startup wait. No port is published.

Reproduce SQL compatibility tests from the monorepo root:

```powershell
node scripts/agents/configurator/spec-review-postgres.mjs
```

## Remaining release gates

**PENDENTE:** full real-QA-schema disposable clone, all constraints/defaults/triggers/RLS/grants, actor-bound gateway credentials and legacy-writer compatibility. The SQL runner uses a deliberately limited compatibility fixture, not a full-schema clone. It does not prove RLS behavior or validate real signed JWTs. No complete schema dump or authorized database connection for such a clone was provided.

**PENDENTE:** trusted server importer with atomic queue recheck/uniqueness and revision control, reconciliation of older findings without MVS, actual individual MMV acceptance and verified UUID receipt, official targeted FIPE and MY/product resolution. Pure planners are not production persistence or authorization boundaries; callers must reload trusted evidence and open cases transactionally before any future mutation.

`CANONICAL_SPEC_REVIEW_ENABLED=false`, `HOSTED_EGRESS_UNVERIFIED`, PARTIAL packages/options and all other safety defaults are unchanged. QA was accessed only for SELECT definitions of the existing operator functions. No QA/Production write, migration, deploy, real FIPE job, merge or Legacy edit occurred. PR #33 remains draft.
