import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';
import {
  CommercialSourceSupabaseAdapter,
  refreshCommercialPriceProofs,
} from '@compra-car/adapter-supabase/commercial-source';
import { collectCommercialSources } from './commercial-source-collector';
import { renderCommercialPage } from './commercial-controlled-browser';
import { commercialPdfText } from './commercial-pdf-text';
import { classifyRuntimeFailure, RuntimeJobFailure } from '@compra-car/core/agents';

/** Called only by the existing Source Monitor job in the existing Worker. */
export async function investigateCommercialSources(
  db: LegacySupabaseClient,
  job: string,
  claimed: string,
) {
  const adapter = new CommercialSourceSupabaseAdapter(db, job, claimed),
    context = await adapter.context();
  let evidence = 0,
    findings = 0;
  try {
    const result = await collectCommercialSources({
      ...context,
      render: renderCommercialPage,
      onPage: async (page) => {
        const receipt = await adapter.capture({
          runId: context.runId,
          url: page.url,
          from: page.discoveredFrom,
          category: page.category,
          contentType: page.contentType,
          bytes: page.bytes,
          sha256: page.sha256,
          text: page.text,
          matches: page.matches,
          receipts: page.receipts,
          sourceDocument: page.sourceDocument,
          renderedArtifact: page.renderedArtifact,
        });
        evidence += receipt.evidence;
        findings += receipt.findings;
      },
    });
    const receipt = {
      revision: 'COMMERCIAL_SOURCE_V1',
      runId: context.runId,
      outcome: result.outcome,
      receipts: result.receipts,
      coverage: result.coverage,
      durationMs: result.durationMs,
      requestCount: result.requestCount,
      providerCalls: 0,
      costUsd: 0,
      evidence,
      findings,
    };
    const settled = await adapter.finish(context.runId, receipt);
    receipt.findings = settled.findings;
    await refreshCommercialPriceProofs(db, context.runId, commercialPdfText);
    return receipt;
  } catch (error) {
    const failure = classifyRuntimeFailure(error);
    await adapter.finish(context.runId, {
      revision: 'COMMERCIAL_SOURCE_V1',
      outcome: 'EXTRACTION_FAILED',
      code: 'CAPTURE_OR_PERSISTENCE_FAILED',
      failure,
      sqlstate:
        error instanceof Error
          ? (error.message.match(/sqlstate=([A-Z0-9]{5}|UNKNOWN)\b/u)?.[1] ?? null)
          : null,
      providerCalls: 0,
      costUsd: 0,
      evidence,
      findings,
      retry: 'BACKOFF_OR_CHANGED_EVIDENCE',
    });
    throw new RuntimeJobFailure(failure);
  }
}
