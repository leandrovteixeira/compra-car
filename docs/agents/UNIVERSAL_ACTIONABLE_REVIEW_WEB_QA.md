# Universal actionable review — Web QA

Based on deployed Web b7dd9dd, preserving manual FIPE lookup, commercial MMV autocomplete, Flight Control696 and archive UI. The operational queue uses the shared backend readiness contract and rechecks it after projection. A reject-only incomplete observation is not active human work. Price approval is shown only when eligible; the existing inline applicability choice and rejection remain available when supported.

The existing review page adds read-only, paginated **Em investigação** with business wording and links to the same finding, plus **Decisões registradas**, independent of current proof validity. Finding details show investigation status without asking the operator to supply technical codes. No discovery or decision is archived/deleted to clean the queue.

Worker/SQL contract, gate matrix, migration, rollback, financial safeguards and operational results: branch `fix/qa-actionable-review-worker`, `docs/agents/UNIVERSAL_ACTIONABLE_REVIEW_QA.md`. Shared contract source/test are identical across the two branches. QA only; Production/Legacy untouched.

Focused tests passed. All root checks ran: typecheck9/9/build passed; lint55 existing warnings, global core tests1140 passed/8 existing failures and formatting backlog remain. Changed files pass focused ESLint/Prettier. Deployment and browser observations: PENDENTE until appended after release.
