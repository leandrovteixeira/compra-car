# QA review queue: operational lifecycle apart from human decisions

Date: 25 December 2026 (America/Sao_Paulo). Scope: QA only.

The operator queue represents active work, while findings, human decisions,
canonical receipts and provenance remain durable evidence. Changing ACCEPT or
REJECT to an archive status would lose that distinction. Deleting findings or
resetting checkpoints would also destroy deduplication and audit history.

We therefore add a separate batch ledger with typed foreign keys to findings,
review cases and pending FIPE candidates. Each entry records its original row
checksum, evidence and proposal fingerprints, canonical context, original
decision, batch, policy revision and archive timestamp. Non-operator records are
explicitly excluded with a reason. Original rows are not rewritten.

The batch covers the source records underlying the Reviews projection, including
historical decisions that the operator can filter in that screen. It is not a
count of consolidated UX rows. Informational findings and already closed FIPE
candidates remain outside the operational archive.

The active projection and operational conflict readers exclude archived and
suppressed evaluations. Canonical readers still see accepted evidence and applied
receipts. Database guards reject new decisions and mutations on archived items;
the history UI provides evidence and decisions without action controls. The
original human decision vocabulary is unchanged.

A new completed evaluation records its actual canonical context at insertion.
Unchanged source evidence and proposal cannot repopulate the queue. New evidence,
an observed canonical-context change with justification, or a genuinely different
proposal from a documented completed job can admit a new unresolved review.
Applied mappings, existing canonical MYs and retroactive/superseded conditions
remain resolved. Existing within-cycle business-key deduplication remains intact.
The archive does not change planner fingerprints, replay jobs or reset windows.

Archiving takes the same transaction advisory lock as Worker claiming and obtains
NOWAIT share locks on review inputs. It asserts equality of before/after snapshots
of canonical, review, source, dependency, job, run, policy and financial records.
Failure rolls back the entire batch. The operation may briefly delay a poll; it
does not stop or reconfigure the Worker. No inference or job is requested.

Only service-role readers can access ledger projections. Functions are revoked
from public/anonymous/authenticated roles. Existing application authorization
remains required. No secrets are recorded in receipts.

Reversal changes only the latest batch's operational state to REVERSED, with a
mandatory reason and timestamp. It restores the old projection without changing
human decisions or canonical application. The ledger is retained. Reversal is
not performed automatically and does not restore old Flight Control policies.

The Web and Worker have different existing deployment branches. This change
preserves those release lines, applies the same QA migrations, and deploys each
service from its own tree. Production and Legacy are outside this delivery.
