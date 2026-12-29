import {
  loadReviewOperationalState,
  loadReconciledReviewPresentation,
} from '@/application/admin/review-archive';
import { catalogFindingTitle } from '@/application/catalog/catalog-json';
import { notFound } from 'next/navigation';
import Link from 'next/link';
import { loadAgentFinding } from '@/application/admin/agent-platform';
import { AgentFindingDetailView } from '@/components/admin/agent-platform-views';
import { PageHeader } from '@/components/admin/page-header';
export default async function AgentFindingPage({
  params,
}: {
  readonly params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const detail = await loadAgentFinding(id);
  if (!detail) notFound();
  const operational = await loadReviewOperationalState(id);
  const current = await loadReconciledReviewPresentation(id);
  const reconciledDetail = {
    ...detail,
    finding: {
      ...detail.finding,
      summary: current.recommendation,
      payload: {
        ...detail.finding.payload,
        reasonCode: current.reasonCode,
        evidenceAssessment: current.evidenceAssessment,
      },
    },
  };
  return (
    <>
      <PageHeader
        title={catalogFindingTitle(
          detail.finding.title,
          detail.finding.subject,
          detail.run.agentType,
        )}
        description="Detalhes e evidências da descoberta. As decisões definitivas ficam na fila de Revisões."
      />
      {operational.state !== 'ACTIVE' ? (
        <p
          className="mt-4 rounded-lg border border-border bg-surface-muted p-4 text-sm"
          role="status"
        >
          {operational.state === 'INVESTIGATING'
            ? 'Em investigação. O agente está complementando as evidências; o caso retornará à revisão quando houver uma decisão segura.'
            : 'Histórico somente leitura. As decisões e evidências originais foram preservadas.'}
        </p>
      ) : null}
      <div className="mt-5 space-y-5">
        <AgentFindingDetailView detail={reconciledDetail} />
        <div className="rounded-lg border border-[#D6DEE3] bg-[#F6F7F8] p-4 text-sm text-[#526670]">
          Aprovar na fila de Revisões já aplica a descoberta elegível. Nenhum segundo clique de
          Aplicar é necessário.
          <div className="mt-3">
            <Link className="text-[#A9541B] underline underline-offset-2" href="/admin/agents">
              Voltar à fila de Revisões
            </Link>
          </div>
        </div>
      </div>
    </>
  );
}
