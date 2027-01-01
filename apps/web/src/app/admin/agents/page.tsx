import { loadReviewArchive } from '@/application/admin/review-archive';
import { ReviewArchiveHistory } from '@/components/admin/review-archive-history';
import { redirect } from 'next/navigation';
import Link from 'next/link';

import {
  loadReviewInbox,
  REVIEW_INBOX_STATUSES,
  type ReviewInboxStatus,
  type ReviewSort,
  type ReviewDirection,
} from '@/application/admin/agent-review-inbox';
import { AgentReviewFilters, type AgentFilter } from '@/components/admin/agent-review-filters';
import { AgentReviewInbox } from '@/components/admin/agent-review-inbox';
import { PageHeader } from '@/components/admin/page-header';

export default async function AgentsPage({
  searchParams,
}: {
  readonly searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  if (params.tab === 'flight' || params.tab === 'overview')
    redirect('/admin/agents/flight-control');
  if (params.tab === 'runs' || params.tab === 'controls') {
    redirect(
      '/admin/agents/flight-control?area=' + (params.tab === 'runs' ? 'orchestration' : 'policies'),
    );
  }
  if (params.view === 'decisions') redirect('/admin/agents?status=RESOLVED');
  const status =
    typeof params.status === 'string' &&
    (params.status === 'ALL' || REVIEW_INBOX_STATUSES.includes(params.status as ReviewInboxStatus))
      ? (params.status as ReviewInboxStatus | 'ALL')
      : 'ALL';
  const agent: AgentFilter =
    params.agent === 'MODEL_YEAR' || params.agent === 'PRODUCT_YEAR'
      ? 'YEAR'
      : typeof params.agent === 'string' &&
          [
            'BRAND_CONNECTOR',
            'MMV_DISCOVERY',
            'GENERATION_CLASSIFIER',
            'FIPE_DISCOVERY',
            'YEAR',
            'SPEC_INTELLIGENCE',
            'PRICE_INTELLIGENCE',
          ].includes(params.agent)
        ? (params.agent as AgentFilter)
        : '';
  const sort: ReviewSort =
    typeof params.sort === 'string' &&
    ['date', 'confidence', 'brand', 'model', 'agent'].includes(params.sort)
      ? (params.sort as ReviewSort)
      : 'date';
  const direction: ReviewDirection = params.direction === 'asc' ? 'asc' : 'desc';
  const search = typeof params.q === 'string' ? params.q.slice(0, 120) : '';
  const requestedPage = typeof params.page === 'string' ? Number(params.page) : 1;
  const page = Number.isSafeInteger(requestedPage) && requestedPage > 0 ? requestedPage : 1;

  const archived = params.view === 'archived';
  const history = archived ? await loadReviewArchive(page) : null;
  const inbox = archived
    ? null
    : await loadReviewInbox({ page, limit: 25, status, agent, search, sort, direction });

  const pageLink = (p: number) =>
    '/admin/agents?' +
    new URLSearchParams({
      status,
      ...(agent ? { agent } : {}),
      ...(search ? { q: search } : {}),
      sort,
      direction,
      page: String(p),
    }).toString();

  return (
    <>
      <PageHeader
        title="Revisões"
        description="Investigações, decisões disponíveis e histórico."
        compact
      />
      <nav
        aria-label="Ciclo de revisões"
        className="mt-4 flex gap-4 border-b border-border pb-3 text-sm"
      >
        <Link
          href="/admin/agents"
          aria-current={!archived && status !== 'RESOLVED' ? 'page' : undefined}
          className="underline"
        >
          Todas as revisões
        </Link>
        <Link
          href="/admin/agents?status=RESOLVED"
          aria-current={status === 'RESOLVED' ? 'page' : undefined}
          className="underline"
        >
          Decisões registradas
        </Link>
        <Link
          href="/admin/agents?view=archived"
          aria-current={archived ? 'page' : undefined}
          className="underline"
        >
          Histórico arquivado
        </Link>
      </nav>
      {history ? (
        <div className="mt-4">
          <ReviewArchiveHistory items={history.items} total={history.total} page={page} />
        </div>
      ) : null}
      <div className="mt-4 space-y-4" data-agent-workspace>
        {inbox ? (
          <>
            <div className="flex flex-wrap items-center justify-between gap-2">
              <p className="text-xs text-text-secondary">
                Descobertas consolidadas para decisão. Evidências e histórico no detalhe.
              </p>
              <div className="flex flex-wrap gap-2 text-xs">
                <span className="rounded-md bg-[#FFF1E7] px-3 py-2 text-[#B85C1B]">
                  {inbox.statusCounts.WAITING} aguardando
                </span>
                <span className="rounded-md bg-[#F0F3F5] px-3 py-2 text-[#526670]">
                  {inbox.statusCounts.INVESTIGATING} investigando
                </span>
                <span className="rounded-md bg-[#E8F6EF] px-3 py-2 text-[#246946]">
                  {inbox.statusCounts.RESOLVED} resolvidos
                </span>
              </div>
            </div>
            <p className="text-xs text-text-muted">
              QA · Aprovar aplica decisões elegíveis automaticamente. Correspondências FIPE são
              revisadas individualmente.
              {inbox.diagnostics.yearToMmvIdentities} pendências de identidade identificadas pelo
              Ano-modelo.
            </p>

            <AgentReviewFilters
              initialSearch={search}
              agent={agent}
              status={status}
              sort={sort}
              direction={direction}
            />
            <AgentReviewInbox items={inbox.items} sort={sort} direction={direction} />
            <nav
              aria-label="Paginação de revisões"
              className="flex flex-wrap items-center justify-end gap-4 text-xs text-text-secondary"
            >
              {page > 1 ? (
                <Link className="underline" href={pageLink(page - 1)}>
                  ‹ Anterior
                </Link>
              ) : null}
              <span>
                Página {page} · {inbox.total} descobertas
              </span>
              {page * 25 < inbox.total ? (
                <Link className="underline" href={pageLink(page + 1)}>
                  Próxima ›
                </Link>
              ) : null}
            </nav>
          </>
        ) : null}
      </div>
    </>
  );
}
