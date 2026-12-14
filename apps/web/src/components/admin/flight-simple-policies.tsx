'use client';

import { flightFrequencies, flightFrequencyLabel } from '@/application/admin/flight-frequencies';
import { useEffect, useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import type { FlightPolicy, createFlightControlAdapter } from '@compra-car/adapter-supabase';
import { flightAgents } from '@/application/admin/flight-agent-labels';
import { flightAgentEnabled } from '@/application/admin/flight-control-model';
import { setFlightSwitch, setFlightSchedule } from '@/application/admin/flight-switch-actions';

type Brand = Awaited<
  ReturnType<ReturnType<typeof createFlightControlAdapter>['readBrands']>
>[number];
type Schedule = { frequency: number; hour: number; autoRun: boolean };
const defaults: Schedule = { frequency: 0, hour: 0, autoRun: false };
const schedulesOf = (policy: FlightPolicy | null) =>
  (policy?.profiles.agentSchedules ?? {}) as Record<string, Schedule>;
type BrandSetting = { enabled?: boolean; mode?: string; agents?: Record<string, boolean> };
export function FlightSimplePolicies({
  policy,
  brands,
  editable,
}: {
  policy: FlightPolicy | null;
  brands: Brand[] | null;
  editable: boolean;
}) {
  const router = useRouter();
  const [query, setQuery] = useState('');
  const [revision, setRevision] = useState(policy?.version ?? 0);
  const [agents, setAgents] = useState(() =>
    Object.fromEntries(flightAgents.map((a) => [a.key, flightAgentEnabled(policy, a.key)])),
  );
  const [schedules, setSchedules] = useState(() => schedulesOf(policy));
  const settings = (policy?.profiles.brandControls ?? {}) as Record<string, BrandSetting>;
  const [brandValues, setBrands] = useState(() =>
    Object.fromEntries((brands ?? []).map((b) => [b.key, settings[b.key]?.enabled === true])),
  );
  const [pending, startTransition] = useTransition();
  const [message, setMessage] = useState('');
  useEffect(() => {
    if (pending || !policy || policy.version < revision) return;
    setRevision(policy.version);
    setSchedules(schedulesOf(policy));
    setAgents(
      Object.fromEntries(flightAgents.map((a) => [a.key, flightAgentEnabled(policy, a.key)])),
    );
    const saved = (policy.profiles.brandControls ?? {}) as Record<string, BrandSetting>;
    setBrands(
      Object.fromEntries((brands ?? []).map((b) => [b.key, saved[b.key]?.enabled === true])),
    );
  }, [policy, brands, pending, revision]);
  const save = (kind: 'agent' | 'brand', key: string, enabled: boolean) => {
    const values = kind === 'agent' ? agents : brandValues;
    const before = values[key] === true;
    const update = kind === 'agent' ? setAgents : setBrands;
    update((current) => ({ ...current, [key]: enabled }));
    setMessage('Salvando…');
    startTransition(async () => {
      try {
        const result = await setFlightSwitch({ kind, key, enabled, expected: revision });
        if (result.ok) {
          setRevision(result.revision);
          setMessage('Alteração salva.');
        } else {
          update((current) => ({ ...current, [key]: before }));
          setMessage(
            result.code === 'stale'
              ? 'A configuração mudou. Estado atualizado; tente novamente.'
              : 'Não foi possível salvar. Alteração desfeita.',
          );
        }
      } catch {
        update((current) => ({ ...current, [key]: before }));
        setMessage('Não foi possível confirmar a gravação. Confira o estado atualizado.');
      }
      router.refresh();
    });
  };

  const scheduleControls = (key: string, label: string) => {
    const current = schedules[key] ?? defaults;
    const disabled = !editable || pending || !policy;
    const update = (patch: Partial<Schedule>) => {
      const next = { ...current, ...patch };
      setSchedules({ ...schedules, [key]: next });
      setMessage('Salvando…');
      startTransition(async () => {
        try {
          const result = await setFlightSchedule({ ...next, key, expected: revision });
          if (!result.ok) throw Error();
          setRevision(result.revision);
          setMessage('Alteração salva.');
        } catch {
          setSchedules(schedules);
          setMessage('Não foi possível salvar. Alteração desfeita.');
        }
        router.refresh();
      });
    };
    return (
      <>
        <td className="px-0.5 py-3 sm:px-2">
          <select
            aria-label={'Frequência de ' + label}
            className="w-full rounded border border-border bg-surface px-0 py-2 sm:px-2 max-sm:text-xs! max-sm:tracking-tight"
            disabled={disabled}
            value={current.frequency}
            onChange={(e) => update({ frequency: Number(e.target.value) })}
          >
            {flightFrequencies.map((n) => (
              <option key={n} value={n}>
                {flightFrequencyLabel(n)}
              </option>
            ))}
          </select>
        </td>
        <td className="px-0.5 py-3 sm:px-2">
          <select
            aria-label={'Primeira execução de ' + label}
            className="w-full rounded border border-border bg-surface px-0 py-2 sm:px-2"
            disabled={disabled}
            value={current.hour}
            onChange={(e) => update({ hour: Number(e.target.value) })}
          >
            {Array.from({ length: 24 }, (_, i) => (
              <option key={i} value={i}>
                {String(i).padStart(2, '0')}:00
              </option>
            ))}
          </select>
        </td>
        <td className="px-0.5 py-3 sm:px-2 text-center">
          <input
            type="checkbox"
            aria-label={'Auto run de ' + label}
            disabled={disabled}
            checked={current.autoRun}
            onChange={(e) => update({ autoRun: e.target.checked })}
            className="h-4 w-4 accent-[#31867D]"
          />
        </td>
      </>
    );
  };
  const status = (enabled: boolean) =>
    !enabled
      ? 'OFF'
      : policy?.paused
        ? 'ON · pausado'
        : policy?.mode === 'DISABLED'
          ? 'ON · global OFF'
          : policy?.mode === 'SHADOW'
            ? 'ON · simulação'
            : 'ON';
  const toggle = (kind: 'agent' | 'brand', key: string, label: string, on: boolean) => (
    <input
      type="checkbox"
      role="switch"
      aria-label={label}
      checked={on}
      disabled={!editable || pending || !policy}
      onChange={(e) => save(kind, key, e.target.checked)}
      className="h-5 w-9 cursor-pointer accent-[#31867D] disabled:cursor-default"
    />
  );
  return (
    <div className="space-y-5">
      <p role="status" aria-live="polite" className="min-h-5 text-sm text-text-secondary">
        {message}
      </p>
      <section
        className="ui-surface overflow-hidden max-sm:-mx-4"
        aria-labelledby="flight-agents-title"
      >
        <h2 id="flight-agents-title" className="border-b border-border p-4 font-semibold">
          Agentes{' '}
          <span className="text-xs font-normal">
            Horário de São Paulo · Auto run libera jobs por evento
          </span>
        </h2>
        <div className="overflow-x-auto">
          <table
            className="w-full min-w-[21.5rem] table-fixed text-left text-xs sm:text-sm"
            aria-labelledby="flight-agents-title"
          >
            <colgroup>
              <col className="w-[26%] sm:w-[32%]" />
              <col className="w-[14%] sm:w-[13%]" />
              <col className="w-[27%] sm:w-[21%]" />
              <col className="w-[21%] sm:w-[20%]" />
              <col className="w-[12%] sm:w-[14%]" />
            </colgroup>
            <thead className="border-b border-border text-[11px] text-text-secondary sm:text-xs">
              <tr>
                <th scope="col" className="pl-2 pr-1 py-3 sm:px-4">
                  Agente
                </th>
                <th scope="col" className="px-0.5 py-3 sm:px-2 text-center">
                  ON/OFF
                </th>
                <th scope="col" className="px-0.5 py-3 sm:px-2">
                  Frequência
                </th>
                <th scope="col" className="px-0.5 py-3 sm:px-2">
                  Primeiro run
                </th>
                <th scope="col" className="px-0.5 py-3 sm:px-2 text-center">
                  Auto run
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-border">
              {flightAgents.map((a) => (
                <tr key={a.key}>
                  <th scope="row" className="pl-2 pr-1 py-3 sm:px-4 font-medium">
                    {a.label}
                  </th>
                  <td
                    className="px-0.5 py-3 sm:px-2 text-center"
                    title={status(agents[a.key] === true)}
                  >
                    {toggle('agent', a.key, a.label, agents[a.key] === true)}
                    <span className="sr-only">{status(agents[a.key] === true)}</span>
                  </td>
                  {scheduleControls(a.key, a.label)}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>
      <section className="ui-surface overflow-hidden" aria-labelledby="flight-brands-title">
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-border p-4">
          <h2 id="flight-brands-title" className="font-semibold">
            Marcas
          </h2>
          <label className="sr-only" htmlFor="flight-brand-search">
            Buscar marca
          </label>
          <input
            id="flight-brand-search"
            className="ui-field max-w-xs"
            placeholder="Buscar marca"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </div>
        {!brands ? (
          <p className="p-4 text-sm" role="status">
            Marcas indisponíveis.
          </p>
        ) : (
          <ul className="divide-y divide-border">
            {brands
              .filter((b) =>
                b.name.toLocaleLowerCase('pt-BR').includes(query.toLocaleLowerCase('pt-BR')),
              )
              .map((b) => {
                const cfg = settings[b.key];
                const enabled = brandValues[b.key] === true;
                const allowed = flightAgents.filter((a) => cfg?.agents?.[a.key] === true);
                const restriction =
                  enabled && cfg?.mode === 'WATCH'
                    ? ' · determinístico'
                    : enabled && allowed.length > 0 && allowed.length < 8
                      ? ' · ' + allowed.map((a) => a.label).join(', ')
                      : '';
                return (
                  <li
                    key={b.key}
                    className="grid grid-cols-[minmax(0,1fr)_auto_auto] items-center gap-4 px-4 py-3 text-sm"
                  >
                    <span className="font-medium">{b.name}</span>
                    <span className="max-w-sm text-right text-xs text-text-secondary">
                      {status(enabled)}
                      {restriction}
                    </span>
                    {toggle('brand', b.key, b.name, enabled)}
                  </li>
                );
              })}
          </ul>
        )}
      </section>
    </div>
  );
}
