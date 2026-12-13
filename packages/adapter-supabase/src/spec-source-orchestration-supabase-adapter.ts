import type { LegacySupabaseClient } from './client';
import type {
  JeepSpecSnapshot,
  SupervisedSpecCatalog27,
  SupervisedSpecAlias27,
  SpecExtractionRule27,
} from '@compra-car/core/agents';

export class SpecSourceOrchestrationSupabaseAdapter {
  constructor(private readonly client: LegacySupabaseClient) {}
  async classify(sourceValidityId: string) {
    const { data, error } = await this.client.rpc('qa_s28b_classify_spec_source', {
      p_source: sourceValidityId,
    });
    if (error) throw Error('SPEC_SOURCE_CLASSIFICATION_FAILED');
    return data;
  }
  async stage(productId: number, runId: string) {
    const { data, error } = await this.client.rpc('s27f_stage_ford_source_validity', {
      p_product_id: productId,
      p_fusion_run_id: runId,
    });
    if (error) throw Error('SPEC_SOURCE_BINDING_STAGE_FAILED');
    return data;
  }
  async readJob(jobId: string): Promise<{
    snapshot: JeepSpecSnapshot;
    evidenceVersion: string;
    extractionRevision?: string;
    persistedRasterRunId?: string;
    originalFindings?: { id: string; label: string; rawValue: string }[];
  }> {
    const { data, error } = await this.client.rpc('qa_s28b_read_spec_source_job', { p_job: jobId });
    if (error || !data?.snapshot || typeof data.evidenceVersion !== 'string')
      throw Error('SPEC_SOURCE_CONTEXT_NOT_CURRENT');
    return data;
  }
  async reconcileRaster(runId: string) {
    const { data, error } = await this.client.rpc('qa_s28b_reconcile_spec_document', {
      p_run: runId,
    });
    if (error) throw Error('SPEC_RASTER_RECONCILIATION_FAILED');
    return data;
  }
  async extractionRules() {
    const { data, error } = await this.client
      .from('spec_extraction_rules')
      .select('id,rule,revision')
      .eq('brand', 'Jeep')
      .eq('method', 'PDF_VERIFIED_TEXT')
      .order('revision', { ascending: false });
    if (error) throw Error('SPEC_EXTRACTION_RULES_UNAVAILABLE');
    return (data ?? []).map((row) => ({ ...row.rule, decisionId: row.id }) as SpecExtractionRule27);
  }
  async catalog() {
    const [specs, aliases] = await Promise.all([
      this.client
        .from('specs')
        .select('id,code,type,display_pt,detail_pt,detail,unit')
        .eq('is_active', true)
        .limit(2000),
      this.client
        .from('spec_field_aliases')
        .select('alias,target_spec_id,value_type,source_context_key')
        .eq('status', 'CONFIRMED')
        .eq('locale', 'pt-BR')
        .in('source_context_key', ['GLOBAL', 'JEEP'])
        .limit(2000),
    ]);
    if (specs.error || aliases.error || !specs.data?.length)
      throw Error('SPEC_SOURCE_CATALOG_UNAVAILABLE');
    const catalog: SupervisedSpecCatalog27[] = specs.data.map((s) => ({
      id: String(s.id),
      code: s.code,
      label: s.display_pt ?? s.detail_pt ?? s.detail ?? s.code,
      kind: s.type,
      unit: s.unit,
    }));
    const byId = new Map(catalog.map((s) => [s.id, s]));
    const approved: SupervisedSpecAlias27[] = (aliases.data ?? []).flatMap((a) => {
      const s = byId.get(String(a.target_spec_id));
      return s && s.kind === a.value_type
        ? [{ label: a.alias, specCode: s.code, approved: true }]
        : [];
    });
    return { catalog, aliases: approved };
  }
  async refreshCoverage(productId: number, runId: string) {
    const { data, error } = await this.client.rpc('qa_s28b_refresh_spec_coverage', {
      p_product: productId,
      p_run: runId,
    });
    if (error) throw Error('SPEC_SOURCE_COVERAGE_PERSIST_FAILED');
    return data;
  }
}
