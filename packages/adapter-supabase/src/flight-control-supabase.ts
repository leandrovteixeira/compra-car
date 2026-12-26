import { msrpColumns, msrpReference } from './msrp-reference';
import type { LegacySupabaseClient } from './client';

type Result<T> = { data: T | null; error: unknown };
function checked<T>(result: Result<T>): T | null {
  if (result.error) throw result.error;
  return result.data;
}

async function readPages<T>(query: (start: number, end: number) => PromiseLike<Result<T[]>>) {
  const rows: T[] = [];
  for (let start = 0; ; start += 500) {
    const page = checked(await query(start, start + 499)) ?? [];
    rows.push(...page);
    if (page.length < 500) return rows;
  }
}

async function readScopedReviews(client: LegacySupabaseClient, ids: string[]) {
  const by = (column: string) =>
    readPages((start, end) =>
      client
        .from('qa_operational_review_findings')
        .select('id,subject_key,subject')
        .eq('requires_review', true)
        .eq('operational_state', 'ACTIVE')
        .in(column, ids)
        .order('id')
        .range(start, end),
    );
  const findings = [
    ...new Map(
      (await Promise.all([by('subject_key'), by('subject->>mmvId')]))
        .flat()
        .map((finding) => [finding.id, finding]),
    ).values(),
  ];
  const open = new Map<string, Array<number | null>>();
  for (let start = 0; start < findings.length; start += 100) {
    const batch = findings.slice(start, start + 100);
    const refs = batch.map((finding) => finding.id);
    const [reviews, cases] = await Promise.all([
      readPages((from, to) =>
        client
          .from('agent_reviews')
          .select('id,finding_id')
          .in('finding_id', refs)
          .order('id')
          .range(from, to),
      ),
      readPages((from, to) =>
        client
          .from('agent_review_cases')
          .select('id,source_ref,status')
          .eq('source_kind', 'AGENT_PLATFORM')
          .in('source_ref', refs)
          .order('id')
          .range(from, to),
      ),
    ]);
    const decided = new Set(reviews.map((review) => review.finding_id));
    for (const finding of batch) {
      const projected = cases.filter((item) => item.source_ref === finding.id);
      if (
        projected.length
          ? !projected.some((item) => item.status === 'WAITING')
          : decided.has(finding.id)
      )
        continue;
      const id = String(finding.subject?.mmvId ?? finding.subject_key);
      const year = Number(finding.subject?.modelYear);
      const values = open.get(id) ?? [];
      values.push(Number.isInteger(year) && year >= 1900 ? year : null);
      open.set(id, values);
    }
  }
  return open;
}

async function readValidSpecIds(client: LegacySupabaseClient, ids: number[]) {
  const rows: Array<{
    product_id: number;
    equipment_id: number;
    is_present: boolean | null;
    value: number | string | null;
    created_at: string;
  }> = [];
  for (let from = 0; ; from += 500) {
    const page =
      checked(
        await client
          .from('product_specs')
          .select('product_id,equipment_id,is_present,value,created_at')
          .in('product_id', ids)
          .order('id')
          .range(from, from + 499),
      ) ?? [];
    rows.push(...page);
    if (page.length < 500) break;
  }
  const result = new Map<number, { ids: Set<number>; updatedAt: string }>();
  const equipment = [...new Set(rows.map((row) => row.equipment_id))];
  for (let from = 0; from < equipment.length; from += 100) {
    const scope = equipment.slice(from, from + 100);
    const [specs, options] = await Promise.all([
      client.from('specs').select('id,type').eq('is_active', true).in('id', scope),
      client.from('spec_scale_family_options').select('spec_id').in('spec_id', scope),
    ]);
    const types = new Map((checked(specs) ?? []).map((entry) => [entry.id, entry.type]));
    const scale = new Set((checked(options) ?? []).map((entry) => entry.spec_id));
    for (const row of rows) {
      const type = types.get(row.equipment_id);
      const valid =
        type === 'numeric'
          ? row.value !== null &&
            String(row.value).trim() !== '' &&
            Number.isFinite(Number(row.value))
          : type === 'binary'
            ? typeof row.is_present === 'boolean'
            : type === 'scale' && row.is_present === true && scale.has(row.equipment_id);
      if (!valid) continue;
      const entries = result.get(row.product_id) ?? {
        ids: new Set<number>(),
        updatedAt: row.created_at,
      };
      entries.ids.add(row.equipment_id);
      if (Date.parse(row.created_at) > Date.parse(entries.updatedAt))
        entries.updatedAt = row.created_at;
      result.set(row.product_id, entries);
    }
  }
  return result;
}

export type FlightPolicy = {
  finance?: {
    version: number;
    day: number;
    month: number;
    agent: number;
    pending: number;
    unknown: number;
    candidate: string | null;
    state: string;
    exposure: number | null;
    tokens: number | null;
    cost: number | null;
    assessment: string | null;
    lastJob: string | null;
    lastAgent?: string;
    stages?: {
      agent: string;
      cap: number;
      used: number;
      brands: { brand: string; reason: string; exposure: number | null }[];
    }[];
    lastStatus: string | null;
    reservationState?: string | null;
    inputTokens?: number | null;
    outputTokens?: number | null;
    technicalCode?: string | null;
    http?: number | null;
    providerCode?: string | null;
    requestId?: string | null;
    responseId?: string | null;
  } | null;
  admission_enabled?: boolean;
  version: number;
  mode: string;
  paused: boolean;
  month_usd: number;
  day_usd: number;
  agent_day_usd: number;
  global_slots: number;
  brand_slots: number;
  profiles: Record<string, unknown>;
};

export function createFlightControlAdapter(client: LegacySupabaseClient) {
  return {
    async setSchedule(input: {
      expected: number;
      actorId: string;
      key: string;
      frequency: number;
      hour: number;
      autoRun: boolean;
    }): Promise<number | null> {
      return checked(
        await client.rpc('qa_s28e_schedule', {
          p_expected: input.expected,
          p_actor: input.actorId,
          p_agent: input.key,
          p_frequency: input.frequency,
          p_hour: input.hour,
          p_auto: input.autoRun,
        }),
      );
    },
    async setSwitch(input: {
      expected: number;
      actorId: string;
      kind: 'agent' | 'brand';
      key: string;
      enabled: boolean;
    }): Promise<number | null> {
      return checked(
        await client.rpc('qa_s28_toggle_flight_control', {
          p_expected: input.expected,
          p_actor: input.actorId,
          p_kind: input.kind,
          p_key: input.key,
          p_enabled: input.enabled,
        }),
      );
    },
    async readReplanIncidents() {
      const rows =
        checked(
          await client
            .from('agent_jobs')
            .select('id,job_type,brand,input,updated_at')
            .not('input->s28Planner->reviewReplanError', 'is', null)
            .order('updated_at', { ascending: false })
            .limit(100),
        ) ?? [];
      return rows.map((row) => ({
        id: String(row.id),
        agent: String(row.job_type),
        brand: String(row.brand),
        code: /^[0-9A-Z]{5}$/u.test(String(row.input?.s28Planner?.reviewReplanError?.code))
          ? `SQLSTATE_${row.input.s28Planner.reviewReplanError.code}`
          : 'EVENT_REPLAN_FAILED',
        stage: 'EVENT_REPLAN',
        updatedAt: String(row.updated_at),
      }));
    },
    async readBrands(): Promise<
      Array<{
        key: string;
        name: string;
        lastDiscovery: string | null;
        lastExecution: string | null;
        pending: number;
        completed: number;
        reviews: number;
      }>
    > {
      return checked(await client.rpc('qa_s28_flight_brands')) ?? [];
    },
    async readExecutions(filters: {
      agent?: string;
      brand?: string;
      status?: string;
      since?: string;
      until?: string;
      page: number;
      ascending?: boolean;
    }) {
      let query = client
        .from('agent_jobs')
        .select('id,job_type,status,brand,run_id,created_at,claimed_at,completed_at,input,error', {
          count: 'exact',
        })
        .order('created_at', { ascending: filters.ascending === true })
        .order('id');
      if (filters.agent === 'BRAND_CONNECTOR')
        query = query.in('job_type', ['BRAND_CONNECTOR', 'SOURCE_MONITOR']);
      else if (filters.agent) query = query.eq('job_type', filters.agent);
      if (filters.brand) query = query.ilike('brand', filters.brand.replace(/[%_*\\]/gu, ''));
      if (filters.status) query = query.eq('status', filters.status);
      if (filters.since) query = query.gte('created_at', filters.since);
      if (filters.until) query = query.lt('created_at', filters.until);
      const result = await query.range((filters.page - 1) * 25, filters.page * 25 - 1);
      const jobs = checked(result) ?? [];
      const blocks: Record<string, string | null> = jobs.length
        ? (checked(
            await client.rpc('qa_s28_flight_job_blocks', { p_jobs: jobs.map((j) => j.id) }),
          ) ?? {})
        : {};
      const runIds = jobs.flatMap((j) => (j.run_id ? [j.run_id] : []));
      const runs = runIds.length
        ? (checked(
            await client
              .from('agent_runs')
              .select('id,started_at,completed_at,status,summary')
              .in('id', runIds),
          ) ?? [])
        : [];
      return {
        total: result.count ?? 0,
        items: jobs.map((job) => {
          const run = runs.find((r) => r.id === job.run_id);
          const planner = job.input?.s28Planner;
          const target = planner?.target ?? job.input?.frozenPrice ?? {};
          const cost = run?.summary?.actualCostUsd;
          return {
            id: String(job.id),
            nextStep:
              job.status === 'FAILED'
                ? 'Conferir diagnóstico'
                : job.status === 'RUNNING'
                  ? 'Aguardar conclusão'
                  : job.status === 'QUEUED'
                    ? blocks[job.id]
                      ? 'Aguardar liberação'
                      : 'Despachar'
                    : planner?.reviewReplanError
                      ? 'Conferir replanejamento'
                      : Array.isArray(planner?.downstream)
                        ? [
                            ...new Set(
                              planner.downstream
                                .map(
                                  (step: {
                                    reason?: string;
                                    agent?: string;
                                    eligibility?: boolean;
                                  }) =>
                                    step.reason === 'CANONICAL_MY_REVIEW_REQUIRED'
                                      ? 'Revisar ano-modelo'
                                      : step.reason === 'DEPENDENCY_OR_REVIEW_BLOCKED'
                                        ? 'Conferir revisões'
                                        : step.eligibility === true
                                          ? step.agent
                                          : null,
                                )
                                .filter(Boolean),
                            ),
                          ].join(' · ') || 'Sem etapa elegível'
                        : '—',
            blockReason: blocks[job.id] ?? null,
            agent: String(job.job_type),
            status: String(job.status),
            brand: String(job.brand),
            runId: job.run_id ? String(job.run_id) : null,
            createdAt: String(job.created_at),
            startedAt: run?.started_at ?? job.claimed_at ?? null,
            completedAt: run?.completed_at ?? job.completed_at ?? null,
            identity: [target.model, target.version, target.modelYear]
              .filter((v) => typeof v === 'string' || typeof v === 'number')
              .join(' '),
            trigger: planner?.reviewReceipt
              ? 'Revisão'
              : planner?.origin === 'S28B_BRAND_PLANNER'
                ? 'Automático'
                : 'Não registrado',
            attempts: Number.isSafeInteger(planner?.attempts) ? Number(planner.attempts) : null,
            evidenceVersion:
              typeof planner?.evidenceVersion === 'string' ? planner.evidenceVersion : null,
            code: typeof job.error?.code === 'string' ? job.error.code : null,
            diagnostic: job.error?.diagnostic ?? job.input?.executionDiagnostic ?? null,
            actualCostUsd: typeof cost === 'number' && Number.isFinite(cost) ? cost : null,
          };
        }),
      };
    },
    async editPolicy(input: {
      expected: number;
      actorId: string;
      reason: string;
      changes: Record<string, string | number | boolean>;
    }): Promise<number | null> {
      if (typeof input.changes.brand === 'string') {
        return checked(
          await client.rpc('qa_s28_edit_brand_control', {
            p_expected: input.expected,
            p_actor: input.actorId,
            p_brand: input.changes.brand,
            p_enabled: input.changes.enabled,
            // Deprecated RPC arguments: activation is only the brand switch.
            p_mode: null,
            p_agents: null,
          }),
        );
      }
      if (typeof input.changes.agent === 'string' && typeof input.changes.enabled === 'boolean') {
        return checked(
          await client.rpc('qa_s28_edit_agent_control', {
            p_expected: input.expected,
            p_actor: input.actorId,
            p_reason: input.reason,
            p_agent: input.changes.agent,
            p_enabled: input.changes.enabled,
          }),
        );
      }
      return checked(
        await client.rpc('qa_s28_save_finance_policy', {
          p_expected: input.expected,
          p_actor: input.actorId,
          p_reason: input.reason,
          p_changes: input.changes,
        }),
      );
    },
    async readOperationalEvidence() {
      const [runs, jobs, schedules, watcherJobs, handoffs] = await Promise.all([
        readPages((from, to) =>
          client
            .from('agent_runs')
            .select('id,agent_type,created_at,status')
            .order('id')
            .range(from, to),
        ),
        readPages((from, to) =>
          client
            .from('agent_jobs')
            .select('id,job_type,status,error,created_at,completed_at')
            .order('id')
            .range(from, to),
        ),
        client
          .from('watcher_schedule_jobs')
          .select('status,created_at,completed_at')
          .order('created_at', { ascending: false })
          .limit(1),
        readPages((from, to) =>
          client
            .from('watcher_ai_revision_jobs')
            .select('state,claimed_at,finished_at')
            .order('claimed_at')
            .range(from, to),
        ),
        readPages((from, to) =>
          client
            .from('agent_handoff_tasks')
            .select('id,target_agent,status')
            .in('status', ['QUEUED', 'CLAIMED', 'BLOCKED', 'EXHAUSTED'])
            .order('id')
            .range(from, to),
        ),
      ]);
      return { runs, jobs, schedule: checked(schedules)?.[0] ?? null, watcherJobs, handoffs };
    },
    async readPolicyHistory() {
      return (
        checked(
          await client
            .from('qa_execution_policy_revisions')
            .select('version,mode,paused,actor_id,reason,created_at,profiles')
            .order('version', { ascending: false })
            .limit(20),
        ) ?? []
      );
    },
    async readLedgerRuns(ids: string[]) {
      const statuses = new Map<string, string>();
      for (let offset = 0; offset < ids.length; offset += 100) {
        const rows =
          checked(
            await client
              .from('agent_runs')
              .select('id,status')
              .in('id', ids.slice(offset, offset + 100)),
          ) ?? [];
        for (const row of rows) statuses.set(String(row.id), String(row.status));
      }
      return statuses;
    },
    async readLedgerJobs(ids: string[]) {
      const jobs = [];
      for (let offset = 0; offset < ids.length; offset += 100) {
        jobs.push(
          ...(checked(
            await client
              .from('agent_jobs')
              .select('id,brand,job_type,status,input')
              .in('id', ids.slice(offset, offset + 100)),
          ) ?? []),
        );
      }
      return jobs.map((job) => ({
        id: String(job.id),
        brand: String(job.brand),
        agent: String(job.job_type),
        status: String(job.status),
        mmvId:
          typeof job.input?.s28Planner?.target?.mmvId === 'string'
            ? job.input.s28Planner.target.mmvId
            : typeof job.input?.mmvId === 'string'
              ? job.input.mmvId
              : null,
      }));
    },
    async readUnreviewedFindingCounts() {
      const [findings, runs, reviews] = await Promise.all([
        readPages((from, to) =>
          client
            .from('qa_operational_review_findings')
            .select('id,run_id')
            .eq('requires_review', true)
            .eq('operational_state', 'ACTIVE')
            .order('id')
            .range(from, to),
        ),
        readPages((from, to) =>
          client.from('agent_runs').select('id,agent_type').order('id').range(from, to),
        ),
        readPages((from, to) =>
          client.from('agent_reviews').select('finding_id').order('id').range(from, to),
        ),
      ]);
      const types = new Map(runs.map((run) => [run.id, String(run.agent_type)]));
      const decided = new Set(reviews.map((review) => review.finding_id));
      const counts = new Map<string, number>();
      for (const finding of findings) {
        const type = types.get(finding.run_id);
        if (type && !decided.has(finding.id)) counts.set(type, (counts.get(type) ?? 0) + 1);
      }
      return counts;
    },
    async readPolicy(): Promise<FlightPolicy | null> {
      const policy = checked<FlightPolicy>(
        await client
          .from('qa_execution_policy_revisions')
          .select(
            'version,mode,paused,month_usd,day_usd,agent_day_usd,global_slots,brand_slots,profiles',
          )
          .order('version', { ascending: false })
          .limit(1)
          .maybeSingle(),
      );
      if (!policy) return null;
      const admission = checked<{ enabled: boolean }>(
        await client.from('qa_budget_policy').select('enabled').eq('singleton', true).single(),
      );
      const { data: finance, error } = await client.rpc('qa_s28_finance_status');
      return {
        ...policy,
        finance: !error && finance?.version === policy.version ? finance : null,
        admission_enabled: admission?.enabled === true,
      };
    },
    async readGateEvidence() {
      return (
        checked(
          await client
            .from('qa_openai_send_decisions')
            .select('agent,result,policy_version,created_at')
            .order('id', { ascending: false })
            .limit(15),
        ) ?? []
      );
    },
    async readCatalog(
      page: number,
      filters: { brand: string; model: string; version: string; my: string },
      size = 10,
    ) {
      const start = (page - 1) * size;
      let query = client
        .from('catalog_mmvs')
        .select('id,brand,model,official_version_label,updated_at')
        .eq('market', 'BR')
        .eq('status', 'ACTIVE');
      if (filters.brand) query = query.ilike('brand', '%' + filters.brand + '%');
      if (filters.model) query = query.ilike('model', '%' + filters.model + '%');
      if (filters.version)
        query = query.ilike('official_version_label', '%' + filters.version + '%');
      if (filters.my) {
        const matches = await readPages((from, to) =>
          client
            .from('catalog_mmv_model_years')
            .select('mmv_id')
            .eq('model_year', Number(filters.my))
            .order('mmv_id')
            .range(from, to),
        );
        if (!matches.length) return { items: [], hasNext: false };
        query = query.in(
          'id',
          matches.map((item) => item.mmv_id),
        );
      }
      const mmvs =
        checked(
          await query
            .order('brand')
            .order('model')
            .order('official_version_label')
            .order('id')
            .range(start, start + size),
        ) ?? [];
      const hasNext = mmvs.length > size;
      const items = mmvs.slice(0, size);
      if (!items.length) return { items: [], hasNext };
      const ids = items.map((item) => item.id);
      const [yearsResult, fipeResult, eligibilityResult, productResult, openReviews] =
        await Promise.all([
          client.from('catalog_mmv_model_years').select('mmv_id,model_year').in('mmv_id', ids),
          client
            .from('catalog_mmv_fipe_mappings')
            .select('mmv_id,fipe_code,model_year_hint,status,updated_at')
            .in('mmv_id', ids)
            .neq('status', 'REJECTED'),
          client.from('agent_my_launch_eligibility').select('mmv_id,eligibility').in('mmv_id', ids),
          client
            .from('products')
            .select('id,mmv_id,model_year')
            .in('mmv_id', ids)
            .eq('is_active', true),
          readScopedReviews(client, ids).catch(() => null),
        ]);
      const years = checked(yearsResult) ?? [];
      const fipecodes = checked(fipeResult) ?? [];
      const eligibility = checked(eligibilityResult) ?? [];
      const products = checked(productResult) ?? [];
      const productIds = products.map((item) => item.id);
      const [priceResult, specResult, sourceResult, validSpecs] = productIds.length
        ? await Promise.all([
            client
              .from('vw_current_product_public_prices')
              .select(msrpColumns)
              .in('product_id', productIds),
            client
              .from('agent_spec_coverage')
              .select('product_id,confirmed_count,pending_count,status,updated_at')
              .in('product_id', productIds),
            client
              .from('agent_spec_source_validities')
              .select('mmv_id,valid_from_my,checked_through_my,valid_until_my,source_document_id')
              .in('mmv_id', ids)
              .eq('status', 'VERIFIED'),
            readValidSpecIds(client, productIds).catch(() => null),
          ])
        : [null, null, null, null];
      const prices = priceResult?.data ?? [];
      const specs = specResult?.data ?? [];
      const sources = sourceResult?.data ?? [];
      return {
        hasNext,
        items: items.flatMap((item) => {
          const modelYears = years.filter(
            (year) =>
              year.mmv_id === item.id && (!filters.my || year.model_year === Number(filters.my)),
          );
          return (modelYears.length ? modelYears.map((year) => year.model_year) : [null]).map(
            (year) => {
              const matches = products.filter(
                (product) => product.mmv_id === item.id && product.model_year === year,
              );
              const product = matches.length === 1 ? matches[0] : undefined;
              const coverage =
                product && !specResult?.error
                  ? specs.find((entry) => entry.product_id === product.id)
                  : undefined;
              return {
                id: item.id as string,
                brand: item.brand as string,
                model: item.model as string,
                version: item.official_version_label as string,
                updatedAt: item.updated_at as string,
                year: year as number | null,
                productId: (product?.id ?? null) as number | null,
                ambiguousProduct: matches.length > 1,
                fipe: fipecodes.filter(
                  (entry) =>
                    entry.mmv_id === item.id &&
                    (entry.model_year_hint === null ||
                      entry.model_year_hint === year ||
                      year === null),
                ),
                eligibility:
                  eligibility.find((entry) => entry.mmv_id === item.id)?.eligibility ?? null,
                price:
                  product && !priceResult?.error
                    ? (prices.find((entry) => entry.product_id === product.id) ?? null)
                    : null,
                msrp: msrpReference(prices.find((entry) => entry.product_id === product?.id)),
                priceVerified: Boolean(product && priceResult && !priceResult.error),
                validSpecIds:
                  product && validSpecs ? [...(validSpecs.get(product.id)?.ids ?? [])] : null,
                pendingReviews: openReviews
                  ? (openReviews.get(item.id) ?? []).filter(
                      (value) => value === null || value === year,
                    ).length
                  : null,
                pendingSpecs: (coverage?.pending_count ?? null) as number | null,
                specStage: (coverage?.status ?? null) as string | null,
                specUpdatedAt:
                  (product && validSpecs?.get(product.id)?.updatedAt) ||
                  coverage?.updated_at ||
                  null,
                sourceDocuments:
                  year !== null && sourceResult && !sourceResult.error
                    ? [
                        ...new Set(
                          sources
                            .filter(
                              (source) =>
                                source.mmv_id === item.id &&
                                year >= source.valid_from_my &&
                                year <=
                                  Math.min(
                                    source.checked_through_my,
                                    source.valid_until_my ?? source.checked_through_my,
                                  ),
                            )
                            .map((source) => String(source.source_document_id)),
                        ),
                      ]
                    : null,
              };
            },
          );
        }),
      };
    },
    async pause(expected: number, actor: string, reason: string) {
      return checked(
        await client.rpc('qa_s28_pause_admissions', {
          p_expected: expected,
          p_actor: actor,
          p_reason: reason,
        }),
      );
    },
  };
}
