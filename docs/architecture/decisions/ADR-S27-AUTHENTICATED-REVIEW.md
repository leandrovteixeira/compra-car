# ADR — Sprint 27 authenticated persistent review

Status: implemented as gated code and review-only SQL drafts; no QA installation.

The server's service key authenticates the application to the API gateway. It does not authenticate a human. Passing a profile UUID to a service-role RPC cannot establish that identity.

The Next server first authorizes its session through the existing Auth/profile boundary. The adapter reloads the session token and verifies that exact token with Auth, matching its user ID to the authorized profile. A short-lived client retains the original user bearer and the server-only API key. It does not mint JWTs, copy claims, store a session, or replace the bearer with a service token.

PostgREST verifies the bearer and selects the authenticated database role. New narrow entry RPCs derive the actor from auth.uid(), require an existing matching auth.sessions row, and lock/check the live active admin profile. They accept no actor argument. SECURITY DEFINER is limited to these transactional entry points and their private helpers because authenticated users have no direct write access to the queue/catalog. Existing effect functions keep service-only grants; authenticated callers cannot invoke them directly.

There are two independent default-OFF gates: CANONICAL_SPEC_REVIEW_ENABLED in the application and s27_review_private.execution_gate in the database. The latter also protects callers bypassing the web UI. The actual QA app_role enum supports admin/seller/public; this change does not invent a master enum value or broaden that contract.

The trusted worker loads a fixed manifest from a configured server directory, resolves paths inside that directory, verifies raw capture and identity-snapshot SHA-256 hashes, and rebuilds all five findings. Raw source ingestion is service-only, transactional, and sealed. Updates, deletes and appended evidence/findings on a sealed source are rejected. No browser action accepts a raw bundle, source path, verified flag, actor or claimed identity definition.

Queue materialization receives only a sealed source run ID and expected case versions. It reloads the original records, checks their seal, age and current brand state, and serializes all snapshots by BR/Jeep/Compass/MVS/MY. The existing unique scope_key identifies the case. New evidence revisions reuse that case; stale snapshots, conflicting identities and unmatched legacy cases fail closed. A single reviewed identity is projected into the existing s26 individual-approval function, followed by verification of the actual canonical MMV receipt. A decision event and case revision commit in the same transaction.

FIPE handoff is an immutable UUID-only intent in the decision receipt. It does not enqueue a job. The existing scheduler permits one active agent job per brand, so a future approved dispatcher must process these intents serially. The integration test invokes the real dispatcher per UUID inside rollback-only transactions.

Specs keep LINK/LEARN/BOTH/REJECT. Materialization/commit use the same authenticated boundary and rehash original Spec sources. Global learning remains independent of vehicle linkage. A database trigger blocks all writers from linking Compass MY2027 unless its unique active product, canonical MMV, confirmed MY and FIPE mapping are resolved. Shared alias normalization, collision serialization and transactional BOTH rollback remain in effect.

Full-schema validation uses a SELECT-only catalog export, with no QA application/auth data. It restores all non-extension objects across the exported schemas, the exact extension versions, ownership, role memberships, safe role settings, table/column/default grants, constraints, row and event triggers, RLS and policies. The clone compares normalized metadata before installing drafts as the non-superuser postgres role. Auth migration version identifiers are metadata used to prevent local GoTrue from changing the restored schema.

JWT/RLS tests use an actual local GoTrue session and PostgREST signature verification. HTTP travels within an internal Docker network through docker exec/curl, without host ports or egress. No operational identity is established through set_config. The older small compatibility smoke remains a separate transaction fixture and is not evidence of authentication.
