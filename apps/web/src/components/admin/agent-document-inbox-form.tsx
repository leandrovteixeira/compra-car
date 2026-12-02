'use client';

import {useActionState} from 'react';
import {useFormStatus} from 'react-dom';
import {uploadSpecInboxDocument,type SpecInboxUploadState}
 from '@/app/admin/agents/inbox/actions';
import {buttonClassName,fieldClassName,labelClassName} from '@compra-car/ui';

export type InboxProductOption={id:number;brand:string;model:string;version:string;year:number};
const initial:SpecInboxUploadState={status:'idle',message:'',jobId:null};
function Submit(){
 const {pending}=useFormStatus();
 return <button disabled={pending}
  className={buttonClassName({variant:'interactive'})} type="submit">
  {pending?'Salvando e enfileirando…':'Salvar e executar Spec Agent'}
 </button>;
}
export function AgentDocumentInboxForm({products}:{
 readonly products:readonly InboxProductOption[];
}){
 const [state,action]=useActionState(uploadSpecInboxDocument,initial);
 return <form action={action} className="ui-surface space-y-4 p-5">
  <div>
   <h2 className="text-base font-semibold">Adicionar fonte documental</h2>
   <p className="mt-1 text-sm text-text-secondary">
    Ao salvar, o PDF aciona automaticamente o Spec Agent. Os findings entram em Revisões;
    nenhuma especificação é aplicada sem validação.</p>
  </div>
  <label className={labelClassName+' grid gap-1.5'}>
   Veículo de destino
   <select className={fieldClassName} name="productId" required defaultValue="">
    <option value="" disabled>Selecione marca, modelo, versão e MY</option>
    {products.map(p=><option value={p.id} key={p.id}>
      {p.brand} · {p.model} · {p.version} · MY{p.year} (#{p.id})
    </option>)}
   </select>
  </label>
  <label className={labelClassName+' grid gap-1.5'}>
   Catálogo ou ficha técnica (PDF, até 12 MB)
   <input type="file" name="document" required accept=".pdf,application/pdf"
    className={fieldClassName+' min-h-11 cursor-pointer py-2'}/>
  </label>
  <div className="flex flex-wrap items-center justify-between gap-4">
   <p className="text-xs text-text-muted">
    Documentos ficam em armazenamento privado. Fontes de MY anterior podem ser
    aproveitadas por carry-over, com verificação de mudanças e revisão.
   </p>
   <Submit/>
  </div>
  {state.status!=='idle'?<div role="status"
   className={state.status==='success'
    ?'rounded-lg bg-emerald-950/15 p-3 text-sm text-emerald-600'
    :'rounded-lg bg-rose-950/15 p-3 text-sm text-rose-600'}>
   {state.message}
   {state.jobId?<span className="ml-2 font-mono text-xs">Job: {state.jobId}</span>:null}
  </div>:null}
 </form>;
}
