# Sprint 28 — operator-assisted FIPE lookup (QA)

The product editor includes Código FIPE / Investigar FIPE and an optional short
official-consultation reference. An authenticated admin action calls the Supabase
adapter, which requests Planner work; it never writes a mapping. Status polls
read the durable job/run receipt. Corrections and commercial ambiguity link to
the existing Reviews queue. A not-found message is scoped to the discovery
source. Provider/database errors are sanitized.

Parallelum is secondary discovery evidence. An operator reference can contain
code, description, MY and reference period, but carries operator attribution and
`verifiedByWorker=false`. It does not become a fabricated official lookup or an
automatic confirmation. Current policy is SUPERVISED; Ora 05 does not prove BEV58
versus BEV45 exclusivity. Existing valid review/apply handles confirmation and
MY/Spec/Price replanning; the FIPE amount never becomes MSRP.

QA worker implementation and operational audit live on
`fix/s28-fipe-discovery-recovery`, docs/agents/S28_FIPE_DISCOVERY_RECOVERY.md.
Web is based on `53c72a4d`, preserving the separately deployed worker base.
Nine action tests and the nine-task full typecheck passed; root build passed.
Root lint has 55 pre-existing web warnings (max-warnings=0); format check reports
221 divergent files; root test stops at core with 1,121 passed / nine failed.
Changed-file lint/format pass. Local Node 24.18 differs from requested Node 22.
Browser validation is PENDENTE: the browser host returned unavailable.

Two attempts to install dependencies hit Windows EBUSY on cached files. Tests and
build used the already installed external dependencies from the prior web
worktree after verifying identical lockfile hashes. Workspace package links point
to this worktree, so the new adapter/actions were exercised. No dependency or
lockfile was added or changed.

Rollback: redeploy QA web commit
`6534f7b6ca014acabf41b7a2761e023cb503bdfd`; preserve all backend job/evidence
receipts. No Production/Legacy/Flight policy modification belongs to this diff.
Final QA deployment: `84bbcf0d-ced9-4c9e-a1ba-fab4f6fda5bb`, commit
`e8e65098717ebae04d00876072cbf9b6e3a97672`, SUCCESS. `/api/health` returned 200;
anonymous editor access returned 307 to login. Startup preflight still verifies
the exact deployed SHA and reports revision 696 / SUPERVISED. An initial attempt
was refused because its startup command expected the old SHA. The command's SHA
argument was synchronized to this release, retaining the verifier. For rollback,
restore that argument to `6534f7b6ca014acabf41b7a2761e023cb503bdfd` before
redeploying the rollback commit. No Flight policy or credential was changed.
