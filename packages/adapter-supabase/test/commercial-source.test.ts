import { describe, expect, it, vi } from 'vitest';
import { gunzipSync } from 'node:zlib';
import type { SupabaseClient } from '@supabase/supabase-js';
import { CommercialSourceSupabaseAdapter } from '../src/commercial-source-supabase';
describe('commercial Worker persistence contract', () => {
  it('pins every operation to the claimed job and preserves original and rendered bytes', async () => {
    const rpc = vi.fn(async () => ({
      data: { snapshotId: 'snapshot', findings: 0, evidence: 0 },
      error: null,
    }));
    const a = new CommercialSourceSupabaseAdapter(
      { rpc } as unknown as SupabaseClient,
      'job',
      'claimed',
    );
    await a.capture({
      runId: 'run',
      url: 'https://official.example/car',
      from: 'https://official.example/',
      category: 'MODEL_PAGE',
      contentType: 'text/html',
      bytes: new TextEncoder().encode('<html>original</html>'),
      sha256: 'hash',
      text: 'text',
      matches: [],
      receipts: [],
      renderedArtifact: {
        bytes: new TextEncoder().encode('<html>rendered</html>'),
        sha256: 'rendered-hash',
      },
    });
    const [name, args] = rpc.mock.calls[0]! as unknown as [
      string,
      {
        p_job: string;
        p_claimed: string;
        p_run: string;
        p_capture: { gzipBase64: string; artifacts: { gzipBase64: string }[] };
      },
    ];
    expect(name).toBe('qa_commercial_source_capture');
    expect(args).toMatchObject({ p_job: 'job', p_claimed: 'claimed', p_run: 'run' });
    expect(gunzipSync(Buffer.from(args.p_capture.gzipBase64, 'base64')).toString()).toBe(
      '<html>original</html>',
    );
    expect(
      gunzipSync(Buffer.from(args.p_capture.artifacts[0].gzipBase64, 'base64')).toString(),
    ).toBe('<html>rendered</html>');
  });
  it('fails closed without leaking arbitrary database messages', async () => {
    const rpc = vi.fn(async () => ({ data: null, error: { message: 'private database detail' } }));
    const a = new CommercialSourceSupabaseAdapter(
      { rpc } as unknown as SupabaseClient,
      'job',
      'claimed',
    );
    await expect(a.context()).rejects.toThrow('COMMERCIAL_CONTEXT_FAILED');
    await expect(a.finish('run', {})).rejects.toThrow('COMMERCIAL_RECEIPT_FAILED');
  });
});
