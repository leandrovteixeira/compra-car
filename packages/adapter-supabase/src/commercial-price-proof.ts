import { createHash } from 'node:crypto';
import { gunzipSync } from 'node:zlib';
import { refreshPriceMyApplicability } from './price-my-applicability';
import type { SupabaseClient } from '@supabase/supabase-js';
import {
  buildCommercialPriceProof,
  commercialText,
  type CommercialTarget,
} from '@compra-car/core/agents';

type ProofInput = {
  evidenceId: string;
  inputHash: string;
  sourceUrl: string;
  capturedAt: string;
  amount: string;
  target: CommercialTarget;
  targets: CommercialTarget[];
  artifactHash: string;
  compressedHash: string;
  byteLength: number;
  gzipBase64: string;
  textHash: string;
  contentType: string;
};
const sha = (b: Uint8Array | string) => createHash('sha256').update(b).digest('hex');

export function deriveCommercialReviewProof(row: ProofInput) {
  try {
    if (!/html|json|text/iu.test(row.contentType))
      return { proof: null, reason: 'UNSUPPORTED_ARTIFACT' };
    const compressed = Buffer.from(row.gzipBase64, 'base64');
    if (compressed.length > 12_000_000 || sha(compressed) !== row.compressedHash)
      return { proof: null, reason: 'COMPRESSED_INTEGRITY' };
    const raw = gunzipSync(compressed, { maxOutputLength: 8_000_000 });
    if (raw.length !== row.byteLength || sha(raw) !== row.artifactHash)
      return { proof: null, reason: 'ARTIFACT_INTEGRITY' };
    const body = raw.toString('utf8');
    if (sha(commercialText(body)) !== row.textHash)
      return { proof: null, reason: 'SNAPSHOT_TEXT_INTEGRITY' };
    const proof = buildCommercialPriceProof({ ...row, body });
    return {
      proof,
      reason: proof ? 'VERIFIED_SEGMENT' : 'INSUFFICIENT_SEGMENT_IDENTITY_MY_OR_PRICE',
    };
  } catch {
    return { proof: null, reason: 'INVALID_COMPRESSED_ARTIFACT' };
  }
}

/** Existing Worker only. No jobs, provider calls, decisions or catalog writes. */
export async function refreshCommercialPriceProofs(
  db: SupabaseClient,
  runId: string | null = null,
  decodePdf?: (bytes: Uint8Array) => Promise<string>,
) {
  const { data, error } = await db.rpc('qa_commercial_review_inputs', {
    p_run: runId,
    p_limit: 50,
  });
  if (error) throw Error('COMMERCIAL_REVIEW_INPUTS_FAILED');
  let verified = 0,
    blocked = 0;
  for (const row of (data ?? []) as ProofInput[]) {
    const result = deriveCommercialReviewProof(row);
    const { error: writeError } = await db.rpc('qa_commercial_record_review_proof', {
      p_evidence: row.evidenceId,
      p_input_hash: row.inputHash,
      p_proof: result.proof,
      p_reason: result.reason,
    });
    if (writeError) throw Error('COMMERCIAL_REVIEW_PROOF_WRITE_FAILED');
    if (result.proof) verified++;
    else blocked++;
  }
  const applicability = await refreshPriceMyApplicability(db, runId, decodePdf);
  return { verified, blocked, applicability, providerCalls: 0, costUsd: 0 };
}
