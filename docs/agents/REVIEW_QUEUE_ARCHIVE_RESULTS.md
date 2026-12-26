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

PENDING: fill with final batch timestamp/ID, measured counts, deployments and
validation results after the authorized QA operation. No batch has been applied
at the point this implementation receipt was written.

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
