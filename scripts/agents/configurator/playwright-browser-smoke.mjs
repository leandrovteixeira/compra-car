import assert from 'node:assert/strict';
import { PlaywrightConfiguratorPort } from './playwright-configurator-port';
import { runAuthorizedConfiguratorDiscovery } from './authorized-configurator-run';
import { handoffConfiguratorToSpecAgent27 } from './configurator-spec-handoff';
import { reconcileSpecDocuments27 } from '../../../packages/core/src/agents/spec-agent-reconciliation.ts';

const moduleUrl = process.env.PLAYWRIGHT_MODULE_URL;
if (!moduleUrl) throw new Error('PLAYWRIGHT_MODULE_URL_REQUIRED');
const { chromium } = await import(moduleUrl);
const browser = await chromium.launch({ channel: 'chrome', headless: true });
try {
  const context = await browser.newContext({ serviceWorkers: 'block', acceptDownloads: false });
  const page = await context.newPage();
  const sourceUrl = 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21';
  const html = `<!doctype html><html lang="pt-br"><head><meta charset="utf-8"><title>Piloto sintético</title></head>
<body><main><p>1. Escolha uma</p><p>Versão</p>
<button onclick="select('COMPASS SPORT FLEX 2027')">COMPASS SPORT FLEX 2027</button>
<button onclick="select('COMPASS LONGITUDE FLEX 2027')">COMPASS LONGITUDE FLEX 2027</button>
<p>próximo: Cor</p><h2>Seu carro</h2>
<div id="chosen">COMPASS SPORT FLEX 2027</div><div>Valor Total</div>
<h2>Itens de Série</h2>
<ul id="equipment"><li>Não foram encontrados itens de série para a versão selecionada.</li></ul>
<h2>CORES DISPONÍVEIS</h2><div>PRETO CARBON</div>
</main><script>
function select(name) {
  document.getElementById('chosen').textContent = name;
  document.getElementById('equipment').innerHTML =
    name.includes('LONGITUDE')
    ? '<li>Freio de estacionamento eletrônico</li><li>Sensor de chuva</li>'
    : '<li>Freio de estacionamento eletrônico</li><li>Seis airbags</li>';
}
</script></body></html>`;
  // Hermetic route interception: neither Jeep nor any other real site is accessed.
  await context.route('**/*', async (route) => {
    if (route.request().url() === sourceUrl) {
      await route.fulfill({ status: 200, contentType: 'text/html; charset=utf-8', body: html });
    } else {
      await route.abort('blockedbyclient');
    }
  });
  await page.goto(sourceUrl, { waitUntil: 'domcontentloaded' });
  console.log('SYNTHETIC_VISIBLE_TEXT', JSON.stringify(await page.locator('main').innerText()));
  const port = new PlaywrightConfiguratorPort(page, {
    brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
  });
  let result;
  try {
    result = await runAuthorizedConfiguratorDiscovery(port, {
    sourceUrl, brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
  }, {
    sourceId: 'synthetic-browser-smoke',
    officialDomains: ['www.jeep.com.br'],
    automationAuthorized: true,
    bulkIngestAuthorized: false,
    factsReuseReviewRequired: false,
    notes: 'Local route intercept only. NEVER use this test policy on the live site.',
    });
  } catch (error) {
    console.error('SYNTHETIC_DOM_DUMP', JSON.stringify(await page.locator('main').innerText().catch(() => 'PAGE_CLOSED')));
    throw error;
  }
  assert.equal(result.coveredTrims, 2);
  assert.equal(result.evidences.length, 4);
  assert(result.evidences.some((e) => e.identity.version.includes('SPORT') && e.itemLabel === 'Seis airbags'));
  assert(result.evidences.some((e) => e.identity.version.includes('LONGITUDE') && e.itemLabel === 'Sensor de chuva'));
  assert(!result.evidences.some((e) => e.identity.version.includes('LONGITUDE') && e.itemLabel === 'Seis airbags'));
  assert.equal(result.statesVisited, 6);
  assert.equal(result.coverage.filter((x) => x.status === 'UNSUPPORTED').length, 4);
  assert.equal(result.blockedCanonicalApplication, true);
  // Exercise the actual Sprint 27 reconciliation kernel with evidence captured
  // by Chromium. These product IDs are synthetic; no database is touched.
  const aliases = [
    { alias: 'Freio de estacionamento eletrônico', specCode: 'E_BRAKE', approved: true },
    { alias: 'Seis airbags', specCode: 'AIRBAGS', approved: true },
    { alias: 'Sensor de chuva', specCode: 'RAIN_SENSOR', approved: true },
  ];
  const reports = [];
  for (const version of ['COMPASS SPORT FLEX 2027', 'COMPASS LONGITUDE FLEX 2027']) {
    const target = {
      productId: 'synthetic-' + version.toLowerCase().replaceAll(' ', '-'),
      brand: 'Jeep', model: 'Compass', version, modelYear: 2027,
    };
    const evidenceForVersion = result.evidences.filter((e) => e.identity.version === version);
    const handoff = handoffConfiguratorToSpecAgent27(evidenceForVersion, target);
    const recon = reconcileSpecDocuments27({
      target, documents: [handoff.document], aliases,
      binaryCatalog: ['E_BRAKE', 'AIRBAGS', 'RAIN_SENSOR'], budgetUsd: 2,
    });
    assert.equal(recon.telemetry.deterministicMatches, 2);
    assert.equal(handoff.document.completeEquipmentInventory, false);
    assert.equal(recon.changes.length, 2);
    reports.push(recon);
  }
  assert(reports[0].specs.some((e) => e.specCode === 'AIRBAGS'));
  assert(!reports[1].specs.some((e) => e.specCode === 'AIRBAGS'));
  assert(reports[1].specs.some((e) => e.specCode === 'RAIN_SENSOR'));
  console.log('PLAYWRIGHT_CHROMIUM_SMOKE_PASS trims=2 evidences=4 reconciled=4 cross_mmv=0 live_requests=0');
  await context.close();
} finally {
  await browser.close();
}
