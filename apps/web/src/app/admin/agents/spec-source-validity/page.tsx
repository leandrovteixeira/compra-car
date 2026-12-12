import Link from 'next/link';
import { SpecSourceValidityReviewSupabaseAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { PageHeader } from '@/components/admin/page-header';
import { SourceValidityActions } from './source-validity-actions';

export const dynamic = 'force-dynamic';
export default async function SpecSourceValidityPage() {
  await requireFeatureIdentity23C('agents', 'write');
  const db = createPrivilegedAdminClient();
  const { policies, reviews, docs } = await new SpecSourceValidityReviewSupabaseAdapter(db).list();
  const byCase = new Map(reviews.map((c) => [String(c.id), c]));
  const byDoc = new Map(docs.map((d) => [String(d.id), d]));
  return (
    <>
      <PageHeader
        title="Vigência das fichas técnicas"
        description="Aplicabilidade das fontes oficiais por versão e ano-modelo, com rastreabilidade."
        compact
      />
      <div className="mt-4 space-y-4">
        <Link
          href="/admin/agents?agent=SPEC_INTELLIGENCE"
          className="text-xs font-medium text-[#A9541B] underline"
        >
          Voltar para Revisões de Specs
        </Link>
        <section className="rounded-lg border border-[#D6DEE3] bg-white p-4 text-sm">
          <h2 className="font-semibold">Como funciona o carry-over</h2>
          <p className="mt-2 text-xs leading-5 text-[#526670]">
            A matriz permanece válida para o mesmo MMV e geração enquanto o monitoramento de
            lançamentos estiver atualizado. Nova geração ou facelift interrompem a herança;
            alterações específicas substituem apenas os respectivos equipamentos. A ausência de um
            item no HTML não prova sua remoção.
          </p>
        </section>
        {policies.length === 0 ? (
          <p className="rounded-lg bg-white p-4 text-sm">
            Ainda não há fontes propostas para homologação.
          </p>
        ) : (
          policies.map((policy) => {
            const review = byCase.get(String(policy.source_review_case_id));
            const doc = byDoc.get(String(policy.source_document_id));
            const evidence = policy.applicability_evidence as Record<string, unknown> | null;
            const waiting = review?.status === 'WAITING' || review?.status === 'POSTPONED';
            return (
              <section key={policy.id} className="rounded-lg border border-[#D6DEE3] bg-white p-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <h2 className="text-base font-semibold">
                    {policy.brand} {policy.model} · {policy.version_label}
                  </h2>
                  <span className="rounded bg-[#F0F3F5] px-2 py-1 text-xs text-[#526670]">
                    {policy.status === 'VERIFIED'
                      ? 'Vigente'
                      : policy.status === 'REVOKED'
                        ? 'Rejeitada'
                        : 'Pendente de homologação'}
                  </span>
                </div>
                <div className="mt-3 grid gap-3 text-xs sm:grid-cols-3">
                  <p>
                    <span className="text-[#526670]">MY inicial verificado</span>
                    <strong className="mt-1 block text-sm">{policy.valid_from_my}</strong>
                  </p>
                  <p>
                    <span className="text-[#526670]">Monitorado até</span>
                    <strong className="mt-1 block text-sm">{policy.checked_through_my}</strong>
                  </p>
                  <p>
                    <span className="text-[#526670]">Escopo</span>
                    <strong className="mt-1 block text-sm">
                      {policy.section_scope === 'EQUIPMENT_5_COL'
                        ? 'Equipamentos · 5 colunas'
                        : policy.section_scope}
                    </strong>
                  </p>
                </div>
                {policy.section_scope === 'OEM_HTML_SPECIFIC' ? (
                  <>
                    <p className="mt-3 text-xs text-[#526670]">
                      Ficha oficial específica e dados estruturados da mesma versão MY2027. A
                      aprovação vincula apenas este MMV/MY; não publica preços nem aprova novos
                      Specs. A extração automática sem IA cobre os campos explícitos do site, não o
                      PDF raster completo.
                    </p>
                    <p className="mt-2 text-xs text-[#526670]">
                      {String(evidence?.documentIdentity ?? '')} · Dados técnicos modelo 2027.
                    </p>
                    <a
                      className="mt-2 inline-block text-xs underline"
                      href="https://www.jeep.com.br/compass.html"
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      Conferir versão no site oficial Jeep
                    </a>
                  </>
                ) : (
                  <>
                    <p className="mt-3 text-xs text-[#526670]">
                      {String(evidence?.corroboratedCount ?? '—')} itens corroborados por PDF e HTML
                      do MY2027. Dimensões de seis colunas fora do escopo.
                    </p>
                    <p className="mt-2 text-xs text-[#526670]">
                      O caminho do documento não comprova vigência. A homologação começa no MY
                      verificado para a versão.
                    </p>
                  </>
                )}
                {typeof doc?.source_url === 'string' &&
                (doc.source_url.startsWith('https://www.ford.com.br/') ||
                  doc.source_url.startsWith('https://www.jeep.com.br/')) ? (
                  <a
                    className="mt-3 block text-xs font-medium text-[#A9541B] underline"
                    href={doc.source_url}
                    target="_blank"
                    rel="noopener noreferrer"
                  >
                    Conferir PDF oficial · {policy.brand}
                  </a>
                ) : null}
                <p className="mt-2 break-all font-mono text-[10px] text-[#526670]">
                  SHA256 {String(doc?.content_sha256 ?? '')}
                </p>
                {waiting &&
                policy.status === 'PENDING' &&
                review &&
                typeof review.source_snapshot_fingerprint === 'string' ? (
                  <SourceValidityActions
                    id={String(policy.id)}
                    fingerprint={review.source_snapshot_fingerprint}
                    revision={Number(review.revision)}
                  />
                ) : null}
                {policy.status === 'VERIFIED' ? (
                  <p className="mt-3 text-xs font-semibold text-[#246946]">
                    Fonte homologada. O processamento automático é restrito aos specs com aliases,
                    unidades e valores individualmente compatíveis.
                  </p>
                ) : null}
              </section>
            );
          })
        )}
      </div>
    </>
  );
}
