import { readFile, writeFile } from 'node:fs/promises';
const root = new URL('../../', import.meta.url);
const read = async (name: string) => {
  const bytes = await readFile(new URL(name, root));
  return bytes[0] === 0xff && bytes[1] === 0xfe
    ? bytes.subarray(2).toString('utf16le')
    : bytes.toString('utf8');
};
const [lint, tests, types, format, build, certification] = await Promise.all([
  read('.tmp-m42a2-lint-5.log'),
  read('.tmp-m42a2-test-all-5.log'),
  read('.tmp-m42a2-type-final.log'),
  read('.tmp-m42a2-format.log'),
  read('.tmp-m42a2-build-final.log'),
  read('docs/agents/receipts/planner-v2-m42a2-execution-postgres.json'),
]);
const failures = [...tests.matchAll(/@compra-car\/web:test:\s+FAIL\s+([^\r\n]+)/gu)].map(
  (m) => m[1],
);
const totals = [...tests.matchAll(/@compra-car\/([^:]+):test:\s+Tests\s+([^\r\n]+)/gu)].map(
  (m) => ({ package: m[1], result: m[2]?.trim() }),
);
const c = JSON.parse(certification);
const receipt = {
  version: 'PLANNER_V2_M42A2_CI_AUDIT_V1',
  capturedAt: new Date().toISOString(),
  checks: {
    lint: {
      pass: !lint.includes('ELIFECYCLE'),
      remainingPackage: 'web',
      reason: 'MAX_WARNINGS_ZERO',
      warnings: (lint.match(/\bwarning\s+/gu) ?? []).length,
    },
    test: { pass: !tests.includes('ELIFECYCLE'), totals, webFailures: failures },
    typecheck: { pass: !types.includes('ELIFECYCLE') && types.includes('9 successful') },
    format: {
      pass: !format.includes('ELIFECYCLE'),
      files: Number(format.match(/Code style issues found in (\d+) files/u)?.[1] ?? 0),
    },
    build: { pass: !build.includes('ELIFECYCLE') && build.includes('1 successful') },
    isolatedExecution: {
      pass: c.failed === 0,
      passed: c.passed,
      failed: c.failed,
      providerCalls: c.providerCalls,
    },
  },
  limitations: [
    'The nine initial core failures were removed by the documented risk audit, not skipped.',
    'Web failures were exposed after earlier packages could finish. No complete earlier Web baseline is asserted.',
    'No test was skipped or lint rule disabled by this milestone. Existing skipped integrations remain recorded.',
  ],
};
await writeFile(
  new URL('docs/agents/receipts/planner-v2-m42a2-ci-audit.json', root),
  JSON.stringify(receipt, null, 2) + '\n',
);
console.log(
  JSON.stringify({
    checks: receipt.checks.typecheck,
    webFailures: failures.length,
    contracts: c.passed,
    formatFiles: receipt.checks.format.files,
  }),
);
