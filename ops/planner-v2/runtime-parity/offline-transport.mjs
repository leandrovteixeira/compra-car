// Test process only. No fallback to native fetch, socket or external service.
if (process.env.BOOTSY_PARITY_TRANSPORT !== 'LOCAL_FIXTURE_ONLY')
  throw Error('PARITY_FIXTURE_OPT_IN_REQUIRED');
globalThis.fetch = async (input) => {
  const url = new URL(input instanceof Request ? input.url : String(input));
  if (url.origin !== 'https://shfsjyjxmgwnlexmdkcs.supabase.co')
    throw Error('PARITY_FIXTURE_EXTERNAL_TARGET_DENIED');
  if (url.pathname === '/rest/v1/rpc/qa_watcher_schedule_tick')
    return Response.json({ status: 'COMPLETE', inserted: 0, aiCalls: 0 });
  if (url.pathname === '/rest/v1/rpc/watcher_claim_schedule_job') return Response.json(null);
  throw Error('PARITY_FIXTURE_RPC_DENIED');
};
