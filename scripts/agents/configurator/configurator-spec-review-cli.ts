import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { prepareSemanticReview, type ReviewQaSnapshot } from './configurator-spec-review-preview';

const escapeHtml = (value: unknown) =>
  String(value ?? '').replace(
    /[&<>"']/g,
    (match) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[match]!,
  );

export function renderSemanticReviewPreview(report: ReturnType<typeof prepareSemanticReview>) {
  const rank = new Map(report.interpretiveOrder.map((item) => [item.businessKey, item.rank]));
  const sorted = [...report.cases].sort(
    (a, b) =>
      (rank.get(a.queueItem.businessKey) ?? Infinity) -
      (rank.get(b.queueItem.businessKey) ?? Infinity),
  );
  const cards = sorted
    .map((item) => {
      const versions = item.individualLinks
        .map((link) => {
          const value = link.suggestedValue;
          return `<li><strong>${escapeHtml(link.evidence[0]!.identity.version)}</strong>
        <label>Valor sugerido <input value="${escapeHtml(value.value)}" ${value.editable ? '' : 'readonly'}></label>
        <span>${escapeHtml([value.kind, value.unit].filter(Boolean).join(' · '))} · ${escapeHtml(link.state)}</span>
        ${link.conflict ? '<p>Conflito aberto. Consulte a evidência antes de decidir.</p>' : ''}
        <ul>${link.evidence.map((e) => `<li>${escapeHtml(e.rawLabel)} <a href="${escapeHtml(e.sourceUrl)}">Fonte</a></li>`).join('')}</ul></li>`;
        })
        .join('');
      const aliases = item.aliasDrafts
        .map((alias) => `<li>${escapeHtml(alias.label)} · GLOBAL · requer aprovação</li>`)
        .join('');
      return `<details><summary>${rank.has(item.queueItem.businessKey) ? 'Prioridade ' + rank.get(item.queueItem.businessKey) + ' · ' : ''}${escapeHtml(item.queueItem.title)}</summary>
      <p>${escapeHtml(item.queueItem.shortDescription)}</p>
      <p>${escapeHtml(item.proposal.spec?.code ?? 'Sem alvo canônico')} · ${escapeHtml(item.confidence)}</p>
      <ul>${versions}</ul>${aliases ? `<h3>Aliases globais propostos</h3><ul>${aliases}</ul>` : ''}
      <p>${item.actions.map((action) => `<button type="button" disabled>${escapeHtml(action.label)}</button>`).join(' ')}</p>
    </details>`;
    })
    .join('');
  return `<!DOCTYPE html><html lang="pt-BR"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Prévia de revisão Spec Agent</title>
  <style>body{font:1rem system-ui;max-width:67rem;margin:2rem auto;padding:0 1rem}details{border-block-end:1px solid #bbb;padding:.8rem 0}summary{cursor:pointer;font-weight:600}li{margin:.5rem 0}input{max-width:90%;margin:.3rem}button{margin:.25rem}</style>
  <h1>Prévia de revisão Spec Agent</h1><p>Dry-run. As edições são locais à página. Nenhuma decisão é gravada.</p>
  <p>${report.totals.operatorReviewCards} cartões, ${report.totals.interpretationCards} interpretativos, ${report.totals.resolvedMmvs} MMVs resolvidos</p>
  ${cards}</html>`;
}

async function readJson(path: string): Promise<unknown> {
  return JSON.parse((await readFile(path, 'utf8')).replace(/^\uFEFF/, '')) as unknown;
}
async function main() {
  const inputs = process.argv.slice(2);
  const [semantic, snapshot, json, html] = inputs;
  if (
    !semantic ||
    !snapshot ||
    !json ||
    !html ||
    inputs.length !== 4 ||
    new Set(inputs.map((file) => resolve(file))).size !== 4
  )
    throw new Error(
      'Usage: tsx configurator/configurator-spec-review-cli.ts <semantic-report> <qa-snapshot> <new-json> <new-html>',
    );
  const report = prepareSemanticReview(
    (await readJson(semantic)) as Parameters<typeof prepareSemanticReview>[0],
    (await readJson(snapshot)) as ReviewQaSnapshot,
  );
  await writeFile(json, JSON.stringify(report, null, 2) + '\n', { flag: 'wx' });
  await writeFile(html, renderSemanticReviewPreview(report), { flag: 'wx' });
  console.log(JSON.stringify(report.totals));
}
if (process.argv[1]?.replaceAll('\\', '/').endsWith('/configurator-spec-review-cli.ts')) {
  void main().catch((error) => {
    console.error(error instanceof Error ? error.message : 'SEMANTIC_REVIEW_PREVIEW_FAILED');
    process.exitCode = 1;
  });
}
