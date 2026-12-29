# Universal actionable review gate — QA

The queue previously treated `requires_review=true` as enough to request an operator decision. Wey07 had no verified commercial segment;18 MY observations had no actionable proposal. Price-generated identity observations also used a review flag although they had no supported MMV decision. Rejecting an incomplete candidate alone does not make investigation complete.

## Shared contract

`qa_review_actionability(kind,ref)` evaluates FINDING, FIPE and CASE against the current evidence and existing decision implementations. READY means a verified business proposal; HUMAN means an implemented choice with sufficient evidence; INVESTIGATING means evidence, identity, applicability or a supported decision contract is missing; DECIDED retains an existing terminal receipt. Authentication, archive policy, canonical integrity, publication and financial validators remain authoritative. No active product, MMV or URL alone proves applicability.

The three operational queue views use this contract before an observation becomes active human work. The Web revalidates the same contract after projection, including FIPE candidates and source-validity cases. Price approval is absent until it is eligible; the existing inline MY confirmation and rejection remain available for a valid human applicability question. No new operator workflow or technical-code entry is introduced.

The separate readiness journal is private/RLS protected and appends an event only when the assessed input or disposition changes. It never edits review votes or archives an incomplete discovery. The Web shows a paginated, read-only **Em investigação** section linking the original finding and its evidence. **Decisões registradas** reads immutable finding, MMV, FIPE and case decision receipts independently of current source validity. Archived history remains separate.

Active queue admission is evaluated live. Investigation lists use the latest bounded journal assessment, falling back to live evaluation for an observation not yet assessed. Their presentation can lag one fair Worker reassessment cycle; they have no publication controls. Source changes and operator decisions still use live transactional validators, never this cached presentation.

## Investigation and financial control

The existing Planner calls a bounded four-case reassessment during its normal reconcile pass. Initial migration backfill covers up to64 existing cases, with continued fair rotation by checked_at. It creates only readiness state/events, no jobs or decisions. The existing commercial-source planner receives a stable open-gap signal; no per-finding changing timestamp/hash is used to trigger repeated collection. Normal six-hour dedupe, failure backoff, source-change admission and Flight Control remain.

Existing SOURCE_MONITOR jobs prioritize at most four verified official URLs from incomplete findings, then retain original index/model seeds. Their job ID is linked to the readiness record. The existing Worker refreshes a bounded batch of older findings after commercial collection, allowing supplementary documents from a new run to recover the original finding. There is no new Worker, dispatch route or manual paid job.

Paid continuation uses the unchanged normal preflight, maximum exposure, atomic reservation, Gate, dailyUSD0.10/monthlyUSD10, agent budget, concurrency1, measured ledger reconciliation and UNKNOWN handling. Source collection and gate assessment use0 provider calls/USD0. Unchanged paid evidence remains subject to the existing dedupe.

The Spec alias decision previously rejected every brand except Ford. Its existing alias-only flow now accepts another brand only when `qa_review_verified_spec` proves the same existing product/MMV/MY, a current official scoped technical panel, literal source label and matching evidence. Aliases remain namespaced by the actual brand. This never publishes a product spec value. Specialized legacy matrix/value publication is not broadened: unsupported or incomplete outputs stay internal until a supported verified contract exists.

## Gate matrix

| Condition | Before | After |
| --- | --- | --- |
| H6 official price, scoped MY and period | Verified review | READY; normal approval/rejection |
| Wey07 invalid commercial segment | Active price row with blocked approval | INVESTIGATING; same finding/evidence retained |
| Ora5 already approved | Could be reassessed against changed current proof | DECIDED; original MY2027/R$169990 publication receipt retained |
| Price without MY, valid base proof and choices | MY confirmation could coexist with disabled publication | HUMAN; inline confirmation/rejection, publication appears when eligible |
| Contradictory/invalid/expired commercial proof | Premature review | Internal source/applicability investigation |
| MY unknown, no proposal or evidence | Active row without an effective decision | Internal MY investigation and automatic reassessment |
| MMV with evidence and usable identity options | Mixed with incomplete observations | HUMAN through existing commercial identity controls |
| FIPE finding referencing a candidate | Duplicate observation/candidate concepts | Candidate owns one decision; orphan observations remain traceable |
| FIPE dependency/evidence missing | Approval disabled | Internal FIPE investigation |
| Verified Spec alias in another brand | Ford-only backend rejection | HUMAN only with current scoped official panel; brand-isolated alias |
| Specialized Spec contract not proven | Buttons could reach a pilot-only rejection | Internal investigation; pilot publication safeguards retained |
| Source changes after rejection/approval | Risk of a reopened old review | Terminal receipt retained; new relevant evidence needs its own normal cycle |

## Validation and release

SQL regression with rollback passed for real H6/Wey/Ora, price without MY and operator confirmation on the same finding, contradictory/tampered sources, rejection followed by a changed source, and incomplete observations across all five enabled brands × five specialist agents. Existing commercial-proof tests cover multiple versions/MYs and trim isolation. No test decision or price persisted.

Focused Web/core/adapter tests passed; Worker core27 plus collector7 passed. All five root checks were executed on both branches. Typecheck9/9 and builds passed. Global Web tests:1140 passed/8 existing failures; Worker1686 passed/10 existing failures before the new core contract tests. Full lint retains existing errors/warnings and formatting backlog; changed TypeScript files pass focused ESLint/Prettier. Final checks and counts are appended to the operational receipt.

Performance rehearsal: bounded gate tick0.255s; full claim1.572s, no provider dispatch. An initial repeated live aggregation timed out and was corrected before deployment. The journal-backed investigation read measured0.220s for38 cases. Active admission continues to validate current proof. No SQLSTATE57014 fix is claimed from synthetic timing alone; live polls must be observed after release.

QA baselines: Worker2312f27, Web b7dd9dd. Branches remain isolated because the deployed Web and Worker trees diverge. Migrations `20261229224048_qa_universal_actionable_review`, `20261229224430_qa_actionable_investigation_receipts` and `20261229225314_qa_actionable_complete_receipt_reassessment` save seven shared functions and three queue views with parallel-change guards. The receipt view resolves existing commercialRunId provenance even when job.run_id is null. Rollback restores the seven definitions/three operational views and retains readiness/events/investigation trace/decisions/catalog/financial history. The complete seven-function rollback was rehearsed in QA with rollback. Redeploy prior Web/Worker before SQL rollback. No TRUNCATE/reset or protected Legacy change.

Real collection exposed a lifecycle defect: proof refresh ran after the agent run finished but before its job was COMPLETED. The source-integrity validator correctly rejected that pending receipt, and the previous input digest omitted job completion, so the failed assessment could remain cached. The Worker now completes collection first, then reassesses the bounded original finding batch. Job completion participates in the evidence digest; a queued/running collection is deferred rather than assessed as invalid. A proof-processing failure retains the completed collection receipt and retries in the existing idle Worker loop at most once per60s, without provider calls or another job. Snapshot/receipt integrity requirements are unchanged. Four lifecycle tests passed; the SQL lifecycle regression passed with rollback while holding the existing claim/budget locks. Its first unlocked rehearsal encountered55P03 contention; no guard was disabled.

All five brands completed real existing-Worker SOURCE_MONITOR collection automatically after migration: BAIC, GWM, JEEP and KIA returned PRICE_CANDIDATE; VOLKSWAGEN returned NO_EVIDENCE_AFTER_SUPPORTED_STRATEGIES. Every receipt reports0 provider calls/USD0. These outcomes are candidates or source gaps, not publication permission. The initial Web build failed because its existing resolved-MMV test mock lacked the new adapter; the mock was updated and a new incomplete-review regression added. No build guard was removed.

## Real QA operating result

Released Web `f249ad807acac8c45d42e0defb4a16674fb5dac9`, deployment `cac36224-ca2f-41cb-87c0-9d805e901775` SUCCESS; QA health endpoint returned HTTP200/statusok. Released Worker `6df2dec86e3d913b5c7b0de2a77f38b210f64b54`, deployment `1fdeda15-0e4d-489e-8cd7-2b6ede22942f` SUCCESS, booted23:10:54Z. The automatic zero-provider retry recovered H6 at23:11:05Z: same finding/fingerprint/product1165, MY2027/R$225000, official conditions01–31/12/2026, verified/validNowtrue, ACCEPT/REJECT available. It also recovered PHEV19 independently. No human decision or publication was persisted by this release.

Wey07 remains INVALID_COMMERCIAL_EVIDENCE/NO_VERIFIED_PRICE_SEGMENT on the original finding1213, amount429000, MYnull. Its latest completed GWM collection receipt is linked to the investigation. It is absent from active human decisions, remains inspectable, and resumes on new verified source/identity evidence or the eligible existing source refresh. No MY/trim/period was inferred. Ora5's existing ACCEPT and published MY2027/R$169990 receipt remain; changed current proof does not reopen that decision.

| Enabled brand | Actionable findings | Actionable FIPE | Tracked investigations | Impossible active reviews | Actual source collection outcome |
| --- | ---: | ---: | ---: | ---: | --- |
| BAIC | 0 | 0 | 0 | 0 | PRICE_CANDIDATE;14 captures/15 observations |
| GWM | 3 | 0 | 20 | 0 | PRICE_CANDIDATE;10 captures/5 observations |
| JEEP | 0 | 0 | 16 | 0 | PRICE_CANDIDATE;8 captures/124 observations |
| KIA | 0 | 0 | 4 | 0 | PRICE_CANDIDATE;14 captures/33 observations |
| VOLKSWAGEN | 0 | 1 | 0 | 0 | NO_EVIDENCE_AFTER_SUPPORTED_STRATEGIES;6 captures/2 partial observations |

The observations/candidates above are not confirmed MSRP or publication permission. Each brand has a real COMPLETED existing-Worker job/run with0 provider calls/USD0. No job was manually inserted. The source planner scheduled these collections naturally after the new recovery contract; final Worker boot/idle proof processing is separately recorded.

Post-deploy SQL universal and original MY/publication regressions passed with rollback, including operator confirmation, source contradictions/tamper, rejection, duplicate/stale publication prevention and five brands × five agents. Operational audits materialize active IDs before detailed validation. The first unbounded audit timed out on historical Spec rows; a fixture rehearsal also encountered a replan-trigger deadlock against the live Planner. Tests now use the existing claim lock ordering and materialized active IDs; no production guard was disabled and every fixture mutation was rolled back. Lifecycle/integrity SQL tests and the seven-function/three-view rollback passed with rollback.

The23:16Z preservation comparison matches the22:29Z baseline for policy696, products, MMVs, canonical MY, FIPE mappings, specs, published prices and archive. UNKNOWN remains16. Historical reservation, send, review and identity-decision hashes up to22:29:16.847599Z match exactly. Since that cutoff:0 ALLOWED paid sends,0 reservations,USD0 actual spend. Seven deployment preflight checks returned AUTHORIZATION_REQUIRED with no provider attempt; these are startup guard probes, not scheduled product jobs awaiting operator approval. Logs23:10:54–23:16:30Z contain0 claim/execution failures. Final critical Supabase security/performance/health checks completed with no issues.

Machine-readable evidence: `universal-actionable-review-qa-receipt.json`. **PENDENTE:** authenticated visual inspection (the computer-use helper could not start) and observation of the next complete natural scheduled window. These are not claimed as executed. Production and Legacy remain untouched.

### Subsequent authenticated decisions

After the preservation checkpoint and rollback tests, the live review flow recorded ACCEPT for H6 product1165 at23:22:46Z (price2820, MY2027/R$225000), and H6 PHEV19 product1166 at23:23:03Z (price2821, MY2027/R$250000). At23:23:30Z it recorded FIPE candidatec0179d3e ACCEPT, mapping005557-3 confirmed as SECONDARY for Tera. These are separate committed review transactions, not the rolled-back test decisions; they were retained. They legitimately change the current published-price/FIPE aggregates, so the unchanged baseline comparison above is explicitly the earlier23:16Z checkpoint.

At23:26Z the active queue contained one finding and no FIPE candidate; H6 was DECIDED, and46 incomplete investigations remained tracked. The FIPE decision produced the existing CANONICAL_APPLIED and DEPENDENCY_READY events for automatic MY replanning. Evidence: `universal-review-subsequent-decisions.json`. No subsequent decision was reverted or substituted.

The first new Worker boot exposed the eight-second API limit in the proof-input batch. Migration `20261229230024_qa_actionable_bounded_proof_inputs` limits each request to one finding, retaining fair rotation. Startup verifies financial policy first, then treats a proof-processing interruption as retryable rather than preventing the existing Worker from starting. Idle proof retries remain zero-provider and do not create jobs.

Migration `20261229230547_qa_actionable_stored_integrity_digests` stores generated checksums of snapshot JSON and original compressed artifacts, plus generated commercial revision/run references. PostgreSQL recalculates them atomically whenever source data changes; callers cannot assign a forged generated value. Live admission binds the same evidence through those checksums without repeatedly decoding every artifact and serializing the full source bank. No snapshot, receipt, financial or publication validation is waived. The tamper/override SQL regression passed with rollback. The live active-view read fell from5.739s to0.337s; generated metadata is retained and ignored by prior functions on rollback.
