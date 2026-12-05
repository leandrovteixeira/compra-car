import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { expect, it } from 'vitest';
import {
  loadTrustedCompassOriginals,
  importTrustedCompassOriginals,
} from './trusted-compass-importer';
import type { LegacySupabaseClient } from '@compra-car/adapter-supabase';

it('não lê fontes nem escreve quando o importador está desligado', async () => {
  await expect(
    importTrustedCompassOriginals({} as LegacySupabaseClient, 'not-read'),
  ).rejects.toThrow('COMPASS_IMPORT_DISABLED');
});
it('recusa manifesto cujo conteúdo original não confere com o hash', async () => {
  const root = await mkdtemp(join(tmpdir(), 's27-trusted-source-'));
  try {
    await writeFile(join(root, 'capture.json'), '{}');
    await writeFile(join(root, 'identities.json'), '{}');
    await writeFile(
      join(root, 'compass-my2027-source.json'),
      JSON.stringify({
        capture: { file: 'capture.json', sha256: 'a'.repeat(64) },
        identities: { file: 'identities.json', sha256: 'b'.repeat(64) },
      }),
    );
    await expect(loadTrustedCompassOriginals(root)).rejects.toThrow(
      'COMPASS_SOURCE_FINGERPRINT_MISMATCH',
    );
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
