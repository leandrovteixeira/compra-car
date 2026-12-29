import { createHash } from 'node:crypto';
import { gunzipSync } from 'node:zlib';
import type { SupabaseClient } from '@supabase/supabase-js';
import {
  assessPriceModelYear,
  commercialText,
  type CommercialTarget,
} from '@compra-car/core/agents';
type Document = {
  snapshotId: string;
  sourceUrl: string;
  capturedAt: string;
  artifactHash: string;
  compressedHash: string;
  gzipBase64: string;
  byteLength: number;
  textHash: string;
  contentType: string;
};
type Work = {
  targetSelectable?: boolean;
  findingId: string;
  inputHash: string;
  target: CommercialTarget;
  targets: CommercialTarget[];
  amount: string;
  primaryUrl: string;
  primaryArtifactHash: string;
  documents: Document[];
  coverageComplete: boolean;
};
const sha = (x: string | Uint8Array) => createHash('sha256').update(x).digest('hex');
export async function derivePriceMyWork(
  work: Work,
  decodePdf?: (bytes: Uint8Array) => Promise<string>,
) {
  try {
    const documents: (Document & { body: string })[] = [];
    for (const d of work.documents) {
      if (!/html|json|text|pdf/iu.test(d.contentType)) throw Error('UNSUPPORTED_ARTIFACT');
      const compressed = Buffer.from(d.gzipBase64, 'base64');
      if (compressed.length > 12_000_000 || sha(compressed) !== d.compressedHash)
        throw Error('COMPRESSED_INTEGRITY');
      const raw = gunzipSync(compressed, { maxOutputLength: 8_000_000 });
      if (raw.length !== d.byteLength || sha(raw) !== d.artifactHash)
        throw Error('ARTIFACT_INTEGRITY');
      const body =
        /pdf/iu.test(d.contentType) && decodePdf ? await decodePdf(raw) : raw.toString('utf8');
      if (sha(/pdf/iu.test(d.contentType) ? body : commercialText(body)) !== d.textHash)
        throw Error('SNAPSHOT_TEXT_INTEGRITY');
      documents.push({ ...d, body });
    }
    const assessment = assessPriceModelYear({ ...work, documents });
    if (!work.targetSelectable || assessment.status === 'VERIFIED') return assessment;
    const options = work.targets.filter((t) => t.mmvId === work.target.mmvId);
    const verified = options
      .slice(0, 6)
      .map((target) => assessPriceModelYear({ ...work, target, documents }))
      .filter((result) => result.status === 'VERIFIED');
    if (verified.length === 1 && options.length <= 6) return verified[0]!;
    if (verified.length > 1 && assessment.base)
      return {
        ...assessment,
        status: 'NEEDS_CONFIRMATION',
        reason: 'MULTIPLE_OFFICIAL_MODEL_YEARS_REQUIRE_SELECTION',
        claims: verified.flatMap((v) => (v.proof ? [v.proof] : [])),
      };
    return assessment;
  } catch {
    return {
      revision: 'PRICE_MY_ASSESSMENT_V1',
      status: 'INVALID_COMMERCIAL_EVIDENCE',
      reason: 'ARTIFACT_INTEGRITY_OR_UNSUPPORTED_SOURCE',
      coverageComplete: false,
      base: null,
      proof: null,
      claims: [],
      choices: [],
    };
  }
}
/** Existing Worker/backfill only. No provider dispatch, canonical writes or publication. */
export async function refreshPriceMyApplicability(
  db: SupabaseClient,
  runId: string | null = null,
  decodePdf?: (bytes: Uint8Array) => Promise<string>,
) {
  const { data, error } = await db.rpc('qa_price_my_work', { p_run: runId, p_limit: 1 });
  if (error)
    throw Error(
      'PRICE_MY_INPUTS_FAILED sqlstate=' +
        (/^[A-Z0-9]{5}$/u.test(error.code ?? '') ? error.code : 'UNKNOWN'),
    );
  let verified = 0,
    pending = 0;
  for (const work of (data ?? []) as Work[]) {
    const assessment = await derivePriceMyWork(work, decodePdf);
    const { error: writeError } = await db.rpc('qa_price_my_record', {
      p_finding: work.findingId,
      p_input_hash: work.inputHash,
      p_assessment: assessment,
    });
    if (writeError)
      throw Error(
        'PRICE_MY_RECEIPT_FAILED sqlstate=' +
          (/^[A-Z0-9]{5}$/u.test(writeError.code ?? '') ? writeError.code : 'UNKNOWN'),
      );
    if (assessment.status === 'VERIFIED') verified++;
    else pending++;
  }
  return { verified, pending, providerCalls: 0, costUsd: 0 };
}
