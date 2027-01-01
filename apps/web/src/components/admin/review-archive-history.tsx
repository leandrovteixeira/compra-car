import { catalogFindingTitle } from '@/application/catalog/catalog-json';
import Link from 'next/link';
import type { ReviewArchiveHistoryItem } from '@compra-car/core/agent-platform';
import { safeAgentSourceUrl } from '@compra-car/core/agent-platform';

const labels: Record<string, string> = {
  PENDING: 'Pendente',
  APPROVED: 'Aprovado',
  REJECTED: 'Rejeitado',
  APPLIED: 'Já aplicado',
  OBSOLETE: 'Obsoleto',
  HISTORICAL: 'Histórico',
};
const date = (value: string) =>
  new Intl.DateTimeFormat('pt-BR', {
    dateStyle: 'short',
    timeStyle: 'short',
    timeZone: 'America/Sao_Paulo',
  }).format(new Date(value));
export function ReviewArchiveHistory({
  items,
  total,
  page,
}: {
  readonly items: readonly ReviewArchiveHistoryItem[];
  readonly total: number;
  readonly page: number;
}) {
  return (
    <section className="space-y-4" aria-label="Histórico arquivado">
      <p className="text-sm text-text-secondary">
        Itens de ciclos anteriores. Evidências e decisões originais são preservadas; este histórico
        é somente leitura.
      </p>
      {items.length === 0 ? (
        <div className="ui-surface p-6 text-text-muted">Nenhum item arquivado.</div>
      ) : (
        <div className="ui-surface overflow-x-auto">
          <table className="w-full text-left text-sm">
            <thead>
              <tr>
                {[
                  'Arquivamento',
                  'Agente / marca',
                  'Descoberta',
                  'Estado original',
                  'Histórico',
                ].map((label) => (
                  <th key={label} className="p-3" scope="col">
                    {label}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {items.map((item) => {
                const url = item.sourceUrl ? safeAgentSourceUrl(item.sourceUrl) : null;
                const decisions = [...item.reviews, ...item.caseDecisions];
                return (
                  <tr
                    key={`${item.batchId}:${item.entityKind}:${item.entityId}`}
                    className="border-t border-border align-top"
                  >
                    <td className="p-3">
                      <time dateTime={item.archivedAt}>{date(item.archivedAt)}</time>
                      <span className="block text-xs text-text-muted break-all">
                        Lote {item.batchId}
                      </span>
                      {item.batchStatus === 'REVERSED' ? <span>Lote revertido</span> : null}
                    </td>
                    <td className="p-3">
                      {item.agent}
                      <span className="block text-text-muted">{item.brand}</span>
                    </td>
                    <td className="p-3">
                      {catalogFindingTitle(
                        item.title,
                        {
                          brand: item.brand,
                          model: item.model,
                          officialVersionLabel: item.version,
                          modelYear: item.modelYear,
                        },
                        item.agent,
                      )}
                      <span className="block text-xs text-text-muted">
                        {item.model} {item.version}
                      </span>
                    </td>
                    <td className="p-3">
                      {labels[item.classification] ?? item.classification}
                      <span className="block text-xs">
                        {item.originalDecision ?? 'Sem decisão humana'}
                      </span>
                    </td>
                    <td className="p-3 space-y-2">
                      {item.findingId ? (
                        <Link
                          href={`/admin/agents/findings/${item.findingId}`}
                          className="block underline"
                        >
                          Consultar evidências e decisões
                        </Link>
                      ) : url ? (
                        <a
                          href={url}
                          target="_blank"
                          rel="noreferrer noopener"
                          className="block underline"
                        >
                          Consultar fonte oficial
                        </a>
                      ) : (
                        <span className="text-text-muted">Origem {item.entityId}</span>
                      )}
                      <details>
                        <summary className="cursor-pointer">Registro do arquivamento</summary>
                        <dl className="mt-2 space-y-1 text-xs break-all">
                          <dt>Identificador original</dt>
                          <dd>{item.entityId}</dd>
                          <dt>Fingerprint</dt>
                          <dd>{item.fingerprint}</dd>
                          <dt>Motivo</dt>
                          <dd>{item.reason}</dd>
                          <dt>Run / job</dt>
                          <dd>
                            {item.runId ?? 'Não registrado'} / {item.jobId ?? 'Não registrado'}
                          </dd>
                        </dl>
                        {decisions.length ? (
                          <ul className="mt-2 space-y-2">
                            {decisions.map((d, i) => (
                              <li key={i} className="text-xs">
                                {d.decision} · {date(d.at)}
                                {'identityKey' in d && d.identityKey ? (
                                  <span className="block break-all">{String(d.identityKey)}</span>
                                ) : null}
                                {d.note ? <p>{d.note}</p> : null}
                              </li>
                            ))}
                          </ul>
                        ) : (
                          <p className="mt-2 text-xs">Nenhuma decisão registrada.</p>
                        )}
                      </details>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <nav className="flex justify-end gap-4 text-xs" aria-label="Paginação do histórico arquivado">
        {page > 1 ? (
          <Link className="underline" href={`/admin/agents?view=archived&page=${page - 1}`}>
            ‹ Anterior
          </Link>
        ) : null}
        <span>
          Página {page} · {total} registros arquivados
        </span>
        {page * 25 < total ? (
          <Link className="underline" href={`/admin/agents?view=archived&page=${page + 1}`}>
            Próxima ›
          </Link>
        ) : null}
      </nav>
    </section>
  );
}
