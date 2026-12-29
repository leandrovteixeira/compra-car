import { describe, expect, it, vi } from 'vitest';
import {
  completeAndReassessCommercial,
  reassessCommercialReviews,
} from '../commercial-review-postflight';

describe('commercial proof lifecycle', () => {
  it('assesses evidence only after the job has a completed receipt', async () => {
    const order: string[] = [];
    const result = await completeAndReassessCommercial(
      async () => {
        order.push('COMPLETED');
      },
      async () => {
        expect(order).toEqual(['COMPLETED']);
        order.push('ASSESS');
        return { verified: 2, costUsd: 0 };
      },
    );
    expect(order).toEqual(['COMPLETED', 'ASSESS']);
    expect(result.status).toBe('REASSESSED');
  });
  it('does not assess a receipt that failed to commit', async () => {
    const refresh = vi.fn();
    await expect(
      completeAndReassessCommercial(async () => {
        throw Error('commit');
      }, refresh),
    ).rejects.toThrow('commit');
    expect(refresh).not.toHaveBeenCalled();
  });
  it('retains collection completion when proof assessment needs a retry', async () => {
    const complete = vi.fn().mockResolvedValue(undefined);
    expect(
      await completeAndReassessCommercial(complete, async () => {
        throw Error('transient');
      }),
    ).toMatchObject({ status: 'REASSESSMENT_PENDING', providerCalls: 0, costUsd: 0 });
    expect(complete).toHaveBeenCalledOnce();
  });
  it('retries proof processing without creating or dispatching a job', async () => {
    expect((await reassessCommercialReviews(async () => ({ verified: 1 }))).status).toBe(
      'REASSESSED',
    );
  });
  it('records a timeout class without copying SQL or provider diagnostics', async () => {
    expect(
      await reassessCommercialReviews(async () => {
        throw Error('PRICE_MY_INPUTS_FAILED sqlstate=57014');
      }),
    ).toMatchObject({
      status: 'REASSESSMENT_PENDING',
      reason: 'DATABASE_TIMEOUT',
      providerCalls: 0,
      costUsd: 0,
    });
  });
});
