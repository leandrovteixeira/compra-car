import Link from 'next/link';
import {requireRole} from '@/auth/authorization';
import {createPrivilegedAdminClient} from '@/auth/admin-client';
import {PageHeader} from '@/components/admin/page-header';
import {AgentDocumentInboxForm,type InboxProductOption}
 from '@/components/admin/agent-document-inbox-form';

export default async function AgentDocumentInboxPage(){
 await requireRole('admin');
 const qa=process.env.APP_ENV==='qa';
 const client=createPrivilegedAdminClient();
 const [productsResponse,jobsResponse]=qa?await Promise.all([
  client.from('products').select('id,brand,model,version,model_year,mmv_id')
   .not('mmv_id','is',null).order('brand',{ascending:true}).limit(1500),
  client.from('agent_jobs')
   .select('id,status,brand,input,run_id,error,created_at')
   .eq('job_type','SPEC_INTELLIGENCE')
   .contains('input',{documentInbox:true})
   .order('created_at',{ascending:false}).limit(25),
 ]):[{data:[],error:null},{data:[],error:null}];
 const products:InboxProductOption[]=(productsResponse.data??[])
  .filter(p=>p.id&&p.brand&&p.model&&p.version&&p.model_year)
  .map(p=>({id:Number(p.id),brand:String(p.brand),model:String(p.model),
   version:String(p.version),year:Number(p.model_year)}));
 const jobs=jobsResponse.data??[];
 return <>
  <PageHeader title="Inbox" eyebrow="Agentes"
   description="Fontes enviadas pelo operador. Salvar um documento dispara o Spec Agent." compact/>
  <div className="mt-5 space-y-5">
   {!qa?<div role="status" className="ui-surface p-4 text-sm">
    O Inbox está disponível apenas em QA. Nenhuma execução está habilitada em produção.
   </div>:null}
   {qa&&(!productsResponse.error)?<AgentDocumentInboxForm products={products}/>:null}
   {qa&&productsResponse.error?<p className="text-sm text-rose-600">
    Não foi possível carregar os produtos para vincular o documento.</p>:null}
   <section className="ui-surface p-4">
    <div className="mb-3 flex items-center justify-between gap-3">
     <h2 className="text-base font-semibold">Documentos recentes</h2>
     <Link href="/admin/agents/flight-control"
      className="text-xs font-semibold text-interactive underline">
      Flight Control
     </Link>
    </div>
    {jobsResponse.error?<p className="text-sm text-rose-600">
      Histórico indisponível.</p>:null}
    {!jobs.length?<p className="text-sm text-text-secondary">
      Nenhum documento enviado por este Inbox.</p>:null}
    <div className="space-y-2">
     {jobs.map(job=>{
      const info=job.input&&typeof job.input==='object'&&
       'specDocumentInbox' in job.input?
       job.input.specDocumentInbox as {fileName?:string;productId?:number}:null;
      return <div key={job.id} className="flex flex-wrap items-center
       justify-between gap-3 border-b border-border py-3 text-sm">
       <div>
        <p className="font-medium">{info?.fileName??'Documento PDF'}</p>
        <p className="text-xs text-text-muted">
         {job.brand} · Produto #{info?.productId??'—'} ·
         {new Date(job.created_at).toLocaleString('pt-BR',{timeZone:'America/Sao_Paulo'})}
        </p>
       </div>
       <div className="flex items-center gap-3">
        <span className="rounded-md bg-surface-muted px-2 py-1 text-xs">{job.status}</span>
        {job.run_id?<Link href={'/admin/agents/runs/'+job.run_id}
          className="text-xs text-interactive underline">Ver execução</Link>:null}
       </div>
      </div>;
     })}
    </div>
   </section>
  </div>
 </>;
}
