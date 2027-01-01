'use client';
import { useActionState, useEffect } from 'react';
import { useRouter } from 'next/navigation';
import type {
  PriceReviewContext,
  SourceValidityReviewContext,
} from '@compra-car/core/agent-platform';
import { formatPriceReviewAmount } from '@/application/admin/reconciliation-review-projection';
import { reviewPriceFindingAction } from '@/app/admin/agents/price-decisions';
import { decideSourceValidityAction } from '@/app/admin/agents/spec-source-validity/actions';

export function PriceReviewControls({
  context,
  findingId,
  fingerprint,
  open,
}: {
  context: PriceReviewContext;
  findingId: string;
  fingerprint: string;
  open: boolean;
}) {
  const router = useRouter();
  const [state, action, pending] = useActionState(reviewPriceFindingAction, {
    status: 'idle' as const,
    message: '',
  });
  useEffect(() => {
    if (state.status === 'success') router.refresh();
  }, [state.status, router]);
  return (
    <div className="mt-3 space-y-3 text-xs">
      <p className="text-base font-bold text-[#293D47]">
        Preço proposto: {formatPriceReviewAmount(context) ?? 'Não comprovado'}
      </p>
      {context.identity ? <p>MY {context.identity.modelYear}</p> : null}
      {context.startsOn ? (
        <p>Início informado em {context.startsOn.split('-').reverse().join('/')}</p>
      ) : context.effectiveStartsOn ? (
        <p>
          Início não informado pela fabricante. A publicação usará{' '}
          <strong>{context.effectiveStartsOn.split('-').reverse().join('/')}</strong>, data da
          primeira observação oficial.
        </p>
      ) : null}
      {context.endsOn ? <p>Vigência até {context.endsOn.split('-').reverse().join('/')}</p> : null}
      {context.commercialTerms || context.bonus ? (
        <details>
          <summary className="cursor-pointer font-medium">Condições comerciais completas</summary>
          {context.commercialTerms ? (
            <p className="mt-2 whitespace-pre-wrap">{context.commercialTerms}</p>
          ) : null}
          {context.bonus ? (
            <p>Bônus promocional de R$ {context.bonus} · separado do preço de tabela</p>
          ) : null}
        </details>
      ) : null}
      {context.sourceUrl?.startsWith('https://') ? (
        <a
          className="block break-all underline"
          href={context.sourceUrl}
          target="_blank"
          rel="noopener noreferrer"
        >
          {context.sourceUrl}
        </a>
      ) : null}
      {context.blockedReason ? (
        <p role="alert" className="text-[#A33737]">
          {context.blockedReason}
        </p>
      ) : null}
      {open ? (
        <form action={action} className="space-y-3">
          <input type="hidden" name="findingId" value={findingId} />
          <input type="hidden" name="fingerprint" value={fingerprint} />
          <input type="hidden" name="expectedReviewId" value={context.latestReviewId ?? ''} />
          {context.applicability?.canConfirm ? (
            <fieldset className="space-y-2 rounded border border-[#D6DEE3] p-3">
              <legend className="font-semibold">Confirmar ano-modelo</legend>
              <p>
                O preço oficial não informa claramente o MY. Confirme a qual produto ele se aplica.
              </p>
              <input
                type="hidden"
                name="applicabilityRevision"
                value={context.applicability.revision}
              />
              <input
                type="hidden"
                name="applicabilityHash"
                value={context.applicability.inputHash}
              />
              <input
                type="hidden"
                name="applicabilitySource"
                value={context.applicability.sourceUrl ?? ''}
              />
              <label className="block">
                Ano-modelo aplicável
                <select
                  name="applicableProductId"
                  className="mt-1 block w-full rounded border p-2"
                  defaultValue=""
                >
                  <option value="">Selecione o MY</option>
                  {context.applicability.choices.map((choice) => (
                    <option key={choice.productId} value={choice.productId}>
                      MY {choice.modelYear} · Produto {choice.productId}
                    </option>
                  ))}
                </select>
              </label>
              <label className="block">
                Trecho da evidência oficial
                <textarea
                  name="applicabilityExcerpt"
                  maxLength={4000}
                  rows={3}
                  className="mt-1 block w-full rounded border p-2"
                  defaultValue={context.applicability.evidenceText?.slice(0, 1000) ?? ''}
                />
              </label>
              <label className="flex items-start gap-2">
                <input type="checkbox" name="confirmApplicability" />
                Confirmo que o preço e suas condições se aplicam ao ano-modelo selecionado.
              </label>
              <button
                type="submit"
                name="decision"
                value="CONFIRM_MY"
                disabled={pending}
                className="ui-button ui-button--secondary"
              >
                Confirmar aplicabilidade
              </button>
            </fieldset>
          ) : null}
          {!context.effectiveStartsOn && !context.startsOn ? (
            <p className="text-[#526670]">
              A vigência começa na data da identificação do preço em São Paulo.
            </p>
          ) : null}
          <div className="flex flex-wrap gap-2">
            {context.canDecide ? (
              <button
                type="submit"
                name="decision"
                value="ACCEPT"
                disabled={!context.canDecide || pending}
                className="ui-button ui-button--primary ui-button--action"
              >
                Aprovar e publicar preço
              </button>
            ) : null}
            <button
              type="submit"
              name="decision"
              value="REJECT"
              disabled={!(context.canReject ?? context.canDecide) || pending}
              className="ui-button ui-button--destructive ui-button--action"
            >
              Rejeitar preço
            </button>
          </div>
        </form>
      ) : (
        <p className="text-[#526670]">
          Decisão já registrada. Reabra a fila para conferir o estado atual.
        </p>
      )}
      {state.message ? (
        <p role={state.status === 'error' ? 'alert' : 'status'}>{state.message}</p>
      ) : null}
    </div>
  );
}
export function SourceValidityReviewDetail({ source: s }: { source: SourceValidityReviewContext }) {
  const router = useRouter();
  const [state, action, pending] = useActionState(decideSourceValidityAction, {
    status: 'idle' as const,
    message: '',
  });
  useEffect(() => {
    if (state.status === 'success') router.refresh();
  }, [state.status, router]);
  const decisionOpen = ['WAITING', 'POSTPONED'].includes(s.status);
  return (
    <div className="rounded-b-lg border border-t-0 border-[#D6DEE3] bg-[#F6F7F8] p-3 sm:p-4">
      <div className="grid gap-3 xl:grid-cols-[1fr_1fr_1.1fr]">
        <section className="space-y-2 rounded-md bg-white p-3 text-xs">
          <h3 className="font-semibold uppercase tracking-wide text-[#526670]">
            Identidade e aplicabilidade
          </h3>
          <p className="text-sm font-semibold">
            {s.brand} {s.model} · {s.version}
          </p>
          <p className="font-semibold">
            MY {s.modelYear}
            {s.productId ? ' · Produto ' + s.productId : ''}
          </p>
          <p>{String(s.applicability.documentIdentity ?? s.version)}</p>
          <p>
            {String(
              s.applicability.documentYearEvidence ??
                'Confira ano-modelo e versão na fonte oficial.',
            )}
          </p>
          <p className="text-[#526670]">
            A fonte será vinculada somente à identidade e ao ano-modelo indicados.
          </p>
        </section>
        <section className="space-y-3 rounded-md bg-white p-3 text-xs">
          <h3 className="font-semibold uppercase tracking-wide text-[#526670]">
            Proposta e decisão
          </h3>
          <p>Validar a aplicabilidade da fonte técnica.</p>
          <p className="text-[#526670]">
            A aprovação replaneja o MMV e permite executar o lote elegível já autorizado. Novos
            Specs e preços seguem suas próprias regras de revisão.
          </p>
          {s.blockedReason ? (
            <p role="alert" className="text-[#A33737]">
              {s.blockedReason}
            </p>
          ) : null}
          {decisionOpen ? (
            <form action={action} className="space-y-3">
              <input type="hidden" name="sourceValidityId" value={s.id} />
              <input type="hidden" name="fingerprint" value={s.fingerprint} />
              <input type="hidden" name="revision" value={s.revision} />
              <div className="flex flex-wrap gap-2">
                <button
                  type="submit"
                  name="decision"
                  value="APPROVE"
                  disabled={!s.canDecide || pending}
                  className="ui-button ui-button--primary ui-button--action"
                >
                  Aprovar aplicabilidade da fonte
                </button>
                <button
                  type="submit"
                  name="decision"
                  value="REJECT"
                  disabled={!s.canDecide || pending}
                  className="ui-button ui-button--destructive ui-button--action"
                >
                  Rejeitar fonte
                </button>
              </div>
            </form>
          ) : (
            <p className="font-semibold">
              Fonte {s.status === 'APPROVED' ? 'aprovada' : 'rejeitada'}.
            </p>
          )}
          {state.message ? (
            <p role={state.status === 'error' ? 'alert' : 'status'}>{state.message}</p>
          ) : null}
        </section>
        <section className="space-y-3 rounded-md bg-white p-3 text-xs">
          <h3 className="font-semibold uppercase tracking-wide text-[#526670]">
            Documento oficial
          </h3>
          <p className="break-words font-semibold">{s.document.name}</p>
          {s.document.url ? (
            <a
              href={s.document.url}
              target="_blank"
              rel="noopener noreferrer"
              className="block font-semibold text-[#A9541B] underline"
            >
              Abrir PDF oficial em nova aba
            </a>
          ) : (
            <p>Link oficial não comprovado.</p>
          )}
          {s.document.url ? <p className="break-all text-[#526670]">{s.document.url}</p> : null}
          <p className="break-all text-[#526670]">
            SHA256 <code>{s.document.hash}</code>
          </p>
          <p>
            Status da revisão:{' '}
            {s.status === 'WAITING'
              ? 'Aguardando'
              : s.status === 'POSTPONED'
                ? 'Adiado'
                : s.status === 'APPROVED'
                  ? 'Aprovado'
                  : 'Rejeitado'}{' '}
            · Revisão {s.revision}
          </p>
        </section>
      </div>
      <details className="mt-3 rounded-md bg-white p-3 text-xs text-[#526670]">
        <summary className="cursor-pointer font-medium">Histórico e rastreabilidade</summary>
        <p className="mt-2">Caso {s.caseId}</p>
        <p>Documento {s.document.id}</p>
        {s.history.length ? (
          s.history.map((h, i) => (
            <p key={i}>
              {h.decision} · {h.at}
            </p>
          ))
        ) : (
          <p>Nenhuma decisão humana registrada.</p>
        )}
      </details>
    </div>
  );
}
