import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import {
  reconcileSemanticCapture,
  type SemanticCatalogSpec,
  type SemanticGlobalAlias,
} from './configurator-semantic-reconciliation';

type Snapshot = {
  catalog: SemanticCatalogSpec[];
  aliases: SemanticGlobalAlias[];
};

async function json(path: string): Promise<unknown> {
  return JSON.parse((await readFile(path, 'utf8')).replace(/^\uFEFF/, '')) as unknown;
}

async function main() {
  const [capturePath, catalogPath, outputPath] = process.argv.slice(2);
  if (
    !capturePath ||
    !catalogPath ||
    !outputPath ||
    new Set([capturePath, catalogPath, outputPath].map((path) => resolve(path))).size !== 3
  )
    throw new Error(
      'Usage: tsx configurator/configurator-semantic-cli.ts <capture> <catalog snapshot> <new report>',
    );
  const snapshot = (await json(catalogPath)) as Partial<Snapshot> | null;
  if (
    !snapshot ||
    !Array.isArray(snapshot.catalog) ||
    !snapshot.catalog.length ||
    !Array.isArray(snapshot.aliases)
  )
    throw new Error('SEMANTIC_CATALOG_SNAPSHOT_INVALID');
  const report = reconcileSemanticCapture(
    await json(capturePath),
    snapshot.catalog,
    snapshot.aliases,
  );
  await writeFile(
    outputPath,
    JSON.stringify(
      {
        ...report,
        catalogSpecCount: snapshot.catalog.length,
        confirmedAliasCount: snapshot.aliases.length,
      },
      null,
      2,
    ) + '\n',
    { flag: 'wx' },
  );
  console.log(JSON.stringify(report.totals));
}
void main().catch((error) => {
  console.error(error instanceof Error ? error.message : 'SEMANTIC_RECONCILIATION_FAILED');
  process.exitCode = 1;
});
