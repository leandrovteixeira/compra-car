# Sprint 28 — runtime gates, QA

## Scope and deployment baseline

QA project `shfsjyjxmgwnlexmdkcs`; Railway project `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. The environment inside that **QA project** is named `production`; it is not the separate Production project. Production and `Legacy` are outside this change.

Before modification, the deployed Worker was `a440de473be6b83687f097a8bde9e8e4be1bbf7b` (`ced72fe3-4447-4c71-94ed-72b40b5d20d0`), Web `c9336d87a086b4ec286b365f024be4dbe434fb84` (`c2b5df20-223b-4ff4-9f19-a0b2b983f56e`). Both were re-read before migration and unchanged, with no staged Railway configuration. This branch starts at `0b5d9ae` and incorporates the already deployed commercial-price proof work. Web remains on its compatible deployed revision; no Web files change here. Five common Price proof/publication functions are protected by before/after hashes. Each replaced historical function is copied before modification; migration guards fail on a concurrent definition change.

The [inventory](runtime-gates/INDEX.md) indexes 426 public functions, 8,435 SQL decision lines and 542 deployed source references, with definition hashes and SQL call dependencies. Lexical classifications in its JSON are a discovery aid; the operational disposition below is the reviewed interpretation. Dynamic SQL and external clients cannot establish dead-code status from a static call graph. Consequently **DEAD_CODE: no deletion authorized by evidence**; stored compatibility functions remain for audit and rollback.

Deployment metadata is authoritative for the active binary: the Web service's configured source points at `6534f7b`, while its successful deployment receipt `c2b5df20` points at `c9336d8`. The latter contains the grouped MMV autocomplete/manual lookup work and was preserved. The inventory was regenerated against that actual deployed revision; neither the Web deployment nor its configured source was changed.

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
| Request mutation while RUNNING | Original trigger watched only status/job type | Full input frozen at claim, including future flags; allowlisted receipts may append. Authorized queued preparation remains possible and admission runs at claim; **SECURITY_OR_FINANCIAL_GUARD** | Re-admit changed request; retain historical receipt |
| FIPE/MMV/MY; stage/reconcile | Pilot scope and special VW predicate | Normal running job scopes its MMV; no VW predicate on generic alternative matching; **ACTIVE_REQUIRED** | Canonical review/MY evidence, never infer official FIPE from Parallelum |
| Kia Niro hardcoded rule | Embedded exception | Audited identity-exclusion records seeded from existing rule, generic lookup; **LEGACY_COMPATIBILITY** | Canonical identity review; original function kept and equivalence tested |
| Ford/Jeep/Leapmotor/pilot parsers; Worker | Manufacturer routes interleaved | Remain explicitly scoped compatibility; removed Ford/VW producer from normal claim; **LEGACY_COMPATIBILITY** | No blanket promotion of pilot extraction logic |
| Generic Spec sources | No normal multibrand zero-provider investigation | Existing Worker + SourceMonitor, three official entries, strict canonical MMV version/MY and verified snapshot; product aliases do not redefine linked identity; **ACTIVE_REQUIRED** | `SOURCE_UNAVAILABLE`, `NO_VERIFIED_TRIM_MY_SNAPSHOT`, `IDENTITY_OR_MY_REQUIRED` |
| HTTP304 and canonical alias; source/paid Spec cache | Latest observation could hide valid content; literal product label blocked canonical identity | Latest HTTP200 supplies content proof,304 does not change evidence revision; linked active MMV supplies source identity; **ACTIVE_REQUIRED** | New content, canonical change, expiry or verified MY evidence |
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
- Eight migration scripts and all new Spec preflights were exercised in QA transactions and rolled back before deployment. No paid provider dispatch was used in regression. The lifecycle supplement freezes all execution input at RUNNING, including unknown future flags, while preserving authorized queued preparation by Watcher/FIPE RPCs and revalidation at claim. The bounded claim helper also takes the global advisory lock itself, preserving concurrency even when called directly.
- Rollback was rehearsed inside a transaction: all **28** original function definitions restored with exact PostgreSQL definition hashes. Tables, receipts, history and reservations remain.
- `pnpm typecheck`: 9/9 tasks passed. `pnpm build`: passed. Local Node24.18 differs from required/deployed Node22; Worker deploy guard reruns typechecks/tests on Node22.
- Full `pnpm lint`: blocked by seven existing core errors outside this change. Full `pnpm test`: 1,675 passed /10 failed in existing core suites; Turbo stops before the other packages. Full `pnpm format:check`: 403 existing files. Focused new/affected tests and deploy guards are recorded in the operational result below. Do not interpret these global commands as green.

Operational execution/deployment and financial observations are recorded below. A blocked target is a legitimate observed outcome only when its reason and recovery are recorded; it is not proof of completed canonical enrichment. Four-window behavior cannot be claimed as newly observed for a full day during a shorter release session.

Migrations applied only in QA: `20261229192801`, `20261229192808`, `20261229192815`, `20261229192827`, `20261229192834`, `20261229193059`, `20261229193751`, `20261229194026`. Automatic normal claim measured 0.457s and bounded hourly projection 2.136s after an 8s timeout was reproduced and corrected before release. Focused regressions: core16, adapter7, Worker32, Web3 tests passed (58 total). Focused lint/format passed. SQL source-cache regression covers304, canonical product aliases, incorrect MY and expired evidence. Review conflict regression uses DEFER inside rollback, proves the second stale decision fails and publishes nothing. The full global failures above remain outside this scope.

## Observed QA execution and finance

Worker deployment `d930367e-d5c6-4288-885a-20e09089cd35` is SUCCESS at commit `0ed6292a8aaa28e315e03966dc67d60f97867005`. It registered the compatible heartbeat and autonomously planned/claimed the jobs below. Source-cache and claim-lock SQL supplements were then applied without changing the binary. The original build guard chain was preserved and the new runtime suites prepended. Web remains `c9336d8` to preserve the independently deployed review UI.

The [operational receipt](runtime-gates/qa-release-receipt.json) contains full job/run IDs, source URL/hash/status/timing receipts, target outcomes and financial preservation checks. Latest completed Spec investigations after the source-cache migration:

| Brand | Real job / run | Products assessed | Result / recovery |
| --- | --- | --- | --- |
| BAIC | `efa6e545-b673-44c3-a8db-2605446e6c2b` / `9f8b28d0-5097-4245-bbc5-4d0d53252faf` |1296,1297| COMPLETED; no verified trim/MY technical snapshot; new official proof or scheduled source refresh |
| GWM | `c27bfe65-a8c9-4230-886b-376e23fc65ce` / `41d973c3-195b-4b67-a0c1-5ef0cbb93034` |1173| COMPLETED; same explicit source blocker; Price remains independently eligible for review |
| Jeep | `47126a6e-4e30-40c4-9b52-b91d73636f25` / `17fa9778-ae99-46b7-9224-28b4cfef3c46` |1240,1241| COMPLETED; explicit source blocker replaces old paid-authorization projection |
| Kia | `f70936c1-a50a-4ab1-9244-b5a2f233a26f` / `ef8d44f3-edf2-4a90-b93d-9cf819bc151a` |1233,1234| COMPLETED; technical trim/MY evidence remains insufficient |
| Volkswagen | `7e2b69fb-4025-4ee5-ae0e-38bf9b34dd4e` / `06d8eacb-53f7-4082-a37d-21eab0a020ae` |9 products| COMPLETED; canonical product aliases accepted, actual source/MY blocker recorded |

All five checked three official entries. Runs recorded `ZERO_PROVIDER_NO_RESERVATION_REQUIRED`, actualUSD0, no provider calls, no new reservations and no usage events. No new Spec findings were fabricated; the source contract did not establish technical trim/MY proof. Existing confirmed specs were preserved.

The source observations automatically fed the normal projection and Price path. New **database-inline** zero-AI observations: Kia product1234, job `877acc30-43be-458b-810a-a57c3fb6b2b7`, R$194,990, `RESOLVED`; BAIC product1297, job `91724138-ff48-48fa-939d-3c10f3bc9867`, R$139,900, `RESOLVED`. Both are observation-only and `published=false`. They were not incorrectly claimed by Worker. Ora1173 retains finding `86cf5d3e-1619-4ed2-8118-95e1b833133f`, R$169,990, verified segmented commercial proof valid through31/12; no decision or publication was added.

Existing real paid receipts were audited, not replayed: GWM1173 job `58390d99-d1f5-4600-956b-7c2afb223200` reservedUSD0.002174 and reconciledUSD0.000139 (330 input/4 output tokens); Jeep1240 job `e356b01a-ad9d-4ab7-82d6-75b7293f2129` reservedUSD0.002609 and reconciledUSD0.000254 (593/10). Both completed `BLOCKED_SOURCE`, with measured provider usage. This release made **no manual paid dispatch** and no new allowed paid sends. Those historical receipts prove the retained financial path; they are not represented as new paid execution under this binary.

At19:43Z, before/after preservation hashes matched for policy696, products, MMVs, MY, FIPE mappings, canonical specs, published prices and archive. Historical reservation hash `2dba1a78258e2cc42680be754358f575` and send-decision hash `d37fa1e743c84dd91d7b7466306ca29d` matched the19:27 baseline. UNKNOWN remains16. The five common Price proof/review/publication function definition hashes remain unchanged. Gate ON, SUPERVISED, USD0.10/day, USD10/month, global/brand slots1, five brands ON, Ford OFF and six agent schedules at4/day remain intact. Supabase critical security/performance/health issues: none reported after DDL.

Runtime log sample19:33:52–19:44:23Z:88 polls, minimum614ms, p95 5,731ms, maximum7,494ms; zero `AGENT_JOB_CLAIM_FAILED`, SQLSTATE57014 or execution-failed events. Actual Spec execution intervals have zero overlap. The maximum remains close to the8s boundary and warrants continued natural-window observation; this sample is not a load-test guarantee. Startup `DEPLOYMENT_WORKER` authorization denial is the existing no-job financial probe (providerAttempts0), not an admission requirement for scheduled jobs.

## Natural windows and remaining limits

Read-only48h audit found the normal00h/06h/12h/18h local windows on28/12 for all five brands (some extra source/evidence recoveries also occurred). On29/12 the observed windows were00h/06h/12h; policy windows point to21:00Z /18h local next. Their stored schedule was preserved. A full new four-window cycle after this release is **PENDENTE**, rather than claimed from a ten-minute sample.

The current generic Spec capability requires a verified canonical trim/MY semantic snapshot. Manufacturer-specific PDF/raster/configurator compatibility parsers were not made universal by this release; unsupported/unproven source evidence remains an observable blocker. No source, canonical decision, MSRP or Spec value is invented to make the chain look complete. Identity, source and human-review dependencies remain operationally required. Watcher is OFF in policy696; a new live Watcher launch was not enabled for a demonstration. Authorized queued preparation and new-input replan were instead regressed with rollback. No new end-to-end human approval/publication is claimed.

## Rollback

Use [qa_runtime_gates.sql](../../supabase/rollback/qa_runtime_gates.sql) only in QA after active jobs drain. It checks the applied definition hashes to reject parallel changes, disables the new capability heartbeat, cancels only queued new zero-provider Spec jobs, drops the added scope trigger and restores 28 exact saved definitions in one transaction. It does not drop new audit tables/functions or rewrite finance/history. Restore the original Worker build command from the [saved deploy baseline](runtime-gates/deploy-baseline.json), then redeploy `a440de473be6b83687f097a8bde9e8e4be1bbf7b`. Web remains unchanged. This final drift-guarded rollback was rehearsed with ROLLBACK after all eight migrations. Subsequent migrations must be reviewed before using it; do not overwrite later shared-function work.
