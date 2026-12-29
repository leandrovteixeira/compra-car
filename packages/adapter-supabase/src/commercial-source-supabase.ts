import { gzipSync } from 'node:zlib';
export { refreshCommercialPriceProofs } from './commercial-price-proof';
import type { SupabaseClient } from '@supabase/supabase-js';
import type { CommercialTarget, CommercialMatch, SourceDocument } from '@compra-car/core/agents';

export class CommercialSourceSupabaseAdapter {
  constructor(
    private readonly db: SupabaseClient,
    private readonly job: string,
    private readonly claimed: string,
  ) {}
  async context(): Promise<{
    runId: string;
    brand: string;
    domains: string[];
    seeds: { url: string; category: string }[];
    targets: CommercialTarget[];
  }> {
    const { data, error } = await this.db.rpc('qa_commercial_source_context', {
      p_job: this.job,
      p_claimed: this.claimed,
    });
    if (error || !data?.runId) throw Error('COMMERCIAL_CONTEXT_FAILED');
    return data;
  }
  async capture(input: {
    runId: string;
    url: string;
    from: string | null;
    category: string;
    contentType: string;
    bytes: Uint8Array;
    sha256: string;
    text: string;
    matches: readonly CommercialMatch[];
    receipts: unknown;
    sourceDocument?: SourceDocument | null;
    renderedArtifact?: { bytes: Uint8Array; sha256: string };
  }) {
    const { data, error } = await this.db.rpc('qa_commercial_source_capture', {
      p_job: this.job,
      p_claimed: this.claimed,
      p_run: input.runId,
      p_capture: {
        url: input.url,
        discoveredFrom: input.from,
        category: input.category,
        contentType: input.contentType,
        sha256: input.sha256,
        byteLength: input.bytes.length,
        gzipBase64: gzipSync(input.bytes).toString('base64'),
        text: input.text,
        matches: input.matches,
        receipts: input.receipts,
        sourceDocument: input.sourceDocument,
        artifacts: input.renderedArtifact
          ? [
              {
                sha256: input.renderedArtifact.sha256,
                gzipBase64: gzipSync(input.renderedArtifact.bytes).toString('base64'),
                byteLength: input.renderedArtifact.bytes.length,
                contentType: 'text/html; rendered=controlled',
              },
            ]
          : [],
      },
    });
    if (error || !data?.snapshotId)
      throw Error(
        'COMMERCIAL_CAPTURE_FAILED sqlstate=' +
          (/^[A-Z0-9]{5}$/u.test(error?.code ?? '') ? error!.code : 'UNKNOWN'),
      );
    return data as { snapshotId: string; findings: number; evidence: number };
  }
  async finish(runId: string, receipt: unknown) {
    const { data, error } = await this.db.rpc('qa_commercial_source_finish', {
      p_job: this.job,
      p_claimed: this.claimed,
      p_run: runId,
      p_receipt: receipt,
    });
    if (error)
      throw Error(
        'COMMERCIAL_RECEIPT_FAILED sqlstate=' +
          (/^[A-Z0-9]{5}$/u.test(error.code ?? '') ? error.code : 'UNKNOWN'),
      );
    return data as { findings: number };
  }
}
