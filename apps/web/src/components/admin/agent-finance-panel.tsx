import Link from 'next/link';
import { loadQaAgentFinance } from '@/application/admin/agent-finance';

const usd = (amount: number | null) =>
  amount === null
    ? 'Indisponível'
    : new Intl.NumberFormat('pt-BR', {
        style: 'currency',
        currency: 'USD',
        maximumFractionDigits: 6,
      }).format(amount);

export async function AgentFinancePanel() {
  if (process.env.APP_ENV !== 'qa') return null;
  const budgets = await loadQaAgentFinance().catch(() => null);
  return (
    <section className="space-y-3">
      <h2 className="text-base font-semibold">Custos e limites</h2>
      {budgets === null ? (
        <p role="status">Orçamento QA indisponível.</p>
      ) : !budgets.length ? (
        <p role="status">Nenhum orçamento QA registrado.</p>
      ) : (
        budgets.map((budget) => (
          <details key={budget.budgetKey} className="ui-surface p-3 text-sm">
            <summary className="cursor-pointer font-medium">
              {budget.budgetKey.replace(/^qa:/u, '')} · Saldo {usd(budget.availableUsd)}
            </summary>
            <p className="mt-2">
              Teto {usd(budget.capUsd)} · Comprometido {usd(budget.committedUsd)}
            </p>
            {budget.availableUsd !== null && budget.availableUsd <= 0 && (
              <p className="mt-2 font-medium">Sem saldo neste orçamento.</p>
            )}
            <ul className="mt-2 space-y-2">
              {budget.reservations.map((item) => (
                <li key={item.id} className="border-t pt-2">
                  <p>
                    {item.status} · Reserva {usd(item.reservedUsd)} · Estimativa{' '}
                    {usd(item.estimatedUsd)}
                  </p>
                  <p>
                    Valor liquidado {usd(item.settledUsd)}
                    {item.settlementSource ? ' · ' + item.settlementSource : ''}
                  </p>
                  {item.calls !== null ? (
                    <p>
                      {item.calls} chamadas · {item.searches ?? 0} pesquisas
                    </p>
                  ) : null}
                  <p className="break-all text-xs">
                    Reserva {item.id}
                    {item.runId ? (
                      <>
                        {' '}
                        ·{' '}
                        <Link className="underline" href={'/admin/agents/runs/' + item.runId}>
                          Execução
                        </Link>
                      </>
                    ) : null}
                  </p>
                  {item.status === 'UNKNOWN' ? (
                    <p className="text-xs">Aguardando evidência financeira atribuível.</p>
                  ) : null}
                </li>
              ))}
            </ul>
          </details>
        ))
      )}
    </section>
  );
}
