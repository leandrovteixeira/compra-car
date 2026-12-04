import { chromium } from 'playwright-core';
import { expect, it } from 'vitest';
import { captureJeep, jeepUrl } from './browser-worker-jeep';
import type { CompleteConfiguratorEquipmentCapture } from './configurator-complete-capture';

const executablePath = process.env.BROWSER_WORKER_TEST_CHROME;
const sport = 'COMPASS SPORT FLEX 2027';
const longitude = 'COMPASS LONGITUDE FLEX 2027';
const html = `
<div data-testid="geolocation-form" style="position:fixed;inset:0;background:white;z-index:1">
  <input placeholder="Cidade"><ul hidden><li>São Paulo - SP</li></ul><button>TROCAR</button>
</div><span id="city"></span>
<div class="car-details-card"><p class="title">${sport}</p></div>
<div class="car-details-card"><p class="title">${longitude}</p></div>
<div>Seu carro</div><div id="summary"></div><div>ITENS DE SÉRIE</div><div id="equipment"></div><div>CORES DISPONÍVEIS</div>
<script>
const overlay = document.querySelector('[data-testid=geolocation-form]');
overlay.querySelector('input').oninput = () => { overlay.querySelector('ul').hidden = false; };
let selectedCity = false;
overlay.querySelector('li').onclick = () => { selectedCity = true; };
overlay.querySelector('button').onclick = () => {
  if (selectedCity) { overlay.remove(); document.querySelector('#city').textContent = 'SÃO PAULO'; }
};
fetch('https://mvs-service.k8s.fcalatam.com.br/mvs?year=2027&market=pt-BR');
for (const [index, card] of [...document.querySelectorAll('.car-details-card')].entries()) {
  card.onclick = async () => {
    document.querySelector('#summary').textContent = card.innerText;
    const response = await fetch('https://part-service.k8s.fcalatam.com.br/v2/item?year=2027&market=pt-BR&behavior=FEATURED&mvsCode=' + (index ? 'L' : 'S'));
    const rows = await response.json();
    setTimeout(() => document.querySelector('#equipment').replaceChildren(...rows.map(row => {
      const element = document.createElement('div'); element.textContent = row.name; return element;
    })), 700);
  };
}
</script>
`;

it.skipIf(!executablePath)(
  'aguarda a lista correspondente à versão no Chrome com rede sintética',
  async () => {
    const browser = await chromium.launch({ executablePath, chromiumSandbox: true });
    try {
      const context = await browser.newContext();
      await context.route('**/*', (route) => {
        const url = new URL(route.request().url());
        if (url.href === jeepUrl)
          return route.fulfill({ contentType: 'text/html; charset=utf-8', body: html });
        const headers = { 'access-control-allow-origin': '*' };
        if (url.pathname === '/mvs')
          return route.fulfill({
            headers,
            json: [
              { code: 'S', versionName: sport, year: '2027' },
              { code: 'L', versionName: longitude, year: '2027' },
            ],
          });
        if (url.pathname === '/v2/item')
          return route.fulfill({
            headers,
            json: [
              'Comum',
              url.searchParams.get('mvsCode') === 'S' ? 'Sport' : 'Longitude',
              'MODEL YEAR 2027',
            ].map((name) => ({ name, behavior: 'FEATURED' })),
          });
        return route.abort();
      });
      const page = await context.newPage();
      const captures: CompleteConfiguratorEquipmentCapture[] = [];
      const issues: string[] = [];
      await captureJeep(page, {
        sourceUrl: jeepUrl,
        signal: new AbortController().signal,
        stepMs: 5000,
        maxEvidence: 10,
        onDiscovered: (names) => expect(names).toEqual([sport, longitude]),
        onCapture: (capture) => captures.push(capture),
        onIssue: (_, issue) => issues.push(issue),
      });
      expect(issues).toEqual([]);
      expect(
        captures.map((capture) => [capture.manufacturerVersionCode, capture.equipmentLabels]),
      ).toEqual([
        ['S', ['Comum', 'Sport', 'MODEL YEAR 2027']],
        ['L', ['Comum', 'Longitude', 'MODEL YEAR 2027']],
      ]);
    } finally {
      await browser.close();
    }
  },
  15000,
);
