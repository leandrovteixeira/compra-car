# BOOTSY — OpenAI usage (minute) + costs (day), QA

## Implemented
- `qa_openai_agent_key_registry` maps provider `api_key_id` to agent types; **never store the API secret**. Multiple keys per agent are supported. Mapping is not inferred from time overlap.
- `qa_openai_usage_minute` stores OpenAI completions usage grouped by key/project/model for UTC 1-minute buckets. Upsert makes repeat collection safe.
- `qa_openai_cost_daily` stores OpenAI **organization cost** grouped by key/project for UTC 1-day buckets; daily records can be updated by later collection.
- `qa_openai_agent_daily_finance` presents daily provider costs and token usage by agent. `UNMAPPED` retains any cost from unknown API keys.
- `qa_agent_job_cost_observability` presents job start/end, token usage, cost estimate and reservation status, **without attributing provider cost to individual jobs**.

## Running the collector
Node 22; run in a trusted QA worker/CI context with
`APP_ENV=qa`, `SUPABASE_URL=https://shfsjyjxmgwnlexmdkcs.supabase.co`,
`SUPABASE_SERVER_KEY` and a separate OpenAI organization **admin** key
`OPENAI_ADMIN_KEY`. Normal agent API keys cannot call the admin reporting APIs.

`pnpm exec tsx scripts/agents/collect-openai-agent-costs.ts 2026-12-07`

The date is a closed UTC day. Reimport closed days to account for provider reporting delays and retroactive corrections. Do not put the admin key in a browser, a public environment variable, or logs. The collector is **not scheduled automatically** yet.

Register the *actual* OpenAI API Key IDs (not raw keys) in
`qa_openai_agent_key_registry` for Brand, MMV, MY, Spec, Price, Watcher,
Media Enrichment, Batch Research, and any direct CLI. Unregistered charges
remain `UNMAPPED`; do not infer them from timing.

## Billing distinctions
- Individual job: response tokens / requests and estimated USD from Bootsy.
- Per-minute OpenAI usage: independently reported aggregate usage by key and model. It can be used to cross-check **non-overlapping** jobs but is not an individual invoice.
- OpenAI costs: billed aggregation by day/key; multiple line items can contribute. Includes charges other than completions. The current collector retrieves **completions usage**, not every modality's usage buckets. Other modalities remain financially visible in aggregate daily costs.
- Financial admission: pending exposure must cover in-flight or unreported jobs. Do not double-count consumption when provider updates arrive; do not automatically release an UNKNOWN reservation merely because day-level billing appears.
- Zero calls are never inferred from missing usage alone.

## QA verification
Applied migration successfully; rolled-back transaction validated registry-to-agent mapping,
daily-cost join, and idempotent minute-bucket overwrite. Unit tests were added to
`scripts/agents/test/collect-openai-agent-costs.test.ts`, but still require a
repository CI/typecheck run. No admin key was available for a live provider
cost-API call, so live ingestion and cost matching are **not yet validated**.

## Next steps before activation across all agents
1. Configure admin key securely and register API Key IDs for each worker/agent; ensure unique keys are not reused outside an agent.
2. Run collector against prior closed UTC day; validate independent per-key usage vs the existing job telemetry and daily cost totals. Check unknown keys.
3. Add image and web-search minute usage collectors where necessary.
4. Add scheduling, retries and alerting for provider lag/failures; connect read-only results to Flight Control.
5. Implement **one shared daily global admission policy** with pending-exposure accounting, no duplicated confirmed consumption, and a controlled treatment of unresolved historical reservations. Do this after the data matches; keep existing conservative admission until then.
6. Validate real calls and timeouts in Brand, MMV, MY, Spec, Price, Watcher, image and batch paths before switching their admission logic. FIPE has a separate provider budget.

Production remains untouched.
