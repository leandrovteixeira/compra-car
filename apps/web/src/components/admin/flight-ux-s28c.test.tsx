import { renderToStaticMarkup } from 'react-dom/server';
import { describe, it, expect, vi } from 'vitest';
import { FlightGlobalControl, PolicyConfirmation } from './flight-policy-controls';
import { FlightBrandControls } from './flight-brand-controls';
import { FlightExecutionList } from './flight-executions';
import type { FlightPolicy } from '@compra-car/adapter-supabase';
vi.mock('@/application/admin/flight-operational-actions', () => ({
  changeOperationalPolicy: vi.fn(),
}));
vi.mock('next/navigation', () => ({ useRouter: () => ({ refresh: vi.fn() }) }));
vi.mock('@/application/admin/flight-switch-actions', () => ({ setFlightSwitch: vi.fn() }));
const policy: FlightPolicy = {
  version: 98,
  mode: 'DISABLED',
  paused: true,
  admission_enabled: false,
  month_usd: 10,
  day_usd: 1,
  agent_day_usd: 0.5,
  global_slots: 1,
  brand_slots: 1,
  profiles: {},
};
describe('S28C operational UX contracts (server rendering)', () => {
  it('uses a confirmation dialog without textual justification', () => {
    const html = renderToStaticMarkup(
      <PolicyConfirmation label="Salvar" summary="Antes → depois" />,
    );
    expect(html).toContain('<dialog');
    expect(html).toContain('Antes → depois');
    expect(html).toContain('Cancelar');
    expect(html).not.toContain('name="reason"');
    expect(html).toContain('name="confirmed"');
  });
  it('separates provider Gate from global mode and preserves OFF', () => {
    const html = renderToStaticMarkup(<FlightGlobalControl policy={policy} editable />);
    expect(html).toContain('name="aiGate" value="false"');
    expect(html).toContain('SUPERVISED');
    expect(html).toContain('AUTONOMOUS');
    expect(html).not.toContain('Justificativa');
  });
  it('renders only the brand switch with safe disabled defaults', () => {
    const html = renderToStaticMarkup(
      <FlightBrandControls
        policy={policy}
        editable
        brands={[
          {
            key: 'VOLKSWAGEN',
            name: 'Volkswagen',
            lastDiscovery: null,
            lastExecution: null,
            pending: 0,
            completed: 0,
            reviews: 0,
          },
        ]}
      />,
    );
    expect(html.match(/role="switch"/gu)).toHaveLength(1);
    expect(html).not.toContain('checked=""');
    expect(html).not.toContain('WATCH');
    expect(html).not.toContain('Marca × agente');
  });
  it('paginates operational jobs and exposes no review decision actions', () => {
    const html = renderToStaticMarkup(
      <FlightExecutionList
        data={{ total: 26, items: [] }}
        filters={{ brand: 'Jeep', agent: '', status: '', since: '', until: '', order: 'desc' }}
        page={1}
      />,
    );
    expect(html).toContain('Próxima');
    expect(html).toContain('26 jobs');
    expect(html).toContain('name="since"');
    expect(html).toContain('name="status"');
    expect(html).not.toContain('Aprovar');
    expect(html).not.toContain('Rejeitar');
  });
});
