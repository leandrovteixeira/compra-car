'use server';
import {revalidatePath} from 'next/cache';
import {requireFeatureIdentity23C} from '@/auth/account-tier-server';
import {createPrivilegedAdminClient} from '@/auth/admin-client';
import {extractionReviewOptions27} from '@compra-car/core/spec-extraction-review';
import {replaySpecExtraction27} from '@compra-car/core/spec-extraction-learning';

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

export async function decideOperatorSpec(
 _state:OperatorBindingState,form:FormData,
):Promise<OperatorBindingState>{
 if(process.env.APP_ENV!=='qa')return bad('Decisão disponível somente em QA.');
 const {profile}=await requireFeatureIdentity23C('agents','write');
 const finding=form.get('findingId'),fingerprint=form.get('fingerprint');
 const action=form.get('action');
 const extraction=(action==='LEARN'||action==='BOTH')&&form.get('learningKind')==='EXTRACTION';
 if(!id(finding)||typeof fingerprint!=='string'||fingerprint.length<16||
  !['LINK','LEARN','BOTH','REJECT'].includes(String(action)))
  return bad('Decisão inválida. Atualize o finding.');
 const target=Number(form.get(extraction?'extractionTargetSpecId':'targetSpecId'));
 if(action!=='REJECT'&&(!Number.isSafeInteger(target)||target<1))
  return bad('Selecione um spec canônico existente.');
 const kind=form.get('valueKind');
 const method=String(form.get('measurementMethod')??'OEM_CATALOG');
 let numberValue:number|null=null;
 let isPresent:boolean|null=null;
 if(action==='LINK'||action==='BOTH'){
  if(kind==='numeric'){
   const raw=String(form.get('numericValue')??'').trim();
   if(!/^-?\d+(?:[.,]\d+)?$/u.test(raw))
    return bad('Digite o valor numérico sem separadores de milhar.');
   numberValue=Number(raw.replace(',','.'));
   if(!Number.isFinite(numberValue)||Math.abs(numberValue)>1e7)
    return bad('Valor numérico fora do intervalo permitido.');
  }else if(kind==='binary'){
   const v=String(form.get('isPresent')??'');
   if(!['true','false'].includes(v))
    return bad('Selecione a disponibilidade observada do equipamento.');
   isPresent=v==='true';
  }else if(kind==='scale'&&(action==='LINK'||extraction)){
   isPresent=true;
  }else return bad('Tipo de spec ainda não suportado para vinculação.');
 }
 const client=createPrivilegedAdminClient();
 if(extraction){
  const {data:findingData,error:readError}=await client.from('agent_findings')
   .select('payload').eq('id',finding).eq('fingerprint',fingerprint).maybeSingle();
  const payload=findingData?.payload;
  const excerpt=payload?.sourceExcerpt;
  if(readError||typeof excerpt!=='string')return bad('Evidência indisponível. Atualize o finding.');
  const sourceMethod=payload.availability==='STD'?'HTML_CAPTURE':'PDF_VERIFIED_TEXT';
  if(sourceMethod==='PDF_VERIFIED_TEXT'&&payload.extractionVerified!==true)
   return bad('Confira o trecho no PDF antes de ensinar sua extração.');
  const option=extractionReviewOptions27(sourceMethod,excerpt).find(o=>o.target.code===form.get('extractionCode'));
  if(!option)return bad('Selecione um destino comprovado pelo trecho.');
  const {literal:verifiedLiteral,...rule}=option;
  if(form.get('extractionLiteral')!==verifiedLiteral)return bad('O trecho mudou. Atualize a revisão.');
  const structure=sourceMethod==='HTML_CAPTURE'?'configurator-full-capture-v1':'operator-verified-pdf';
  const evidence={sha256:'0'.repeat(64),url:'https://preview.invalid',locator:'revisão'};
  const [replay]=replaySpecExtraction27([{...rule,method:sourceMethod,structure,decisionId:'preview',evidence}],{
   evidence,method:sourceMethod,structure,label:rule.anchor,literal:verifiedLiteral,
   availability:sourceMethod==='HTML_CAPTURE'?'STANDARD':'TECHNICAL_DATA',identityVerified:true,
  });
  if(!replay||(action==='BOTH'&&replay.kind==='numeric'&&numberValue!==Number(replay.rawValue)))
   return bad('O valor a vincular deve corresponder ao replay da evidência.');
  const {error}=await client.rpc('s27_teach_spec_extraction',{
   p_finding:finding,p_fingerprint:fingerprint,p_actor:profile.id,p_target:target,
   p_rule:{...rule,method:sourceMethod,excerpt,structure},
   p_link:action==='BOTH',p_numeric:numberValue,p_present:isPresent,p_measurement:method,
  });
  if(error)return bad('Regra não registrada. Confira a evidência, o destino e a decisão anterior.');
  revalidatePath('/admin/agents');
  return {status:'success',message:action==='BOTH'?'Valor vinculado e regra aprovada.':'Regra de extração aprovada.'};
 }
 const {data,error}=await client.rpc('s27_operator_spec_decision',{
  p_finding:finding,p_fingerprint:fingerprint,
  p_target_spec:action==='REJECT'?null:target,p_action:action,
  p_numeric_value:numberValue,p_is_present:isPresent,
  p_measurement_method:method,p_actor:profile.id,
 });
 if(error){
  const reason=error.message.match(/(?:OPERATOR|SPEC)_[A-Z0-9_]{3,100}/u)?.[0]??'';
  const explanations:Record<string,string>={
   OPERATOR_GLOBAL_ALIAS_AMBIGUOUS:'Esta expressão tem significados diferentes conforme o veículo ou a medição. Use Vincular; não é seguro ensinar globalmente.',
   OPERATOR_GLOBAL_ALIAS_CONFLICT:'Essa expressão já aponta para outro spec. Revise o dicionário antes de ensinar.',
   OPERATOR_GLOBAL_ALIAS_TYPE_MISMATCH:'O tipo da informação não corresponde ao spec. Aprendizado global bloqueado.',
   OPERATOR_GLOBAL_ALIAS_UNIT_MISMATCH:'A unidade da fonte e a unidade canônica são diferentes. Aprendizado global bloqueado.',
   OPERATOR_GLOBAL_ALIAS_UNVERIFIED_SOURCE:'A fonte ainda contém informação marcada como não verificada.',
   OPERATOR_UNIT_MISMATCH:'A unidade não corresponde à especificação selecionada.',
   OPERATOR_TYPE_MISMATCH:'O tipo do atributo é incompatível com o spec.',
   OPERATOR_PRODUCT_VALUE_CONFLICT:'O veículo já possui valor diferente para este spec. Revise o dado antes de confirmar.',
   OPERATOR_TOTAL_RANGE_METHOD_REQUIRED:'Autonomia total exige método WLTP ou equivalente verificado.',
   OPERATOR_E_RANGE_INMETRO_REQUIRED:'Autonomia elétrica Inmetro exige medição Inmetro.',
   OPERATOR_SOURCE_MARKED_UNVERIFIED:'A fonte indica VALIDAR/TBD; busque outra evidência.',
   OPERATOR_SPEC_ALREADY_REJECTED:'Esta descoberta foi rejeitada anteriormente.',
  };
  return bad(explanations[reason]??'Decisão não aplicada. '+(reason||'Confira a fonte e o escopo.'));
 }
 revalidatePath('/admin/agents');
 const messages:Record<string,string>={
  LINK:'Valor vinculado somente ao veículo e MY. Nenhum alias foi aprendido.',
  LEARN:'Equivalência global aprendida. Nenhum valor foi registrado no veículo.',
  BOTH:'Valor vinculado e equivalência global aprendida na mesma transação.',
  REJECT:'Finding rejeitado sem alterar especificações ou aliases.',
 };
 return {status:'success',message:messages[String(action)]??String(data?.status??'Concluído')};
}
