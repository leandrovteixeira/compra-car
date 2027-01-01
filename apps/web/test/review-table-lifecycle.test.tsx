import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';
import { AgentReviewInbox, ReviewReadOnlyDetail } from '../src/components/admin/agent-review-inbox';
import { AgentReviewFilters } from '../src/components/admin/agent-review-filters';
import type { ReviewInboxRow } from '../src/application/admin/agent-review-inbox';
vi.mock('next/navigation', () => ({
  useRouter: () => ({ replace: vi.fn(), refresh: vi.fn() }),
  usePathname: () => '/admin/agents',
  useSearchParams: () => new URLSearchParams(),
}));
vi.mock('@/app/admin/agents/connector-decisions', () => ({ reviewConnectorAction: vi.fn() }));
vi.mock('@/app/admin/agents/model-year-decisions', () => ({ reviewModelYearAction: vi.fn() }));
vi.mock('@/app/admin/agents/spec-decisions', () => ({ reviewSpecFindingAction: vi.fn() }));
vi.mock('@/app/admin/agents/fipe-decisions', () => ({ reviewFipeCandidateAction: vi.fn() }));
vi.mock('@/app/admin/agents/generation-decisions', () => ({
  reviewGenerationDecisionAction: vi.fn(),
}));
vi.mock('@/app/admin/agents/operator-binding-actions', () => ({ decideOperatorSpec: vi.fn() }));
vi.mock('@/app/admin/agents/price-decisions', () => ({ reviewPriceFindingAction: vi.fn() }));
vi.mock('@/app/admin/agents/spec-source-validity/actions', () => ({
  decideSourceValidityAction: vi.fn(),
}));
vi.mock('@/app/admin/agents/spec-value-decisions', () => ({ reviewSpecValueAction: vi.fn() }));
const row = {
  caseId: 'FINDING:wey',
  findingId: 'wey',
  businessKey: 'FINDING:wey',
  caseKind: 'PRICE_NEW',
  brand: 'GWM',
  model: 'Wey 07',
  version: 'PHEV',
  title: 'Preço',
  sourceAgent: 'PRICE_INTELLIGENCE',
  agentLabel: 'Preço',
  status: 'INVESTIGATING',
  recommendation: 'Conferindo a fonte oficial.',
  confidence: null,
  observedAt: '2026-12-29',
  runId: 'run',
  priorRuns: 1,
} as ReviewInboxRow;
describe('original review table with a single lifecycle', () => {
  it('restores original columns and renders investigations within the same table', () => {
    const html = renderToStaticMarkup(
      <AgentReviewInbox
        items={[row, { ...row, caseId: 'resolved', findingId: 'h6', status: 'RESOLVED' }]}
        sort="date"
        direction="desc"
      />,
    );
    expect(html).toContain('<table');
    for (const label of [
      'Marca',
      'Modelo',
      'VERSÃO',
      'DESCOBERTA',
      'VALOR',
      'Agente',
      'Data',
      'Confiança',
      'STATUS',
      'RECOMENDAÇÃO',
      'Investigando',
      'Resolvido',
    ])
      expect(html).toContain(label);
    expect(html).not.toContain('Em investigação');
  });
  it.each(['INVESTIGATING', 'RESOLVED'] as const)(
    'never mounts decision controls for %s',
    (status) => {
      const html = renderToStaticMarkup(<ReviewReadOnlyDetail row={{ ...row, status }} />);
      expect(html).toContain('Ver evidências e histórico');
      expect(html).not.toMatch(/<form|<button|Aprovar|value="ACCEPT"/u);
    },
  );
  it('keeps the existing filters and adds Investigando/Resolvido', () => {
    const html = renderToStaticMarkup(
      <AgentReviewFilters
        initialSearch=""
        agent=""
        status="INVESTIGATING"
        sort="date"
        direction="desc"
      />,
    );
    for (const value of [
      'WAITING',
      'INVESTIGATING',
      'RESOLVED',
      'POSTPONED',
      'REJECTED',
      'APPROVED',
      'ALL',
    ])
      expect(html).toContain('value="' + value + '"');
    expect(html).toContain('Filtrar por agente');
    expect(html).toContain('Ordenar descobertas');
  });
});
