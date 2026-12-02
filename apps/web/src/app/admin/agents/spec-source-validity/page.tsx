import Link from 'next/link';
import {requireFeatureIdentity23C} from '@/auth/account-tier-server';
import {createPrivilegedAdminClient} from '@/auth/admin-client';
import {PageHeader} from '@/components/admin/page-header';
import {SourceValidityActions} from './source-validity-actions';

export const dynamic='force-dynamic';
export default async function SpecSourceValidityPage(){
 await requireFeatureIdentity23C('agents','write');
 const db=createPrivilegedAdminClient();
 const {data:policies,error}=await db.from('agent_spec_source_validities')
  .select('id,status,brand,model,version_label,valid_from_my,checked_through_my,section_scope,source_review_case_id,source_document_id,applicability_evidence')
  .eq('market','BR').eq('brand','Ford')
  .order('created_at',{ascending:false}).limit(20);
 if(error||!policies)throw new Error('SPEC_SOURCE_VALIDITY_UNAVAILABLE');
 const caseIds=policies.map(p=>p.source_review_case_id);
 const docIds=policies.map(p=>p.source_document_id);
 const [reviews,docs]=await Promise.all([
  caseIds.length?db.from('agent_review_cases')
   .select('id,status,revision,source_snapshot_fingerprint').in('id',caseIds):
   Promise.resolve({data:[],error:null}),
  docIds.length?db.from('agent_spec_documents')
   .select('id,source_url,content_sha256').in('id',docIds):
   Promise.resolve({data:[],error:null})
 ]);
 if(reviews.error||docs.error)throw new Error('SPEC_SOURCE_VALIDITY_EVIDENCE_UNAVAILABLE');
 const byCase=new Map((reviews.data??[]).map(c=>[String(c.id),c]));
 const byDoc=new Map((docs.data??[]).map(d=>[String(d.id),d]));
 return <>
  <PageHeader title="Vigência das fichas técnicas"
   description="Homologação única da matriz oficial para herança de equipamentos por MY, com rastreabilidade." compact/>
  <div className="mt-4 space-y-4">
   <Link href="/admin/agents?agent=SPEC_INTELLIGENCE"
    className="text-xs font-medium text-[#A9541B] underline">
    Voltar para Revisões de Specs
   </Link>
   <section className="rounded-lg border border-[#D6DEE3] bg-white p-4 text-sm">
    <h2 className="font-semibold">Como funciona o carry-over</h2>
    <p className="mt-2 text-xs leading-5 text-[#526670]">
     A matriz permanece válida para o mesmo MMV e geração enquanto o monitoramento de
     lançamentos estiver atualizado. Nova geração ou facelift interrompem a herança;
     alterações específicas substituem apenas os respectivos equipamentos.
     A ausência de um item no HTML não prova sua remoção.
    </p>
   </section>
   {policies.length===0?<p className="rounded-lg bg-white p-4 text-sm">
    Ainda não há fontes propostas para homologação.</p>:policies.map(policy=>{
     const review=byCase.get(String(policy.source_review_case_id));
     const doc=byDoc.get(String(policy.source_document_id));
     const evidence=policy.applicability_evidence as Record<string,unknown>|null;
     const waiting=review?.status==='WAITING'||review?.status==='POSTPONED';
     return <section key={policy.id} className="rounded-lg border border-[#D6DEE3] bg-white p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
       <h2 className="text-base font-semibold">{policy.brand} {policy.model} · {policy.version_label}</h2>
       <span className="rounded bg-[#F0F3F5] px-2 py-1 text-xs text-[#526670]">
        {policy.status==='VERIFIED'?'Vigente':policy.status==='REVOKED'?'Rejeitada':'Pendente de homologação'}
       </span>
      </div>
      <div className="mt-3 grid gap-3 text-xs sm:grid-cols-3">
       <p><span className="text-[#526670]">MY inicial verificado</span>
        <strong className="mt-1 block text-sm">{policy.valid_from_my}</strong></p>
       <p><span className="text-[#526670]">Monitorado até</span>
        <strong className="mt-1 block text-sm">{policy.checked_through_my}</strong></p>
       <p><span className="text-[#526670]">Escopo</span>
        <strong className="mt-1 block text-sm">{policy.section_scope==='EQUIPMENT_5_COL'?'Equipamentos · 5 colunas':policy.section_scope}</strong></p>
      </div>
      <p className="mt-3 text-xs text-[#526670]">
       {String(evidence?.corroboratedCount??'—')} itens corroborados por PDF e HTML do MY2027.
       As dimensões técnicas de seis colunas continuam fora deste escopo.
      </p>
      <p className="mt-2 text-xs text-[#526670]">
       A pasta do documento menciona 2025, mas isso não comprova vigência desde MY2025.
       A homologação proposta começa no MY2027, verificado pela página específica da versão.
      </p>
      {typeof doc?.source_url==='string'&&doc.source_url.startsWith('https://www.ford.com.br/')?
       <a className="mt-3 inline-block text-xs font-medium text-[#A9541B] underline"
        href={doc.source_url} target="_blank" rel="noopener noreferrer">
        Conferir PDF oficial da Ford
       </a>:null}
      {waiting&&policy.status==='PENDING'&&review&&
       typeof review.source_snapshot_fingerprint==='string'?
       <SourceValidityActions id={String(policy.id)}
        fingerprint={review.source_snapshot_fingerprint}
        revision={Number(review.revision)}/>:null}
      {policy.status==='VERIFIED'?
       <p className="mt-3 text-xs font-semibold text-[#246946]">
        Fonte homologada. O processamento automático é restrito aos specs com aliases,
        unidades e valores individualmente compatíveis.
       </p>:null}
     </section>;
    })}
  </div>
 </>;
}
