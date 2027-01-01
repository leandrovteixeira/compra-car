import dns from 'node:dns/promises';
import https from 'node:https';
import http from 'node:http';
import { syncBuiltinESMExports } from 'node:module';

// Test preload only. Production entrypoints do not import or enable this transport.
if (process.env.BOOTSY_ISOLATED_REHEARSAL !== 'M42A4_LOCAL_ONLY')
  throw Error('ISOLATED_TRANSPORT_EXPLICIT_OPT_IN_REQUIRED');
const originalFetch = globalThis.fetch;
if (process.env.BOOTSY_ISOLATED_FEED === 'M44_RSS_TRANSPORT_FIXTURE') {
  const lookup = dns.lookup.bind(dns);
  dns.lookup = async (host, ...args) =>
    host === 'motor1.uol.com.br' ? [{ address: '8.8.8.8', family: 4 }] : lookup(host, ...args);
  https.request = (url, options, callback) => {
    const target = new URL(url);
    if (
      target.href !== 'https://motor1.uol.com.br/rss/news/all/' ||
      options.servername !== target.hostname ||
      options.rejectUnauthorized !== true
    )
      throw Error('ISOLATED_RSS_TARGET_REJECTED');
    // Explicit transport fixture: TLS/DNS boundary is simulated, parser/persistence are real.
    return http.request(
      'http://provider:8080/rss',
      { method: 'GET', headers: options.headers, signal: options.signal },
      callback,
    );
  };
  syncBuiltinESMExports();
}
const rest = new URL(process.env.BOOTSY_ISOLATED_POSTGREST ?? 'http://rest:3000');
if (rest.protocol !== 'http:' || rest.hostname !== 'rest' || rest.port !== '3000')
  throw Error('ISOLATED_POSTGREST_TARGET_INVALID');
globalThis.fetch = (input, init) => {
  const source = new URL(input instanceof Request ? input.url : String(input));
  let destination;
  if (
    source.origin === 'https://shfsjyjxmgwnlexmdkcs.supabase.co' &&
    source.pathname.startsWith('/rest/v1/')
  ) {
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
