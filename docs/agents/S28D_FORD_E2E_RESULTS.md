# Sprint 28D — Ford E2E QA results

Completed 13 December 2026, 21:55 (America/Sao_Paulo). Batch approval `3cb2c3ff-ebe7-4274-b540-8931d0e0c26b` closed automatically at 21:55:02. All ten new jobs completed; no failures or paid inference. Full sanitized job IDs, hashes, HTTP receipts and application counts are in [the operational receipt](S28D_FORD_E2E_RECEIPT.json).

| Stage | This continuation | Result |
| --- | --- | --- |
| Brand | Reused | Existing Ford pages, snapshots and classified handoff; no repeated Brand job |
| MMV | Reused | Existing canonical identities; no repeated MMV job |
| FIPE | Reconciled | Existing MY2027 and confirmed mapping reused; no new FIPE job |
| MY | Applied | Nine completed jobs reused to create nine private canonical products/MYs; no new MY job or human ACCEPT |
| Spec | Executed | Nine shared-queue jobs, 127 exact dictionary values applied, zero pending extraction ambiguities |
| Price | Executed | One shared-queue job; Ranger XLS MY2027, R$309,600.00, pending human price review |

## Canonical catalog

| Product | Model/version | MY | Specs before → after |
| --- | --- | --- | --- |
| 1283 | Transit Chassi 350E MT | 2026 | 0 → 17 |
| 1284 | Transit Chassi 470E MT | 2026 | 0 → 17 |
| 1282 | Transit Minibus 410L 14+1 MT | 2026 | 0 → 16 |
| 1286 | Transit Minibus 410L 14+1 AT | 2026 | 0 → 16 |
| 1281 | Transit Minibus 460E 17+1 MT | 2026 | 0 → 16 |
| 1279 | Transit Minibus 460E 17+1 AT | 2026 | 0 → 16 |
| 1285 | Transit City Furgão L1H1 | 2027 | 0 → 10 |
| 1280 | Transit City Furgão L2H2 | 2027 | 0 → 10 |
| 1287 | Transit City Chassi L2H1 | 2027 | 0 → 9 |

Nine verified scope links reuse three official PDFs. Checks use actual bytes/hash, dedicated official page with explicit MY, exact version/body/transmission and printed table column. No applicability is inferred only from a filename. City Chassi does not inherit Van autonomy. Minibus Vidrada columns are not assigned to the other versions. Torque with inconsistent canonical display/storage units and mirror-inclusive widths are excluded.

Ford canonical-linked product Specs increased 2 → 129; nine additional products have technical coverage. Global products 363 → 372; canonical MY links 8 → 17. No global Spec was created (321 total). Coverage records contain confirmed counts and `PARTIAL_OFFICIAL_VERSION_FEATURES`: this is a verified technical subset, not a claim that every equipment item in each brochure has been extracted.

Price job `818274ef-5f92-4759-b393-02053885fa78`, run `b2caa47f-7e90-4aac-b8c2-7e95976e959a`, finding `0e4c2bb5-fbf8-49a1-8a17-613eab89a451`, product1236: official Ranger XLS3.0V6 page yielded R$309,600.00. Price remains `needs_review`; no public price was applied.

## Original findings and remaining dependencies

Nine of nine MY findings applied automatically with literal official evidence and audit, without any new human review. Of the five FIPE findings, MY2027 reused the existing canonical year; MY2024/2025/2026 remain for historical canonical review, and E-Transit L3H3 versus generic FIPE Longo Teto Alto remains ambiguous. Two older mapping mirrors were reconciled against their existing ACCEPT/REJECT, without changing those decisions.

The original three MMV ambiguities remain: generic Transit Furgão, generic Minibus and Ranger XLS2.0. They do not block the nine exact Transit scopes or Ranger XLS3.0. Ranger Chassi MT/AT and Raptor were not assigned unsupported MY2027. The three previously completed MY jobs retain their fingerprints and were not repeated. Pending CONNECTOR_DRIFT did not activate the proposed expanded connector.

127 new immutable Spec findings carry automatic application cases; one new NEW_PRICE remains pending. Findings 1384 → 1512; human review count stays36. No approval was fabricated. No Transit Price job was admitted without an unambiguous commercial amount. Ranger Spec remains blocked by insufficient applicable technical evidence; E-Transit requires identity/FIPE resolution first.

## Corrections and validation

- Existing MY canonical transaction accepts verified automatic evidence under the PO authorization; preserves rejection, stale-fingerprint checks and idempotent receipts.
- Removed a Jeep-only restriction from the shared Spec materializer.
- FIPE historical MY review blocks its own MY, rather than every product of the MMV.
- A rejected obsolete FIPE alternative no longer blocks a different confirmed canonical mapping. The rejection remains intact; migration20261214004950 and actual QA regression assertion passed.
- Frozen source-first Price reads only its exact official URL.
- Spec persists transport before parsing and preserves received bundles before canonical persistence. Committed-run and saved-bundle recovery avoid refetching received results.
- Existing Revisões reads automatic MY/FIPE/Spec cases while findings remain immutable. Real QA read probes passed nine source links/nine MY cases, Flight Control filters and zero replan incidents. Browser visual validation was not performed.

Focused tests: core26, adapter3, Worker7 and Web adapter3 passed; existing remote Worker/Web regression gates passed. Isolated PostgreSQL and actual QA service_role rollback tests passed source classification, dispatch, canonical application, human rejection, idempotence and unchanged financial records. Root typecheck and build passed on both bases. Root lint/test/format were executed but retain unrelated baseline debt: Worker core12 failures/1603 passes, Web core9 failures/1113 passes; formatting440/248 files. Full suites are not green. Local Node24 differs from supported Node22; remote QA gates ran on Node22. No claim of full repository regression success.

## Finance and closure

New estimated/attributable provider cost US$0, provider calls0, new reservations0. Existing usage events100 and reservations63 unchanged; full reservation hash remains `5ab2ac3e6b8337ebaac61dbe006121b5`. Three Price UNKNOWN reserves total US$0.009131 remain untouched; no EX/SX resend or settlement. Other historical ledger records were also unchanged. No new free balance is inferred by clearing uncertainty.

Final policy revision258: DISABLED, paused, Ford OFF, all eight global switch baseline values restored, Global AI Gate OFF, zero queued/running jobs. Caps unchanged: US$10/month, US$1/day, US$0.50/agent/day, one global slot/one per brand. Batch CLOSED automatically. Production and Legacy untouched; no new queue, page, agent or financial control.

Worker deployment `59ecda88-5601-4da6-b0ec-e0ca361f905d`, code `cb94f8d96fc5c37082d6136925aef6bdd7a86d70`. Web deployment `c5834683-31d5-4f16-a250-86b8a13753c8`, code `3a283ebafb643acf4271b1d3ed022ef801d87143`. Both SUCCESS in the isolated Compra Car QA project. SQL correction is separately versioned at `79b3df7c`. Supabase critical security/performance/health checks all completed with no critical issues.
