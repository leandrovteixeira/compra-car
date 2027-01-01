const topic = 'bootsy-review-inbox';
const localEvent = 'bootsy-review-inbox-changed';
const sources = new WeakMap<object, string>();
function sourceFor(target: object): string {
  let source = sources.get(target);
  if (!source) {
    source = crypto.randomUUID();
    sources.set(target, source);
  }
  return source;
}

/** Invalidation only: no identity, credentials or write command is broadcast. */
export function notifyReviewInboxChanged(): void {
  if (typeof window === 'undefined') return;
  window.dispatchEvent(new Event(localEvent));
  try {
    const channel = new BroadcastChannel(topic);
    channel.postMessage({ type: 'changed', source: sourceFor(window) });
    channel.close();
  } catch {
    /* Local refresh still works when cross-tab messaging is unavailable. */
  }
}

export function subscribeReviewInboxChanges(onChange: (remote: boolean) => void): () => void {
  const target = window;
  const local = () => onChange(false);
  target.addEventListener(localEvent, local);
  let channel: BroadcastChannel | undefined;
  try {
    channel = new BroadcastChannel(topic);
    channel.onmessage = (event) => {
      if (
        event.data?.type === 'changed' &&
        typeof event.data.source === 'string' &&
        event.data.source !== sourceFor(target)
      )
        onChange(true);
    };
  } catch {
    /* Focus refresh is the fallback for restricted browser contexts. */
  }
  return () => {
    target.removeEventListener(localEvent, local);
    channel?.close();
  };
}
