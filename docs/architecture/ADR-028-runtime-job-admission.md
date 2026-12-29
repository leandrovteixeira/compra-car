# ADR-028 — QA normal runtime admission and compatibility isolation

Status: accepted for QA, Sprint28.

Historical batch permits and multibrand Flight policy represented different authorization models. Removing permit predicates globally would silently broaden old approvals; keeping them globally blocks unrelated scheduled work and can allow a batch-close routine to disable Flight Control.

Normal work therefore uses a shared admission contract and transient policy projection that omits only pilot metadata. Explicit compatibility jobs retain the frozen permit and original financial/auth guards. A Worker validates claim and immutable request scope before execution. Database-inline jobs are not dispatched to Worker fallback. New zero-provider Spec investigations use verified source transport and review-only generic extraction in the existing Worker; manufacturer pilot parsers remain scoped compatibility.

Execution inputs, including unknown future flags, freeze at RUNNING; authorized queued construction remains compatible and admission revalidates at claim. Receipts use an explicit allowlist. Source identity follows the linked active canonical MMV and applicable MY, rather than requiring literal equality with historical product aliases. HTTP304 observations preserve the last verified HTTP200 content and do not change its evidence revision. The bounded claim helper acquires the same advisory lock as the public controller, even when called directly.

Paid investigation continues through the existing Flight request/preflight/reserve/send/reconcile path. No new provider, Worker, dispatch route or manual paid enqueue is introduced. Identity, MY, financial, UNKNOWN, concurrency, review and publication guards remain. Work is checkpointed with bounded target selection; source evidence and request hashes determine dedupe/retry.

Consequences: more explicit per-job/target state and two executor lanes; retained historical functions and tables for rollback; no deletion based only on a static call graph. QA-only deployment requires a compatible Worker heartbeat and regression with rollback. Production promotion requires separate authorization and operational evidence.
