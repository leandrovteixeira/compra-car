import Link from 'next/link';
import type { AutonomyCoverage } from '@compra-car/adapter-supabase';

export function AutonomyCoverageTable({ data }: { data: AutonomyCoverage }) {
  return (
    <details className="ui-surface p-3 text-sm">
      <summary className="cursor-pointer font-semibold">
        Cobertura dos produtos ativos · {data.total} produtos nas marcas habilitadas
      </summary>
      <p className="my-3 text-xs text-text-secondary">
        Inclui produtos sem MMV ou MY canônico. Valores preenchidos não comprovam validação nem
        cobertura completa de specs. Um job concluído não encerra estas lacunas.
        {data.truncated ? ' Exibindo os primeiros 200 produtos.' : ''}
      </p>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[720px] text-left text-sm">
          <thead>
            <tr>
              {['Produto', 'Lacunas atuais', 'Specs', 'Próxima avaliação programada', 'Ação'].map(
                (label) => (
                  <th key={label} scope="col" className="p-2">
                    {label}
                  </th>
                ),
              )}
            </tr>
          </thead>
          <tbody className="divide-y divide-border">
            {data.products.map((product) => {
              const retry =
                !product.mmv && product.identity_retry_at !== 'infinity'
                  ? product.identity_retry_at
                  : product.scheduled_reassessment_at;
              const retryDate = retry ? new Date(retry) : null;
              const gaps = [
                !product.mm && 'Modelo canônico',
                !product.mmv && 'Vínculo MMV',
                !product.fipe && 'FIPE confirmada',
                !product.my && 'MY canônico',
                !product.current_price && 'Preço vigente',
                !product.spec_coverage && 'Cobertura de specs não registrada',
                product.spec_coverage?.status === 'PENDING_REVIEW' && 'Revisão de specs',
                product.spec_coverage?.reason?.startsWith('PARTIAL_') && 'Specs parciais',
              ].filter(Boolean);
              return (
                <tr key={product.id}>
                  <td className="p-2">
                    {[
                      product.brand,
                      product.model,
                      product.version,
                      `MY${product.model_year}`,
                    ].join(' ')}
                  </td>
                  <td className="p-2">
                    {gaps.join(' · ') || 'Sem lacunas registradas neste recorte'}
                  </td>
                  <td className="p-2">
                    {product.spec_values} valores preenchidos ·{' '}
                    {product.spec_coverage?.confirmed ?? 0} confirmados
                    {product.spec_coverage?.pending
                      ? ` · ${product.spec_coverage.pending} pendentes`
                      : ''}
                  </td>
                  <td className="p-2">
                    {retryDate && Number.isFinite(retryDate.getTime())
                      ? retryDate.toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' })
                      : 'Aguardar nova evidência'}
                  </td>
                  <td className="p-2">
                    <Link className="underline" href={`/admin/products/${product.id}/edit`}>
                      Abrir cadastro
                    </Link>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </details>
  );
}
