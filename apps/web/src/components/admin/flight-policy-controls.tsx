'use client';

import Link from 'next/link';
import { useState } from 'react';
import type { FlightPolicy } from '@compra-car/adapter-supabase';
import { changeOperationalPolicy } from '@/application/admin/flight-operational-actions';
import { gateFromPolicy } from '@/application/admin/flight-control-model';

const results: Record<string, string> = {
  unchanged: 'O controle já estava no estado selecionado.',
  saved: 'Revisão salva. Valores efetivos recarregados.',
  stale: 'A política mudou. Confira a revisão atual e revise suas alterações.',
  denied: 'Perfil sem permissão para editar políticas.',
  disabled: 'Edição bloqueada neste ambiente ou modo.',
  invalid: 'Configuração rejeitada. Confira os tetos homologados, a confirmação e a justificativa.',
  unavailable: 'O backend não confirmou a alteração. Confira a revisão vigente.',
};

export function FlightAgentControl({
  agent,
  label,
  enabled,
  revision,
  editable,
}: {
  agent: string;
  label: string;
  enabled: boolean;
  revision: number | undefined;
  editable: boolean;
}) {
  const [next, setNext] = useState(enabled);
  const control = (
    <label className="ui-label flex items-center gap-2">
      <input
        type="checkbox"
        role="switch"
        checked={next}
        disabled={!editable}
        onChange={(event) => setNext(event.target.checked)}
      />
      Admitir novos jobs de {label}
    </label>
  );
  if (!editable || revision === undefined) return control;
  return (
    <form
      action={changeOperationalPolicy}
      className="mt-3 space-y-3"
      aria-label={'Controle de ' + label}
    >
      <input type="hidden" name="operation" value="agent" />
      <input type="hidden" name="revision" value={revision} />
      <input type="hidden" name="agent" value={agent} />
      <input type="hidden" name="enabled" value={String(next)} />
      {control}
      {next !== enabled && <PolicyConfirmation label="Salvar controle do agente" />}
    </form>
  );
}

export function OperationalPolicyFeedback({ result }: { result: unknown }) {
  return typeof result === 'string' && Object.hasOwn(results, result) ? (
    <p role="status" className="ui-surface p-3 text-sm">
      {results[result]}
    </p>
  ) : null;
}

export function PolicyConfirmation({ label }: { label: string }) {
  return (
    <div className="space-y-2 border-t border-border pt-3">
      <label className="ui-label">
        Justificativa
        <input className="ui-field" name="reason" required minLength={8} maxLength={500} />
      </label>
      <label className="flex items-center gap-2 text-sm">
        <input type="checkbox" name="confirmed" value="yes" required /> Confirmo a publicação de uma
        nova revisão.
      </label>
      <button type="submit" className="ui-button ui-button--primary ui-button--action">
        {label}
      </button>
    </div>
  );
}

export function FlightGlobalControl({
  policy,
  editable,
}: {
  policy: FlightPolicy | null;
  editable: boolean;
}) {
  const [mode, setMode] = useState(policy?.mode ?? 'DISABLED');
  const [paused, setPaused] = useState(policy?.paused ?? true);
  if (!policy)
    return (
      <p role="status" className="ui-surface p-4 text-sm">
        Política indisponível.
      </p>
    );
  const enabled = mode !== 'DISABLED';
  const fields = (
    <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      <label className="ui-label">
        Global AI Gate
        <span className="mt-1 flex items-center gap-2">
          <input
            role="switch"
            type="checkbox"
            checked={enabled}
            disabled={!editable}
            onChange={(event) => setMode(event.target.checked ? 'SHADOW' : 'DISABLED')}
          />
          {gateFromPolicy(policy)} <span className="sr-only">vigente</span>
        </span>
      </label>
      <label className="ui-label">
        Modo
        <select
          className="ui-field"
          name="mode"
          value={mode}
          disabled={!editable}
          onChange={(event) => setMode(event.target.value)}
        >
          <option value="DISABLED">DISABLED</option>
          <option value="SHADOW">SHADOW</option>
          <option value="SUPERVISED" disabled>
            SUPERVISED
          </option>
          <option value="AUTONOMOUS" disabled>
            AUTONOMOUS
          </option>
        </select>
      </label>
      <label className="ui-label">
        Pausa Geral
        <span className="mt-1 flex items-center gap-2">
          <input
            role="switch"
            type="checkbox"
            checked={paused}
            disabled={!editable}
            onChange={(event) => setPaused(event.target.checked)}
          />{' '}
          {paused ? 'Pausado' : 'Sem pausa'}
        </span>
      </label>
      <div className="text-sm">
        <p>Revisão da Política</p>
        <Link href="?area=policies#policy-governance" className="font-semibold underline">
          Revisão {policy.version} · Histórico
        </Link>
      </div>
    </div>
  );
  if (!editable)
    return (
      <section aria-label="Controle global" className="ui-surface p-4">
        {fields}
      </section>
    );
  return (
    <form
      action={changeOperationalPolicy}
      aria-label="Controle global"
      className="ui-surface space-y-3 p-4"
    >
      <input type="hidden" name="operation" value="gate" />
      <input type="hidden" name="revision" value={policy.version} />
      <input type="hidden" name="paused" value={String(paused)} />
      {fields}
      <p className="text-xs text-text-secondary">
        O toggle alterna entre DISABLED e SHADOW. SHADOW simula sem envios pagos. Pausa mantém
        precedência no gate.
      </p>
      <PolicyConfirmation label="Salvar controle global" />
    </form>
  );
}
