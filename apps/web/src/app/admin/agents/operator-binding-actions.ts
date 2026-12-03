'use server';
import {revalidatePath} from 'next/cache';
import {requireFeatureIdentity23C} from '@/auth/account-tier-server';
import {createPrivilegedAdminClient} from '@/auth/admin-client';

export type OperatorBindingState={status:'idle'|'success'|'error';message:string};
const bad=(message:string):OperatorBindingState=>({status:'error',message});
const id=(s:unknown)=>typeof s==='string'&&/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/iu.test(s);
export async function bindOperatorSpecValue(
 _state:OperatorBindingState,form:FormData,
):Promise<OperatorBindingState>{
 if(process.env.APP_ENV!=='qa')return bad('Vinculação disponível apenas em QA.');
 const {profile}=await requireFeatureIdentity23C('agents','write');
 const finding=form.get('findingId'),fingerprint=form.get('fingerprint');
 const spec=Number(form.get('targetSpecId')),kind=form.get('valueKind');
 const method=form.get('measurementMethod'),confirmed=form.get('confirmApplicability')==='yes';
 if(!id(finding)||typeof fingerprint!=='string'||fingerprint.length<16||
  !Number.isSafeInteger(spec)||spec<1||
  !['numeric','binary'].includes(String(kind))||
  typeof method!=='string'||!confirmed)
  return bad('Confira o spec, o valor, o método e a aplicabilidade do documento.');
 const raw=String(form.get('numericValue')??'').trim();
 let value:number|null=null;
 let present:boolean|null=null;
 if(kind==='numeric'){
   // Operator must enter the normalized number; never guess 1.885 vs 1,885.
   if(!/^-?\d+(?:[.,]\d+)?$/u.test(raw))
    return bad('Digite o valor numérico em formato claro, sem separador de milhar.');
   value=Number(raw.replace(',','.'));
   if(!Number.isFinite(value)||Math.abs(value)>1e7)
    return bad('Valor numérico inválido.');
 }else{
   const selected=String(form.get('isPresent')??'');
   if(!['true','false'].includes(selected))return bad('Confirme se o equipamento está presente.');
   present=selected==='true';
 }
 const client=createPrivilegedAdminClient();
 const {data,error}=await client.rpc('s27_operator_bind_document_value',{
   p_finding:finding,p_fingerprint:fingerprint,p_target_spec:spec,
   p_numeric_value:value,p_is_present:present,p_measurement_method:method,
   p_confirm_applicability:confirmed,p_actor:profile.id,
 });
 if(error){
   const code=error.message.match(/OPERATOR_[A-Z0-9_]+/u)?.[0]??'';
   const messages:Record<string,string>={
    OPERATOR_PRODUCT_VALUE_CONFLICT:'Este veículo já possui um valor diferente para esse spec. Confira o cadastro antes de sobrescrever.',
    OPERATOR_PRODUCT_VALUE_ALREADY_PRESENT:'Esse spec já está preenchido no veículo. Não há necessidade de vinculá-lo novamente.',
    OPERATOR_UNIT_MISMATCH:'A unidade do documento não corresponde à unidade canônica.',
    OPERATOR_TYPE_MISMATCH:'O tipo do dado não corresponde ao spec escolhido.',
    OPERATOR_TOTAL_RANGE_METHOD_REQUIRED:'Para autonomia total, selecione o ciclo WLTP ou outro método verificado.',
    OPERATOR_E_RANGE_INMETRO_REQUIRED:'O campo de autonomia elétrica Inmetro exige medição Inmetro.',
    OPERATOR_SOURCE_MARKED_UNVERIFIED:'A fonte ainda contém indicação VALIDAR/TBD. Confirme em outra fonte antes de aprovar.',
    OPERATOR_FINDING_ALREADY_DECIDED:'Esta descoberta já possui uma decisão.',
   };
   return bad(messages[code]??'Não foi possível vincular o valor. '+(code||'Verifique a fonte e o escopo.'));
 }
 revalidatePath('/admin/agents');
 return {status:'success',message:data?.status==='ALREADY_APPLIED'?
   'Valor já vinculado anteriormente.':'Valor vinculado ao veículo. Nenhuma regra de semântica foi criada.'};
}
export async function linkOperatorExistingMmv(
 _state:OperatorBindingState,form:FormData,
):Promise<OperatorBindingState>{
 if(process.env.APP_ENV!=='qa')return bad('Revisão disponível apenas em QA.');
 const {profile}=await requireFeatureIdentity23C('agents','write');
 const finding=form.get('findingId'),fingerprint=form.get('fingerprint'),
 target=form.get('targetMmvId');
 if(!id(finding)||!id(target)||typeof fingerprint!=='string'||fingerprint.length<16)
  return bad('Selecione um MMV existente compatível.');
 const {data,error}=await createPrivilegedAdminClient().rpc('s27_operator_link_existing_mmv',{
  p_finding:finding,p_fingerprint:fingerprint,p_target_mmv:target,p_actor:profile.id,
 });
 if(error){
  const code=error.message.match(/MMV_OPERATOR_[A-Z0-9_]+/u)?.[0]??'';
  const messages:Record<string,string>={
   MMV_OPERATOR_BRAND_MODEL_CONFLICT:'O MMV selecionado não corresponde à marca e ao modelo encontrados.',
   MMV_OPERATOR_VERSION_CONFLICT:'A versão comercial não corresponde ao MMV selecionado.',
   MMV_OPERATOR_ALREADY_DECIDED:'Essa descoberta já foi decidida.',
   MMV_OPERATOR_TARGET_NOT_ACTIVE:'O MMV selecionado não está ativo.',
  };
  return bad(messages[code]??'Não foi possível vincular o MMV. '+(code||'Confira os dados.'));
 }
 revalidatePath('/admin/agents');
 return {status:'success',message:data?.status==='ALREADY_LINKED'?
 'MMV já vinculado anteriormente.':'Finding vinculado ao MMV existente, sem criar outro modelo.'};
}
