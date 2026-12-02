'use server';
import {revalidatePath} from 'next/cache';
import {requireFeatureIdentity23C} from '@/auth/account-tier-server';
import {createMutableServerClient} from '@/auth/server-client';

export type SourceValidityDecisionState={status:'idle'|'success'|'error';message:string};
const value=(data:FormData,key:string)=>{const x=data.get(key);return typeof x==='string'?x.trim():'';};
export async function decideSourceValidityAction(
 _state:SourceValidityDecisionState,data:FormData
):Promise<SourceValidityDecisionState>{
 if(process.env.APP_ENV!=='qa')
  return {status:'error',message:'Validação de fonte disponível apenas em QA.'};
 await requireFeatureIdentity23C('agents','write');
 const id=value(data,'sourceValidityId'),fingerprint=value(data,'fingerprint');
 const revision=Number(value(data,'revision'));
 const decision=value(data,'decision');
 if(!/^[0-9a-f-]{36}$/iu.test(id)||!/^[a-f0-9]{64}$/u.test(fingerprint)||
   !Number.isSafeInteger(revision)||revision<1||
   !['APPROVE','REJECT','POSTPONE'].includes(decision))
  return {status:'error',message:'Fonte ou decisão inválida. Recarregue a página.'};
 const db=await createMutableServerClient();
 const {data:receipt,error}=await db.rpc('s27f_decide_source_validity',{
  p_source_validity:id,p_fingerprint:fingerprint,
  p_revision:revision,p_decision:decision
 });
 if(error){
  const code=error.message.match(/S27F_[A-Z0-9_]+/u)?.[0];
  return {status:'error',message:code?
   'A decisão não pôde ser concluída: '+code:
   'Não foi possível registrar a decisão. Nenhum estado parcial foi confirmado.'};
 }
 revalidatePath('/admin/agents/spec-source-validity');
 revalidatePath('/admin/agents');
 const status=(receipt as {status?:string}|null)?.status;
 return {status:'success',message:status==='APPROVED'?
  'Matriz homologada para XLS MY2027. O worker fará a aplicação de specs com aliases e valores seguros; exceções permanecem em revisão.':
  'Decisão registrada. Nenhum valor foi aplicado por esta ação.'};
}
