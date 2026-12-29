# QA — Price MY applicability in the existing review drawer

Based on the actual deployed Web c9336d8. The hotfix adds inline MY selection, official evidence excerpt and explicit attestation only when the backend returns an eligible applicability context. Confirmation is authenticated, QA-only, optimistic/versioned and never publishes. The existing approval/rejection actions remain; rejection can close a candidate lacking MY, while publication requires verified applicability and every existing price/source/period guard. Canonical casing is normalized; an active product alone never proves MY applicability. A price-specific verified MY proof may establish price applicability without writing the canonical MY catalog.

Worker/SQL implementation, regression and operating receipts are on branch `fix/qa-price-my-applicability`, `docs/agents/PRICE_MY_APPLICABILITY_QA.md`. Web branch `fix/qa-price-my-web` preserves all current Flight Control, archive, MMV autocomplete and manual FIPE lookup work. Production/Legacy are outside this release.

Validation: focused Web/action/projection32 and core4 tests passed; typecheck9/9/build passed. Global test/lint/format backlog remains documented in the Worker report. QA deployment and final operating receipt will be appended after release.
