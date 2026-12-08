import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import {
  buildCompleteConfiguratorEquipmentReport,
  type CompleteConfiguratorEquipmentCapture,
} from './configurator-complete-capture';

type CaptureBatch = {
  schemaVersion: 'configurator-full-capture-v1';
  captures: CompleteConfiguratorEquipmentCapture[];
};

/** Pure decoder to test the local JSON handoff without file system access. */
export function parseCompleteCaptureBatch(data: unknown): CaptureBatch {
  if (typeof data !== 'object' || data === null || Array.isArray(data)) {
    throw new Error('CONFIGURATOR_CAPTURE_BATCH_INVALID');
  }
  const source = data as Partial<CaptureBatch>;
  if (source.schemaVersion !== 'configurator-full-capture-v1' ||
      !Array.isArray(source.captures) ||
      source.captures.length < 1 || source.captures.length > 10) {
    throw new Error('CONFIGURATOR_CAPTURE_SCHEMA_INVALID');
  }
  const captured = source.captures;
  const keys = new Set<string>();
  for (const capture of captured) {
    if (!capture || typeof capture !== 'object' ||
        !capture.identity || typeof capture.identity !== 'object' ||
        !Array.isArray(capture.equipmentLabels)) {
      throw new Error('CONFIGURATOR_CAPTURE_ROW_INVALID');
    }
    if (capture.identity.market !== 'BR') throw new Error('CONFIGURATOR_CAPTURE_MARKET_MISMATCH');
    const key = [capture.identity.market,capture.identity.brand,
      capture.identity.model,capture.identity.version,capture.identity.modelYear].join('|').toLowerCase();
    if (keys.has(key)) throw new Error('CONFIGURATOR_CAPTURE_DUPLICATE_MMV');
    keys.add(key);
  }
  return { schemaVersion: 'configurator-full-capture-v1', captures: captured };
}
export function buildCompleteCaptureBatchReport(data: unknown) {
  const batch = parseCompleteCaptureBatch(data);
  const reports = batch.captures.map(buildCompleteConfiguratorEquipmentReport);
  return {
    schemaVersion: 'configurator-full-report-v1',
    dryRun: true,
    captureCount: reports.length,
    sourceLines: reports.reduce((n,r) => n + r.sourceCount,0),
    equipmentObservations: reports.reduce((n,r) => n + r.equipmentCount,0),
    metadataLines: reports.reduce((n,r) => n + r.metadataCount,0),
    canonicalWrites: 0 as const,
    reports,
  };
}
async function main(argv: string[]): Promise<void> {
  if (argv.length !== 2 || argv.some(x => !x.trim())) {
    throw new Error('Usage: tsx configurator/complete-capture-cli.ts <input.json> <report.json>');
  }
  const inputPath = resolve(argv[0]!);
  const outputPath = resolve(argv[1]!);
  if (inputPath === outputPath) throw new Error('CONFIGURATOR_CAPTURE_INPUT_OUTPUT_SAME');
  const parsed: unknown = JSON.parse(await readFile(inputPath, 'utf8'));
  const result = buildCompleteCaptureBatchReport(parsed);
  await writeFile(outputPath, JSON.stringify(result, null, 2) + '\n', { flag:'wx' });
  console.log(JSON.stringify({
    schemaVersion: result.schemaVersion, dryRun: true,
    captureCount: result.captureCount,
    sourceLines: result.sourceLines,
    equipmentObservations: result.equipmentObservations,
    metadataLines: result.metadataLines,
    canonicalWrites: 0,
    outputFile: outputPath,
  }));
}
if (process.argv[1]?.replaceAll('\\', '/').endsWith('/complete-capture-cli.ts')) {
  main(process.argv.slice(2)).catch(err => {
    console.error('CONFIGURATOR_CAPTURE_IMPORT_FAILED:',err instanceof Error ? err.message : 'UNKNOWN');
    process.exitCode = 1;
  });
}
