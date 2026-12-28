import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  notifyReviewInboxChanged,
  subscribeReviewInboxChanges,
} from '../src/application/admin/review-inbox-refresh';

describe('review inbox invalidation across tabs', () => {
  afterEach(() => vi.unstubAllGlobals());
  it('closes the local resolved detail, notifies the other tab once and ignores unrelated messages', () => {
    const listeners: FakeChannel[] = [];
    class FakeChannel {
      onmessage: ((event: { data: unknown }) => void) | null = null;
      closed = false;
      constructor(readonly name: string) {
        listeners.push(this);
      }
      postMessage(data: unknown) {
        for (const target of listeners)
          if (target !== this && !target.closed) target.onmessage?.({ data });
      }
      close() {
        this.closed = true;
      }
    }
    vi.stubGlobal('window', new EventTarget());
    vi.stubGlobal('BroadcastChannel', FakeChannel);
    const first = vi.fn();
    const second = vi.fn();
    const stopFirst = subscribeReviewInboxChanges(first);
    // Separate tab has its own window event target, while channels share origin.
    vi.stubGlobal('window', new EventTarget());
    const stopSecond = subscribeReviewInboxChanges(second);
    notifyReviewInboxChanged();
    expect(first).toHaveBeenCalledExactlyOnceWith(true);
    expect(second).toHaveBeenCalledExactlyOnceWith(false);
    listeners[0]!.onmessage?.({ data: { forged: 'write' } });
    expect(first).toHaveBeenCalledTimes(1);
    stopFirst();
    stopSecond();
    expect(listeners.every((c) => c.closed)).toBe(true);
  });
  it('keeps local invalidation working without BroadcastChannel', () => {
    vi.stubGlobal('window', new EventTarget());
    vi.stubGlobal('BroadcastChannel', undefined);
    const changed = vi.fn();
    const stop = subscribeReviewInboxChanges(changed);
    notifyReviewInboxChanged();
    expect(changed).toHaveBeenCalledExactlyOnceWith(false);
    stop();
  });
});
