import Link from 'next/link';
import type { CompletedReviewDecision } from '@compra-car/adapter-supabase';

export function CompletedReviewDecisions({
  items,
  total,
  page,
}: {
  items: readonly CompletedReviewDecision[];
  total: number;
  page: number;
}) {
  return (
    <section className="ui-surface mt-4 p-4">
      <h2 className="font-semibold">Decisões registradas ({total})</h2>
      <p className="mt-2 text-sm text-text-secondary">
        O histórico permanece preservado mesmo quando a fonte muda depois da decisão.
      </p>
      <ul className="mt-3 divide-y divide-border">
        {items.map((item) => (
          <li key={item.id} className="py-3 text-sm">
            <p>
              {[item.brand, item.model, item.version].filter(Boolean).join(' · ')} ·{' '}
              {item.decision === 'REJECT' ? 'Rejeitado' : 'Aprovado'}
            </p>
            {item.finding_id ? (
              <Link className="underline" href={'/admin/agents/findings/' + item.finding_id}>
                Ver evidências e decisão
              </Link>
            ) : item.run_id ? (
              <Link className="underline" href={'/admin/agents/runs/' + item.run_id}>
                Ver evidências e decisão
              </Link>
            ) : null}
          </li>
        ))}
      </ul>
      <nav className="mt-3 flex gap-4 text-sm" aria-label="Decisões registradas">
        {page > 1 ? (
          <Link href={'/admin/agents?view=decisions&page=' + (page - 1)}>Anteriores</Link>
        ) : null}
        <span>Página {page}</span>
        {page * 25 < total ? (
          <Link href={'/admin/agents?view=decisions&page=' + (page + 1)}>Próximas</Link>
        ) : null}
      </nav>
    </section>
  );
}
