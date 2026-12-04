import { describe, expect, it, vi } from 'vitest';
import {
  parseConfiguratorTrims, readConfiguratorStandardEquipment,
  PlaywrightConfiguratorPort, type ConfiguratorPage, type ConfiguratorLocator,
} from './playwright-configurator-port';
import { runConfiguratorDiscovery } from './configurator-driver';

const text = `1. Escolha uma
Versão
COMPASS SPORT FLEX 2027
R$ 174.990,00
Mais detalhes
COMPASS LONGITUDE FLEX 2027
R$ 199.990,00
Mais detalhes
próximo: Cor
Seu carro
COMPASS SPORT FLEX 2027
Valor Total
R$ 174.990,00
Itens de Série
Apple Carplay e Android Auto sem fio
Freio de estacionamento eletrônico
CORES DISPONÍVEIS
PRETO CARBON`;
function pageFixture(geolocationVisible = false, delayedEquipmentTicks = 0): ConfiguratorPage {
  let selected = 'COMPASS SPORT FLEX 2027';
  let selectedEquipment: 'NONE' | 'SPORT' | 'LONGITUDE' = 'NONE';
  let equipmentPending: 'SPORT' | 'LONGITUDE' | null = null;
  let remainingTicks = 0;
  const currentText = () => {
    let rendered = text.replaceAll('COMPASS SPORT FLEX 2027\\nValor Total', selected + '\\nValor Total');
    if (selectedEquipment === 'NONE') {
      rendered = rendered.replace('Apple Carplay e Android Auto sem fio\\nFreio de estacionamento eletrônico',
        'Não foram encontrados itens de série para a versão selecionada.');
    } else if (selectedEquipment === 'LONGITUDE') {
      rendered = rendered.replace('Apple Carplay e Android Auto sem fio', 'Piloto automático adaptativo');
    }
    return rendered;
  };
  const activate = (label: string) => {
    selected = label;
    const next = label.includes('LONGITUDE') ? 'LONGITUDE' : 'SPORT';
    if (delayedEquipmentTicks > 0) {
      equipmentPending = next;
      remainingTicks = delayedEquipmentTicks;
    } else {
      selectedEquipment = next;
    }
  };
  const locator: ConfiguratorLocator = {
    innerText: vi.fn(async () => text.replaceAll('COMPASS SPORT FLEX 2027\nValor Total', selected + '\nValor Total')),
    count: vi.fn(async () => 1),
    isVisible: vi.fn(async () => false),
    allInnerTexts: vi.fn(async () => ['COMPASS SPORT FLEX 2027', 'COMPASS LONGITUDE FLEX 2027']),
    click: vi.fn(async () => {}),
    first: () => locator,
    filter: () => locator,
  };
  return {
    goto: vi.fn(async () => {}),
    locator: vi.fn((selector) => {
      if (selector === '[data-testid="geolocation-form"]') {
        return {
          ...locator,
          count: vi.fn(async () => geolocationVisible ? 1 : 0),
          isVisible: vi.fn(async () => geolocationVisible),
          first() { return this; },
        };
      }
      if (selector === '.car-details-card') {
        return {
          ...locator,
          filter: ({ hasText }: { hasText: string }) => ({
            ...locator,
            click: vi.fn(async () => { activate(hasText); }),
            first() { return this; },
          }),
        };
      }
      return locator;
    }),
    getByText: vi.fn((label) => ({
      ...locator,
      click: vi.fn(async () => { activate(label); }),
      first() { return this; },
    })),
    url: () => 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    close: vi.fn(async () => {}),
    waitForTimeout: vi.fn(async () => {
      if (equipmentPending && --remainingTicks <= 0) {
        selectedEquipment = equipmentPending;
        equipmentPending = null;
      }
    }),
  };
}
describe('Playwright-compatible browser port', () => {
  it('waits for equipment refresh after summary changes to Longitude', async () => {
    const page = pageFixture(false, 4);
    const port = new PlaywrightConfiguratorPort(page, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
    });
    const result = await runConfiguratorDiscovery(port, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
      sourceUrl: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    });
    const longitude = result.evidences.filter((e) => e.identity.version.includes('LONGITUDE'));
    expect(longitude).toHaveLength(2);
    expect(longitude.some((e) => e.itemLabel === 'Piloto automático adaptativo')).toBe(true);
    expect(longitude.some((e) => e.itemLabel === 'Apple Carplay e Android Auto sem fio')).toBe(false);
    expect(page.waitForTimeout).toHaveBeenCalled();
  });
  it('stops before the trim click if local geolocation form covers the page', async () => {
    const page = pageFixture(true);
    const port = new PlaywrightConfiguratorPort(page, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
    });
    await port.open('https://www.jeep.com.br/compass/monte.html');
    const trims = await port.availableTrims();
    expect(trims).toHaveLength(2);
    await expect(port.selectTrim(trims[0]!))
      .rejects.toThrow('CONFIGURATOR_GEOLOCATION_ACTION_REQUIRED');
    expect(page.getByText).not.toHaveBeenCalled();
    await port.close();
  });
  it('does not interpret an unselected configuration as equipment evidence', async () => {
    const page = pageFixture(true);
    const port = new PlaywrightConfiguratorPort(page, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
    });
    await port.open('https://www.jeep.com.br/compass/monte.html');
    await expect(port.snapshot('standard'))
      .rejects.toThrow('CONFIGURATOR_TRIM_NOT_CONFIRMED');
    await port.close();
  });
  it('reports HTTP 403 as access denied before interpreting missing version labels', async () => {
    const page = pageFixture();
    page.goto = vi.fn(async () => ({ status: () => 403 }));
    const port = new PlaywrightConfiguratorPort(page, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
    });
    await expect(port.open('https://www.jeep.com.br/compass/monte.html'))
      .rejects.toThrow('CONFIGURATOR_SOURCE_HTTP_403');
    await port.close();
  });
  it('parses version labels without treating price as a trim', () => {
    expect(parseConfiguratorTrims(text, 'Compass', 2027)).toHaveLength(2);
    expect(parseConfiguratorTrims(text, 'Compass', 2026)).toHaveLength(0);
  });
  it('captures de-duplicated standard equipment, not prices or colors', () => {
    expect(readConfiguratorStandardEquipment(text)).toEqual([
      'Apple Carplay e Android Auto sem fio', 'Freio de estacionamento eletrônico',
    ]);
    expect(readConfiguratorStandardEquipment('Itens de Série\nNão foram encontrados itens de série para a versão selecionada.\nCORES DISPONÍVEIS')).toEqual([]);
  });
  it('navigates synthetic page through the existing discovery runner', async () => {
    const page = pageFixture();
    const port = new PlaywrightConfiguratorPort(page, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
    });
    const result = await runConfiguratorDiscovery(port, {
      brand: 'Jeep', model: 'Compass', market: 'BR', expectedModelYear: 2027,
      sourceUrl: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    });
    expect(result.coveredTrims).toBe(2);
    expect(result.evidences).toHaveLength(4);
    expect(result.evidences.every((x) => x.availability === 'STD')).toBe(true);
    expect(result.evidences.some((e) =>
      e.identity.version.includes('LONGITUDE') && e.itemLabel === 'Piloto automático adaptativo')).toBe(true);
    expect(result.evidences.some((e) =>
      e.identity.version.includes('LONGITUDE') && e.itemLabel === 'Apple Carplay e Android Auto sem fio')).toBe(false);
    expect(page.close).toHaveBeenCalledTimes(1);
  });
});
