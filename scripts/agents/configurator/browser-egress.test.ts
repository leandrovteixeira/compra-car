import { connect, Socket } from 'node:net';
import { once } from 'node:events';
import { describe, expect, it, vi } from 'vitest';
import { publicEgressAddress, startBrowserEgress, type EgressNetwork } from './browser-egress';

const host = 'catalog.example';
const permit = '8.8.8.8';
const deny = '10.0.0.4';
const options = { hosts: [host], timeoutMs: 2000, maxTunnels: 8 };

function peer(address: string) {
  const socket = new Socket();
  Object.defineProperty(socket, 'remoteAddress', { value: address });
  setImmediate(() => socket.emit('connect'));
  return socket;
}

async function attempt(endpoint: string, authority: string) {
  const client = connect(Number(new URL(endpoint).port), '127.0.0.1');
  client.write('CONNECT ' + authority + ' HTTP/1.1\r\nHost: ' + authority + '\r\n\r\n');
  try {
    const [data] = await once(client, 'data');
    return String(data).split('\r\n')[0];
  } finally {
    client.destroy();
  }
}

describe('egress do Chromium', () => {
  it.each([
    '0.0.0.0',
    '10.0.0.1',
    '127.0.0.1',
    '169.254.169.254',
    '172.16.0.1',
    '192.168.0.1',
    '100.100.100.200',
    '168.63.129.16',
    '192.0.2.1',
    '192.88.99.1',
    '198.18.0.1',
    '224.0.0.1',
    '240.0.0.1',
    '::1',
    '::ffff:8.8.8.8',
    'fd00::1',
    'fe80::1',
    '2001:db8::1',
    '3fff::1',
  ])('rejeita destino reservado %s', (address) => {
    expect(publicEgressAddress(address)).toBe(false);
  });

  it('permite IPv4 e IPv6 globais e recusa resolução mista', async () => {
    expect(publicEgressAddress(permit)).toBe(true);
    expect(publicEgressAddress('2606:4700:4700::1111')).toBe(true);
    const network: EgressNetwork = {
      resolve: vi.fn(async () => [permit, deny]),
      connect: vi.fn(),
      cancelResolution: vi.fn(),
    };
    const proxy = await startBrowserEgress(options, network);
    try {
      expect(await attempt(proxy.server, host + ':443')).toContain('403');
      expect(network.connect).not.toHaveBeenCalled();
    } finally {
      await proxy.close();
    }
  });

  it('bloqueia a próxima autoridade não autorizada sem DNS, inclusive IP literal e outra porta', async () => {
    const network: EgressNetwork = {
      resolve: vi.fn(async () => [permit]),
      connect: vi.fn(peer),
      cancelResolution: vi.fn(),
    };
    const proxy = await startBrowserEgress(options, network);
    try {
      expect(await attempt(proxy.server, host + ':443')).toContain('200');
      expect(await attempt(proxy.server, 'outside.example:443')).toContain('403');
      expect(await attempt(proxy.server, '8.8.8.8:443')).toContain('403');
      expect(await attempt(proxy.server, '[::1]:443')).toContain('403');
      expect(await attempt(proxy.server, host + ':8443')).toContain('403');
      expect(network.resolve).toHaveBeenCalledTimes(1);
    } finally {
      await proxy.close();
    }
  });

  it('fixa o IP por conexão e revalida o DNS ao abrir outro túnel', async () => {
    const network: EgressNetwork = {
      resolve: vi.fn().mockResolvedValueOnce([permit]).mockResolvedValueOnce([deny]),
      connect: vi.fn(peer),
      cancelResolution: vi.fn(),
    };
    const proxy = await startBrowserEgress(options, network);
    try {
      expect(await attempt(proxy.server, host + ':443')).toContain('200');
      expect(await attempt(proxy.server, host + ':443')).toContain('403');
      expect(network.connect).toHaveBeenCalledExactlyOnceWith(permit);
    } finally {
      await proxy.close();
    }
  });

  it('recusa o socket quando o endereço remoto diverge do IP fixado', async () => {
    const network: EgressNetwork = {
      resolve: vi.fn(async () => [permit]),
      connect: vi.fn(() => peer('1.1.1.1')),
      cancelResolution: vi.fn(),
    };
    const proxy = await startBrowserEgress(options, network);
    try {
      expect(await attempt(proxy.server, host + ':443')).toContain('403');
    } finally {
      await proxy.close();
    }
  });

  it('limita túneis simultâneos antes da resolução e fecha sockets e DNS ao encerrar', async () => {
    let requested!: () => void;
    const lookupStarted = new Promise<void>((resolve) => {
      requested = resolve;
    });
    let finish!: (addresses: string[]) => void;
    const answer = new Promise<string[]>((resolve) => {
      finish = resolve;
    });
    const network: EgressNetwork = {
      resolve: vi.fn(() => {
        requested();
        return answer;
      }),
      connect: vi.fn(),
      cancelResolution: vi.fn(() => finish([permit])),
    };
    const proxy = await startBrowserEgress({ ...options, maxConcurrent: 1 }, network);
    const client = connect(Number(new URL(proxy.server).port), '127.0.0.1');
    const ended = once(client, 'close');
    client.write('CONNECT catalog.example:443 HTTP/1.1\r\nHost: catalog.example:443\r\n\r\n');
    try {
      await lookupStarted;
      expect(await attempt(proxy.server, host + ':443')).toContain('503');
      expect(network.resolve).toHaveBeenCalledTimes(1);
      await proxy.close();
      await ended;
      expect(network.cancelResolution).toHaveBeenCalledTimes(1);
      expect(network.connect).not.toHaveBeenCalled();
    } finally {
      client.destroy();
      await proxy.close();
    }
  });
});
