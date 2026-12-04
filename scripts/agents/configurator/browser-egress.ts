import { Resolver } from 'node:dns/promises';
import { createServer } from 'node:http';
import { connect, type Socket } from 'node:net';
import { once } from 'node:events';
import ipaddr from 'ipaddr.js';
import { isPublicWatcherAddress } from '../watcher-feed-transport';

export interface EgressNetwork {
  resolve(host: string): Promise<string[]>;
  connect(address: string): Socket;
  cancelResolution(): void;
}

function nodeNetwork(): EgressNetwork {
  const resolver = new Resolver({ timeout: 2000, tries: 1 });
  return {
    async resolve(host) {
      const lookup = async (family: 'resolve4' | 'resolve6') => {
        try {
          return await resolver[family](host + '.');
        } catch (error) {
          const code = (error as NodeJS.ErrnoException).code;
          if (code === 'ENODATA' || code === 'ENOTFOUND') return [];
          throw error;
        }
      };
      const answers = await Promise.all([lookup('resolve4'), lookup('resolve6')]);
      return answers.flat();
    },
    connect: (address) => connect({ host: address, port: 443 }),
    cancelResolution: () => resolver.cancel(),
  };
}

export function publicEgressAddress(value: string): boolean {
  // Azure platform virtual address is special although it looks public.
  return value !== '168.63.129.16' && isPublicWatcherAddress(value);
}

function allowedAuthority(authority: string, hosts: ReadonlySet<string>): string | undefined {
  const match = /^([a-z0-9-]+(?:\.[a-z0-9-]+)+):443$/i.exec(authority);
  const host = match?.[1]?.toLowerCase();
  return host && !ipaddr.isValid(host) && hosts.has(host) ? host : undefined;
}

function sameAddress(peer: string | undefined, pinned: string): boolean {
  return (
    !!peer &&
    publicEgressAddress(peer) &&
    ipaddr.parse(peer).toNormalizedString() === ipaddr.parse(pinned).toNormalizedString()
  );
}

/** Only HTTPS CONNECT tunnels. Chromium performs TLS and certificate validation itself. */
export async function startBrowserEgress(
  options: {
    hosts: readonly string[];
    timeoutMs: number;
    maxTunnels: number;
    maxConcurrent?: number;
  },
  network: EgressNetwork = nodeNetwork(),
) {
  const hosts = new Set(options.hosts);
  const clients = new Set<Socket>();
  const upstreams = new Set<Socket>();
  let active = 0;
  let admitted = 0;
  let closing: Promise<void> | undefined;
  const server = createServer(
    { headersTimeout: options.timeoutMs, maxHeaderSize: 4096 },
    (_request, response) => response.writeHead(405, { connection: 'close' }).end(),
  );
  server.maxConnections = (options.maxConcurrent ?? 32) + 4;
  server.on('connection', (socket) => {
    clients.add(socket);
    socket.setTimeout(options.timeoutMs, () => socket.destroy());
    socket.on('close', () => clients.delete(socket));
    socket.on('error', () => socket.destroy());
  });
  server.on('connect', (request, client: Socket, head) => {
    const deny = (status: '403 Forbidden' | '502 Bad Gateway' | '503 Service Unavailable') => {
      if (!client.destroyed) client.end('HTTP/1.1 ' + status + '\r\nConnection: close\r\n\r\n');
    };
    const host = allowedAuthority(request.url ?? '', hosts);
    if (!host || closing) return deny('403 Forbidden');
    if (active >= (options.maxConcurrent ?? 32) || admitted >= options.maxTunnels)
      return deny('503 Service Unavailable');
    active++;
    admitted++;
    let upstream: Socket | undefined;
    client.once('close', () => {
      active--;
      upstream?.destroy();
    });
    void (async () => {
      const answers = await network.resolve(host);
      if (client.destroyed || closing) return;
      if (!answers.length || answers.some((address) => !publicEgressAddress(address)))
        return deny('403 Forbidden');
      const pinned =
        answers.find((address) => ipaddr.parse(address).kind() === 'ipv4') ?? answers[0]!;
      // The numeric address is the socket argument. There is no second DNS lookup.
      upstream = network.connect(pinned);
      upstreams.add(upstream);
      upstream.setTimeout(options.timeoutMs, () => upstream?.destroy());
      upstream.once('close', () => {
        if (upstream) upstreams.delete(upstream);
        if (client.writable && !client.writableEnded) client.destroy();
      });
      upstream.on('error', () => deny('502 Bad Gateway'));
      upstream.once('connect', () => {
        if (client.destroyed || !sameAddress(upstream?.remoteAddress, pinned)) {
          deny('403 Forbidden');
          upstream?.destroy();
          return;
        }
        client.write('HTTP/1.1 200 Connection Established\r\n\r\n');
        if (head.length) upstream?.write(head);
        if (upstream) client.pipe(upstream).pipe(client);
      });
    })().catch(() => deny('502 Bad Gateway'));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  if (!server.listening) throw new Error('BROWSER_EGRESS_UNAVAILABLE');
  const endpoint = server.address();
  if (!endpoint || typeof endpoint === 'string') throw new Error('BROWSER_EGRESS_UNAVAILABLE');
  return {
    server: 'http://127.0.0.1:' + endpoint.port,
    close() {
      closing ??= new Promise<void>((resolve, reject) => {
        network.cancelResolution();
        for (const socket of clients) socket.destroy();
        for (const socket of upstreams) socket.destroy();
        server.close((error) => (error ? reject(error) : resolve()));
      });
      return closing;
    },
  };
}
