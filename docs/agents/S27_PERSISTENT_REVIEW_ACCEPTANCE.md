# Sprint 27 — Persistent queue and authenticated execution

Date: 2026-12-05. Starting checkpoint: 9289c319. PR #33 remains draft.

## Acceptance

Persistent MMV import, individual transactional review and authenticated Spec entry points are implemented as default-OFF server code and review-only SQL. They were exercised in a disposable reconstruction of the real QA schema, with real local GoTrue sessions and PostgREST JWT verification. Nothing was installed or executed for mutation in QA/Production.

### Contract audit

| Contract | Finding and implementation |
| --- | --- |
| agent_findings / agent_evidence | Originals were previously dry-run bundles. Trusted server ingestion now persists all five originals and 15 evidence records in one transaction, verifies their MVS/MY/powertrain/fingerprint, and seals the run. Sealed records reject mutation, deletion or appended evidence/findings. |
| agent_review_cases | Existing scope_key uniqueness and positive revision are reused. Cases are keyed by market/brand/model/MVS/MY across runs. New snapshots advance the same cases; old/conflicting evidence and optimistic-version mismatches abort the entire import. Locks are acquired in MVS order. Unknown older Compass cases require explicit reconciliation. |
| agent_decision_events | Existing immutable journal, unique idempotency key and case/revision constraints are reused. Actor, source fingerprint, decision selection, canonical receipt and UUID-only FIPE intent commit with the case revision. Replays with changed selection/actor/version fail. |
| Administrative inbox/actions | The inbox previously projected virtual cases from findings. Durable Compass cases now replace their virtual rows and expose real IDs/revisions. The individual form posts only case/version/fingerprint/decision/reason. Source ingestion is not a browser action. |
| Auth / RPC | An unbound service key plus p_actor could not establish human identity. The server verifies the session token with Auth, preserves the original bearer and keeps the API key server-side. Narrow authenticated RPCs derive auth.uid(), check the live session and active profile, then invoke service-only effect functions. No actor parameter, copied claims, custom service JWT or operational set_config. |
| Existing canonical MMV path | ACCEPT creates one reviewed projection and calls the existing s26 individual-decision/apply functions. It checks the actual canonical UUID and identity receipt, then appends the common decision event. It never bulk-stages the five candidates automatically. |
| FIPE | Real QA enforces one active job per agent/market/brand, not merely one per MMV. The durable handoff is an intent, not a job. The test calls the existing targeted dispatcher serially per verified UUID, repeats each dispatch, asserts one matching job and rolls back. |
| Specs | LINK/LEARN/BOTH/REJECT and global alias learning are retained. Spec materialization/commit bind to the authenticated session and rehash their original sources. A trigger also blocks legacy/direct product_specs writers for unresolved Compass MY2027 targets. No scale-alias or CREATE activation. |

The actual QA app_role enum has admin/seller/public; it has no master value. This delivery does not widen that enum. Authorization reads the live profile, not user_metadata/app_metadata role claims.

### Trusted import

The worker reads the fixed compass-my2027-source.json manifest from a server-configured directory. It resolves paths within that directory, verifies raw capture and identity-snapshot SHA-256 values, reloads both originals, and rebuilds the five findings through the existing Compass validator. A browser cannot provide a path, bundle, verified flag or actor.

The service-only ingest RPC seals the original persisted run. The authenticated materializer receives only its ID plus expected versions/fingerprints for the five queue scopes. It reloads originals, verifies the seal and source age, checks current Jeep brand activation, and deduplicates transactionally. Seven days is a conservative freshness gate, not a claim of OEM validity. A changed original fingerprint, future timestamp, drivetrain/propulsion conflict or newer sealed source blocks promotion.

Source files are not copied into this repository. For a future pilot, the configured directory must be a protected snapshot location with reviewed provenance and restricted write access. Equipment/package coverage remains PARTIAL. These five identities do not establish official FIPE codes or canonical MY/products.

Capture/document/catalog inputs in the integration tests are synthetic fixtures. This session did not reload the owner's real 284-equipment capture or import it anywhere. The real input to the clone was schema metadata only. Provisioning and reviewing the original capture/identity manifest remains a pilot prerequisite.

## Full-schema validation

Only catalog SELECTs and Auth migration-version metadata were read from Compra Car Staging. No application rows, users, sessions, passwords, JWT secrets or QA data were cloned.

The local snapshot reconstructs all non-extension objects across 13 schemas; native extension objects are recreated by the same extension versions on Supabase PostgreSQL 17.6.1.147. Coverage:

| Object | Count |
| --- | ---: |
| Relations, including tables/views/sequences | 203 |
| Columns | 2,212 |
| Constraints | 993 |
| Standalone indexes | 233 |
| Functions | 224 |
| Row triggers / event triggers | 84 / 6 |
| RLS policies | 10 |
| Sequences / enum types | 33 / 28 |
| Default ACL groups / role memberships | 27 / 25 |

The harness restores ownership, table and column grants, default ACLs, safe role settings, RLS/force-RLS, policies, trigger enablement and memberships. It compares normalized catalogs before installing drafts. Database ownership is restored to postgres; review drafts are installed as the non-superuser postgres role. The bootstrap administrative role is separate. No authentication test is performed as a superuser or by setting request claims through SQL.

Snapshot SHA-256: 7b0354eb50a491d2dc4ff6edb3299f83ab05846ea4f005622e914e2bffcb08fe. Catalog parity report: empty differences. Snapshot and local logs stay ignored under .local-reports/s27; only the exporter, harness and this report are versioned.

GoTrue 2.194.0 and PostgREST 14.14 run alongside the clone on an internal Docker network. Auth migration identifiers prevent GoTrue from modifying the restored schema. All users/sessions are newly created test fixtures. A random local signing secret is never logged or committed. HTTP runs through docker exec/curl; no host ports or egress are enabled. Containers and their network are removed after the run.

### Passed integration scenarios

- Trusted manifest reload and raw-file hash validation; disabled importer rejects before persistence.
- Five persisted originals/cases, replay, cross-snapshot reuse, atomic revision updates, concurrent import with one winning revision, stale/contradictory source rejection and immutable originals.
- Actual GoTrue JWT forwarded by the adapter; PostgREST rejects invalid signatures and altered sub; actor substitution, seller/disabled profiles, revoked sessions and authenticated direct writes are rejected.
- With the same real JWT, explicit temporary table grants in the clone still leave SELECT rows hidden and INSERT blocked by RLS; those grants are revoked immediately after the assertion.
- Five individual canonical MMV receipts; changed decision replay/stale case rejection; the existing FIPE dispatcher receives only those UUIDs in rollback-only transactions, leaving zero jobs.
- Both Spec RPCs racing for the same global alias with equal/divergent targets; one alias for equal targets and a closed conflict for divergent targets.
- LEARN without product propagation; REJECT; unresolved Compass LINK and BOTH fail, leaving no product_specs row or partial operator binding.
- Authenticated Spec source materialization, rejection after the original source changes, revision of the same case and successful global LEARN only after reloading the fresh snapshot.

### Automated regression

| Check | Result |
| --- | --- |
| Configurator / trusted importer | 122 passed, 7 skipped |
| New authenticated adapter tests | 3 passed |
| Web action/auth tests | 5 passed |
| Adapter full suite | 229 passed, 3 skipped, 6 failed |
| pnpm test | Core: 1,415 passed, 10 failed; downstream tasks stop at core |
| pnpm lint | Six existing core errors; targeted changed-file lint passes |
| pnpm typecheck | Nine tasks passed |
| pnpm build | Passed |
| pnpm format:check | 367 existing files remain outside the formatter standard |

The reference worktree reproduces the same six adapter failures (226 passes before the three new tests) and the same ten core failures. Their source/test files are unchanged by this delivery. Early type errors in new test mocks and clone-startup/configuration failures were corrected and rerun; they are not counted as passing runs. Local Node is 24.18.0, while CI uses the supported Node 22.

The existing CI workflow now runs the new adapter/action tests, the configurator suite and the small SQL compatibility smoke. The full-schema/Auth harness requires the private SELECT export and was run locally; a green CI does not by itself prove this full-schema validation.

Reproduce locally after saving the metadata-only exporter result to a private file:

```powershell
pnpm --filter @compra-car/agents exec tsx configurator/full-review-postgres.mjs C:/private/qa-full-schema.json
```

Use S27_QA_SCHEMA_EXPORT_READONLY.sql through a read-only connection with search_path public,extensions. The snapshot includes only safe role settings and migration identifiers, not signing secrets or operational credentials. The harness accepts only a local Docker endpoint.

## Before any QA pilot

**PENDENTE — explicit approval:** review/install the SQL drafts in QA, provision the protected source snapshot and trusted worker, and separately enable the database/application gates for a bounded pilot. No migration is created or applied by this delivery. A real QA Auth session and managed API-gateway path must be verified read-only before authorized writes; the test covers the local Auth/PostgREST stack, not a login to QA.

**PENDENTE — operator/data decisions:** reconcile older findings without MVS, approve each canonical identity, and verify FIPE/MY/product through official evidence. Do not infer MY2026 continuity, apply secondary FIPE candidates or link Specs to unresolved Compass products. Dispatch at most one active brand/agent job and process the durable intents serially.

**PENDENTE — existing debt:** the documented core/adapter lint/test/format baseline remains. No broad repair was included.

CANONICAL_SPEC_REVIEW_ENABLED=false and HOSTED_EGRESS_UNVERIFIED remain unchanged. No hosted worker activation, QA/Production writes, migration, merge, deploy or Legacy edit occurred.
