# QA review queue archive — operational receipt

Scope: Supabase staging `shfsjyjxmgwnlexmdkcs`; Railway **Compra Car QA** project
`ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. Railway calls the sole environment
`production`; it belongs to the QA project and is not BOOTSY Production.

## Preflight and regression

Preflight: 1,558 findings (1,435 require review; 123 informational), 43 human
reviews (37 ACCEPT, 4 REJECT, 2 DEFER), 316 cases (41 WAITING, 259 APPROVED,
16 REJECTED), and 51 FIPE candidates (15 PENDING, 19 ACCEPT, 17 REJECT).
Jobs: 430 (385 COMPLETED, 45 FAILED), no QUEUED or RUNNING. Runs: 377; the old
orphan RUNNING record is preserved rather than rewritten.

The archive universe is the source records supporting the consolidated queue,
not the number of deduplicated rows rendered by its default filter.

Expected archive: 1,435 findings + 316 cases + 15 pending FIPE candidates =
1,766 records. Exclusions: 123 informational findings and 36 already closed FIPE
candidates, each recorded with its explicit exclusion reason.

Canonical baseline: 376 products, 321 Specs, 49,638 product-Spec associations,
830 public-price records, 42 MMVs, 30 MMV/MYs and 19 confirmed FIPE mappings.
The 19 products with NULL historical manufacturing metadata are untouched.
Financial baseline: 65 reservations and 101 usage events; all UNKNOWN records
are preserved. Full table counts/checksums are in the adjacent JSON receipt.

The actual archive function was rehearsed in a transaction followed by ROLLBACK:
14.4 seconds, expected counts, equal before/after snapshots, no persisted batch.
Regression SQL clones actual functions and QA data into temporary tables and
tests empty active projections, original-row integrity, repeated archive,
read-only archived items, new human decisions, unchanged-evidence suppression,
new source evidence, documented unresolved-gap reassessment, observed canonical
context changes, applied/retroactive protection and idempotent metadata reversal.
All fixture jobs and runs exist only in TEMP tables, never operational tables.

## Release and operational evidence

Applied batch **eea6481b-f2d1-477a-a4e7-826ca2431dac**, key
`SPRINT_28_OPERATIONAL_BASELINE_20261225_V1`, reason `QA_PILOT_BASELINE_RESET`.
Watermark: **2026-12-25 22:08:39.041566 BRT** (2026-12-26 01:08:39.041566Z),
policy **696**. End-to-end statement: 18.8 seconds including lock acquisition;
the ledger-to-completion portion took 11.7 seconds.

Actual archive: **1,766** (1,435 findings, 316 cases, 15 FIPE candidates).
Explicit exclusions: **159** (123 informational findings, 36 closed FIPE
candidates). Original 1,558 findings, 43 reviews, 316 cases, all 430 jobs and
377 runs remain. Repeated real invocation returned the same batch with
`idempotent: true` and unchanged counts.

Immediately after: active findings **0**, active cases **0**, pending active FIPE
**0**, archived history **1,766**. Original-row checksum mismatches **0**, broken
ledger references **0**. All **34** protected table counts/checksums matched
before/after and the subsequent audit, including canonical records, sources,
provenance, human decisions, jobs/runs, dependencies, windows and finance.
Products/Specs/MSRP/FIPE/MY are identical. No duplicate republication occurred.
The 19 NULL historical-year products remain 19.

Financial state unchanged: 49 COMPLETED reservations (actual cost US$2.698340),
16 UNKNOWN reservations (reserved amount US$18.451894; actual cost unknown),
101 usage events. These are preserved historical totals, not archive costs.
No new reservation, usage event, inference, job or run was created by the archive.

Runtime commits: Web `74a41029a5a712a6e8ca63c6e9aa8d58e5f56b85`, Worker
`e7f742440a6379d59f14fc1464098d756c2bc139`. Both deployments SUCCESS:
Web `d6ed9a97-8962-40f0-9f65-72237291924a`; Worker
`32765a83-f508-4835-992f-b2b7278f5f9a`. Their QA source pins preserve the
existing separate release lines. Later receipt commits change documentation and
SQL-file whitespace only and do not automatically redeploy pinned services.

Migrations applied in QA: `20261226004251` operational archive/readers/guards;
`20261226005038` history source/identity context; `20261226005114` scoped context
variables; `20261226005145` scoped batch alias. Two PL/pgSQL ambiguity errors
were found during rollback rehearsal and corrected before applying the real batch.

Validation: 50 Web review/Flight Control tests, 45 domain tests and 15 adapter
tests PASS (110 total in these focused groups). Worker-specific new suites: 6
domain + 4 adapter tests PASS. Full SQL rollback fixture PASS against actual
function copies, including new human decisions and canonical-context changes.
Both full `pnpm typecheck` and `pnpm build` PASS. All changed TypeScript files
pass Prettier; changed adapter files pass ESLint. The modified FIPE inbox retains
one preexisting unused `_mmvId` warning.

Mandatory broad checks ran but are not fully green: Web lint has 55 existing
warnings; Worker lint stops on 7 existing core errors. Global tests stop in core:
Web 10 failures / 1,120 passes (including 4 load-related timeout failures), Worker
13 failures / 1,624 passes (including 3 timeout failures). These suites include
existing catalogue/identity/price assertions outside this change. Global formatting
reports 225 Web / 404 Worker preexisting unformatted files. Node locally is 24.18
while the repository requests 22.x. No unrelated files were reformatted or fixed.

Railway Web health verifier PASS: GET `/api/health` 200 in 327ms. Browser verifier
PASS for access protection: visiting `/admin/agents?view=archived` shows Entrar
and a password field. This proves authentication protection, **not an authenticated
visual review of the new table**. The readonly table was tested by server rendering;
its data and empty active projection were verified in QA. Authenticated browser
acceptance remains PENDING because no operator browser session was available.

Post-archive real Worker logs show repeated successful `PLANNER_POLL`, typically
3.6 seconds with zero claims, consistent with no queued work and a future window.
A poll overlapping archive lock acquisition took 6.7 seconds. No manual job or
SQL enqueue was used. The next automatic pilot window is intentionally left to
Flight Control; new real-evidence generation after that window is not claimed
as executed by this delivery. Worker verifiers PASS: 17 Planner poll log entries in the verification window
(minimum required 3); zero `AGENT_JOB_CLAIM_FAILED` over 120 seconds. Verifiers:
`2678f81d-e78c-4507-909f-8f6a397d81a7` and
`7f504dde-78a4-4ab3-9b6c-8c1fcfb6c22a`. Web verifiers:
`2ac19d4c-ac39-4021-87dd-3dfa377dceff` (health) and
`3e3de228-f157-459a-bb94-02b1f4514e2c` (authentication protection).

Final recheck: 1,558 findings, 430 jobs, 377 runs, 65 reservations, 101 usage
events, policy 696; all three active projections still zero. Existing 51 dirty
entries in the main working directory were preserved. Both isolated release
worktrees are committed separately. Production and Legacy were untouched.

Policy 696 is preserved: SUPERVISED, five brands ON (BAIC, GWM, Jeep, Kia,
Volkswagen), Ford OFF, global agent settings and Gate unchanged, 4x/day schedules,
budget limits and UNKNOWN reservations unchanged. The legacy brand-agent matrix
is not used. The next global window observed before release was 26 December 2026,
00:00 BRT. No job or inference is triggered manually for this archive.

## Reversal procedure

An authorized QA operator can invoke the metadata-only function
`qa_reverse_review_archive(batch_uuid, 'documented operational reason')` for the
latest applied batch. It is idempotent and retains all ledger entries. Reversal
restores archived work to the prior projection; it does not undo canonical
applications, rewrite decisions, delete evidence, restore old policies, or enqueue
jobs. Test the projection before making any further human decisions. Do not drop
the archive tables or remove the archived-item guards to reverse the operation.
