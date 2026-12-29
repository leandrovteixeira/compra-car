import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

// Input is an authorized, read-only pg_get_functiondef export. No database credentials.
const input = process.argv[2];
if (!input) throw new Error('Usage: node runtime-gate-inventory.mjs <function-export.json>');
const functions = JSON.parse(readFileSync(input, 'utf8'));
const baselines = {
  worker: 'a440de473be6b83687f097a8bde9e8e4be1bbf7b',
  web: 'c9336d87a086b4ec286b365f024be4dbe434fb84',
};
const dependencies = new Map(functions.map((f) => [f.name, new Set()]));
for (const f of functions) {
  for (const match of f.ddl.matchAll(/public\.([a-z0-9_]+)\s*\(/g)) {
    if (match[1] !== f.name) dependencies.get(match[1])?.add(f.signature);
  }
}
function classify(text, owner) {
  if (
    /auth\.|service_role|has_role|permission|actor_id|budget|usd|reserv|unknown|concurr|global_slots|advisory|for update|send_decision|sha256|integrity|fingerprint|dedup|duplicate|idempot|contradict|expir|publish|review|canonical/i.test(
      text,
    )
  )
    return 'SECURITY_OR_FINANCIAL_GUARD';
  if (/priceBatch|fipePilot/i.test(text)) return 'ACTIVE_OBSOLETE';
  if (/prev_|pilot|ford|jeep|leapmotor|niro|018100|volkswagen/i.test(owner + ' ' + text))
    return 'LEGACY_COMPATIBILITY';
  return 'ACTIVE_REQUIRED';
}
const catalog = functions.map((f) => ({
  name: f.name,
  signature: f.signature,
  definitionMd5: f.hash,
  sqlConsumers: [...(dependencies.get(f.name) ?? [])].sort(),
  calls: [...new Set([...f.ddl.matchAll(/public\.([a-z0-9_]+)\s*\(/g)].map((m) => m[1]))]
    .filter((n) => n !== f.name)
    .sort(),
  decisions: f.ddl
    .split('\n')
    .flatMap((text, index) =>
      !text.trimStart().startsWith('--') &&
      /\b(if|elsif|when|where|and|or|limit|raise|exception|on conflict)\b/i.test(text)
        ? [{ line: index + 1, classification: classify(text, f.name), expression: text.trim() }]
        : [],
    ),
}));
const sources = [];
for (const [surface, revision] of Object.entries(baselines)) {
  let output;
  try {
    output = execFileSync(
      'git',
      [
        'grep',
        '-n',
        '-E',
        String.raw`priceBatch|fipePilot|FORD|JEEP|LEAPMOTOR|NIRO|57014|AGENT_JOB_CLAIM_FAILED|\.rpc\(|reserve|financialPreflight|globalConcurrency`,
        revision,
        '--',
        'scripts/agents',
        'packages/adapter-supabase/src',
        'packages/core/src/agents',
        'apps/web/src',
      ],
      { encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 },
    );
  } catch (error) {
    if (error.status !== 1) throw error;
    output = '';
  }
  for (const row of output.trim().split('\n').filter(Boolean)) {
    const match = row.match(/^[^:]+:(.*?):(\d+):(.*)$/);
    if (!match || /test|fixture/i.test(match[1])) continue;
    sources.push({
      surface,
      revision,
      path: match[1],
      line: Number(match[2]),
      classification: classify(match[3], match[1]),
      expression: match[3].trim(),
    });
  }
}
const report = {
  version: 'QA_RUNTIME_GATE_INVENTORY_V1',
  baselines,
  method:
    'Static exhaustive public-function decision-line index; lexical categories are an audit aid. Critical operational overrides and recoveries are reviewed in RUNTIME_GATES_CONSOLIDATION.md. SQL consumers exclude dynamic/external clients; absence of a caller does not establish dead code.',
  deadCode:
    'No deletion justified by static analysis alone. Historical compatibility and rollback definitions retained.',
  functions: catalog,
  deployedSourceConsumers: sources,
};
mkdirSync('docs/agents/runtime-gates', { recursive: true });
writeFileSync('docs/agents/runtime-gates/inventory.json', JSON.stringify(report, null, 2) + '\n');
const count = catalog.reduce((sum, f) => sum + f.decisions.length, 0);
writeFileSync(
  'docs/agents/runtime-gates/INDEX.md',
  `# QA runtime gate inventory\n\n${catalog.length} public functions; ${count} SQL decision lines; ${sources.length} deployed source references.\n\nGenerated with \`node scripts/staging/runtime-gate-inventory.mjs <authorized-function-export.json>\`. Definition MD5 is the PostgreSQL definition hash, used for concurrency guards rather than evidence integrity. SHA-256 remains required for source snapshots.\n\nSee [reviewed before/after matrix](../RUNTIME_GATES_CONSOLIDATION.md) and [machine-readable inventory](inventory.json). Categories in the raw index describe the historical baseline; the matrix defines current operational disposition. No function is declared DEAD_CODE merely because no static caller was found. Dynamic clients remain an audit limitation.\n`,
);
console.log(
  JSON.stringify({ functions: catalog.length, decisions: count, sourceReferences: sources.length }),
);
