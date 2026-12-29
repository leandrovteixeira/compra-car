# QA hotfix — Price MY applicability

The Haval H6 HEV2 candidate225000 was attached to product1165/MY2027 but its commercial finding had `modelYear=null`. The model page omitted MY; the old review required MY even to reject. The canonical MMV model differed only in casing and the auxiliary canonical MY relation was absent. An active product is never sufficient proof of price applicability.

## Implementation

Price proof and MY applicability are separate. The existing Worker validates original gzip/raw/text hashes and receipt provenance, scans the latest captured official commercial HTML/JSON/PDF documents across the brand, and reuses bounded PDF extraction. Confirmed commercial aliases and canonical MMV identity resolve nomenclature without brand/product exceptions. Scope boundaries separate different trim/MY campaigns. Source applicability never comes from filenames, dates, an active product, a neighboring trim or a provisional target.

For1165, the official conditions contain **HAVAL H6 HEV2 26/27, R$225000,01–31/12/2026**. The same document separately advertises26/26 at224000; those terms are not borrowed. The existing finding `5430b750-8333-45ca-bec9-daf24072a45f` and fingerprint remain. Only its price applicability/proposal evidence is enriched; MMV, products and canonical MY associations are not created by the price recovery.

When no official MY proof resolves the scope, the existing price drawer offers MY selection, an official excerpt and explicit operator attestation. It records an authenticated, versioned applicability decision, then uses the same approval/publication function on the same finding. Confirmation itself never publishes. Explicit contradictions cannot be overridden by this confirmation. A candidate with multiple canonical MYs may remain unassigned until proof or the operator selects the existing product. The provisional investigation target is not proof.

Rejection retires a candidate without requiring it to be publication eligible. Authentication, pricing-admin authorization, active-review/fingerprint/latest-decision checks remain. All source, amount, currency, validity, commercial conditions, MY, canonical scope and duplicate-price guards remain mandatory for acceptance. A current applicability assessment is authoritative, including conflict/stale states; the legacy proof cannot bypass it.

Migrations `20261229212820_qa_price_my_applicability` and `20261229212918_qa_price_my_contract_precedence` add private RLS-protected state/events and guarded shared-function replacements. The original three functions are saved for rollback. The Worker has no new job, dispatch route, paid calls or provider; startup and existing commercial completion perform the backfill. Assessment inputs have an immutable digest and optimistic revision. New snapshots/canonical changes invalidate the proof. Up to8 findings and32 source URLs are assessed per batch; incomplete coverage is explicit and fails closed, with rejection still available. Unsupported/corrupt artifacts do not become fabricated findings.

## Validation

- Core16 tests: page without MY, supplementary official conditions, canonical aliases, multiple MYs, different manufacturers, contradictory amounts, sibling trim/year isolation, FIPE/deposit, incomplete coverage.
- Adapter7 tests including original integrity tests: gzip/raw/text tamper, PDF reuse, versioned receipt, initially unassigned multi-MY candidate.
- Existing collector7 tests passed after PDF helper reuse.
- Web/core36 focused tests: inline controls, explicit attestation, existing authenticated action, no publication during confirmation, valid proof and expired/incorrect MY, normal price projection.
- Real23-document offline replay produced VERIFIED/MY2027 for1165 in about4s, with official conditions and period preserved.
- `supabase/tests/price_my_applicability.sql` passed against real QA artifacts in a rolled-back transaction: same finding, unassigned candidate binding, approval/publication to correct MY, rejection without MY, operator confirmation then normal publication, stale duplicate decision, contradictory-source refusal and snapshot tamper. No tested approval/rejection/publication persisted. Sequence gaps from rolled-back inserts are expected and were not reset.
- Both branches: `pnpm typecheck`9/9 and `pnpm build` passed. Full Worker tests1683 passed/13 existing failures; Web1128 passed/9 existing failures. Worker lint stopped at7 existing core errors; Web lint55 existing warnings. Full formatting checks failed on existing/style backlog (410/221 at the initial check); changed files were subsequently formatted and focused checks pass. Local Node24 differs from configured Node22; Railway guards rerun the relevant suites/typechecks.

## Deployment and operating receipt

QA only: Supabase `shfsjyjxmgwnlexmdkcs`, Railway project `ebeddc5e-bb68-4fce-96b3-a43bb9e4d387`. Worker base0ed6292; Web basec9336d8. The configured Web source6534f7b is stale metadata; actual deploymentc2b5df20 runs c9336d8. Separate branches preserve the deployed Web/manual lookup/MMV autocomplete and the current Worker/financial runtime. No merge of the divergent application trees.

Worker/Web new deployment IDs, real recovery receipt and preservation comparison: **PENDENTE until release observation is appended**. No automatic price publication is authorized by this hotfix.

## Rollback

Drain in-flight work. Restore the saved Worker/Web build/start commands and redeploy Worker0ed6292 and Webc9336d8 first, then apply `supabase/rollback/qa_price_my_applicability.sql`. The rollback restores only the three saved shared definitions after checking for parallel changes, disables the new authenticated confirmation RPC and retains state/events/evidence and any real human decisions. It does not undo published prices or canonical data. A rollback fails closed on applicability that the older contract cannot read; it does not silently make that evidence eligible. Production and Legacy remain untouched.
