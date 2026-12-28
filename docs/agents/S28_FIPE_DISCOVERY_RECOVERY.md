# Sprint 28 — FIPE discovery recovery / Watcher handoff

QA only: Supabase `shfsjyjxmgwnlexmdkcs`; Railway project
`ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. Production, Legacy, Flight 696,
five enabled brands and four daily windows are outside the mutation scope.

## Operational diagnosis

Product 1173 / MMV `5295d751-b3a7-49f8-9f7b-e0a019bddf34`: GWM Ora 5 BEV58.
Runs `836a7ab9-cb57-4bcb-9859-d57727794b30` and
`b1120cfd-b07e-4903-80d3-f953bcbd85bd` each completed with two requests, one
target, zero candidates and zero valuations. There are no mapping candidates.
The model gate required exact token membership (`5` != `05`), so it stopped
before years. A second gate required commercial version tokens, excluding a
generic electric FIPE description. Canonical powertrain/propulsion are null.

Numeric model spelling normalization is search-only. It does not merge or rename
commercial identities. Generic electric descriptions become review candidates
with exact base model, electric fuel and an already validated MY. Other model or
trim descriptors remain blockers. A code can support several MMV candidates;
BEV45 and BEV58 need independent evidence and decisions.

## Decision: operator input requests investigation

The editor sends product ID and original code through an authenticated admin
action and adapter-backed service-role RPC. The RPC resolves MMV, serializes by
MMV and reuses an active same-code request. Another active code is refused.
Original/normalized code, operator, timestamp and policy stay in Agent Jobs.
No new queue, direct mapping or fictitious FIPE record is created.

Planner claim lock, global single slot, brand/agent switches, zero-cost FIPE
envelope and Budget Control remain mandatory. An eligible manual request wakes
work outside periodic windows without modifying schedules. Worker rechecks the
guard. HTTP retry is bounded; typo recovery uses model-directed search, not
enumeration of neighboring codes, within a combined maximum of 40 requests.
Candidate responses retain reference, fuel, MY and commercial label evidence.
Finding staging/upserts reuse existing dedupe and Reviews/Apply. Existing
confirmation triggers/replanning handle MY reuse and downstream eligibility;
there is no FIPE-to-MSRP conversion.

**PENDENTE: official FIPE lookup implementation.** The worker uses the documented
[Parallelum API](https://fipe.api.br/docs/api/busca-por-codigo-fipe), an independent
database. The repository has an official lookup port but no implementation or
supplied authorized feed. Results carry `officialValidated=false` and cannot
auto-confirm. A secondary miss cannot prove official NOT_FOUND and is reported
TEMPORARILY_UNAVAILABLE with an explicit reason. REVIEW_REQUIRED and
CORRECTION_SUGGESTED use existing Reviews. Full official acceptance remains open.

## Watcher diagnosis and decision

Article `49c69109-a1e0-4302-940d-c8fde4f2dd76`, revision
`7b3c1447-37a0-4992-bbbe-8c51e49efcdd`, was captured 27/11 at 23:05 UTC.
Its completed AI job has NEW_VERSION / POWERTRAIN / MARKET_ENTRY, uncertain,
but `launches=[]` and rejected_claims=1. No candidate evidence, hint or
intelligence unit exists for that revision. Event classification succeeded;
the launch-dependent operational handoff lost NEW_VERSION. The comparison with
Jeep Avenger is not evidence of GWM commercial identity.

NEW_VERSION now idempotently wakes SOURCE_MONITOR for the enabled brand's
approved MODEL_PAGE/MEDIA_CENTER entries. One revision/brand handoff and one
active brand monitor are admitted. Up to two model-directed news links beneath
an approved HTTPS media root are followed. No domains, connectors, schedules or
paid model calls are added. Cross-origin/query-bearing/unrelated links are
rejected. Exact known model + adjacent literal BEV/PHEV/REEV label is evidence;
launch dates never become MY. Old snapshots remain intact. Existing semantic
Brand -> MMV produces review findings or reuses canonical identity; fingerprints
dedupe commercial variants across articles. No automatic product/MY creation.

Official sources independently inspected:

- [GWM 27/11](https://www.gwmmotors.com.br/pt/media-center/news/2026/gwm-amplia-linha-ora-5-com-nova-versao-bev45):
  BEV45 and BEV58 are distinct, with 45.3 and 58.3 kWh batteries.
- [GWM 07/12](https://www.gwmmotors.com.br/pt/media-center/news/2026/gwm-inicia-vendas-do-ora-5-bev45-que-tem-autonomia-de-ate-345-km):
  confirms commercial availability. January 2027 forecast is not model-year proof.

## Validation and rollback

Core focused: 27 passed. FIPE/transport focused: 31 passed; focused monitor/manual
rerun: 13 passed. Full typecheck: nine tasks passed. Full build passed on worker
base. Full lint: seven pre-existing core errors; changed-file lint passed. Full
format: 411 divergent files, including pre-existing worker formatting. Full test
run: 1,638 passed / 15 failed, including one semantic reason regression then
corrected and covered by focused rerun. Full suite is not green. Local Node is
24.18; repository asks for Node 22. Final extension checks/receipts are appended
when executed. SQL migrations were exercised with BEGIN/ROLLBACK in QA.

Worker base `47082bf4`, published code `87701bb0`; web base `53c72a4d`, published
code `6534f7b6`. Preserve their separate bases. Railway CLI OAuth expired; the
authenticated connector supports one-off deployment of a specific pushed SHA.

Rollback: redeploy QA worker SHA `87701bb097c28c45a42e1d0093ff793d87f4d12f`
and web SHA `6534f7b6ca014acabf41b7a2761e023cb503bdfd`. Before schema rollback,
inspect/drain active investigations. `scripts/agents/test/s28-fipe-watcher-rollback.sql`
restores six exact pre-change functions captured from QA and removes new helper
definitions. Review drift before execution. Preserve jobs, runs, snapshots,
findings, operator decisions and confirmed mappings. No rollback was committed.

PENDENTE: official boundary, complete real QA acceptance, final regression
matrix, deployment receipts and explicit downstream replan proof after a real
operator confirmation. Do not insert 096018-7 or simulate an operator acceptance.
## Operational continuation — 28/12/2026

The operator explicitly confirmed that no integrated official FIPE service is
available and authorized secondary Parallelum discovery with attributed official
consultation references. This supersedes the earlier official-service acceptance
block: no official scraper/feed is being implemented. `NOT_FOUND` means no
candidate in secondary discovery, not proven absence in the official database.
Unavailable transport remains TEMPORARILY_UNAVAILABLE. The optional reference
is retained with operator/date and `verifiedByWorker=false`; existing findings
receive additive evidence, preserving their prior evidence.

Real QA investigation `ce1930ce-79e0-435f-a629-b9a2946a52aa` completed as run
`92006f44-81f9-426e-ad2a-f3149c4df8c7`: two HTTP requests, zero AI calls/cost,
one candidate and REVIEW_REQUIRED. Two concurrent requests returned that same
job (QUEUED then RUNNING, second deduplicated). Candidate
`c6bd537c-912f-41cb-a6ae-eb5a9da3b4e6` is Ora 05 / MY2027 / Elétrico /
dezembro de 2026. Finding `de91fd90-9b53-4d8a-b0bb-5499a1d81b6f` is pending
review. No approval or canonical mapping was fabricated. The source returned
R$139,809 as FIPE valuation, never MSRP.

The real request exposed that the enqueue trigger also enforced execution-slot
capacity. The capacity migration separates QUEUED admission from RUNNING checks;
the existing claim lock and running-job guards still serialize execution.
Budget row acquisition has a bounded two-second wait; lock contention is a
retryable request refusal, not permission to bypass Budget Control.

Watcher revision `7b3c1447-37a0-4992-bbbe-8c51e49efcdd` produced monitor job
`26b59fe3-3e66-4135-96c3-47425a55e047`, completed with six successful official
HTTP reads and zero provider calls. The raw media-center HTML did not contain
the current BEV45 links. An additive service-role source-evidence request can
therefore route up to two independently found official URLs under the already
approved media root. It retains the Watcher revision, operator and dedupe key;
the worker fetches/verifies those actual pages before creating semantic evidence.
This is a targeted evidence recovery, not silent connector activation or MY creation.

Continuity now stores actual by-code valuations independently and monitors
documented `/cars/{code}/years` paths. A confirmed code is not exclusive across
MMVs. Each commercial mapping still needs its own accepted candidate. A human
decision on a generic label can unlock a matching observed MY, retaining fuel,
brand, exact code/source and forward-only checks; existing products are reused.

Final root worker build and nine-task typecheck passed. General worker test rerun:
1,643 passed / 11 failed outside this diff; full lint seven pre-existing errors;
format had 411 divergences. Focused core 27 passed, latest manual/monitor 17 passed,
and source-monitor/manual/year combination 20 passed. Updated-file lint passed.
Web has nine action tests, full typecheck and build passed on its separate base.
General web checks are recorded in its own report. Browser inspection could not
run: browser host unavailable. No visual acceptance is claimed.

First worker deployment `ce8cf0b4-f281-4998-8d3f-74733dd97da0` / SHA `544faa96`
succeeded. Supabase migrations are named with the actual server-assigned versions
after application; local filenames are synchronized. Final continuation deploy
and official-source handoff receipts are recorded after execution.
## Final operational receipts

[Machine-readable receipts](receipts/S28_FIPE_RECOVERY_QA.json) distinguish committed
observations from rolled-back decision tests. Worker `cbac3619` / SHA `5842b8eb`
and web `84bbcf0d` / SHA `e8e65098` are SUCCESS. Web `/api/health` returns 200;
anonymous editor access redirects to login (307). The SHA argument of the existing
web preflight was updated to the deployed SHA; the verifier was not disabled.
For web rollback, first restore the startup argument to the rollback SHA, then
redeploy that SHA. Flight policy remains 696, SUPERVISED, five brands, 4/day.

Real FIPE job `64cf1be7-20ba-4207-af89-4709f46979a7`, run
`96043725-f514-4c34-b378-bc350868268f`: two requests, one candidate, one actual
valuation, REVIEW_REQUIRED and no AI cost. The supplied official reference is
additive evidence with operator/date and no automatic official verification.

Real official-source recovery `f7cd623c-7a04-446a-87be-1d838c17107a` read both
GWM news URLs with HTTP 200. Both semantic events became RELEVANT/CONSUMED.
Brand job `60930509-ecf1-42a6-b4da-12161ad17dfb` completed and handed off to
MMV job `614e615c-5ed6-4e23-ab7d-3d56386d4d22`, which created exactly one
BEV45 NEW_VERSION finding `a90c0f66-3351-4c26-9ac5-fe7397c03c97`. No MY,
canonical BEV45 or product was created. Repeating the request returned the same
completed source job. The short attachment article supplied a literal BEV45
label; full raw source hashes/snapshots remain distinct and preserved.

The decision regression found two old guards that skipped an already-existing
MY/product. Migration `qa_s28_fipe_existing_my_reuse` now permits equality only
to reconcile exactly one active product already linked to the same MMV. Older
years and ambiguous/unlinked products remain blocked. The real-case test
`scripts/agents/test/s28-fipe-existing-my-proof.sql` passed with ROLLBACK: valid
mapping decision -> canonical MY2027 -> product 1173 reused, count remains one.
Spec was separately blocked by SPEC_SOURCE_NOT_APPLICABLE; Price was eligible
but required its existing compact permit. No paid job or permit was fabricated.
After rollback, the actual candidate remains PENDING, with zero confirmed maps
and zero newly committed canonical MYs. No operator decision was committed.

Seven QA migrations are applied with synchronized local filenames. Rollback now
restores nine pre-change function definitions and removes only new helpers.
Modified implementation lint and selected new-file formatting pass. Full-suite
failures and older formatting/warnings remain disclosed above. Visual acceptance
and the operator's actual decisions remain pending; implementation and real
operational request/handoff were exercised in QA.
Rollback script validation also passed in a reverted QA transaction: the new
request RPCs were removed and the prior Planner definitions remained present
inside the test, then ROLLBACK restored this release. No rollback was committed.
