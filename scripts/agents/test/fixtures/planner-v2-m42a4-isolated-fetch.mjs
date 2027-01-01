import dns from 'node:dns/promises';
import https from 'node:https';
import http from 'node:http';
import { syncBuiltinESMExports } from 'node:module';

// Test preload only. Production entrypoints do not import or enable this transport.
if (process.env.BOOTSY_ISOLATED_REHEARSAL !== 'M42A4_LOCAL_ONLY')
  throw Error('ISOLATED_TRANSPORT_EXPLICIT_OPT_IN_REQUIRED');
const originalFetch = globalThis.fetch;
const nativeSources = process.env.BOOTSY_ISOLATED_NATIVE_SOURCES === 'M44_REGISTERED_HTML_FIXTURE';
const officialHosts = new Set([
  'www.jeep.com.br',
  'www.kia.com.br',
  'www.vw.com.br',
  'www.gwmmotors.com.br',
  'www.baicauto.com.br',
]);
if (process.env.BOOTSY_ISOLATED_FEED === 'M44_RSS_TRANSPORT_FIXTURE' || nativeSources) {
  const lookup = dns.lookup.bind(dns);
  dns.lookup = async (host, ...args) =>
    host === 'motor1.uol.com.br' || (nativeSources && officialHosts.has(host))
      ? [{ address: '8.8.8.8', family: 4 }]
      : lookup(host, ...args);
  https.request = (url, options, callback) => {
    const target = new URL(url);
    if (
      (target.href !== 'https://motor1.uol.com.br/rss/news/all/' &&
        !(nativeSources && target.protocol === 'https:' && officialHosts.has(target.hostname))) ||
      options.servername !== target.hostname ||
      options.rejectUnauthorized !== true
    )
      throw Error('ISOLATED_RSS_TARGET_REJECTED');
    // Explicit transport fixture: TLS/DNS boundary is simulated, parser/persistence are real.
    return http.request(
      target.hostname === 'motor1.uol.com.br'
        ? 'http://provider:8080/rss'
        : 'http://provider:8080/manufacturer?url=' + encodeURIComponent(target.href),
      { method: 'GET', headers: options.headers, signal: options.signal },
      callback,
    );
  };
  syncBuiltinESMExports();
}
const rest = new URL(process.env.BOOTSY_ISOLATED_POSTGREST ?? 'http://rest:3000');
if (rest.protocol !== 'http:' || rest.hostname !== 'rest' || rest.port !== '3000')
  throw Error('ISOLATED_POSTGREST_TARGET_INVALID');
globalThis.fetch = async (input, init) => {
  const source = new URL(input instanceof Request ? input.url : String(input));
  let destination;
  if (
    source.origin === 'https://shfsjyjxmgwnlexmdkcs.supabase.co' &&
    source.pathname.startsWith('/rest/v1/')
  ) {
    if (nativeSources && source.pathname === '/rest/v1/rpc/qa_planner_v2_next_ready') {
      // Explicit fault injection holds admission while the actual Worker builds its frame.
      // It never substitutes decisions or grants permission: releasing it calls the real RPC.
      const phase = await originalFetch('http://provider:8080/phase').then((r) => r.json());
      if (phase.admissionHeld === true)
        return new Response(
          JSON.stringify({ code: 'ISOLATED_ADMISSION_HOLD', message: 'ISOLATED_ADMISSION_HOLD' }),
          { status: 503, headers: { 'Content-Type': 'application/json' } },
        );
    }
    destination = new URL(source.pathname.slice('/rest/v1'.length) + source.search, rest);
  } else if (
    source.origin === 'https://shfsjyjxmgwnlexmdkcs.supabase.co' &&
    source.pathname.startsWith('/auth/v1/') &&
    process.env.BOOTSY_ISOLATED_AUTH === 'http://auth:9999'
  ) {
    destination = new URL(
      source.pathname.slice('/auth/v1'.length) + source.search,
      process.env.BOOTSY_ISOLATED_AUTH,
    );
  } else if (source.origin === rest.origin) destination = source;
  else if (
    source.href === 'https://api.openai.com/v1/responses' &&
    process.env.BOOTSY_ISOLATED_PROVIDER === 'http://provider:8080'
  )
    destination = new URL('/v1/responses', process.env.BOOTSY_ISOLATED_PROVIDER);
  else if (
    nativeSources &&
    source.origin === 'https://fipe.parallelum.com.br' &&
    source.pathname.startsWith('/api/v2/')
  )
    destination = new URL('/fipe' + source.pathname + source.search, 'http://provider:8080');
  else throw Error('ISOLATED_NETWORK_EGRESS_DENIED');
  return originalFetch(
    input instanceof Request ? new Request(destination, input) : destination,
    init,
  ).then(async (response) => {
    if (!response.ok && source.pathname.includes('/rest/v1/')) {
      const error = await response
        .clone()
        .json()
        .catch(() => null);
      console.error(
        'M44_ISOLATED_REST_REJECTED',
        JSON.stringify({
          path: source.pathname,
          status: response.status,
          code: error?.code,
          message: error?.message,
        }),
      );
    }
    return response;
  });
};
