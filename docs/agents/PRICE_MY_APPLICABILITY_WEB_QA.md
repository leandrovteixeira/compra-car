# QA — Price MY applicability in the existing review drawer

Based on the actual deployed Web c9336d8. The hotfix adds inline MY selection, official evidence excerpt and explicit attestation only when the backend returns an eligible applicability context. Confirmation is authenticated, QA-only, optimistic/versioned and never publishes. The existing approval/rejection actions remain; rejection can close a candidate lacking MY, while publication requires verified applicability and every existing price/source/period guard. Canonical casing is normalized; an active product alone never proves MY applicability. A price-specific verified MY proof may establish price applicability without writing the canonical MY catalog.

Worker/SQL implementation, regression and operating receipts are on branch `fix/qa-price-my-applicability`, `docs/agents/PRICE_MY_APPLICABILITY_QA.md`. Web branch `fix/qa-price-my-web` preserves all current Flight Control, archive, MMV autocomplete and manual FIPE lookup work. Production/Legacy are outside this release.

Validation: focused Web/action/projection32 and core4 tests passed; typecheck9/9/build passed. Global test/lint/format backlog remains documented in the Worker report.

Released Web b7dd9dd: QA deployment `29753d25-097f-4119-a1fc-33785cd2dff6` SUCCESS. Existing startup guard checks the exact deployed SHA. Worker2312f27 deployment `ad98edf4-4267-4a2c-9fd1-6f1cd8908d0e` SUCCESS recovered the existing H6 product1165 finding to MY2027/R$225000 with official01–31/12/2026 conditions; common contract `verified=true`, `validNow=true`. No approval/publication persisted. Operational publication/rejection/operator-confirmation SQL tests passed with rollback after the real recovery. Financial receipt:0 paid calls,0 new reservations,USD0; policy696/catalog/archive/history hashes unchanged. Full receipt is on the Worker branch at `docs/agents/price-my-qa-receipt.json`.

PENDENTE: visual validation of the authenticated drawer; the computer-use helper was unavailable. No browser decision was executed or claimed. Component/action/projection checks and the deployed Web build passed. Production/Legacy untouched.
