'use client';
import {useActionState,useEffect} from 'react';
import {useRouter} from 'next/navigation';
import {decideSourceValidityAction,type SourceValidityDecisionState} from './actions';
export function SourceValidityActions({id,fingerprint,revision}:{
 id:string;fingerprint:string;revision:number;
}){
 const router=useRouter();
 const [state,action,pending]=useActionState<SourceValidityDecisionState,FormData>(
  decideSourceValidityAction,{status:'idle',message:''}
 );
 useEffect(()=>{if(state.status==='success')router.refresh()},[state.status,router]);
 return <form action={action} className="mt-4 space-y-3">
  <input type="hidden" name="sourceValidityId" value={id}/>
  <input type="hidden" name="fingerprint" value={fingerprint}/>
  <input type="hidden" name="revision" value={revision}/>
  <p className="text-xs text-[#526670]">
   A decisão aprova a aplicabilidade da matriz de equipamentos de cinco colunas à XLS MY2027.
   Não aprova as dimensões de seis colunas, não cria specs canônicos e não herda valores de outra versão.
  </p>
  <div className="flex flex-wrap gap-2">
   <button type="submit" name="decision" value="APPROVE" disabled={pending}
    className="ui-button ui-button--primary ui-button--action">
    Homologar fonte e liberar carry-over
   </button>
   <button type="submit" name="decision" value="POSTPONE" disabled={pending}
    className="ui-button ui-button--secondary ui-button--action">Adiar</button>
   <button type="submit" name="decision" value="REJECT" disabled={pending}
    className="ui-button ui-button--destructive ui-button--action">Rejeitar fonte</button>
  </div>
  {pending?<p role="status" className="text-xs text-[#A9541B]">Registrando homologação…</p>:null}
  {state.message?<p role={state.status==='error'?'alert':'status'} className="text-xs">{state.message}</p>:null}
 </form>;
}
