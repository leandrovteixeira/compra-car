'use server';
import {revalidatePath} from 'next/cache';
import {requireFeatureIdentity23C} from '@/auth/account-tier-server';
import {createPrivilegedAdminClient} from '@/auth/admin-client';

export type SpecDecisionState={status:'idle'|'success'|'error';message:string};
export async function reviewSpecFindingAction(
  _previous:SpecDecisionState,data:FormData,
):Promise<SpecDecisionState>{
  const {profile}=await requireFeatureIdentity23C('agents','write');
  const findingId=data.get('findingId');
  const fingerprint=data.get('fingerprint');
  const decision=data.get('decision');
  const rawTarget=data.get('targetSpecId');
  if(typeof findingId!=='string'||!/^[a-f\d-]{36}$/iu.test(findingId)||
    typeof fingerprint!=='string'||fingerprint.length<10||fingerprint.length>512||
    !['CANONICALIZE','REJECT','DEFER'].includes(String(decision)))
    return {status:'error',message:'Decisão inválida ou desatualizada.'};
  const client=createPrivilegedAdminClient();
  if(decision==='CANONICALIZE'){
    const target=typeof rawTarget==='string'?Number(rawTarget):NaN;
    if(!Number.isSafeInteger(target)||target<=0)
      return {status:'error',message:'Selecione uma especificação canônica válida.'};
    // A generic brand-scoped alias cannot encode REEV-specific range semantics.
    // Prevent a user from teaching future vehicles that "electric combined"
    // is always the total gasoline+electric range; this is a value-level
    // correction requiring a model-specific, cycle-aware evidence decision.
    const {data:finding,error:findingError}=await client.from('agent_findings')
      .select('proposal,subject').eq('id',findingId).maybeSingle();
    const {data:targetSpec,error:targetError}=await client.from('specs')
      .select('code').eq('id',target).maybeSingle();
    if(findingError||targetError||!finding||!targetSpec)
      return {status:'error',message:'Não foi possível validar a fonte e a especificação.'};
    const observed=String(finding.proposal?.sourceLabel??'').normalize('NFD')
      .replace(/[\\u0300-\\u036f]/gu,'').toLowerCase();
    if(/autonomia.*eletrica.*combinada/u.test(observed)&&targetSpec.code==='OW_0008')
      return {status:'error',message:'Este valor pode ser autonomia total WLTP do REEV, mas o nome da fonte é ambíguo. Não será criado um alias reutilizável que confunda autonomia elétrica com total. Registre a correção específica do veículo na revisão de valor.'};
    if(/largura.*sem espelhos/u.test(observed)&&targetSpec.code==='EX_0003')
      return {status:'error',message:'EX_0003 é largura dos pneus. Para largura da carroceria do veículo use DM_0002.'};
    const {data:receipt,error}=await client.rpc('s27_canonicalize_spec_finding',{
      p_finding:findingId,p_fingerprint:fingerprint,p_target_spec:target,p_actor:profile.id,
    });
    if(error)return {status:'error',message:'Não foi possível canonicalizar: '+error.message};
    revalidatePath('/admin/agents');
    const code=typeof receipt?.specCode==='string'?receipt.specCode:'';
    return {status:'success',message:'Alias confirmado'+(code?' → '+code:'')+'. Nenhuma ficha de produto foi alterada.'};
  }
  const {error}=await client.rpc('s27_decide_spec_finding',{
    p_finding:findingId,p_fingerprint:fingerprint,
    p_decision:decision,p_actor:profile.id,
  });
  if(error)return {status:'error',message:'Não foi possível registrar a decisão: '+error.message};
  revalidatePath('/admin/agents');
  return {status:'success',message:decision==='REJECT'
    ?'Candidato rejeitado, sem alterar o catálogo.'
    :'Candidato adiado para análise posterior.'};
}
