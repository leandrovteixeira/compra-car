import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  BrandConnectorAgent,
  FixtureBrandConnectorResearchProvider,
  fixtureActiveConnector,
  builtInConnectorDefinitions,
  connectorText,
  connectorMarket,
  type BrandConnectorRepository,
  type BrandConnectorResearchProvider,
} from '@compra-car/core/agents';
import type { AgentPlatformRepository } from '@compra-car/core/agent-platform';
import { OpenAIBrandConnectorResearchProvider } from '@compra-car/adapter-openai';
import { redactSecrets } from './report-writer';
import { requireAgentOpenAiApiKey, agentOpenAiSecrets } from './agent-openai-credentials';
import { loadAgentEnvironment } from './agent-environment';
import { safeAgentFailure } from './agent-diagnostics';
import { recordAiUsage, estimateAiCostUsd } from './ai-usage';
import { withProductSourceExpansion } from './brand-product-source-expansion';
export function parseBrandConnectorArguments(args: readonly string[]) {
  const values = args[0] === '--' ? args.slice(1) : args,
    options = new Map<string, string>();
  let persistFindings = false;
  for (let i = 0; i < values.length; i++) {
    const name = values[i]!;
    if (name === '--persist-findings' && !persistFindings) {
      persistFindings = true;
      continue;
    }
    const value = values[++i];
    if (
      !['--brand', '--market', '--mode', '--provider', '--fixture-state'].includes(name) ||
      !value ||
      value.startsWith('--') ||
      options.has(name)
    )
      throw new Error('INVALID_CONNECTOR_ARGUMENTS');
    options.set(name, value);
  }
  const brand = connectorText(options.get('--brand'), 100),
    market = connectorMarket(options.get('--market') ?? 'BR'),
    mode = options.get('--mode'),
    provider = options.get('--provider'),
    fixtureState = options.get('--fixture-state') ?? 'healthy';
  if (
    (mode !== 'discover' && mode !== 'health-check') ||
    (provider !== 'fixture' && provider !== 'openai') ||
    !['healthy', 'drift'].includes(fixtureState) ||
    (provider !== 'fixture' && options.has('--fixture-state'))
  )
    throw new Error('INVALID_CONNECTOR_ARGUMENTS');
  return { brand, market, mode, provider, persistFindings, fixtureState } as const;
}
export async function runBrandConnectorCli(
  args: readonly string[],
  env: Readonly<Record<string, string | undefined>> = process.env,
  log: (message: string) => void = console.log,
  root = fileURLToPath(new URL('../../', import.meta.url)),
  dependencies: {
    repository?: BrandConnectorRepository;
    persistence?: Pick<AgentPlatformRepository, 'persistRunBundle'>;
    research?: BrandConnectorResearchProvider;
  } = {},
): Promise<number> {
  const openAiUsage = { current: null as null | { model: string; inputTokens: number; outputTokens: number; totalTokens: number; webSearchCount: number } };
  let usageScope: { brand: string; market: string } | null = null;
  let usageRecorded = false;
  const attemptId = randomUUID();
  try {
    const options = parseBrandConnectorArguments(args);
    env = await loadAgentEnvironment(root, env);
    usageScope = { brand: options.brand, market: options.market };
    if (options.provider === 'openai' && !dependencies.research) {
      requireAgentOpenAiApiKey(env, 'BRAND_CONNECTOR');
      if (!env.OPENAI_AGENT_MODEL?.trim()) throw new Error('OPENAI_AGENT_MODEL_REQUIRED');
    }
    let repository = dependencies.repository,
      persistence = dependencies.persistence;
    if (
      (options.provider === 'openai' && !repository) ||
      (options.persistFindings && !persistence)
    ) {
      if (!env.SUPABASE_URL?.trim() || !env.SUPABASE_SERVER_KEY?.trim())
        throw new Error('SUPABASE_AGENT_CONFIG_REQUIRED');
      const { AgentPlatformSupabaseAdapter, createLegacySupabaseClient } =
        await import('@compra-car/adapter-supabase');
      const { BrandConnectorSupabaseAdapter } =
        await import('@compra-car/adapter-supabase/brand-connectors');
      const client = createLegacySupabaseClient({
        url: env.SUPABASE_URL ?? '',
        serverKey: env.SUPABASE_SERVER_KEY ?? '',
      });
      repository ??= new BrandConnectorSupabaseAdapter(client);
      persistence ??= new AgentPlatformSupabaseAdapter(client);
    }
    const activeConnector =
      options.provider === 'fixture'
        ? options.mode === 'health-check'
          ? fixtureActiveConnector(
              builtInConnectorDefinitions().find(
                (d) => d.brand.toLowerCase() === options.brand.toLowerCase(),
              ),
            )
          : undefined
        : ((await repository!.getActiveConnector(options.brand, options.market)) ?? undefined);
    const activeIdentity =
      options.provider === 'openai' && repository
        ? await repository.resolveBrandIdentity(options.brand, options.market)
        : null;
    const research =
      dependencies.research ??
      (options.provider === 'fixture'
        ? new FixtureBrandConnectorResearchProvider(options.fixtureState === 'drift')
        : new OpenAIBrandConnectorResearchProvider({
            apiKey: requireAgentOpenAiApiKey(env, 'BRAND_CONNECTOR'),
            model: env.OPENAI_AGENT_MODEL ?? '',
            prompt: await readFile(
              resolve(root, 'docs/agents/prompts/brand-connector-agent-v1.md'),
              'utf8',
            ),
            onUsage: (usage) => {
              openAiUsage.current = usage;
            },
          }));
    // The paid research discovers official domains/indexes. A bounded, free
    // traversal then expands concrete product pages before the review proposal.
    const enrichedResearch = options.provider === 'openai'
      ? withProductSourceExpansion(research) : research;
    let providerCalls = 0;
    const baseBundle = await new BrandConnectorAgent({
      researchConnector: async (input) => {
        providerCalls++;
        return enrichedResearch.researchConnector(input);
      },
    }).run(
      {
        brand: options.brand,
        market: options.market,
        mode: options.mode,
        activeConnector,
        activeIdentity,
      },
      undefined,
      options.provider,
    );
    const metered = openAiUsage.current;
    const estimated = metered ? estimateAiCostUsd(metered, env) : null;
    const bundle = {
      ...baseBundle,
      run: {
        ...baseBundle.run,
        summary: {
          ...baseBundle.run.summary,
          aiCalls: metered ? 1 : 0,
          aiInputTokens: metered?.inputTokens ?? 0,
          aiOutputTokens: metered?.outputTokens ?? 0,
          aiWebSearches: metered?.webSearchCount ?? 0,
          aiModel: metered?.model ?? null,
          aiEstimatedCostUsd: estimated?.priced ? estimated.cost : null,
          aiCostEstimatePriced: estimated?.priced ?? !metered,
          // HTTP traversal uses ordinary requests. This does not claim
          // its network/compute cost is included in OpenAI token costs.
          aiCostScope: 'OpenAI API only; HTTP/network compute excluded',
        },
      },
    };
    const secrets = [...agentOpenAiSecrets(env),env.SUPABASE_SERVER_KEY ?? ''];
    const clean = JSON.parse(redactSecrets(JSON.stringify(bundle), secrets)) as typeof bundle;
    const finding = clean.findings[0]!.finding;
    const directory = resolve(root, '.local-reports/agents/brand-connector');
    await mkdir(directory, { recursive: true });
    await writeFile(
      resolve(directory, bundle.run.id + '.json'),
      JSON.stringify(clean, null, 2) + '\n',
    );
    // Local CLI diagnostics only. The existing usage ledger remains authoritative.
    const metrics = {
      schemaVersion: '22.5B',
      provider: options.provider,
      runId: clean.run.id,
      providerCalls,
      llmCalls: metered ? 1 : null,
      inputTokens: metered?.inputTokens ?? null,
      outputTokens: metered?.outputTokens ?? null,
      webSearchCount: metered?.webSearchCount ?? null,
      estimatedCostUsd: clean.run.summary.aiEstimatedCostUsd,
    };
    await writeFile(
      resolve(directory, clean.run.id + '.telemetry.json'),
      JSON.stringify(metrics, null, 2) + '\n',
    );
    if (options.mode === 'health-check') {
      // A connector definition alone is not a fresh source verification.
      await writeFile(
        resolve(directory, clean.run.id + '.engineering-shadow.json'),
        JSON.stringify({
          ...metrics,
          reuseEligible: false,
          llmCallsAvoided: 0,
          sourceFreshnessVerified: false,
        }, null, 2) + '\n',
      );
    }
    const cell = (value: unknown) => String(value ?? '').replace(/[<>\[\]|\r\n]/gu, ' ');
    await writeFile(
      resolve(directory, bundle.run.id + '.md'),
      [
        '# Brand Connector',
        '',
        'Brand: ' + cell(clean.run.brand),
        'Market: ' + cell(clean.run.market),
        'Observed manufacturer label: ' + cell(finding.payload.observedBrandLabel),
        'Mode: ' + options.mode,
        'Provider: ' +
          options.provider +
          (options.provider === 'fixture' ? ' (sintético; não é pesquisa real)' : ''),
        'Finding: ' + finding.findingType,
        'Confidence: ' + finding.confidence,
        '',
        'Candidate domains: ' + cell(finding.payload.candidateDomains),
        'Sources: ' + cell(finding.payload.sourceCoverage),
        'Source inventory: ' + cell(finding.payload.sourceInventory),
        'AI calls: ' + cell(clean.run.summary.aiCalls),
        'AI token input/output: ' + cell(clean.run.summary.aiInputTokens) +
          ' / ' + cell(clean.run.summary.aiOutputTokens),
        'AI web search calls: ' + cell(clean.run.summary.aiWebSearches),
        'AI estimated cost USD: ' + cell(clean.run.summary.aiEstimatedCostUsd),
        'HTTP source crawl: ' + cell(finding.payload.sourceCrawlTelemetry),

        '',
        ...(finding.payload.sourceEntries
          ? (finding.payload.sourceEntries as unknown as { type: string; url: string; notes?: string }[]).map(
              (e) => '- ' + cell(e.type) + ': ' + cell(e.url) + (e.notes ? ' — ' + cell(e.notes) : ''),
            )
          : []),
        '',
        'Warnings: ' + cell(finding.payload.warnings),
        cell(finding.summary),
        '',
        'Accept não ativa. Ativação exige ação administrativa separada.',
        '',
      ].join('\n'),
    );
    if (options.persistFindings) await persistence!.persistRunBundle(clean);
    if (options.provider === 'openai' && openAiUsage.current) {
      const { createLegacySupabaseClient } = await import('@compra-car/adapter-supabase');
      await recordAiUsage(
        createLegacySupabaseClient({
          url: env.SUPABASE_URL!,
          serverKey: env.SUPABASE_SERVER_KEY!,
        }),
        {
          // Link a persisted run only after the persistence transaction commits.
          runId: options.persistFindings ? bundle.run.id : null,
          intendedRunId: bundle.run.id,
          agentType: 'BRAND_CONNECTOR',
          market: options.market,
          brand: options.brand,
          provider: 'openai',
          model: openAiUsage.current.model,
          inputTokens: openAiUsage.current.inputTokens,
          outputTokens: openAiUsage.current.outputTokens,
          totalTokens: openAiUsage.current.totalTokens,
          webSearchCount: openAiUsage.current.webSearchCount,
          reason: 'BRAND_CONNECTOR_RESEARCH',
        },
        env,
      );
      usageRecorded = true;
    }
    log(
      'Run: ' +
        bundle.run.id +
        ' | ' +
        finding.findingType +
        ' | Reports: .local-reports/agents/brand-connector/' +
        bundle.run.id +
        '.{json,md}',
    );
    return 0;
  } catch (error) {
    // Record incomplete OpenAI attempts as orphan-safe usage receipts.
    // No agent run exists yet and the provider may still have billed tokens.
    if (usageScope && openAiUsage.current && !usageRecorded &&
        env.SUPABASE_URL?.trim() && env.SUPABASE_SERVER_KEY?.trim()) {
      try {
        const { createLegacySupabaseClient } = await import('@compra-car/adapter-supabase');
        await recordAiUsage(
          createLegacySupabaseClient({url:env.SUPABASE_URL,serverKey:env.SUPABASE_SERVER_KEY}),
          {
            runId:null,
            intendedRunId:attemptId,
            agentType:'BRAND_CONNECTOR',
            market:usageScope.market,
            brand:usageScope.brand,
            provider:'openai',
            model:openAiUsage.current.model,
            inputTokens:openAiUsage.current.inputTokens,
            outputTokens:openAiUsage.current.outputTokens,
            totalTokens:openAiUsage.current.totalTokens,
            webSearchCount:openAiUsage.current.webSearchCount,
            reason:'BRAND_CONNECTOR_FAILED_ATTEMPT',
          },
          env,
        );
      } catch { /* never replace the original failure with telemetry errors */ }
    }
    log(safeAgentFailure('BRAND_CONNECTOR_FAILED', error));
    return 1;
  }
}
