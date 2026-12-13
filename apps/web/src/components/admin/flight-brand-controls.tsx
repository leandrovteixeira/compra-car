'use client';

import { useState } from 'react';
import type { FlightPolicy, createFlightControlAdapter } from '@compra-car/adapter-supabase';
import { flightAgents } from '@/application/admin/flight-agent-labels';
import { changeOperationalPolicy } from '@/application/admin/flight-operational-actions';
import { PolicyConfirmation } from './flight-policy-controls';

type Brand = Awaited<
  ReturnType<ReturnType<typeof createFlightControlAdapter>['readBrands']>
>[number];
type Setting = { enabled?: boolean; mode?: string; agents?: Record<string, boolean> };
function BrandControl({
  brand,
  policy,
  editable,
}: {
  brand: Brand;
  policy: FlightPolicy;
  editable: boolean;
}) {
  const previous = (policy.profiles.brandControls as Record<string, Setting> | undefined)?.[
    brand.key
  ];
  const [enabled, setEnabled] = useState(previous?.enabled === true);
  const [mode, setMode] = useState(previous?.mode ?? 'DISABLED');
  const [agents, setAgents] = useState(previous?.agents ?? {});
  return (
    <form
      action={changeOperationalPolicy}
      aria-label={`Política de ${brand.name}`}
      className="ui-surface space-y-3 p-4"
    >
      <input type="hidden" name="operation" value="brand" />
      <input type="hidden" name="revision" value={policy.version} />
      <input type="hidden" name="brand" value={brand.key} />
      <input type="hidden" name="enabled" value={String(enabled)} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h3 className="font-semibold">{brand.name}</h3>
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            role="switch"
            disabled={!editable}
            checked={enabled}
            onChange={(e) => setEnabled(e.target.checked)}
          />
          {enabled ? 'Habilitada' : 'Desabilitada'}
        </label>
        <label className="ui-label">
          Perfil
          <select
            name="mode"
            className="ui-field"
            disabled={!editable}
            value={mode}
            onChange={(e) => setMode(e.target.value)}
          >
            {['DISABLED', 'SHADOW', 'WATCH', 'SUPERVISED', 'AUTONOMOUS'].map((m) => (
              <option key={m}>{m}</option>
            ))}
          </select>
        </label>
      </div>
      <p className="text-xs text-text-secondary">
        {brand.pending} jobs pendentes · {brand.completed} concluídos · {brand.reviews} revisões.
        Descoberta:{' '}
        {brand.lastDiscovery
          ? new Date(brand.lastDiscovery).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
          : 'Não registrada'}
        .
      </p>
      <fieldset className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <legend className="mb-2 text-sm font-medium">Marca × agente</legend>
        {flightAgents.map((a) => (
          <label key={a.key} className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              role="switch"
              name="agents"
              value={a.key}
              checked={agents[a.key] === true}
              disabled={!editable}
              onChange={(e) => setAgents({ ...agents, [a.key]: e.target.checked })}
            />
            {a.label}
          </label>
        ))}
      </fieldset>
      <p className="text-xs text-text-secondary">
        Permissão efetiva sujeita ao modo e pausa globais, switch do agente, dependências e admissão
        financeira. WATCH executa somente trabalho determinístico autorizado; SHADOW apenas planeja.
      </p>
      {editable && (
        <PolicyConfirmation
          label={`Salvar ${brand.name}`}
          summary={`${brand.name}: ${previous?.enabled ? 'habilitada' : 'desabilitada'} → ${enabled ? 'habilitada' : 'desabilitada'}; ${previous?.mode ?? 'DISABLED'} → ${mode}. Agentes: ${
            flightAgents
              .filter((a) => previous?.agents?.[a.key])
              .map((a) => a.label)
              .join(', ') || 'nenhum'
          } → ${
            flightAgents
              .filter((a) => agents[a.key])
              .map((a) => a.label)
              .join(', ') || 'nenhum'
          }. Isso não autoriza inferência paga.`}
        />
      )}
    </form>
  );
}
export function FlightBrandControls({
  brands,
  policy,
  editable,
}: {
  brands: Brand[] | null;
  policy: FlightPolicy | null;
  editable: boolean;
}) {
  const [search, setSearch] = useState('');
  return (
    <section className="space-y-3">
      <h2 className="font-semibold">Marcas e matriz de agentes</h2>
      <p className="text-sm text-text-secondary">
        Marcas descobertas e canônicas. Nenhuma marca é ativada automaticamente. Escolha uma ou duas
        para o piloto.
      </p>
      <label className="ui-label">
        Buscar marca
        <input className="ui-field" value={search} onChange={(e) => setSearch(e.target.value)} />
      </label>
      {!brands || !policy ? (
        <p role="status">Configuração de marcas indisponível.</p>
      ) : (
        brands
          .filter((b) =>
            b.name.toLocaleLowerCase('pt-BR').includes(search.toLocaleLowerCase('pt-BR')),
          )
          .map((brand) => (
            <details key={`${policy.version}:${brand.key}`} className="ui-surface p-3">
              <summary className="cursor-pointer text-sm">
                <span className="font-semibold">{brand.name}</span>
                <span className="ml-3 text-text-secondary">
                  {(policy.profiles.brandControls as Record<string, Setting> | undefined)?.[
                    brand.key
                  ]?.enabled
                    ? 'Habilitada'
                    : 'Desabilitada'}{' '}
                  · {brand.pending} jobs · {brand.reviews} revisões
                </span>
              </summary>
              <BrandControl brand={brand} policy={policy} editable={editable} />
            </details>
          ))
      )}
    </section>
  );
}
