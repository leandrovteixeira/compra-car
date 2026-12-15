'use client';

import Link from 'next/link';
import { useId, useRef, useState } from 'react';
import type { FlightPolicy } from '@compra-car/adapter-supabase';
import { changeOperationalPolicy } from '@/application/admin/flight-operational-actions';
import { gateFromPolicy } from '@/application/admin/flight-control-model';

const results: Record<string, string> = {
  unchanged: 'O controle já estava no estado selecionado.',
  saved: 'Revisão salva. Valores efetivos recarregados.',
  stale: 'A política mudou. Confira a revisão atual e revise suas alterações.',
  denied: 'Perfil sem permissão para editar políticas.',
  disabled: 'Edição bloqueada neste ambiente ou modo.',
  invalid: 'Configuração rejeitada. Confira os tetos homologados e a confirmação.',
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
      {next !== enabled && (
        <PolicyConfirmation
          label="Salvar controle do agente"
          summary={`${label}: ${enabled ? 'habilitado' : 'desabilitado'} → ${next ? 'habilitado' : 'desabilitado'}`}
        />
      )}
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

export function PolicyConfirmation({
  label,
  summary = 'Publicar os valores selecionados em uma nova revisão auditada?',
  before,
}: {
  label: string;
  summary?: string;
  before?: Record<string, string | number>;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const title = useId();
  const [comparison, setComparison] = useState<string[]>([]);
  return (
    <div className="space-y-2 border-t border-border pt-3">
      <button
        type="button"
        onClick={(event) => {
          const form = event.currentTarget.form;
          if (form && !form.reportValidity()) return;
          if (form && before) {
            const current = new FormData(form);
            setComparison(
              Object.entries(before).map(
                ([name, previous]) =>
                  `${({ monthUsd: 'Teto mensal (US$)', dayUsd: 'Teto diário (US$)', agentDayUsd: 'Teto por agente/dia (US$)', globalSlots: 'Jobs simultâneos' } as Record<string, string>)[name] ?? name}: ${previous} → ${String(current.get(name) ?? '—')}`,
              ),
            );
          }
          dialog.current?.showModal();
        }}
        className="ui-button ui-button--primary ui-button--action"
      >
        {label}
      </button>
      <dialog
        ref={dialog}
        aria-labelledby={title}
        className="m-auto w-[min(92vw,32rem)] rounded-xl border border-border bg-surface p-6 text-text-primary backdrop:bg-black/50"
      >
        <h2 id={title} className="text-lg font-semibold">
          Confirmar alteração
        </h2>
        <p className="my-4 text-sm">{summary}</p>
        {comparison.length > 0 && (
          <ul className="mb-4 space-y-1 text-sm">
            {comparison.map((line) => (
              <li key={line}>{line}</li>
            ))}
          </ul>
        )}
        <p className="mb-4 text-xs text-text-secondary">
          Operador, data e revisão serão registrados automaticamente.
        </p>
        <div className="flex justify-end gap-2">
          <button
            type="button"
            className="ui-button ui-button--secondary"
            onClick={() => dialog.current?.close()}
          >
            Cancelar
          </button>
          <button
            type="submit"
            name="confirmed"
            value="yes"
            className="ui-button ui-button--primary"
          >
            Confirmar
          </button>
        </div>
      </dialog>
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
  const [aiGate, setAiGate] = useState(policy?.admission_enabled === true);
  if (!policy)
    return (
      <p role="status" className="ui-surface p-4 text-sm">
        Política indisponível.
      </p>
    );
  const fields = (
    <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      <label className="ui-label">
        Global AI Gate
        <span className="mt-1 flex items-center gap-2">
          <input
            role="switch"
            type="checkbox"
            checked={aiGate}
            disabled={!editable}
            onChange={(event) => setAiGate(event.target.checked)}
          />
          {aiGate ? 'ON' : 'OFF'}{' '}
          <span className="text-xs text-text-secondary">Efetivo: {gateFromPolicy(policy)}</span>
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
          <option value="SUPERVISED">SUPERVISED</option>
          <option value="AUTONOMOUS">AUTONOMOUS</option>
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
        <Link href="?area=overview#policy-history" className="font-semibold underline">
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
      <input type="hidden" name="aiGate" value={String(aiGate)} />
      {fields}
      <p className="text-xs text-text-secondary">
        SHADOW apenas planeja. Execução paga exige Gate ON, SUPERVISED, teto por job salvo no
        Orçamento, dependências e admissão financeira. A pausa prevalece sobre o despacho.
      </p>
      <PolicyConfirmation
        label="Salvar controle global"
        summary={`Global AI Gate: ${policy.admission_enabled ? 'ON' : 'OFF'} → ${aiGate ? 'ON' : 'OFF'}. Modo: ${policy.mode} → ${mode}. Pausa: ${policy.paused ? 'Pausado' : 'Operando'} → ${paused ? 'Pausado' : 'Operando'}. Revisão vigente: ${policy.version}.`}
      />
    </form>
  );
}
