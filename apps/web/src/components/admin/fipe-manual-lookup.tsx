'use client';

import { useEffect, useId, useState } from 'react';
import Link from 'next/link';
import {
  investigateProductFipe,
  productFipeInvestigationStatus,
} from '@/app/admin/products/fipe-investigation';

export function FipeManualLookup({ productId }: { readonly productId: string }) {
  const id = useId();
  const [requestId, setRequestId] = useState<string | null>(null);
  const [pending, setPending] = useState(false);
  const [message, setMessage] = useState('');
  const [review, setReview] = useState(false);
  useEffect(() => {
    if (!requestId) return;
    let disposed = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const poll = async () => {
      try {
        const receipt = await productFipeInvestigationStatus(requestId);
        if (disposed) return;
        if (receipt.status === 'FAILED') {
          setMessage('Consulta indisponível. Tente novamente.');
          setPending(false);
          return;
        }
        if (receipt.status === 'COMPLETED') {
          const outcome = receipt.outcome;
          setReview(outcome === 'REVIEW_REQUIRED' || outcome === 'CORRECTION_SUGGESTED');
          setMessage(
            outcome === 'CONFIRMED'
              ? 'Correspondência encontrada'
              : outcome === 'REVIEW_REQUIRED'
                ? 'Precisa de revisão'
                : outcome === 'CORRECTION_SUGGESTED'
                  ? 'Precisa de revisão: há uma sugestão de código.'
                  : outcome === 'NOT_FOUND'
                    ? 'Código não encontrado para este veículo na fonte de descoberta'
                    : 'Consulta indisponível',
          );
          setPending(false);
          return;
        }
        timer = setTimeout(() => {
          void poll();
        }, 5000);
      } catch {
        if (!disposed) {
          setMessage('Consulta indisponível. Tente novamente.');
          setPending(false);
        }
      }
    };
    void poll();
    return () => {
      disposed = true;
      if (timer) clearTimeout(timer);
    };
  }, [requestId]);
  return (
    <section
      className="ui-surface mt-4 rounded-lg border border-[#D6DEE3] p-4"
      aria-label="Informar código FIPE"
    >
      <h2 className="text-sm font-semibold">Informar código FIPE</h2>
      <form
        className="mt-3 flex flex-wrap items-end gap-3"
        action={async (data) => {
          setPending(true);
          setReview(false);
          setMessage('Investigando');
          setRequestId(null);
          try {
            const receipt = await investigateProductFipe(
              productId,
              String(data.get('fipeCode') ?? ''),
              String(data.get('officialReference') ?? ''),
            );
            if (receipt.ok) setRequestId(receipt.requestId);
            else {
              setMessage(receipt.message);
              setPending(false);
            }
          } catch {
            setMessage('Consulta indisponível. Tente novamente.');
            setPending(false);
          }
        }}
      >
        <label htmlFor={id} className="grid gap-1 text-sm">
          Código FIPE
          <input
            id={id}
            name="fipeCode"
            required
            maxLength={32}
            pattern="[0-9]{5,6}-[0-9]"
            placeholder="096018-7"
            disabled={pending}
            className="ui-input w-full sm:w-48"
          />
        </label>
        <label className="grid w-full gap-1 text-sm">
          Referência da consulta oficial (opcional)
          <textarea
            name="officialReference"
            maxLength={2000}
            rows={2}
            disabled={pending}
            placeholder="Código, descrição, ano-modelo e período consultado"
            className="ui-input w-full"
          />
        </label>
        <button className="ui-button ui-button--secondary" type="submit" disabled={pending}>
          {pending ? 'Investigando' : 'Investigar FIPE'}
        </button>
      </form>
      {message ? (
        <p role="status" className="mt-2 text-sm">
          {message}
        </p>
      ) : null}
      {review ? (
        <Link href="/admin/agents?tab=reviews" className="mt-2 inline-block text-sm underline">
          Abrir revisões
        </Link>
      ) : null}
    </section>
  );
}
