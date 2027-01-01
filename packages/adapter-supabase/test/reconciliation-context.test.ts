import { describe, it, expect, vi } from 'vitest';
import type { SupabaseClient } from '@supabase/supabase-js';
import { SpecSourceValidityReviewSupabaseAdapter } from '../src/spec-source-validity-review-supabase';
function clientFor(tables: Record<string, unknown[]>) {
  const from = vi.fn((table: string) => {
    let rows = tables[table] ?? [];
    const q = {
      select: () => q,
      eq: (key: string, value: string) => {
        if (key === 'operational_state')
          rows = rows.filter((row) => (row as Record<string, unknown>)[key] === value);
        return q;
      },
      in: () => q,
      order: () => q,
      limit: () => q,
      then: (resolve: (v: unknown) => unknown) =>
        Promise.resolve({ data: rows, error: null }).then(resolve),
    };
    return q;
  });
  return { client: { from, rpc: vi.fn() } as unknown as SupabaseClient, from };
}
const tables = () => ({
  agent_spec_source_validities: [
    {
      id: 'source',
      source_review_case_id: 'case',
      source_document_id: 'doc',
      source_run_id: 'run',
      source_scope_sha256: 'sha',
      mmv_id: 'mmv',
      brand: 'Jeep',
      model: 'Compass',
      version_label: 'BLACKHAWK 2027',
      valid_from_my: 2027,
      checked_through_my: 2027,
      status: 'PENDING',
      created_at: '2026-12-12',
      section_scope: 'OEM_HTML_SPECIFIC',
      applicability_evidence: { documentIdentity: 'Blackhawk' },
    },
  ],
  qa_operational_review_cases: [
    {
      id: 'case',
      operational_state: 'ACTIVE',
      status: 'WAITING',
      revision: 1,
      source_snapshot_fingerprint: 'sha',
      source_ref: 'doc',
      case_kind: 'SPEC_SOURCE_VALIDITY',
    },
  ],
  agent_spec_documents: [
    {
      id: 'doc',
      content_sha256: 'sha',
      source_url: 'https://www.jeep.com.br/blackhawk.pdf',
      original_filename: 'blackhawk.pdf',
      source_authority: 'MANUFACTURER',
    },
  ],
  agent_runs: [
    {
      id: 'run',
      status: 'COMPLETED',
      input: {
        targetProductId: 1240,
        pdfSha256: 'sha',
        pdfUrl: 'https://www.jeep.com.br/blackhawk.pdf',
      },
    },
  ],
  products: [
    {
      id: 1240,
      mmv_id: 'mmv',
      brand: 'Jeep',
      model: 'Compass',
      version: 'BLACKHAWK 2027',
      model_year: 2027,
      is_active: true,
    },
  ],
  catalog_mmvs: [{ id: 'mmv', market: 'BR', status: 'ACTIVE' }],
  catalog_mmv_model_years: [{ mmv_id: 'mmv', model_year: 2027 }],
  agent_spec_source_validity_decisions: [],
});
describe('source drawer relationship checks', () => {
  it('omits archived source cases without hiding canonical receipts', async () => {
    const t = tables();
    t.qa_operational_review_cases[0]!.operational_state = 'ARCHIVED';
    const { client } = clientFor(t);
    expect(await new SpecSourceValidityReviewSupabaseAdapter(client).listForInbox()).toEqual([]);
    expect(t.agent_spec_source_validities[0]!.status).toBe('PENDING');
  });
  it('joins the document, source case, source run and canonical product', async () => {
    const { client } = clientFor(tables());
    const row = (await new SpecSourceValidityReviewSupabaseAdapter(client).listForInbox())[0]!;
    expect(row.canDecide).toBe(true);
    expect(row.document.name).toBe('blackhawk.pdf');
    expect(row.productId).toBe(1240);
  });
  it.each(['document', 'hash', 'run', 'product', 'year', 'case'])(
    'blocks a mismatched %s without mutating',
    async (mutation) => {
      const t = tables();
      if (mutation === 'document')
        t.agent_spec_documents[0]!.source_url = 'https://www.jeep.com.br/serie-s.pdf';
      if (mutation === 'hash') t.agent_spec_documents[0]!.content_sha256 = 'other';
      if (mutation === 'run') t.agent_runs[0]!.input.pdfSha256 = 'other';
      if (mutation === 'product') t.products[0]!.mmv_id = 'other';
      if (mutation === 'year') t.products[0]!.model_year = 2026;
      if (mutation === 'case') t.qa_operational_review_cases[0]!.source_ref = 'other';
      const { client } = clientFor(t);
      expect(
        (await new SpecSourceValidityReviewSupabaseAdapter(client).listForInbox())[0]?.canDecide,
      ).toBe(false);
    },
  );
});
