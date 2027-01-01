import { renderToStaticMarkup } from 'react-dom/server';
import { describe, it, expect, vi } from 'vitest';
import { FlightSimplePolicies } from './flight-simple-policies';
import type { FlightPolicy } from '@compra-car/adapter-supabase';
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
const brands = [
  {
    key: 'JEEP',
    name: 'Jeep',
    lastDiscovery: null,
    lastExecution: null,
    pending: 0,
    completed: 0,
    reviews: 0,
  },
];
describe('S28D simple policies', () => {
  it('shows exactly eight agent switches and one switch for each brand, in the matrix and brand list', () => {
    const html = renderToStaticMarkup(
      <FlightSimplePolicies policy={policy} brands={brands} editable />,
    );
    expect(html.match(/role="switch"/gu)).toHaveLength(9);
    expect(html.match(/scope="col"/gu)).toHaveLength(5);
    expect(html.match(/scope="row"/gu)).toHaveLength(8);
    for (const name of ['Agente', 'ON/OFF', 'Frequência', 'Primeiro run', 'Auto run'])
      expect(html.split('>' + name + '</th>')).toHaveLength(2);
    expect(html).not.toContain('Primeira execução<!--');
    expect(html).toContain('Agentes');
    expect(html).toContain('Marcas');
    expect(html).toContain('Buscar marca');
    for (const forbidden of [
      '<details',
      '<dialog',
      '<form',
      '<a ',
      'Justificativa',
      'Confirmar',
      'Salvar',
      'Governança',
      'Perfil',
    ])
      expect(html).not.toContain(forbidden);
  });
  it('keeps unauthorized and unavailable controls read-only', () => {
    const html = renderToStaticMarkup(
      <FlightSimplePolicies policy={policy} brands={brands} editable={false} />,
    );
    expect(html.match(/disabled=""/gu)).toHaveLength(33);
    expect(html.match(/<select/gu)).toHaveLength(16);
    expect(html.match(/23:00/gu)).toHaveLength(8);
    expect(html.match(/Auto run de/gu)).toHaveLength(8);
  });
  it('ignores legacy matrix and profile metadata without adding controls or agent lists', () => {
    const html = renderToStaticMarkup(
      <FlightSimplePolicies
        policy={{
          ...policy,
          profiles: {
            brandControls: {
              JEEP: { enabled: true, mode: 'WATCH', agents: { FIPE_DISCOVERY: true } },
            },
          },
        }}
        brands={brands}
        editable
      />,
    );
    expect(html).not.toContain('determinístico');
    const brandList = html.split('id="flight-brand-search"')[1]!;
    expect(brandList).not.toContain('FIPE');
    expect(brandList).not.toContain('WATCH');
    expect(html).toContain('ON');
    expect(html.match(/role="switch"/gu)).toHaveLength(9);
  });
});

it('restores hourly from the saved value and lists each frequency once per agent', () => {
  const html = renderToStaticMarkup(
    <FlightSimplePolicies
      policy={{
        ...policy,
        profiles: {
          agentSchedules: { BRAND_CONNECTOR: { frequency: 24, hour: 23, autoRun: true } },
        },
      }}
      brands={brands}
      editable
    />,
  );
  for (const label of [
    'Manual',
    '1x/dia',
    '2x/dia',
    '3x/dia',
    '4x/dia',
    '6x/dia',
    '8x/dia',
    '12x/dia',
    'A cada hora',
  ])
    expect(html.split('>' + label + '</option>')).toHaveLength(9);
  expect(html).toMatch(/value="24" selected="">A cada hora/u);
  expect(html).toMatch(/value="23" selected="">23:00/u);
});
