import { createHash } from 'node:crypto';
import { readFile, realpath } from 'node:fs/promises';
import { isAbsolute, relative, resolve } from 'node:path';
import type { LegacySupabaseClient as SupabaseClient } from '@compra-car/adapter-supabase';
import { ingestTrustedCompassSource } from '@compra-car/adapter-supabase';
import { buildCompassMmvDiscovery } from './configurator-compass-mmv-discovery';

/** Worker configuration only. This loader is never called with a path from a form/API. */
export async function loadTrustedCompassOriginals(directory: string) {
  const root = await realpath(directory);
  async function load(name: string, expected?: string) {
    if (typeof name !== 'string' || isAbsolute(name)) throw new Error('COMPASS_SOURCE_PATH_DENIED');
    const path = await realpath(resolve(root, name));
    const part = relative(root, path);
    if (part.startsWith('..') || isAbsolute(part)) throw new Error('COMPASS_SOURCE_PATH_DENIED');
    const raw = await readFile(path);
    if (raw.length > 8_000_000) throw new Error('COMPASS_SOURCE_TOO_LARGE');
    const sha = createHash('sha256').update(raw).digest('hex');
    if (expected !== undefined && (!/^[a-f0-9]{64}$/.test(expected) || expected !== sha))
      throw new Error('COMPASS_SOURCE_FINGERPRINT_MISMATCH');
    return { sha, value: JSON.parse(raw.toString('utf8').replace(/^\uFEFF/, '')) as unknown };
  }
  const manifest = await load('compass-my2027-source.json');
  const config = manifest.value as {
    capture: { file: string; sha256: string };
    identities: { file: string; sha256: string };
  };
  if (!config?.capture || !config?.identities) throw new Error('COMPASS_TRUSTED_MANIFEST_REQUIRED');
  const capture = await load(config.capture.file, config.capture.sha256);
  const identities = await load(config.identities.file, config.identities.sha256);
  const bundle = buildCompassMmvDiscovery(
    capture.value,
    identities.value as Parameters<typeof buildCompassMmvDiscovery>[1],
  );
  return {
    ...bundle,
    run: {
      ...bundle.run,
      runMode: 'VERIFIED_COMPASS_SERVER_IMPORT',
      input: {
        ...bundle.run.input,
        captureSha256: capture.sha,
        identitySha256: identities.sha,
        manifestSha256: manifest.sha,
      },
    },
  };
}

/** Server job, not a browser action. Database execution gate independently defaults OFF. */
export async function importTrustedCompassOriginals(
  client: SupabaseClient,
  directory: string,
  enabled = false,
) {
  if (!enabled) throw new Error('COMPASS_IMPORT_DISABLED');
  return ingestTrustedCompassSource(client, await loadTrustedCompassOriginals(directory));
}
