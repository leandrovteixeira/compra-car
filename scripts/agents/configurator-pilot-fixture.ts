import type {
  BrandConnectorResearchInput,
  BrandConnectorResearchProvider,
  BrandConnectorResearch,
  ConnectorSourceEntry,
} from '@compra-car/core/agents';

/**
 * Offline research fixtures grounded in public configurator metadata.
 * These are not browser captures and do not validate live accessibility.
 * Only used when the CLI is explicitly invoked with --provider fixture.
 */
const FIXTURES = {
  jeep: {
    brand: 'Jeep',
    domain: 'www.jeep.com.br',
    url: 'https://www.jeep.com.br/compass/monte.html?mvs=675CA21',
    model: 'Compass 2027',
    versions: [
      'Sport Flex 2027', 'Longitude Flex 2027',
      'Longitude Night Eagle MHEV 2027',
      'Serie S MHEV 2027', 'Blackhawk Hurricane Flex 2027',
    ],
  },
  peugeot: {
    brand: 'Peugeot',
    domain: 'www.peugeot.com.br',
    url: 'https://www.peugeot.com.br/gama/peugeot-208/monte.html',
    model: '208 26/27',
    versions: [
      'Style 1.0 MT 26/27', 'Allure T200 AT 26/27',
      'GT T200 MHEV AT 26/27',
    ],
  },
} as const;

export function hasConfiguratorPilotFixture(brand: string): boolean {
  return Object.prototype.hasOwnProperty.call(FIXTURES, brand.toLowerCase());
}

export class ConfiguratorPilotResearchFixture implements BrandConnectorResearchProvider {
  async researchConnector(input: BrandConnectorResearchInput): Promise<BrandConnectorResearch> {
    const fixture = FIXTURES[input.brand.toLowerCase() as keyof typeof FIXTURES];
    if (!fixture || input.market !== 'BR') throw new Error('CONFIGURATOR_PILOT_FIXTURE_NOT_AVAILABLE');
    const sources: ConnectorSourceEntry[] = [
      { type: 'MODEL_INDEX', url: 'https://' + fixture.domain + '/', priority: 1,
        notes: 'Synthetic fixture: official site home, not a verified current model index' },
      { type: 'CONFIGURATOR', url: fixture.url, priority: 2,
        notes: 'Research-only multistep configurator; no live browser navigation' },
    ];
    return {
      observedBrandLabel: fixture.brand,
      canonicalBrand: fixture.brand,
      aliases: [],
      market: input.market,
      candidateDomains: [fixture.domain],
      sourceEntries: sources,
      searchHints: ['configurador ' + fixture.model, 'monte o seu ' + fixture.model],
      terminologyHints: ['versão', 'cor', 'kit opcionais', 'acessórios', 'resumo'],
      confidence: 0.75,
      warnings: [
        'Pilot uses an offline research fixture, not a live official-site extraction.',
        'Actual model/trim MY identity and standard-equipment values require independent verification.',
      ],
      evidence: [
        {
          url: 'https://' + fixture.domain + '/',
          title: 'Synthetic official-domain fixture',
          excerpt: 'Fixture metadata is not proof of current official-domain status.',
        },
        {
          url: fixture.url,
          title: 'Monte o seu ' + fixture.model + ' — offline snapshot',
          excerpt: 'Versão → Cor → Kit Opcionais → Acessórios → Resumo. ' +
            'Publicly displayed trim labels: ' + fixture.versions.join('; '),
        },
      ],
      verificationSummary: 'Offline configurator pilot for ' + fixture.model +
        ': ' + fixture.versions.length + ' version labels seeded from public metadata; no live browser verification.',
      checksPerformed: ['Fixture-only configurator behavior recognition; no website access'],
      driftDetected: false,
    };
  }
}
