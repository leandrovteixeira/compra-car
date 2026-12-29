import Link from 'next/link';
import { reviewInvestigationMessage } from '@compra-car/core/agent-platform';
import type { ReviewInvestigation } from '@compra-car/adapter-supabase';

export function ReviewInvestigations({
  items,
  total,
  page = 1,
}: {
  items: readonly ReviewInvestigation[];
  total: number;
  page?: number;
}) {
  if (!total) return null;
  return (
    <details className="ui-surface mt-4 p-4">
      <summary className="cursor-pointer text-sm font-semibold">Em investigação ({total})</summary>
      <p className="mt-2 text-sm text-text-secondary">
        Os agentes estão complementando as evidências. Os casos retornam à revisão quando houver uma
        decisão segura, respeitando a programação e o orçamento do Flight Control.
      </p>
      <ul className="mt-3 divide-y divide-border">
        {items.map((item) => (
          <li key={item.entity_kind + item.entity_id} className="py-3 text-sm">
            <p className="font-medium">
              {[item.brand, item.model, item.version].filter(Boolean).join(' · ')}
            </p>
            <p className="text-text-secondary">{reviewInvestigationMessage(item.reason)}</p>
            {item.entity_kind === 'FINDING' ? (
              <span className="flex gap-4">
                <Link className="underline" href={'/admin/agents/findings/' + item.entity_id}>
                  Ver evidências e histórico
                </Link>
                {item.run_id ? (
                  <Link className="underline" href={'/admin/agents/runs/' + item.run_id}>
                    Ver investigação
                  </Link>
                ) : null}
              </span>
            ) : item.run_id ? (
              <Link className="underline" href={'/admin/agents/runs/' + item.run_id}>
                Ver investigação
              </Link>
            ) : null}
          </li>
        ))}
      </ul>
      {total > items.length ? (
        <nav className="mt-2 flex gap-4 text-xs" aria-label="Investigações">
          {page > 1 ? (
            <Link className="underline" href={'/admin/agents?investigationPage=' + (page - 1)}>
              Anteriores
            </Link>
          ) : null}
          <span>
            Página {page} · {total} casos
          </span>
          {page * 25 < total ? (
            <Link className="underline" href={'/admin/agents?investigationPage=' + (page + 1)}>
              Próximas investigações
            </Link>
          ) : null}
        </nav>
      ) : null}
    </details>
  );
}
