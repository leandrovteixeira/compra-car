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
findings, operator decisions and confirmed mappings. No rollback was executed.

PENDENTE: official boundary, complete real QA acceptance, final regression
matrix, deployment receipts and explicit downstream replan proof after a real
operator confirmation. Do not insert 096018-7 or simulate an operator acceptance.
