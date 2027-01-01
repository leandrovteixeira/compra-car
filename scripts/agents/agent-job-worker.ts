import { resolve } from 'node:path';
import { AsyncLocalStorage } from 'node:async_hooks';
import {
  configuredPlannerAuthority,
  installPlannerExecutionReader,
  type PlannerExecutionContext,
} from '@compra-car/core/planner-authority';
import { PlannerV2ReadinessAdapter } from '@compra-car/adapter-supabase/planner-v2-readiness';
import { PlannerContinuousShadow } from '@compra-car/adapter-supabase/planner-v2-shadow-runtime';
import { PlannerV2WorkerCycle } from '@compra-car/adapter-supabase/planner-v2-worker-cycle';
import { randomUUID } from 'node:crypto';
import type { AgentRunBundle } from '@compra-car/core/agent-platform';
import {
  createLegacySupabaseClient,
  recoverQaBrand,
  reconcileVolkswagenJob,
} from '@compra-car/adapter-supabase';
import { runNewProductCheckCli } from './run-new-product-check';
import { runSourceSemanticHandoff } from './source-semantic-handoff-job';
import { runBrandConnectorCli } from './run-brand-connector';
import { replayBrandProductSourceExpansion } from './brand-source-expansion-replay';
import { refreshGwmBrandPriceSources } from './gwm-brand-price-source-refresh';
import { runModelYearJob } from './model-year-job';
import { runModelYearReuseJob } from './run-model-year-reuse-job';
import { ModelYearReuseSupabaseAdapter } from '@compra-car/adapter-supabase';
import { runMyLaunchBenchmark } from './my-launch-benchmark';
import { runFipePilot } from './fipe-agent-pilot';
import { runFipeManualInvestigation } from './fipe-manual-investigation';
import { runPriceCli } from './run-price';
import { validatePriceExecutionMode } from './price-source-first-envelope';
import { runFordSpecDocumentJob } from './ford-spec-document-job';
import { runJeepSpecSourceJob } from './jeep-spec-source-job';
import {
  flightLedger,
  pollFlightWorker,
  registerWatcherWorker,
} from '@compra-car/adapter-supabase';
import { executeFlightReview } from './s28-flight-paid';
import {
  assertRuntimeClaim,
  recordRuntimeFailure,
  registerRuntimeWorker,
} from '@compra-car/adapter-supabase';
import { classifyRuntimeFailure } from '@compra-car/core/agents';
import { investigateVerifiedSpecSources } from './runtime-spec-job';
import {
  withOpenAiScope,
  currentPriceDiagnostics,
  PriceExecutionDiagnostics,
  withPriceDiagnostics,
} from '@compra-car/adapter-openai';
import type { CompactPriceExecution } from '@compra-car/adapter-openai';
import { PriceAgentSupabaseTelemetry } from '@compra-car/adapter-supabase/price-agent-context';
import { runOra5PriceProbe } from './price-ora5-direct-probe';
import {
  runSupervisedFordSpecJob,
  type SupervisedSpecSourceSnapshot,
} from './spec-supervised-worker';
import { runSupervisedFordPdfJob, type SupervisedFordPdfJob } from './ford-supervised-pdf-job';
import { runFordSpecVocabularyJob } from './ford-spec-vocabulary-worker';
import { auditFordXls2027SourceJob } from './ford-xls-2027-source-audit-job';
import { stageFordRangerXlsMatrix27 } from './ford-xls-matrix-staging-job';
import { runFordXlsCoordinateProbe27 } from './ford-xls-coordinate-probe';
import { reconcileFordXls2027Qa27 } from './ford-xls-source-fusion-job';
import { previewFordXlsCanonicalReview27 } from './ford-xls-quality-review-preview';
import { runFordXlsAliasReusePreview27 } from './ford-xls-approved-alias-reuse-preview';
import {
  runOfficialLeapmotorHtmlSpecQa,
  preflightOfficialLeapmotorHtmlSpecQa,
} from './official-leapmotor-html-spec-job';
import { runInboxSpecDocument, type SpecInboxSource } from './spec-document-inbox-job';
import {
  runSpecInboxConfiguratorReview,
  type SpecConfiguratorReviewInput,
} from './configurator/spec-inbox-configurator-review';
import { runLeapmotorConfiguratorSpecQa } from './leapmotor-configurator-spec-job';
import { runInboxSemanticReplay27 } from './spec-inbox-semantic-replay';
import { monitorBrandSources } from './source-monitor';
import { investigateCommercialSources } from './commercial-source-job';
import { investigateEntitySources } from './entity-source-research-job';
import { registerEntitySourceResearch } from '@compra-car/adapter-supabase/entity-source-research';
import { refreshCommercialPriceProofs } from '@compra-car/adapter-supabase/commercial-source';
import { commercialPdfText } from './commercial-pdf-text';
import {
  completeAndReassessCommercial,
  reassessCommercialReviews,
} from './commercial-review-postflight';
import { runBrandIdentityClassification, runClassifiedMmvHandoff } from './brand-mmv-handoff-job';
import { runMmvLaunchWatch } from './mmv-launch-watch';
import { journalWorkerJob } from './engineering-worker-telemetry';
import {
  needsAgentBudget,
  reserveAgentPilotBudget,
  finishAgentPilotBudget,
  type AgentBudgetClient,
} from './agent-pilot-budget';

type JobRow = {
  id: string;
  job_type: string;
  status: string;
  market: string;
  brand: string;
  created_by?: string | null;
  created_at: string;
  claimed_at?: string | null;
  input: {
    provider?: string;
    agentRecoveryBundle?: AgentRunBundle;
    brandIdentitySourceRunId?: string;
    classifiedBrandRunId?: string;
    sourceMonitorUrls?: string[];
    watcherVersionLead?: { model: string };
    sourceMonitorReceipt?: unknown;
    supervisedPrice?: boolean;
    s28Planner?: Readonly<{ origin?: string }>;
    expectedRequestHash?: string;
    priceBatchApproval?: string;
    frozenPrice?: Readonly<{
      wire: string;
      productId: string;
      mmvId: string;
      modelYear: number;
      policyRevision: number;
      model: string;
      version: string;
      evidenceVersion: string;
    }>;
    persistFindings?: boolean;
    marketReconcile?: boolean;
    marketModel?: string | null;
    mode?: 'discover' | 'health-check';
    parentRunId?: string;
    noFipe?: boolean;
    mmvId?: string;
    fipeInvestigation?: {
      code: string;
      originalCode: string;
      operatorOfficialReferences?: readonly Record<string, unknown>[];
    };
    allowMyFallback?: boolean;
    launchWatchId?: string;
    launchWatchAuditMmvId?: string;
    benchmarkModel?: string;
    benchmarkVersion?: string;
    shadowConnectorRunId?: string;
    brandPriceSourceRefresh?: boolean;
    brandSourceExpandRunId?: string;
    brandSourceSeedUrls?: string[];
    priceAuditOnly?: boolean;
    priceDirectProbe?: boolean;
    priceProbeModel?: 'ORA5' | 'WEY07';
    supervisedSpecSnapshot?: SupervisedSpecSourceSnapshot;
    supervisedPdfSource?: SupervisedFordPdfJob;
    vocabularySourceRunId?: string;
    vocabularyPdfUrl?: string;
    sourceAuditOnly?: boolean;
    sourceAuditProductId?: number;
    specApprovedAliasFindingId?: string;
    specCarryoverFusionRunId?: string;
    officialLeapmotorHtmlSpecProductId?: number;
    leapmotorConfiguratorSpec?: { productId: number; url: string; probeOnly?: boolean };
    specDocumentInbox?: SpecInboxSource;
    specInboxConfiguratorReview?: SpecConfiguratorReviewInput;
    specDocumentSemanticReplayRunId?: string;
    specCarryoverProductId?: number;
    specSourceFirst?: boolean;
    specSourceValidityId?: string;
    frozenSpec?: { wire: string };
    xlsAliasReusePreviewOnly?: boolean;
    xlsAliasReuseFusionRunId?: string;
    xlsReviewPreviewOnly?: boolean;
    xlsReviewFusionRunId?: string;
    xlsFusionOnly?: boolean;
    xlsFusionPdfRunId?: string;
    xlsCoordinateProbeOnly?: boolean;
    xlsMatrixStageOnly?: boolean;
    xlsMatrixProductId?: number;
  };
};

const env = process.env;
const stagingUrl = 'https://shfsjyjxmgwnlexmdkcs.supabase.co';

if (env.APP_ENV !== 'qa') throw new Error('AGENT_WORKER_QA_ONLY');
if (env.SUPABASE_URL !== stagingUrl) throw new Error('AGENT_WORKER_STAGING_REQUIRED');
if (!env.SUPABASE_SERVER_KEY?.trim()) throw new Error('SUPABASE_AGENT_CONFIG_REQUIRED');
// Individual agent CLIs validate only their own credential at dispatch.
// PRICE in deterministic mode and MY reusing an MMV run require no OpenAI key.

const plannerToken = configuredPlannerAuthority(
  env.BOOTSY_PLANNER_AUTHORITY,
  env.BOOTSY_PLANNER_EPOCH,
  env.BOOTSY_PLANNER_REQUIRE_EXPLICIT === 'true',
);
if (
  plannerToken.authority === 'V2' &&
  env.SUPABASE_URL.replace(/\/$/u, '') !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co'
)
  throw Error('PLANNER_V2_QA_ONLY');
const executionScopes = new AsyncLocalStorage<PlannerExecutionContext>();
installPlannerExecutionReader(() => executionScopes.getStore());
const leases = new Map<string, PlannerExecutionContext>();
const client = createLegacySupabaseClient({
  url: env.SUPABASE_URL,
  serverKey: env.SUPABASE_SERVER_KEY,
});
const plannerV2 = new PlannerV2ReadinessAdapter(client);

const repositoryRoot = resolve(process.cwd(), '../..');
const sleep = (ms: number) => new Promise((resolvePromise) => setTimeout(resolvePromise, ms));

async function claim(): Promise<JobRow | null> {
  if (plannerToken.authority === 'V2') {
    const result = await plannerV2.claim({
      boot: workerBoot,
      commit: env.RAILWAY_GIT_COMMIT_SHA ?? '',
    });
    if (!result.job) return null;
    if (result.epoch !== plannerToken.epoch || typeof result.leaseToken !== 'string')
      throw Error('PLANNER_V2_LEASE_INVALID');
    const job = result.job as JobRow;
    leases.set(job.id, {
      jobId: job.id,
      leaseToken: result.leaseToken,
      boot: workerBoot,
      commit: env.RAILWAY_GIT_COMMIT_SHA ?? '',
    });
    return job;
  }
  const pollStartedAt = Date.now();
  const data = await pollFlightWorker(client);
  const rows = Array.isArray(data) ? data : data ? [data] : [];
  const durationMs = Date.now() - pollStartedAt;
  if (rows.length > 0 || durationMs >= 1000) {
    console.info(
      '[agent-worker] PLANNER_POLL',
      JSON.stringify({ durationMs, claimedJobs: rows.length }),
    );
  }
  return (rows[0] as JobRow | undefined) ?? null;
}

async function complete(jobId: string, runId: string) {
  const lease = leases.get(jobId);
  if (lease) {
    await plannerV2.finishRun(jobId, lease.leaseToken, lease, runId);
    return;
  }
  const diagnostic = currentPriceDiagnostics();
  if (diagnostic) {
    diagnostic.stage('COMPLETE_JOB');
    diagnostic.result(runId, 'PERSISTED');
    await new PriceAgentSupabaseTelemetry(client).persistCurrentJobDiagnostic(
      jobId,
      diagnostic.snapshot(),
    );
  }
  const { error } = await client.rpc('complete_agent_job', {
    p_job_id: jobId,
    p_run_id: runId,
  });
  if (error) throw new Error('AGENT_JOB_COMPLETE_FAILED');
}

async function completeWithoutRun(jobId: string) {
  const lease = leases.get(jobId);
  if (lease) {
    await plannerV2.finish(jobId, lease.leaseToken, lease);
    return;
  }
  const { error } = await client.rpc('complete_agent_job_without_run', {
    p_job_id: jobId,
  });
  if (error) throw new Error('AGENT_JOB_COMPLETE_FAILED');
}

async function fail(jobId: string, code: string): Promise<void> {
  const lease = leases.get(jobId);
  if (lease && !executionScopes.getStore())
    return executionScopes.run(lease, () => fail(jobId, code));
  const { error } = await client.rpc('fail_agent_job', {
    p_job_id: jobId,
    p_error: currentPriceDiagnostics()
      ? {
          code: currentPriceDiagnostics()!.snapshot().code ?? code,
          diagnostic: currentPriceDiagnostics()!.snapshot(),
        }
      : { code },
  });
  if (error) throw new Error('AGENT_JOB_FAIL_FAILED');
}

async function execute(job: JobRow) {
  if (!job.claimed_at) throw Error('AGENT_JOB_CLAIM_REQUIRED');
  await assertRuntimeClaim(client, job.id, job.claimed_at);
  const startedAtMs = Date.now();
  const preserveExecution = async (
    bundle?: unknown,
    field: 'priceRecoveryBundle' | 'agentRecoveryBundle' = 'priceRecoveryBundle',
  ) => {
    const diagnostic = currentPriceDiagnostics()?.snapshot();
    if (!diagnostic || !job.claimed_at) return;
    const input = {
      ...job.input,
      executionDiagnostic: diagnostic,
      ...(bundle ? { [field]: bundle } : {}),
    };
    await new PriceAgentSupabaseTelemetry(client).persistJobExecution(
      job.id,
      job.claimed_at,
      input,
    );
    job.input = input;
  };
  const journal = async (status: 'SUCCESS' | 'FAILED', runId: string, code?: string) => {
    try {
      await journalWorkerJob(client, {
        runId,
        jobType: job.job_type,
        brand: job.brand,
        startedAtMs,
        status,
        failureCode: code,
      });
    } catch {
      console.error('[engineering] QA central logging failed', job.id);
    }
  };
  const logs: string[] = [];
  const log = (line: string) => {
    logs.push(line);
    console.log('[agent-job]', job.id, line);
  };

  if (job.input.provider === 'runtime-spec-source') {
    const result = await investigateVerifiedSpecSources(client, job.id, job.claimed_at);
    await complete(job.id, result.runId);
    await journal('SUCCESS', result.runId);
    log('Verified Spec source investigation: ' + JSON.stringify(result.result));
    return;
  }

  if (job.input.provider === 'entity-source-research') {
    if (!job.claimed_at) throw Error('SOURCE_RESEARCH_CLAIM_REQUIRED');
    const result = await investigateEntitySources(client, job.id, job.claimed_at);
    await completeWithoutRun(job.id);
    log('Entity source research: ' + JSON.stringify(result));
    return;
  }

  if (job.input.provider === 'flight-paid') {
    const agent = job.job_type;
    if (
      !job.claimed_at ||
      (agent !== 'MMV_DISCOVERY' &&
        agent !== 'SPEC_INTELLIGENCE' &&
        agent !== 'PRICE_INTELLIGENCE' &&
        agent !== 'BRAND_CONNECTOR' &&
        agent !== 'PRODUCT_YEAR' &&
        agent !== 'WATCHER')
    )
      throw Error('COST_INVALID_SCOPE');
    const runId = await executeFlightReview(
      flightLedger(client, job.id, job.claimed_at),
      env,
      fetch,
      agent,
    );
    log(runId ? 'Flight review run ' + runId : 'Flight review failed, see worker diagnostic');
    return;
  }

  if (job.input.provider === 'semantic-evidence') {
    if (!job.claimed_at) throw Error('SEMANTIC_CLAIM_REQUIRED');
    const runId = await runSourceSemanticHandoff(client, job.id, job.claimed_at);
    await complete(job.id, runId);
    await journal('SUCCESS', runId);
    log('Semantic handoff completed; providerCalls=0; runId=' + runId);
    return;
  }

  if (job.input.provider === 'vw-catalog-evidence') {
    if (!job.claimed_at || job.brand !== 'Volkswagen' || job.market !== 'BR') {
      throw Error('VW_JOB_SCOPE_INVALID');
    }
    const runId = await reconcileVolkswagenJob(client, job.id, job.claimed_at);
    await journal('SUCCESS', runId);
    log('VW catalog evidence committed ' + job.job_type + ' ' + runId);
    return;
  }

  // Reject redundant paid launch research before reserving a budget.
  if (job.job_type === 'PRODUCT_YEAR' && !job.input.parentRunId && !job.input.benchmarkModel) {
    let query = client
      .from('agent_my_launch_eligibility')
      .select('mmv_id')
      .eq('brand', job.brand)
      .eq('eligibility', 'ELIGIBLE')
      .limit(1);
    if (job.input.mmvId) query = query.eq('mmv_id', job.input.mmvId);
    const { data, error } = await query;
    if (error) throw new Error('MY_LAUNCH_PREFLIGHT_FAILED');
    if (!data?.length) {
      log('MY launch preflight: no eligible MMV; zero AI calls and no budget reserved');
      await completeWithoutRun(job.id);
      return;
    }
  }

  // Deterministic Brand Connector source verification: only official GWM BR,
  // no AI invocation and no billing reservation. Generates review proposal,
  // never activates or mutates the currently approved connector.
  if (job.job_type === 'BRAND_CONNECTOR' && job.input.brandPriceSourceRefresh === true) {
    if (job.brand !== 'GWM' || job.market !== 'BR')
      throw new Error('BRAND_PRICE_REFRESH_SCOPE_INVALID');
    const result = await refreshGwmBrandPriceSources(client, log);
    await complete(job.id, result.runId);
    await journal('SUCCESS', result.runId);
    return;
  }

  // Reuse an existing Brand research result and crawl its official model
  // index. Deterministic only: no OpenAI key, no paid reservation.
  if (
    job.input.provider === 'classified-sources' &&
    ((job.job_type === 'BRAND_CONNECTOR' && job.input.brandIdentitySourceRunId) ||
      (job.job_type === 'MMV_DISCOVERY' && job.input.classifiedBrandRunId))
  ) {
    const runId =
      job.job_type === 'BRAND_CONNECTOR'
        ? await runBrandIdentityClassification(client, job.id)
        : await runClassifiedMmvHandoff(client, job.id);
    await complete(job.id, runId);
    await journal('SUCCESS', runId);
    log('Classified Brand/MMV handoff completed; providerCalls=0; Run: ' + runId);
    return;
  }
  if (job.job_type === 'BRAND_CONNECTOR' && job.input.brandSourceExpandRunId) {
    if (job.market !== 'BR') throw new Error('BRAND_REPLAY_MARKET_UNSUPPORTED');
    const replay = await replayBrandProductSourceExpansion(
      client,
      job.input.brandSourceExpandRunId,
      job.brand,
      log,
      Array.isArray(job.input.brandSourceSeedUrls)
        ? job.input.brandSourceSeedUrls.slice(0, 12)
        : [],
    );
    await complete(job.id, replay.runId);
    await journal('SUCCESS', replay.runId);
    return;
  }

  // An approved canonical MMV can be checked against official dedicated
  // Brand Connector pages with zero AI. This must not trigger the brand-wide
  // discovery or the MY Agent before commercial approval.
  if (
    job.job_type === 'MMV_DISCOVERY' &&
    (job.input.launchWatchId || job.input.launchWatchAuditMmvId)
  ) {
    if (job.market !== 'BR') throw new Error('LAUNCH_WATCH_QA_BR_ONLY');
    const runId = await runMmvLaunchWatch(
      client,
      {
        brand: job.brand,
        market: job.market,
        watchId: job.input.launchWatchId,
        mmvId: job.input.launchWatchAuditMmvId,
        auditOnly: Boolean(job.input.launchWatchAuditMmvId),
      },
      log,
    );
    await complete(job.id, runId);
    await journal('SUCCESS', runId);
    return;
  }

  // Explicitly supervised QA pilot only: source claims must already have been
  // extracted, verified and bound to the actual Ford MY and product.
  // Review proposals only; no product_specs or canonical dictionary mutations.
  if (job.job_type === 'SPEC_INTELLIGENCE') {
    if (job.input.specSourceFirst === true) {
      if (job.brand === 'Ford') {
        if (env.QA_SUPERVISED_SPEC_ENABLED !== '1' || job.market !== 'BR')
          throw Error('SPEC_SOURCE_SCOPE_INVALID');
        const result = await runFordSpecDocumentJob({
          db: client,
          jobId: job.id,
          createdAt: job.created_at,
          preserve: (bundle) => preserveExecution(bundle, 'agentRecoveryBundle'),
          recoveryBundle: job.input.agentRecoveryBundle,
        });
        currentPriceDiagnostics()?.stage('COMPLETE_JOB');
        await complete(job.id, result.runId);
        await journal('SUCCESS', result.runId);
        log('Ford Spec verified document: ' + JSON.stringify(result));
        return;
      }
      if (env.QA_SUPERVISED_SPEC_ENABLED !== '1' || job.market !== 'BR' || job.brand !== 'Jeep')
        throw Error('SPEC_SOURCE_SCOPE_INVALID');
      const result = await runJeepSpecSourceJob({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        preserve: (bundle) => preserveExecution(bundle, 'agentRecoveryBundle'),
      });
      currentPriceDiagnostics()?.stage('COMPLETE_JOB');
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Jeep Spec source-first: ' + JSON.stringify(result));
      return;
    }
    if (job.input.leapmotorConfiguratorSpec) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        job.brand !== 'Leapmotor'
      )
        throw new Error('SPEC_CONFIG_QA_SCOPE_DENIED');
      // Deterministic HTTP and existing classifier: no OpenAI call,
      // no spend reservation, no canonical/product spec mutation.
      const result = await runLeapmotorConfiguratorSpecQa({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        productId: job.input.leapmotorConfiguratorSpec.productId,
        url: job.input.leapmotorConfiguratorSpec.url,
        brand: job.brand,
        probeOnly: job.input.leapmotorConfiguratorSpec.probeOnly === true,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Leapmotor configurator spec source: ' + JSON.stringify(result));
      return;
    }
    if (job.input.specDocumentSemanticReplayRunId) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        !/^[0-9a-f-]{36}$/iu.test(job.input.specDocumentSemanticReplayRunId)
      )
        throw new Error('SPEC_REPLAY_QA_SCOPE_DENIED');
      const result = await runInboxSemanticReplay27({
        db: client,
        runId: job.input.specDocumentSemanticReplayRunId,
        replayJobId: job.id,
        brand: job.brand,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Spec Inbox semantic replay: ' + JSON.stringify(result));
      return;
    }
    if (job.input.specInboxConfiguratorReview) {
      if (env.QA_SUPERVISED_SPEC_ENABLED !== '1' || job.market !== 'BR')
        throw new Error('SPEC_INBOX_CONFIGURATOR_QA_SCOPE_DENIED');
      const result = await runSpecInboxConfiguratorReview({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        brand: job.brand,
        source: job.input.specInboxConfiguratorReview,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Spec Inbox configurator review: ' + JSON.stringify(result));
      return;
    }
    if (job.input.specDocumentInbox) {
      const source = job.input.specDocumentInbox;
      if (env.QA_SUPERVISED_SPEC_ENABLED !== '1' || job.market !== 'BR')
        throw new Error('SPEC_INBOX_QA_SCOPE_DENIED');
      if (source.validation) {
        const result = await runInboxSpecDocument({
          db: client,
          jobId: job.id,
          createdAt: job.created_at,
          source,
          brand: job.brand,
          market: job.market,
          apiKey: '',
          maxCostUsd: 0,
        });
        await complete(job.id, result.runId);
        await journal('SUCCESS', result.runId);
        log('Spec Inbox validation: ' + JSON.stringify(result));
        return;
      }
      if (!env.OPENAI_SPEC_AGENT_API_KEY?.trim()) throw new Error('SPEC_INBOX_QA_SCOPE_DENIED');
      const reservation = await reserveAgentPilotBudget(
        client as unknown as AgentBudgetClient,
        job,
      );
      try {
        const result = await runInboxSpecDocument({
          db: client,
          jobId: job.id,
          createdAt: job.created_at,
          source: job.input.specDocumentInbox,
          brand: job.brand,
          market: job.market,
          apiKey: env.OPENAI_SPEC_AGENT_API_KEY,
          maxCostUsd: Math.min(reservation.reservedUsd, 2),
        });
        await complete(job.id, result.runId);
        await journal('SUCCESS', result.runId);
        log('Spec Inbox PDF reviewed: ' + JSON.stringify(result));
      } finally {
        await finishAgentPilotBudget(client as unknown as AgentBudgetClient, reservation);
      }
      return;
    }
    if (job.input.officialLeapmotorHtmlSpecProductId) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        job.brand !== 'Leapmotor' ||
        job.input.officialLeapmotorHtmlSpecProductId !== 1237 ||
        !env.OPENAI_SPEC_AGENT_API_KEY?.trim()
      )
        throw new Error('SPEC_HTML_QA_SCOPE_DENIED');
      // Network/version validation is free. Reserve USD only after an
      // official, MY-specific source has passed all preflight checks.
      const preflight = await preflightOfficialLeapmotorHtmlSpecQa();
      const reservation = await reserveAgentPilotBudget(
        client as unknown as AgentBudgetClient,
        job,
      );
      try {
        const result = await runOfficialLeapmotorHtmlSpecQa({
          db: client,
          jobId: job.id,
          createdAt: job.created_at,
          productId: 1237,
          apiKey: env.OPENAI_SPEC_AGENT_API_KEY,
          preflight,
        });
        await complete(job.id, result.runId);
        await journal('SUCCESS', result.runId);
        log('Leapmotor official MY2027 HTML spec extraction: ' + JSON.stringify(result));
      } finally {
        await finishAgentPilotBudget(client as unknown as AgentBudgetClient, reservation);
      }
      return;
    }
    if (job.input.specCarryoverFusionRunId) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        job.brand !== 'Ford' ||
        job.input.specCarryoverProductId !== 1236 ||
        !/^[0-9a-f-]{36}$/iu.test(job.input.specCarryoverFusionRunId)
      )
        throw new Error('S27F_CARRYOVER_QA_SCOPE_DENIED');
      // Source-level approval is separately checked inside this
      // service-role-only transaction. Missing or stale source applicability
      // creates NO product values. All rows use canonical alias and unit gates.
      const { data: receipt, error: carryError } = await client.rpc('s27f_run_verified_carryover', {
        p_product_id: 1236,
        p_fusion_run_id: job.input.specCarryoverFusionRunId,
        p_dry_run: false,
      });
      if (carryError) throw new Error('S27F_CARRYOVER_BATCH_FAILED');
      const status = typeof receipt?.status === 'string' ? receipt.status : 'UNEXPECTED';
      if (!['PROCESSED', 'SOURCE_ATTESTATION_REQUIRED'].includes(status))
        throw new Error('S27F_CARRYOVER_RECEIPT_INVALID');
      const { error: runError } = await client.from('agent_runs').insert({
        id: job.id,
        agent_type: 'SPEC_INTELLIGENCE',
        status: 'COMPLETED',
        market: 'BR',
        brand: 'Ford',
        provider: 'deterministic',
        run_mode: 'SOURCE_VALIDITY_CARRYOVER_APPLICATION',
        schema_version: 'S27F-VALIDITY-CARRYOVER.1',
        started_at: job.created_at,
        completed_at: new Date().toISOString(),
        input: { productId: 1236, sourceFusionRunId: job.input.specCarryoverFusionRunId },
        summary: {
          receipt,
          aiCalls: 0,
          estimatedCostUsd: 0,
          policy: 'VERIFIED_SOURCE_VALIDITY_WITH_GENERATION_AND_SPEC_EVENTS',
        },
        config_snapshot: { qaOnly: true, sourceScopeApprovalRequired: true },
      });
      if (runError) {
        console.error('[s27f] audit run persist unavailable; receipts remain in DB', job.id);
        await completeWithoutRun(job.id);
      } else await complete(job.id, job.id);
      await journal('SUCCESS', job.id);
      log('S27F source validity carryover: ' + JSON.stringify({ status, runId: job.id }));
      return;
    }
    if (job.input.specApprovedAliasFindingId) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        job.brand !== 'Ford' ||
        !/^[-a-f0-9]{36}$/iu.test(job.input.specApprovedAliasFindingId)
      )
        throw new Error('S27E_ALIAS_AUTO_QA_SCOPE_INVALID');
      // The service-role-only SQL function independently checks version,
      // PDF+HTML evidence, alias decision, exact type/unit and existing values.
      const { data: receipt, error: commitError } = await client.rpc(
        's27e_auto_apply_approved_spec_alias',
        { p_finding: job.input.specApprovedAliasFindingId },
      );
      if (commitError) throw new Error('S27E_ALIAS_AUTO_ATOMIC_COMMIT_FAILED');
      const status = typeof receipt?.status === 'string' ? receipt.status : 'UNEXPECTED';
      if (
        ![
          'AUTO_APPLIED',
          'SKIP_ALREADY_APPLIED',
          'SKIP_REVIEW_ALREADY_RESOLVED',
          'REVIEW_REQUIRED',
        ].includes(status)
      )
        throw new Error('S27E_ALIAS_AUTO_INVALID_RECEIPT');
      const { error: runError } = await client.from('agent_runs').insert({
        id: job.id,
        agent_type: 'SPEC_INTELLIGENCE',
        status: 'COMPLETED',
        market: 'BR',
        brand: 'Ford',
        provider: 'deterministic',
        run_mode: 'APPROVED_ALIAS_AUTO_APPLICATION',
        schema_version: 'S27E-ALIAS-AUTO.1',
        started_at: job.created_at,
        completed_at: new Date().toISOString(),
        input: { findingId: job.input.specApprovedAliasFindingId },
        summary: {
          receipt,
          aiCalls: 0,
          estimatedCostUsd: 0,
          operatorApprovedAliasRequired: true,
          sourceQualityRequired: 'CORROBORATED',
        },
        config_snapshot: { qaOnly: true, verifiedSourceOnly: true },
      });
      if (runError) {
        // The DB transaction already committed or intentionally abstained.
        // Never mislabel a committed value as a failed job or retry payment.
        console.error('[s27e] journal run unavailable; atomic receipt is authoritative', job.id);
        await completeWithoutRun(job.id);
        await journal('SUCCESS', job.id);
        return;
      }
      await complete(job.id, job.id);
      await journal('SUCCESS', job.id);
      log('S27E approved alias auto-apply: ' + JSON.stringify({ status, runId: job.id }));
      return;
    }
    if (job.input.xlsAliasReusePreviewOnly === true) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        job.brand !== 'Ford' ||
        job.input.xlsMatrixProductId !== 1236 ||
        !job.input.xlsAliasReuseFusionRunId
      )
        throw new Error('S27E_ALIAS_REUSE_QA_SCOPE_INVALID');
      const result = await runFordXlsAliasReusePreview27({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        productId: 1236,
        fusionRunId: job.input.xlsAliasReuseFusionRunId,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('S27E approved-alias QA dry run: ' + JSON.stringify(result));
      return;
    }
    if (job.input.xlsReviewPreviewOnly === true) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.market !== 'BR' ||
        job.brand !== 'Ford' ||
        job.input.xlsMatrixProductId !== 1236 ||
        !job.input.xlsReviewFusionRunId
      )
        throw new Error('FORD_S27D_REVIEW_QA_SCOPE_DENIED');
      const result = await previewFordXlsCanonicalReview27({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        productId: 1236,
        fusionRunId: job.input.xlsReviewFusionRunId,
      });
      // Automatic safe dispatch: previously approved aliases take the worker
      // path, while unknown/ambiguous mappings enter the human review queue.
      // The DB staging function rechecks source identity and deduplicates by
      // fusion-run + row; its trigger only enqueues, never applies a value.
      const { data: staging, error: stagingError } = await client.rpc(
        's27e_stage_spec_alias_or_review',
        { p_preview_run: result.runId },
      );
      if (stagingError) throw new Error('S27E_ALIAS_REUSE_STAGE_FAILED');
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Ford XLS canonical reuse / review stage: ' + JSON.stringify({ result, staging }));
      return;
    }
    if (job.input.xlsFusionOnly === true) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.brand !== 'Ford' ||
        job.market !== 'BR' ||
        job.input.xlsMatrixProductId !== 1236 ||
        !job.input.xlsFusionPdfRunId
      )
        throw new Error('FORD_XLS_FUSION_QA_SCOPE_DENIED');
      const result = await reconcileFordXls2027Qa27({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        productId: job.input.xlsMatrixProductId,
        pdfRunId: job.input.xlsFusionPdfRunId,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Ford XLS MY2027 PDF/HTML review fusion: ' + JSON.stringify(result));
      return;
    }
    if (job.input.xlsCoordinateProbeOnly === true) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.brand !== 'Ford' ||
        job.market !== 'BR' ||
        job.input.xlsMatrixProductId !== 1236
      )
        throw new Error('FORD_XLS_GEOMETRY_QA_SCOPE_DENIED');
      const result = await runFordXlsCoordinateProbe27({
        db: client,
        jobId: job.id,
        createdAt: job.created_at,
        productId: job.input.xlsMatrixProductId,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Ford XLS zero-AI geometry: ' + JSON.stringify(result));
      return;
    }
    if (job.input.xlsMatrixStageOnly === true) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.brand !== 'Ford' ||
        job.market !== 'BR' ||
        job.input.xlsMatrixProductId !== 1236 ||
        !env.OPENAI_SPEC_AGENT_API_KEY?.trim()
      )
        throw new Error('FORD_XLS_MATRIX_QA_SCOPE_DENIED');
      const reservation = await reserveAgentPilotBudget(
        client as unknown as AgentBudgetClient,
        job,
      );
      try {
        const result = await stageFordRangerXlsMatrix27({
          db: client,
          jobId: job.id,
          jobCreatedAt: job.created_at,
          productId: job.input.xlsMatrixProductId,
          apiKey: env.OPENAI_SPEC_AGENT_API_KEY,
        });
        await complete(job.id, result.runId);
        await journal('SUCCESS', result.runId);
        log('Ford XLS exact-column matrix staged for review: ' + JSON.stringify(result));
      } finally {
        await finishAgentPilotBudget(client as unknown as AgentBudgetClient, reservation);
      }
      return;
    }
    if (job.input.sourceAuditOnly === true) {
      if (
        env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
        job.brand !== 'Ford' ||
        job.market !== 'BR' ||
        job.input.sourceAuditProductId !== 1236
      )
        throw new Error('FORD_XLS_AUDIT_QA_SCOPE_DENIED');
      const result = await auditFordXls2027SourceJob({
        db: client,
        runId: job.id,
        createdAt: job.created_at,
        productId: job.input.sourceAuditProductId,
      });
      await complete(job.id, result.runId);
      await journal('SUCCESS', result.runId);
      log('Ford XLS MY source audit only: ' + JSON.stringify(result));
      return;
    }
    const vocabulary = Boolean(job.input.vocabularySourceRunId && job.input.vocabularyPdfUrl);
    const attested = Boolean(job.input.supervisedSpecSnapshot);
    const pdf = Boolean(job.input.supervisedPdfSource);
    if (
      env.QA_SUPERVISED_SPEC_ENABLED !== '1' ||
      job.market !== 'BR' ||
      job.brand.toUpperCase() !== 'FORD' ||
      Number(vocabulary) + Number(attested) + Number(pdf) !== 1
    )
      throw new Error('SPEC_SUPERVISED_DISABLED_OR_SOURCE_MISSING');
    const paidSpec = vocabulary || pdf;
    if (paidSpec && !env.OPENAI_SPEC_AGENT_API_KEY?.trim())
      throw new Error('SPEC_DEDICATED_KEY_REQUIRED');
    const specReservation = paidSpec
      ? await reserveAgentPilotBudget(client as unknown as AgentBudgetClient, job)
      : null;
    try {
      if (vocabulary) {
        const r = await runFordSpecVocabularyJob({
          jobId: job.id,
          jobCreatedAt: job.created_at,
          market: job.market,
          brand: job.brand,
          db: client,
          sourceRunId: job.input.vocabularySourceRunId!,
          pdfUrl: job.input.vocabularyPdfUrl!,
          apiKey: env.OPENAI_SPEC_AGENT_API_KEY!,
        });
        await complete(job.id, r.runId);
        await journal('SUCCESS', r.runId);
        log('Spec vocabulary review-only: ' + JSON.stringify(r));
      } else {
        const r = pdf
          ? await runSupervisedFordPdfJob({
              jobId: job.id,
              jobCreatedAt: job.created_at,
              market: job.market,
              brand: job.brand,
              source: job.input.supervisedPdfSource!,
              db: client,
              apiKey: env.OPENAI_SPEC_AGENT_API_KEY!,
            })
          : await runSupervisedFordSpecJob({
              jobId: job.id,
              jobCreatedAt: job.created_at,
              market: job.market,
              brand: job.brand,
              snapshot: job.input.supervisedSpecSnapshot!,
              db: client,
            });
        await complete(job.id, r.runId);
        await journal('SUCCESS', r.runId);
        log('Spec review-only: ' + JSON.stringify(r));
      }
    } finally {
      if (specReservation)
        await finishAgentPilotBudget(client as unknown as AgentBudgetClient, specReservation);
    }
    return;
  }

  // A non-reserved paid job never reaches any OpenAI CLI. The entire USD 2
  // reservation is held until independent reconciliation of real provider usage.
  const paid = needsAgentBudget(job, env);
  const boundedCompact =
    job.job_type === 'PRICE_INTELLIGENCE' &&
    job.input.provider === 'compact-match' &&
    (env.QA_S28_BUDGET_CONTROL === '1' ||
      (job.input.priceBatchApproval !== undefined && job.input.frozenPrice !== undefined));
  const sourceFirstEnvelope = validatePriceExecutionMode(job.input, boundedCompact);
  let reservation =
    paid && !boundedCompact
      ? await reserveAgentPilotBudget(client as unknown as AgentBudgetClient, job)
      : null;
  try {
    let code: number = 1;
    if (job.job_type === 'MMV_DISCOVERY') {
      code = await runNewProductCheckCli(
        [
          '--brand',
          job.brand,
          '--provider',
          'openai',
          '--persist-findings',
          ...(job.input.marketReconcile ? ['--market-reconcile'] : []),
          ...(job.input.marketModel ? ['--market-model', job.input.marketModel] : []),
          ...(job.input.shadowConnectorRunId
            ? ['--shadow-connector-run-id', job.input.shadowConnectorRunId]
            : []),
        ],
        env,
        log,
        repositoryRoot,
      );
    } else if (job.job_type === 'FIPE_DISCOVERY') {
      if (job.input.s28Planner?.origin === 'S28B_BRAND_PLANNER') {
        const { data: allowed, error } = await client.rpc('qa_s28b_can_start_fipe', {
          p_job: job.id,
        });
        if (error || allowed !== true) throw new Error('PLANNER_FIPE_NOT_CURRENT');
      }
      const fipeStarted = new Date().toISOString();
      const fipeRunId = randomUUID();
      const fipe =
        job.input.fipeInvestigation && job.input.mmvId
          ? await runFipeManualInvestigation(
              env,
              { brand: job.brand, mmvId: job.input.mmvId, ...job.input.fipeInvestigation },
              log,
            )
          : await runFipePilot(env, log, {
              brand: job.brand,
              mmvId: job.input.mmvId,
            });
      const { error: fipeRunErr } = await client.from('agent_runs').insert({
        id: fipeRunId,
        agent_type: 'FIPE_DISCOVERY',
        status: 'COMPLETED',
        brand: job.brand,
        market: job.market,
        provider: 'parallelum-v2',
        run_mode: 'CANONICAL_FIPE_MAPPING',
        schema_version: 'FIPE-1',
        started_at: fipeStarted,
        completed_at: new Date().toISOString(),
        input: {
          jobId: job.id,
          mmvId: job.input.mmvId ?? null,
          fipeInvestigation: job.input.fipeInvestigation ?? null,
        },
        summary: {
          requests: fipe.requests,
          requestRetries: fipe.requestRetries,
          candidatesObserved: fipe.candidateCount,
          valuationsObserved: fipe.valuationCount,
          targets: fipe.targets,
          ...('outcome' in fipe && 'reason' in fipe
            ? { outcome: fipe.outcome, reason: fipe.reason, officialValidated: false }
            : {}),
          aiCalls: 0,
          estimatedCostUsd: 0,
        },
      });
      if (fipeRunErr) throw new Error('FIPE_AGENT_RUN_PERSIST_FAILED');
      const { data: reviewRun, error: stageErr } = await client.rpc(
        'qa_stage_fipe_review_findings',
        { p_brand: job.brand },
      );
      if (stageErr) throw new Error('FIPE_REVIEW_STAGING_FAILED');
      await complete(job.id, fipeRunId);
      await journal('SUCCESS', fipeRunId);
      log('FIPE: ' + JSON.stringify({ runId: fipeRunId, reviewRun, ...fipe }));
      // Semiautonomous QA: paid MY is permitted only when both the explicit
      // job flag AND operator-controlled environment gate are enabled.
      // The DB dispatcher independently rechecks all FIPE/MY blockers.
      if (job.input.allowMyFallback === true && env.QA_SEMIAUTONOMOUS_MY_ENABLED === '1') {
        const { data: dispatch, error: dispatchError } = await client.rpc('qa_dispatch_fipe_my', {
          p_brand: job.brand,
          p_mmv_id: job.input.mmvId ?? null,
          p_allow_paid_my: true,
        });
        if (dispatchError) {
          console.error('[agent-worker] FIPE-MY eligible dispatch failed', job.id);
        } else log('FIPE-MY eligible dispatch: ' + JSON.stringify(dispatch));
      }
      return;
    } else if (job.job_type === 'PRODUCT_YEAR' && job.input.benchmarkModel) {
      if (!job.input.benchmarkVersion) throw new Error('MY_BENCHMARK_VERSION_REQUIRED');
      await runMyLaunchBenchmark(
        {
          id: job.id,
          brand: job.brand,
          model: job.input.benchmarkModel,
          version: job.input.benchmarkVersion,
        },
        env,
        log,
      );
      await completeWithoutRun(job.id);
      return;
    } else if (job.job_type === 'PRODUCT_YEAR') {
      const runId =
        job.input.provider === 'reused-evidence'
          ? await runModelYearReuseJob(job.id, env, (bundle) =>
              preserveExecution(bundle, 'agentRecoveryBundle'),
            )
          : await runModelYearJob(job, env, log);
      if (!runId) {
        await completeWithoutRun(job.id);
        return;
      }
      await complete(job.id, runId);
      await journal('SUCCESS', runId);
      if (job.input.provider === 'reused-evidence') {
        const next = await new ModelYearReuseSupabaseAdapter(client).reassess(job.id);
        log('Dependency reassessment: ' + JSON.stringify(next));
      }
      return;
    } else if (job.job_type === 'PRICE_INTELLIGENCE') {
      if (job.input.priceDirectProbe === true) {
        if (job.brand !== 'GWM' || job.market !== 'BR')
          throw new Error('PRICE_PROBE_SCOPE_INVALID');
        const probe = await runOra5PriceProbe(
          log,
          job.input.priceProbeModel === 'WEY07' ? 'WEY07' : 'ORA5',
        );
        const { error: probeError } = await client
          .from('agent_jobs')
          .update({ input: { ...job.input, priceDirectProbeResult: probe } })
          .eq('id', job.id);
        if (probeError) throw new Error('PRICE_PROBE_RESULT_PERSIST_FAILED');
        await completeWithoutRun(job.id);
        return;
      }
      // The Price CLI persists an immutable run/finding bundle, consumed by the
      // shared Reviews inbox. Never run against an unexpected market.
      if (job.market !== 'BR') throw new Error('PRICE_MARKET_UNSUPPORTED');
      const compactRequested = job.input.provider === 'compact-match';
      const priceAiRequested = job.input.provider === 'openai' || compactRequested;
      // An explicit paid Price job cannot silently downgrade to deterministic
      // or borrow a generic/other-agent key.
      const priceEnv = compactRequested
        ? {
            ...env,
            PRICE_AGENT_LLM_ENABLED: '0',
            PRICE_AGENT_COMPACT_MATCH_ENABLED: '1',
            PRICE_AGENT_HARD_COST_CAP_USD: '0.03',
          }
        : priceAiRequested
          ? {
              ...env,
              PRICE_AGENT_COMPACT_MATCH_ENABLED: '0',
              PRICE_AGENT_LLM_ENABLED: '1',
              PRICE_AGENT_HARD_COST_CAP_USD: '2',
            }
          : {
              ...env,
              PRICE_AGENT_COMPACT_MATCH_ENABLED: '0',
              PRICE_AGENT_LLM_ENABLED: '0',
              PRICE_AGENT_HARD_COST_CAP_USD: '2',
            };
      let compactExecution: CompactPriceExecution | undefined;
      if (boundedCompact) {
        if (!/^[a-f0-9]{64}$/u.test(job.input.expectedRequestHash ?? ''))
          throw Error('COST_PREVIEW_HASH_REQUIRED');
        if (
          env.APP_ENV !== 'qa' ||
          env.SUPABASE_URL !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co' ||
          !job.claimed_at
        )
          throw Error('COST_JOB_LEASE_INVALID');
        const { data, error } = await client
          .from('qa_execution_policy_revisions')
          .select('version,mode,paused,profiles')
          .order('version', { ascending: false })
          .limit(1)
          .single();
        if (error || !data || data.paused || data.mode !== 'SUPERVISED')
          throw Error('COST_POLICY_NOT_ACTIVE');
        const frozen = job.input.frozenPrice;
        if (
          frozen !== undefined &&
          (!frozen ||
            typeof frozen.wire !== 'string' ||
            typeof frozen.productId !== 'string' ||
            typeof frozen.mmvId !== 'string' ||
            typeof frozen.model !== 'string' ||
            typeof frozen.version !== 'string' ||
            !Number.isSafeInteger(frozen.modelYear) ||
            frozen.policyRevision !== Number(data.version))
        ) {
          throw Error('COST_FROZEN_PRICE_SCOPE_MISMATCH');
        }
        if (frozen) {
          const { data: receipt, error: receiptError } = await client.rpc(
            'qa_s28b_stage_proposal',
            {
              p_agent: 'PRICE_INTELLIGENCE',
              p_brand: job.brand,
              p_handoff: null,
              p_target: {
                productId: frozen.productId,
                mmvId: frozen.mmvId,
                modelYear: frozen.modelYear,
                model: frozen.model,
                version: frozen.version,
              },
            },
          );
          if (
            receiptError ||
            receipt?.eligibility !== true ||
            receipt.reason !== 'PRICE_COMPACT_PERMIT_REQUIRED' ||
            receipt.evidenceVersion !== frozen.evidenceVersion
          ) {
            throw Error('COST_FROZEN_PRICE_SCOPE_MISMATCH');
          }
        }
        const profile = data.profiles?.priceCompact;
        if (
          !profile ||
          profile.model !== 'gpt-5.6-luna' ||
          profile.inputUsdPerMillion < 1 ||
          profile.outputUsdPerMillion < 2.4 ||
          profile.marginBasisPoints !== 2000 ||
          profile.inputTokens !== 20000 ||
          profile.outputTokens !== 1100 ||
          profile.maximumUsd > 0.03
        )
          throw Error('COST_EXECUTION_POLICY_INVALID');
        currentPriceDiagnostics()?.request(profile.model, job.input.expectedRequestHash!);
        compactExecution = {
          expectedRequestHash: job.input.expectedRequestHash,
          frozen,
          scope: { jobId: job.id, agent: job.job_type, target: job.market + ':' + job.brand },
          policy: { ...profile, version: Number(data.version) },
          authorize: async (evidence) => {
            const { data: ticket, error: admitError } = await client.rpc(
              'qa_s28_admit_compact_request',
              {
                p_job: job.id,
                p_claimed: job.claimed_at,
                p_version: evidence.version,
                p_hash: evidence.requestHash,
                p_model: evidence.model,
                p_input: evidence.inputTokens,
                p_output: evidence.outputTokens,
                p_usd: evidence.maximumUsd,
              },
            );
            if (admitError || !ticket?.id) throw Error(ticket?.blocked ?? 'COST_ADMISSION_FAILED');
            reservation = {
              id: ticket.id,
              budgetKey: '',
              reservedUsd: Number(ticket.reservedUsd),
              jobId: job.id,
            };
          },
          recordReceipt: () => preserveExecution(),
        };
      }
      code = await runPriceCli(
        [
          '--brand',
          job.brand,
          job.input.priceAuditOnly === true ? '--audit-only' : '--persist-findings',
          ...(job.input.shadowConnectorRunId
            ? ['--shadow-connector-run-id', job.input.shadowConnectorRunId]
            : []),
        ],
        priceEnv,
        log,
        repositoryRoot,
        { compactExecution, sourceFirstEnvelope, preserveBundle: preserveExecution },
      );
    } else if (job.job_type === 'SOURCE_MONITOR') {
      if (!job.claimed_at) throw Error('SOURCE_MONITOR_CLAIM_REQUIRED');
      if (job.input.provider === 'commercial-source') {
        const receipt = await investigateCommercialSources(client, job.id, job.claimed_at);
        console.log('[commercial-source]', job.id, JSON.stringify(receipt));
        console.log(
          '[commercial-review-postflight]',
          job.id,
          JSON.stringify(
            await completeAndReassessCommercial(
              () => completeWithoutRun(job.id),
              () => refreshCommercialPriceProofs(client, null, commercialPdfText),
            ),
          ),
        );
        return;
      }
      const observed: unknown[] = [];
      const persistMonitor = async (result: unknown) => {
        const input = { ...job.input, sourceMonitorReceipt: result };
        await new PriceAgentSupabaseTelemetry(client).persistJobExecution(
          job.id,
          job.claimed_at!,
          input,
        );
        job.input = input;
      };
      const result = await monitorBrandSources(client, job.brand, job.market, {
        sourceUrls: job.input.sourceMonitorUrls,
        watcherModel: job.input.watcherVersionLead?.model,
        onObservation: async (receipt) => {
          observed.push(receipt);
          await persistMonitor({ status: 'OBSERVING', receipts: observed });
        },
      });
      await persistMonitor({
        status: 'PERSISTED',
        ...result,
        downstream:
          result.changed > 0
            ? 'CHANGE_EVENTS_PENDING_HANDOFF'
            : result.baselined > 0
              ? 'BASELINE_ONLY_NO_MMV_EXTRACTION'
              : 'NO_CONFIRMED_CHANGE',
        providerCalls: 0,
      });
      console.log('[source-monitor]', job.id, JSON.stringify(result));
      if (result.changed > 0) {
        const { data: enqueued, error } = await client.rpc('enqueue_ai_jobs_for_source_changes', {
          p_monitor_job_id: job.id,
          p_brand: job.brand,
          p_created_by: job.created_by,
          p_change_count: result.changed,
        });
        if (error) throw new Error('SOURCE_MONITOR_TRIGGER_FAILED');
        await persistMonitor({
          status: 'PERSISTED',
          ...result,
          providerCalls: 0,
          downstream:
            Number(enqueued) > 0
              ? 'DOWNSTREAM_MATERIALIZED'
              : 'SEMANTIC_EVENTS_AWAITING_ORCHESTRATOR',
          downstreamJobs: Number(enqueued ?? 0),
        });
      }
      await completeWithoutRun(job.id);
      return;
    } else if (job.job_type === 'BRAND_CONNECTOR') {
      code = await runBrandConnectorCli(
        [
          '--brand',
          job.brand,
          '--market',
          job.market,
          '--mode',
          job.input.mode ?? 'discover',
          '--provider',
          'openai',
          '--persist-findings',
        ],
        env,
        log,
        repositoryRoot,
      );
    } else {
      await fail(job.id, 'UNSUPPORTED_AGENT_JOB');
      return;
    }

    const runLine = logs.find((line) => line.startsWith('Run: '));
    const runId = runLine?.match(/^Run:\s+([0-9a-fA-F-]{36})(?:\s|$)/u)?.[1] ?? null;

    if (code !== 0 || !runId) {
      const code =
        logs.find(
          (line) =>
            line.startsWith('NEW_PRODUCT_CHECK_FAILED:') ||
            line.startsWith('BRAND_CONNECTOR_FAILED:') ||
            line.startsWith('Model Year run failed:') ||
            line.startsWith('PRICE_AGENT_FAILED'),
        ) ?? 'AGENT_JOB_EXECUTION_FAILED';
      if (currentPriceDiagnostics() && !currentPriceDiagnostics()!.snapshot().code)
        currentPriceDiagnostics()!.failure(Error(code));
      await fail(
        job.id,
        logs.find(
          (line) =>
            line.startsWith('NEW_PRODUCT_CHECK_FAILED:') ||
            line.startsWith('BRAND_CONNECTOR_FAILED:') ||
            line.startsWith('Model Year run failed:') ||
            line.startsWith('PRICE_AGENT_FAILED'),
        ) ?? 'AGENT_JOB_EXECUTION_FAILED',
      );
      await journal('FAILED', job.id, code);
      return;
    }
    currentPriceDiagnostics()?.stage('COMPLETE_JOB');
    await complete(job.id, runId);
    await journal('SUCCESS', runId);
    if (
      plannerToken.authority === 'V1' &&
      job.job_type === 'PRICE_INTELLIGENCE' &&
      job.input.provider === 'source-first'
    ) {
      try {
        log(
          'Dependency reassessment: ' +
            JSON.stringify(await new ModelYearReuseSupabaseAdapter(client).reassess(job.id)),
        );
      } catch {
        console.error('[agent-worker] completed Price dependency reassessment failed', job.id);
      }
    }

    if (
      plannerToken.authority === 'V1' &&
      job.job_type === 'MMV_DISCOVERY' &&
      !job.input.shadowConnectorRunId
    ) {
      // A completed brand-wide discovery only makes *approved canonical* MMVs
      // eligible for FIPE-first dispatch. Never queue paid MY directly.
      const { data: dispatch, error: dispatchError } = await client.rpc('qa_dispatch_fipe_my', {
        p_brand: job.brand,
        p_mmv_id: null,
        p_allow_paid_my: false,
      });
      if (dispatchError) {
        console.error('[agent-worker] QA FIPE-first dispatch failed', job.id);
      } else log('FIPE-first dispatch: ' + JSON.stringify(dispatch));
    }
  } finally {
    if (reservation) {
      try {
        // Token receipts contain estimates. Only confirmed financial evidence
        // can release unused admission capacity.
        await finishAgentPilotBudget(client as unknown as AgentBudgetClient, reservation);
      } catch {
        // Retain UNKNOWN whenever usage is incomplete; never release a reserve
        // using a guess or an unrelated agent's token receipt.
        console.error('[agent-worker] budget reservation requires reconciliation', job.id);
      }
    }
  }
}

const workerBoot = new Date().toISOString();
// One ledger reconciliation loop in the existing Worker. SQL retains the closed QA guard.
const shadow = new PlannerContinuousShadow(
  client,
  { boot: workerBoot, commit: env.RAILWAY_GIT_COMMIT_SHA ?? '' },
  (receipt) => console.info('[agent-worker] PLANNER_SHADOW', JSON.stringify(receipt)),
);
const ledgerCycle = new PlannerV2WorkerCycle(plannerToken, {
  reconcile: async () => {
    await shadow.tick();
    return { complete: shadow.complete };
  },
  ready: () => plannerV2.ready(),
  materialize: async (id, revision) => {
    const receipt = await plannerV2.materialize(id, revision);
    const admission =
      receipt.admission && typeof receipt.admission === 'object'
        ? (receipt.admission as Record<string, unknown>)
        : {};
    console.info(
      '[agent-worker] PLANNER_V2_ADMISSION',
      JSON.stringify({
        obligationId: id,
        revision,
        admitted: receipt.admitted === true,
        jobId: typeof receipt.jobId === 'string' ? receipt.jobId : null,
        reason:
          typeof admission.reason === 'string' && /^[A-Z0-9_]{1,100}$/u.test(admission.reason)
            ? admission.reason
            : null,
      }),
    );
    return receipt;
  },
});
// V1 keeps asynchronous metadata refresh; V2 serializes reconciliation/admission before claim.
if (plannerToken.authority === 'V1') {
  const timer = setInterval(() => {
    void ledgerCycle
      .tick()
      .catch(() => console.error('[agent-worker] SHADOW_RECONCILIATION_RETRY_REQUIRED'));
  }, 2000);
  timer.unref();
}
let runtimeHeartbeatAt = 0;
let recoveryPending = true;
console.log('[agent-worker] started');

let lastCommercialReassessment = 0;
for (;;) {
  try {
    if (plannerToken.authority === 'DRAINING') {
      if (Date.now() - runtimeHeartbeatAt > 60000) {
        console.info(
          '[agent-worker] PLANNER_DRAINING',
          JSON.stringify({
            epoch: plannerToken.epoch,
            admission: false,
            claim: false,
            providerCalls: 0,
          }),
        );
        runtimeHeartbeatAt = Date.now();
      }
      await sleep(2000);
      continue;
    }
    if (Date.now() - runtimeHeartbeatAt > 60000) {
      if (plannerToken.authority === 'V2') {
        await plannerV2.register(
          { boot: workerBoot, commit: env.RAILWAY_GIT_COMMIT_SHA ?? '' },
          Boolean(env.OPENAI_WATCHER_API_KEY?.trim()),
        );
      } else {
        await registerRuntimeWorker(client, workerBoot, env.RAILWAY_GIT_COMMIT_SHA ?? '');
        await registerEntitySourceResearch(client, workerBoot, env.RAILWAY_GIT_COMMIT_SHA ?? '');
        if (env.OPENAI_WATCHER_API_KEY?.trim()) {
          await registerWatcherWorker(client, workerBoot, env.RAILWAY_GIT_COMMIT_SHA ?? '');
        }
        await plannerV2.register(
          { boot: workerBoot, commit: env.RAILWAY_GIT_COMMIT_SHA ?? '' },
          Boolean(env.OPENAI_WATCHER_API_KEY?.trim()),
        );
      }
      runtimeHeartbeatAt = Date.now();
    }
    if (recoveryPending && plannerToken.authority === 'V1') {
      const result = await recoverQaBrand(client, workerBoot);
      if (result.status === 'WAITING') {
        await sleep(2000);
        continue;
      }
      recoveryPending = false;
      console.log('[agent-worker] recovery', result.status, result.jobId ?? '', result.runId ?? '');
    }
    if (plannerToken.authority === 'V2') await ledgerCycle.tick();
    const job = await claim();
    if (!job) {
      if (plannerToken.authority === 'V1' && Date.now() - lastCommercialReassessment > 60000) {
        lastCommercialReassessment = Date.now();
        console.log(
          '[commercial-review-retry]',
          JSON.stringify(
            await reassessCommercialReviews(() =>
              refreshCommercialPriceProofs(client, null, commercialPdfText),
            ),
          ),
        );
      }
      await sleep(2000);
      continue;
    }
    console.log('[agent-worker] claimed', job.id, job.brand);
    const priceDiagnostics = [
      'PRICE_INTELLIGENCE',
      'MMV_DISCOVERY',
      'BRAND_CONNECTOR',
      'PRODUCT_YEAR',
      'SPEC_INTELLIGENCE',
      'GENERATION_CLASSIFIER',
    ].includes(job.job_type)
      ? new PriceExecutionDiagnostics(job.id, randomUUID(), job.job_type)
      : null;
    try {
      const work = () =>
        withOpenAiScope(
          { agent: job.job_type, jobId: job.id, target: job.market + ':' + job.brand },
          async () => {
            const lease = leases.get(job.id);
            if (!lease) return execute(job);
            return executionScopes.run(lease, async () => {
              const timer = setInterval(() => {
                void plannerV2
                  .renew(job.id, lease.leaseToken, lease)
                  .catch(() =>
                    console.error('[agent-worker] PLANNER_V2_LEASE_RENEWAL_FAILED', job.id),
                  );
              }, 30000);
              try {
                return await execute(job);
              } finally {
                clearInterval(timer);
              }
            });
          },
        );
      try {
        await (priceDiagnostics ? withPriceDiagnostics(priceDiagnostics, work) : work());
      } finally {
        ledgerCycle.invalidate();
      }
    } catch (error) {
      const runtimeFailure = classifyRuntimeFailure(error);
      if (job.claimed_at) {
        try {
          const lease = leases.get(job.id);
          const record = () =>
            recordRuntimeFailure(client, job.id, job.claimed_at!, runtimeFailure);
          await (lease ? executionScopes.run(lease, record) : record());
        } catch {
          console.error('[agent-worker] runtime failure receipt unavailable', job.id);
        }
      }
      if (job.input.provider === 'flight-paid') {
        console.error('[agent-worker] financial reconciliation pending', job.id);
        continue;
      }
      const priceFailure = priceDiagnostics?.failure(error);
      if (priceFailure)
        console.error('[agent-worker] PRICE_DIAGNOSTIC', JSON.stringify(priceFailure));
      const budgetError =
        error instanceof Error &&
        [
          'COST_BUDGET_NOT_CONFIGURED',
          'COST_BUDGET_EXHAUSTED',
          'COST_INVALID_SCOPE',
          'COST_INVALID_RESERVATION',
          'COST_ADMISSION_FAILED',
        ].includes(error.message)
          ? error.message
          : null;
      // Preserve only allowlisted, non-sensitive FIPE failure codes so QA
      // pilots can distinguish rate limit, HTTP, identity, mapping and DB
      // failures. Never persist raw provider bodies or credentials.
      const fipeCode =
        job.job_type === 'FIPE_DISCOVERY' &&
        error instanceof Error &&
        /^FIPE_(?:[A-Z][A-Z0-9_]{2,80}|HTTP_[0-9]{3})$/u.test(error.message)
          ? error.message
          : null;
      // Persist only enumerated Ford matrix validation codes; never raw
      // model/provider responses or secrets. Distinguish source extraction
      // refusal from infrastructure failure in QA telemetry.
      const matrixCode =
        job.job_type === 'SPEC_INTELLIGENCE' &&
        job.input.xlsMatrixStageOnly === true &&
        error instanceof Error &&
        /^FORD_XLS_MATRIX_(?:INVALID_RESULT|INVALID_JSON|INCOMPLETE|CELL_INVALID|COLUMN_IDENTITY_UNVERIFIED|AVAILABILITY_MISMATCH|GOLDEN_ROW_MISMATCH|ROW_EVIDENCE_MISSING|SOURCE_INVALID|PDF_INVALID|USAGE_MISSING|BUDGET_EXCEEDED|RUN_PERSIST_FAILED|TARGET_NOT_CANONICAL)$/u.test(
          error.message,
        )
          ? error.message
          : null;
      const geometryCode =
        job.input.xlsCoordinateProbeOnly === true &&
        error instanceof Error &&
        [
          'FORD_PDF_BBOX_PAGE_UNREADABLE',
          'FORD_PDF_BBOX_DIMENSIONS_INVALID',
          'FORD_PDF_BBOX_WORD_INVALID',
          'FORD_PDF_BBOX_TOO_MANY_WORDS',
          'FORD_PDF_BBOX_TEXT_MISSING',
          'FORD_PDF_POPPLER_UNAVAILABLE',
          'FORD_PDF_POPPLER_TIMEOUT',
          'FORD_PDF_POPPLER_FAILED',
          'FORD_XLS_GEOMETRY_RUN_PERSIST_FAILED',
          'FORD_PDF_FETCH_FAILED',
        ].includes(error.message)
          ? error.message
          : null;
      const fusionCode =
        job.input.xlsFusionOnly === true &&
        error instanceof Error &&
        /^FORD_XLS_FUSION_[A-Z0-9_]{3,70}$/u.test(error.message)
          ? error.message
          : null;
      const reviewPreviewCode =
        job.input.xlsReviewPreviewOnly === true &&
        error instanceof Error &&
        /^FORD_S27D_REVIEW_[A-Z0-9_]{3,70}$/u.test(error.message)
          ? error.message
          : null;
      const aliasReuseCode =
        job.input.xlsAliasReusePreviewOnly === true &&
        error instanceof Error &&
        /^S27E_ALIAS_REUSE_[A-Z0-9_]{3,70}$/u.test(error.message)
          ? error.message
          : null;
      const validityCode =
        job.input.specCarryoverFusionRunId &&
        error instanceof Error &&
        /^S27F_CARRYOVER_[A-Z0-9_]{3,70}$/u.test(error.message)
          ? error.message
          : null;
      const aliasStageCode =
        job.input.xlsReviewPreviewOnly === true &&
        error instanceof Error &&
        error.message === 'S27E_ALIAS_REUSE_STAGE_FAILED'
          ? error.message
          : null;
      const aliasAutoCode =
        job.input.specApprovedAliasFindingId &&
        error instanceof Error &&
        /^S27E_ALIAS_AUTO_[A-Z0-9_]{3,70}$/u.test(error.message)
          ? error.message
          : null;
      const htmlSpecCode =
        job.input.officialLeapmotorHtmlSpecProductId === 1237 &&
        error instanceof Error &&
        /^SPEC_HTML_[A-Z0-9_]{3,85}$/u.test(error.message)
          ? error.message
          : null;
      const configuratorCode =
        job.input.leapmotorConfiguratorSpec &&
        error instanceof Error &&
        /^SPEC_CONFIG_[A-Z0-9_]{3,85}$/u.test(error.message)
          ? error.message
          : null;
      const specReplayCode =
        job.input.specDocumentSemanticReplayRunId &&
        error instanceof Error &&
        /^SPEC_REPLAY_[A-Z0-9_]{3,85}$/u.test(error.message)
          ? error.message
          : null;
      const inboxCode =
        (job.input.specDocumentInbox || job.input.specInboxConfiguratorReview) &&
        error instanceof Error &&
        /^SPEC_(?:INBOX|PDF|SUPERVISED)_[A-Z0-9_]{3,70}$/u.test(error.message)
          ? error.message
          : null;
      const failureCode =
        budgetError ??
        fipeCode ??
        matrixCode ??
        geometryCode ??
        fusionCode ??
        reviewPreviewCode ??
        aliasReuseCode ??
        aliasStageCode ??
        aliasAutoCode ??
        validityCode ??
        htmlSpecCode ??
        specReplayCode ??
        configuratorCode ??
        inboxCode ??
        runtimeFailure.code;
      console.error('[agent-worker] execution failed', job.id, failureCode);
      try {
        if (priceDiagnostics) {
          await withPriceDiagnostics(priceDiagnostics, () =>
            fail(job.id, priceFailure!.code ?? failureCode),
          );
        } else await fail(job.id, failureCode);
        try {
          await journalWorkerJob(client, {
            runId: job.id,
            jobType: job.job_type,
            brand: job.brand,
            startedAtMs: Date.now(),
            status: 'FAILED',
            failureCode,
          });
        } catch {
          console.error('[engineering] QA central failure logging unavailable', job.id);
        }
      } catch (failError) {
        console.error('[agent-worker] could not mark failed', job.id, failError);
      }
    } finally {
      leases.delete(job.id);
    }
  } catch (error) {
    console.error('[agent-worker] loop error', error);
    await sleep(5000);
  }
}
