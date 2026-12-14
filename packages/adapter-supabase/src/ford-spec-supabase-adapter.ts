import type { SupabaseClient } from '@supabase/supabase-js';
import { createHash, randomUUID } from 'node:crypto';
import {
  canonicalAgentJson,
  type AgentObject,
  type AgentRunBundle,
} from '@compra-car/core/agent-platform';
import { fordDocumentManifest, type FordDocumentManifest } from '@compra-car/core/agents';
import { AgentPlatformSupabaseAdapter } from './agent-platform-supabase-adapter';
import { BrandMmvHandoffSupabaseAdapter } from './brand-mmv-handoff-supabase-adapter';

export class FordSpecSupabaseAdapter {
  constructor(private readonly db: SupabaseClient) {}
  async priceTargets() {
    const { data, error } = await this.db
      .from('products')
      .select('id,brand,model,version,model_year,mmv_id')
      .eq('brand', 'Ford')
      .eq('is_active', true)
      .not('mmv_id', 'is', null);
    if (error || !data) throw Error('FORD_PRICE_CATALOG_UNAVAILABLE');
    const targets = [];
    for (const p of data) {
      const { data: scope, error: failure } = await this.db.rpc('qa_s28b_stage_proposal', {
        p_agent: 'PRICE_INTELLIGENCE',
        p_brand: 'Ford',
        p_target: {
          mmvId: p.mmv_id,
          productId: String(p.id),
          model: p.model,
          version: p.version,
          modelYear: p.model_year,
        },
        p_handoff: null,
      });
      if (failure) throw Error('FORD_PRICE_PROPOSAL_UNAVAILABLE');
      if (scope?.eligibility === true) targets.push(p);
    }
    return targets;
  }
  async priceEntry(target: AgentObject, observation: AgentObject) {
    const { data: scope, error } = await this.db.rpc('qa_s28b_stage_proposal', {
      p_agent: 'PRICE_INTELLIGENCE',
      p_brand: 'Ford',
      p_target: target,
      p_handoff: null,
    });
    if (error || scope?.eligibility !== true) throw Error('FORD_PRICE_DEPENDENCY_BLOCKED');
    const wire = canonicalAgentJson({
      kind: 'PRICE_SOURCE_FIRST',
      brand: 'Ford',
      market: 'BR',
      target,
      maximumUsd: 0,
      maximumProviderCalls: 0,
      observation,
    });
    return {
      agent: 'PRICE_INTELLIGENCE',
      mmvId: target.mmvId,
      target,
      evidenceVersion: String(scope.evidenceVersion),
      wire,
      hash: createHash('sha256').update(wire).digest('hex'),
    };
  }
  async products() {
    const { data, error } = await this.db
      .from('products')
      .select('id,brand,model,version,model_year,mmv_id')
      .eq('brand', 'Ford')
      .eq('is_active', true)
      .not('mmv_id', 'is', null);
    if (error || !data) throw Error('FORD_SPEC_PRODUCTS_UNAVAILABLE');
    return data.filter((p) => fordDocumentManifest(p.model, p.version, p.model_year));
  }
  async existingSource(productId: number, sha256: string) {
    const { data, error } = await this.db
      .from('agent_spec_source_validities')
      .select('id,applicability_evidence,source_run_id')
      .eq('brand', 'Ford')
      .eq('status', 'VERIFIED')
      .eq('source_scope_sha256', sha256);
    if (error) throw Error('FORD_SPEC_SOURCE_READ_FAILED');
    return data?.find((v) => v.applicability_evidence?.productId === productId) ?? null;
  }
  async stage(
    product: { id: number; model: string; version: string; model_year: number; mmv_id: string },
    manifest: FordDocumentManifest,
    html: string,
  ) {
    const prior = await this.existingSource(product.id, manifest.pdfSha256);
    if (prior)
      return { sourceValidityId: prior.id, sourceRunId: prior.source_run_id, reused: true };
    const htmlSha256 = createHash('sha256').update(html).digest('hex');
    const snapshotId = await new BrandMmvHandoffSupabaseAdapter(this.db).snapshot({
      url: manifest.htmlUrl,
      type: 'MODEL_PAGE',
      httpStatus: 200,
      sha256: htmlSha256,
      normalizedSha256: htmlSha256,
      bytes: Buffer.byteLength(html),
      brandIdentityId: null,
    });
    const id = randomUUID(),
      now = new Date().toISOString();
    const snapshot = {
      productId: product.id,
      mmvId: product.mmv_id,
      model: product.model,
      version: product.version,
      modelYear: product.model_year,
      htmlUrl: manifest.htmlUrl,
      htmlSnapshotId: snapshotId,
      htmlSha256,
      pdfUrl: manifest.pdfUrl,
      pdfSha256: manifest.pdfSha256,
      technicalSha256: createHash('sha256').update(canonicalAgentJson(manifest)).digest('hex'),
      manifest,
    };
    const bundle: AgentRunBundle = {
      run: {
        id,
        agentType: 'SPEC_INTELLIGENCE',
        status: 'COMPLETED',
        market: 'BR',
        brand: 'Ford',
        provider: 'deterministic',
        runMode: 'OFFICIAL_SPEC_SOURCE_BINDING',
        schemaVersion: manifest.revision,
        startedAt: now,
        completedAt: now,
        createdAt: now,
        updatedAt: now,
        input: {
          targetProductId: product.id,
          pdfUrl: manifest.pdfUrl,
          pdfSha256: manifest.pdfSha256,
        },
        summary: JSON.parse(
          JSON.stringify({
            sourceQualityGate: manifest.revision,
            snapshot,
            aiCalls: 0,
            estimatedCostUsd: 0,
          }),
        ),
        configSnapshot: { maximumProviderCalls: 0, maximumUsd: 0 },
        error: null,
        sourceCommitSha: null,
        createdBy: null,
      },
      findings: [],
    };
    await new AgentPlatformSupabaseAdapter(this.db).persistRunBundle(bundle);
    const { data, error } = await this.db.rpc('s27f_stage_ford_source_validity', {
      p_product_id: product.id,
      p_fusion_run_id: id,
    });
    if (error || !data?.sourceValidityId || data.classification !== 'APPLICABLE')
      throw Error('FORD_SPEC_SOURCE_STAGE_FAILED');
    return { sourceValidityId: String(data.sourceValidityId), sourceRunId: id, reused: false };
  }
  async context(jobId: string) {
    const { data, error } = await this.db.rpc('qa_s28b_read_spec_source_job', { p_job: jobId });
    if (
      error ||
      data?.extractionRevision !== 'FORD_VERIFIED_DOCUMENT_V1' ||
      !data.snapshot?.manifest
    )
      throw Error('FORD_SPEC_CONTEXT_NOT_CURRENT');
    return data as {
      snapshot: {
        productId: number;
        mmvId: string;
        model: string;
        version: string;
        modelYear: number;
        pdfUrl: string;
        pdfSha256: string;
        technicalSha256: string;
        manifest: FordDocumentManifest;
      };
      evidenceVersion: string;
    };
  }
  async savedRun(jobId: string) {
    const { data, error } = await this.db
      .from('agent_runs')
      .select('id,run_mode,summary')
      .eq('id', jobId)
      .maybeSingle();
    if (error) throw Error('FORD_SPEC_RESULT_READ_FAILED');
    return data;
  }
  async recordTransport(jobId: string, receipt: AgentObject) {
    const { data, error } = await this.db
      .from('agent_jobs')
      .select('input,claimed_at')
      .eq('id', jobId)
      .eq('status', 'RUNNING')
      .single();
    if (error || !data) throw Error('FORD_SPEC_JOB_NOT_CURRENT');
    const { data: saved, error: write } = await this.db
      .from('agent_jobs')
      .update({ input: { ...data.input, sourceReceipt: receipt } })
      .eq('id', jobId)
      .eq('status', 'RUNNING')
      .eq('claimed_at', data.claimed_at)
      .select('id')
      .maybeSingle();
    if (write || !saved) throw Error('FORD_SPEC_TRANSPORT_PERSIST_FAILED');
  }
  async entry(
    product: { id: number; model: string; version: string; model_year: number; mmv_id: string },
    source: { sourceValidityId: string; sourceRunId: string },
  ) {
    const target = {
      productId: String(product.id),
      mmvId: product.mmv_id,
      model: product.model,
      version: product.version,
      modelYear: product.model_year,
    };
    const { data: scope, error } = await this.db.rpc('qa_s28b_stage_proposal', {
      p_agent: 'SPEC_INTELLIGENCE',
      p_brand: 'Ford',
      p_target: target,
      p_handoff: null,
    });
    if (error || scope?.eligibility !== true) throw Error('FORD_SPEC_DEPENDENCY_BLOCKED');
    const manifest = fordDocumentManifest(product.model, product.version, product.model_year)!;
    const wire = canonicalAgentJson({
      kind: 'SPEC_SOURCE_FIRST',
      brand: 'Ford',
      market: 'BR',
      target,
      maximumUsd: 0,
      maximumProviderCalls: 0,
      extractionRevision: manifest.revision,
      sourceValidityId: source.sourceValidityId,
      sourceRunId: source.sourceRunId,
      pdfSha256: manifest.pdfSha256,
      technicalSha256: createHash('sha256').update(canonicalAgentJson(manifest)).digest('hex'),
      rasterClaimsHash: manifest.hash,
      manifest,
    });
    return {
      agent: 'SPEC_INTELLIGENCE',
      mmvId: product.mmv_id,
      target,
      evidenceVersion: String(scope.evidenceVersion),
      wire,
      hash: createHash('sha256').update(wire).digest('hex'),
    };
  }
}
