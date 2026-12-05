import { describe, expect, it } from 'vitest';
import { enrichConfiguratorSources } from './brand-configurator-source-intelligence';
import type { BrandConnectorResearch } from '@compra-car/core/agents';

const base = {
  candidateDomains: ['www.peugeot.com.br'],
  sourceEntries: [
    { type: 'CONFIGURATOR', url: 'https://www.peugeot.com.br/configurador.html', priority: 2, notes: 'Official configurator' },
    { type: 'MODEL_PAGE', url: 'https://www.peugeot.com.br/carros/208.html', priority: 1, notes: 'Official model' },
  ],
  evidence: [{
    url: 'https://www.peugeot.com.br/configurador.html',
    title: 'Configurador',
    excerpt: 'Versão → Cor → Kits opcionais → Acessórios → Resumo',
  }],
  checksPerformed: [],
  warnings: [],
  verificationSummary: 'Official page discovered.',
} as unknown as BrandConnectorResearch;

describe('Brand Connector configurator intelligence', () => {
  it('adds behavior hints without changing source types or inventing specs', () => {
    const next = enrichConfiguratorSources(base);
    expect(next.sourceEntries).toHaveLength(2);
    expect(next.sourceEntries[0]?.type).toBe('CONFIGURATOR');
    expect(next.sourceEntries[0]?.notes).toContain('SELECT_TRIM');
    expect(next.sourceEntries[0]?.notes).toContain('READ_SUMMARY');
    expect(next.sourceEntries[1]).toEqual(base.sourceEntries[1]);
    expect(next.verificationSummary).toContain('navigation not verified');
    expect(next.evidence).toEqual(base.evidence);
  });
  it('marks unobserved navigation as unknown, without claiming verification', () => {
    const next = enrichConfiguratorSources({ ...base, evidence: [] });
    expect(next.sourceEntries[0]?.notes).toContain('not yet evidenced');
    expect(next.warnings.join(' ')).toContain('remain unverified');
  });
  it('does not modify research with no configurator source', () => {
    const next = enrichConfiguratorSources({ ...base, sourceEntries: base.sourceEntries.slice(1) });
    expect(next.sourceEntries[0]).toEqual(base.sourceEntries[1]);
    expect(next.warnings).toEqual(base.warnings);
  });
});
