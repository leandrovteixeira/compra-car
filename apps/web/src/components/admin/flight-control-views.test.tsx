import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';
import { FlightCatalogView, FlightNav, FlightPolicies } from './flight-control-views';
import { AgentJobQueue } from './agent-job-queue';

vi.mock('@/application/admin/flight-control-actions', () => ({
  changeFlightPolicy: vi.fn(),
}));

describe('Flight Control views', () => {
  it('labels materialized, running and financially blocked jobs separately', () => {
    const base = {
      jobType: 'SPEC_INTELLIGENCE',
      brand: 'Jeep',
      input: {},
      runId: null,
      createdAt: '2026-12-09T12:00:00Z',
      claimedAt: null,
      completedAt: null,
    };
    const html = renderToStaticMarkup(
      <AgentJobQueue
        items={[
          { ...base, id: 'queued', status: 'QUEUED', error: null },
          { ...base, id: 'running', status: 'RUNNING', error: null },
          {
            ...base,
            id: 'failed',
            status: 'FAILED',
            error: { code: 'COST_BUDGET_NOT_CONFIGURED' },
          },
        ]}
      />,
    );
    expect(html).toContain('Materializado · na fila');
    expect(html).toContain('Executando');
    expect(html).toContain('Bloqueio financeiro');
  });
  it('renders six areas and marks only the current page', () => {
    const html = renderToStaticMarkup(<FlightNav area="catalog" />);
    expect(html.match(/href="/gu)).toHaveLength(6);
    expect(html.match(/aria-current="page"/gu)).toHaveLength(1);
    expect(html).toContain('area=catalog');
    expect(html).toContain('Catálogo');
  });

  it('distinguishes an unavailable view from an empty result', () => {
    const html = renderToStaticMarkup(
      <FlightCatalogView data={null} area="catalog" page={1} gate="OFF" />,
    );
    expect(html).toContain('indisponível');
    expect(html).not.toContain('Nenhum MMV');
  });

  it('keeps policy writes out of the read-only interface', () => {
    const html = renderToStaticMarkup(
      <FlightPolicies
        policy={{
          version: 1,
          mode: 'DISABLED',
          paused: true,
          month_usd: 100,
          day_usd: 3,
          agent_day_usd: 1,
          global_slots: 3,
          brand_slots: 1,
          profiles: {},
        }}
        canWrite={false}
        result="stale"
      />,
    );
    expect(html).toContain('OFF');
    expect(html).toContain('A política mudou');
    expect(html).not.toContain('<form');
  });
});
