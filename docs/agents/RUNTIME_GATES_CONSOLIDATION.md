# Sprint 28 — runtime gates, QA

## Scope and deployment baseline

QA project `shfsjyjxmgwnlexmdkcs`; Railway project `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. The environment inside that **QA project** is named `production`; it is not the separate Production project. Production and `Legacy` are outside this change.

Before modification, the deployed Worker was `a440de473be6b83687f097a8bde9e8e4be1bbf7b` (`ced72fe3-4447-4c71-94ed-72b40b5d20d0`), Web `6534f7b6ca014acabf41b7a2761e023cb503bdfd` (`c2b5df20-223b-4ff4-9f19-a0b2b983f56e`). Both were re-read before migration and unchanged, with no staged Railway configuration. This branch starts at `0b5d9ae` and incorporates the already deployed commercial-price proof work. Web remains on its compatible deployed revision; no Web files change here. Five common Price proof/publication functions are protected by before/after hashes. Each replaced historical function is copied before modification; migration guards fail on a concurrent definition change.

The [inventory](runtime-gates/INDEX.md) indexes 426 public functions, 8,435 SQL decision lines and 540 deployed source references, with definition hashes and SQL call dependencies. Lexical classifications in its JSON are a discovery aid; the operational disposition below is the reviewed interpretation. Dynamic SQL and external clients cannot establish dead-code status from a static call graph. Consequently **DEAD_CODE: no deletion authorized by evidence**; stored compatibility functions remain for audit and rollback.

## Reviewed gates before and after

| Decision / consumers | Before | After / classification | Recovery / observable state |
| --- | --- | --- | --- |
| Flight mode, pause, market, brand/agent switches; claim, planner, admission | Multiple checks | Shared `qa_runtime_job_contract`; **ACTIVE_REQUIRED** | Enable authorized policy/agent; `POLICY_OR_AGENT_DISABLED` |
| Actor, service role, admin review; RPC/trigger | Existing authorization | Preserved; **SECURITY_OR_FINANCIAL_GUARD** | Authorized actor/role; no anonymous admission |
| `priceBatch`/`fipePilot` existence; claim, polling, SourceMonitor, reconciliation, controls | Any historical metadata could veto normal work | Transient planning-policy projection removes only pilot metadata for normal jobs; **ACTIVE_OBSOLETE** on normal path | Normal admission no longer requires a batch |
| Explicit pilot providers, flags, approvals; compatibility execution | Pilot-specific frozen authorization | Original permit validation retained; **LEGACY_COMPATIBILITY** | Valid original permit; never borrow normal admission |
| Pilot markers injected into commercial/runtime/Flight jobs | Mixed mechanisms | Rejected; **SECURITY_OR_FINANCIAL_GUARD** | Remove incompatible request scope through a newly admitted job |
| Batch closing functions called by normal claim | Could create global DISABLED policy | Removed from normal claim; explicit compatibility APIs retained; **ACTIVE_OBSOLETE / LEGACY_COMPATIBILITY** | No policy696 rewrite or silent permit expansion |
| Global AI Gate, agent/day/month USD; paid preflight/reserve/send | Existing financial enforcement | Preserved through existing Flight finance and Worker; **SECURITY_OR_FINANCIAL_GUARD** | `BLOCKED_BUDGET`, budget capacity or reconciliation |
| PENDING/UNKNOWN ledger; retry and stale recovery | Financial exposure | Never released or inferred as zero; **SECURITY_OR_FINANCIAL_GUARD** | Reconcile measured receipt/uncertainty explicitly |
| Global concurrency1; claim/queue | Broad queued existence could starve eligible jobs | Advisory lock + running check + bounded fair admission; blocked queue observed separately; **SECURITY_OR_FINANCIAL_GUARD** | `qa_runtime_job_state.contract/retry_at` |
| Four daily windows; normal planners | Existing slots | Preserved schedule/frequency; no manual paid enqueue; **ACTIVE_REQUIRED** | Eligible scheduled refresh or evidence change |
| Inline database jobs; queued legacy records | Could fall into generic Worker fallback | Executor `DATABASE` is never claimed by Worker; **ACTIVE_REQUIRED** | Inline reconciler, `INLINE_DATABASE_EXECUTION_ONLY` |
| Request mutation while RUNNING | Original trigger watched only status/job type | Additional payload-scope trigger freezes authorization; receipts may append; **SECURITY_OR_FINANCIAL_GUARD** | Re-admit changed request; retain historical receipt |
| FIPE/MMV/MY; stage/reconcile | Pilot scope and special VW predicate | Normal running job scopes its MMV; no VW predicate on generic alternative matching; **ACTIVE_REQUIRED** | Canonical review/MY evidence, never infer official FIPE from Parallelum |
| Kia Niro hardcoded rule | Embedded exception | Audited identity-exclusion records seeded from existing rule, generic lookup; **LEGACY_COMPATIBILITY** | Canonical identity review; original function kept and equivalence tested |
| Ford/Jeep/Leapmotor/pilot parsers; Worker | Manufacturer routes interleaved | Remain explicitly scoped compatibility; removed Ford/VW producer from normal claim; **LEGACY_COMPATIBILITY** | No blanket promotion of pilot extraction logic |
| Generic Spec sources | No normal multibrand zero-provider investigation | Existing Worker + SourceMonitor, three official entries, strict literal version/MY and verified snapshot; **ACTIVE_REQUIRED** | `SOURCE_UNAVAILABLE`, `SOURCE_OR_MY_EVIDENCE_REQUIRED`, `IDENTITY_OR_MY_REQUIRED` |
| Spec readiness vs Price | Spec-only applicability could dominate old projection | Independent stage contract; Price proof untouched; **ACTIVE_REQUIRED** | Price can proceed while Spec waits for technical evidence |
| Deterministic Spec findings | Manufacturer-specific write paths | Generic parser produces review-only existing dictionary candidates; never writes canonical specs; **SECURITY_OR_FINANCIAL_GUARD** | `AWAITING_REVIEW`, human transaction |
| Paid Spec candidate/preflight | Unbounded products and legacy panel provenance | LIMIT4 before extraction; strict generic panel returned with request; existing bounded Flight financial path; **ACTIVE_REQUIRED / SECURITY_OR_FINANCIAL_GUARD** | Specific finance/source state, changed evidence or refresh |
| Price commercial/official-panel | Common proof already corrected in parallel | Reused unchanged `qa_price_review_contract` and decision/publication functions; **SECURITY_OR_FINANCIAL_GUARD** | Official source, immutable snapshot, matching trim/MY, period, conditions and receipt |
| Expired/contradictory/FIPE-as-MSRP/ambiguous price | Existing protected proof checks | Preserved; **SECURITY_OR_FINANCIAL_GUARD** | New valid manufacturer evidence or human review; no duplicate publication |
| Claim SQLSTATE57014 / heavy loops | Multiple nested planners | LIMIT4 before heavy target/claim processing, persistent cursor, per-step checkpoint; **ACTIVE_REQUIRED** | Classified TIMEOUT, bounded retry, no full replay |
| Source transport | Redirect/body could exceed declared source scope | HTTPS verified-domain checks on every redirect, max3 redirects, 8MB streaming cap; **SECURITY_OR_FINANCIAL_GUARD** | Source correction/availability; no anti-bot bypass |
| Retry identical paid evidence | Historical retry paths coexist | Existing paid send dedupe plus evidence scope, reservations and failure cap; **SECURITY_OR_FINANCIAL_GUARD** | New evidence or explicit reconciliation, never automatic repeat of a sent scope |
| Zero-provider partial failure | Generic execution failed | Safe classified receipt and source checkpoints, stale recovery only without any reservation; **ACTIVE_REQUIRED** | Up to3 unchanged failed attempts/backoff, then changed evidence |
| Archive/history/review decisions | Existing transaction and stale-decision checks | Preserved; no approvals, publications or archive resets during migration; **SECURITY_OR_FINANCIAL_GUARD** | Human decision; conflicting stale decision rejected |

## Runtime contracts and bounded execution

`qa_runtime_job_contract` is the shared admission result: allowed, lane, executor, controller, reason, recovery, financial-preflight requirement. Compatibility evaluates the actual policy; normal jobs evaluate a transient composite without pilot metadata. The stored policy is never edited by that projection. SQL inline jobs and Worker jobs have separate executor ownership.

`RUNTIME_FAILURE_V1` records seven failure classes: source unavailable, incomplete extraction, insufficient evidence, ambiguous identity, budget blocked, timeout, infrastructure failure. Only enumerated codes and SQLSTATE leave exceptions. Arbitrary error text, URLs, request bodies and credentials do not enter failure telemetry. UNKNOWN always requires reconciliation. A recorded paid send suppresses retry on unchanged evidence. Source/infrastructure attempts cap at three; insufficient/ambiguous evidence waits for a source/identity change or eligible refresh.

Spec jobs record source receipts incrementally, process four products per database step and at most eight steps per job. The completed summary explicitly records partial/pending targets beyond that bound. A source response is not fetched again for each DB step. HTTP failure retains its actual status and partial evidence. New source fingerprints and canonical changes invalidate the cache; unchanged completed source investigations wait six hours. Failed same-evidence source jobs wait an hour and stop after three. No PENDING/UNKNOWN reservation is cleared by zero-cost recovery.

A fresh compatible Worker heartbeat is required before the planner emits new Spec jobs. Deploying SQL first therefore cannot send those jobs to the old Worker. Restart recovery only completes orphaned zero-provider jobs with no ledger reservation and preserves their partial receipts. Old paid recovery remains authoritative.

## Validation and release record

- `supabase/tests/runtime_gates.sql`: real QA transaction with rollback; five brands, expired pilot metadata, Gate OFF for zero-cost source work, paid Gate/budget denial, concurrency, frozen scope, UNKNOWN exposure, partial-source recovery and idempotence.
- Six migration scripts and all new Spec preflights were exercised in QA transactions and rolled back before deployment. No paid provider dispatch was used in regression. The lifecycle supplement freezes all execution input at RUNNING, including unknown future flags, while preserving authorized queued preparation by Watcher/FIPE RPCs and revalidation at claim.
- Rollback was rehearsed inside a transaction: all **28** original function definitions restored with exact PostgreSQL definition hashes. Tables, receipts, history and reservations remain.
- `pnpm typecheck`: 9/9 tasks passed. `pnpm build`: passed. Local Node24.18 differs from required/deployed Node22; Worker deploy guard reruns typechecks/tests on Node22.
- Full `pnpm lint`: blocked by seven existing core errors outside this change. Full `pnpm test`: 1,675 passed /10 failed in existing core suites; Turbo stops before the other packages. Full `pnpm format:check`: 403 existing files. Focused new/affected tests and deploy guards are recorded in the operational result below. Do not interpret these global commands as green.

Operational execution/deployment and financial observations: **PENDENTE until appended after QA release**. A blocked target is a legitimate observed outcome only when its reason and recovery are recorded; it is not proof of completed canonical enrichment. Four-window behavior cannot be claimed as newly observed for a full day during a shorter release session.

Migrations applied only in QA: `20261229192801`, `20261229192808`, `20261229192815`, `20261229192827`, `20261229192834`, `20261229193059`. Automatic normal claim measured0.457s and bounded hourly projection2.136s after an8s timeout was reproduced and corrected before release. Focused regressions: core16, adapter7, Worker32 tests passed (55 total). Focused lint/format passed. The full global failures above remain outside this scope.

## Rollback

Use [qa_runtime_gates.sql](../../supabase/rollback/qa_runtime_gates.sql) only in QA after active jobs drain. It disables the new capability heartbeat, cancels only queued new zero-provider Spec jobs, drops the added scope trigger and restores28 exact saved definitions in one transaction. It does not drop new audit tables/functions or rewrite finance/history. Restore the original Worker build command from the pre-release Railway description, then redeploy `a440de473be6b83687f097a8bde9e8e4be1bbf7b`. Web remains unchanged. Subsequent migrations must be reviewed before using this rollback; do not overwrite later shared-function work.
