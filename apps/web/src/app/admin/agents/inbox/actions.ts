'use server';

import {createHash} from 'node:crypto';
import {revalidatePath} from 'next/cache';
import {requireRole} from '@/auth/authorization';
import {createPrivilegedAdminClient} from '@/auth/admin-client';

export type SpecInboxUploadState={
 status:'idle'|'success'|'error';message:string;jobId:string|null;
};
const BUCKET='import-engine-documents';
const MAX_BYTES=12*1024*1024;
const invalid=(message:string):SpecInboxUploadState=>({status:'error',message,jobId:null});
export async function uploadSpecInboxDocument(
 _previous:SpecInboxUploadState,formData:FormData,
):Promise<SpecInboxUploadState>{
 const {profile}=await requireRole('admin');
 if(process.env.APP_ENV!=='qa')
  return invalid('Inbox de agentes disponível para processamento apenas em QA.');
 const id=Number(formData.get('productId'));
 const value=formData.get('document');
 if(!Number.isSafeInteger(id)||id<1)
  return invalid('Selecione o modelo e ano-modelo de destino.');
 if(!(value instanceof File)||value.size<512||value.size>MAX_BYTES||
  !value.name.toLowerCase().endsWith('.pdf')||
  (value.type!==''&&value.type!=='application/pdf')||
  value.name.length>200)
  return invalid('Selecione um PDF válido de até 12 MB.');
 const bytes=Buffer.from(await value.arrayBuffer());
 if(bytes.subarray(0,4).toString('ascii')!=='%PDF')
  return invalid('O arquivo não possui assinatura PDF.');
 const hash=createHash('sha256').update(bytes).digest('hex');
 const client=createPrivilegedAdminClient();
 const {data:product,error:productError}=await client.from('products')
  .select('id,brand,model,version,model_year,mmv_id')
  .eq('id',id).maybeSingle();
 if(productError||!product||!product.mmv_id||
  !product.brand||!product.model||!product.version)
  return invalid('Modelo de destino não encontrado ou sem identidade canônica.');
 // Idempotent by actual file hash + canonical product, not filename.
 const {data:existing,error:existingError}=await client.from('agent_jobs')
  .select('id,status').eq('job_type','SPEC_INTELLIGENCE')
  .contains('input',{specDocumentInbox:{productId:id,sha256:hash}})
  .limit(1);
 if(existingError)return invalid('Não foi possível verificar documentos já cadastrados.');
 if(existing?.length)return {status:'success',jobId:existing[0]!.id,
  message:'Este PDF já foi enviado para o mesmo veículo. Execução existente: '+existing[0]!.status+'.'};
 const path='agent-spec-inbox/'+id+'/'+hash+'.pdf';
 const uploaded=await client.storage.from(BUCKET).upload(path,bytes,{
  contentType:'application/pdf',upsert:false,cacheControl:'3600'
 });
 if(uploaded.error)return invalid(
  'Não foi possível salvar o documento no armazenamento privado. Verifique se já foi enviado.');
 const {data:job,error:queueError}=await client.from('agent_jobs').insert({
  job_type:'SPEC_INTELLIGENCE',status:'QUEUED',market:'BR',
  brand:product.brand,created_by:profile.id,
  input:{
   documentInbox:true,
   specDocumentInbox:{
    productId:id,bucket:BUCKET,path,sha256:hash,
    fileName:value.name,mimeType:'application/pdf',size:bytes.length
   }
  }
 }).select('id').single();
 if(queueError||!job){
  // The PDF is not left orphaned when the queue transaction fails.
  await client.storage.from(BUCKET).remove([path]).catch(()=>undefined);
  return invalid('Não foi possível enfileirar o Spec Agent. O upload foi desfeito.');
 }
 revalidatePath('/admin/agents/inbox');
 revalidatePath('/admin/agents');
 return {status:'success',jobId:job.id,
  message:'PDF salvo. A execução do Spec Agent foi enfileirada automaticamente em QA.'};
}
