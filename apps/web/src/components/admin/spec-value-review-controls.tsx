'use client';

import {useActionState,useEffect,useRef,useState} from 'react';
import {useRouter} from 'next/navigation';
import {reviewSpecValueAction} from '@/app/admin/agents/spec-value-decisions';
import type {ReviewStatus} from '@compra-car/core/agent-platform';

type Choice={id:number;code:string;label:string;type:string;unit:string|null};
type Evidence={scope?:string;sourceUrl?:string;evidenceExcerpt?:string;
 value?:string|null;unit?:string|null;availability?:string};
const foldSpecSearch=(v:string)=>v.normalize('NFD').replace(/[\u0300-\u036f]/gu,'')
 .toLocaleLowerCase('pt-BR').trim();
/** Presentation only: retain source value/unit unchanged for the atomic save. */
const displaySpecValue=(value:string|null,unit:string|null,availability:string,kind:string)=>{
 if(kind==='binary')return availability==='STANDARD'?'Presente':
  availability==='NOT_AVAILABLE'?'Não disponível':'A confirmar';
 if(value===null)return 'Valor não confirmado';
 const unitLabels:Record<string,string>={
  inch:Number(value.replace(',','.'))===1?'polegada':'polegadas',
  in:Number(value.replace(',','.'))===1?'polegada':'polegadas',
  mm:'mm',cm:'cm',km:'km',kg:'kg',l:'litros',
  cv:'cv',nm:'Nm',unit:'unidades'
 };
 const displayUnit=unit?unitLabels[unit.trim().toLowerCase()]??unit:null;
 const number=Number(value.replace(',','.'));
 const localized=Number.isFinite(number)?number.toLocaleString('pt-BR',{maximumFractionDigits:4}):value;
 return localized+(displayUnit?' '+displayUnit:'');
};
function CanonicalSpecSearch({options,loaded,pending,suggestedCodes}:{
 options:readonly Choice[];loaded:boolean;pending:boolean;suggestedCodes:readonly string[];
}){
 const root=useRef<HTMLDivElement>(null);
 const input=useRef<HTMLInputElement>(null);
 const [selectedId,setSelectedId]=useState('');
 const [query,setQuery]=useState('');
 const [open,setOpen]=useState(false);
 const [showAll,setShowAll]=useState(false);
 const [active,setActive]=useState(0);
 const selected=options.find(o=>String(o.id)===selectedId);
 const tokens=foldSpecSearch(query).split(/\s+/u).filter(Boolean);
 const ranked=[...options].sort((a,b)=>{
  const ai=suggestedCodes.indexOf(a.code),bi=suggestedCodes.indexOf(b.code);
  if(ai!==-1&&bi===-1)return -1;
  if(ai===-1&&bi!==-1)return 1;
  if(ai!==-1&&bi!==-1)return ai-bi;
  return a.code.localeCompare(b.code);
 });
 const available=tokens.length?ranked.filter(o=>{
  const haystack=foldSpecSearch([o.code,o.label,o.unit??''].join(' '));
  return tokens.every(token=>haystack.includes(token));
 }):showAll?ranked:ranked.filter(o=>suggestedCodes.includes(o.code));
 const matches=available.slice(0,40);
 useEffect(()=>{
  const close=(event:PointerEvent)=>{
   if(root.current&&!root.current.contains(event.target as Node))setOpen(false);
  };
  document.addEventListener('pointerdown',close);
  return ()=>document.removeEventListener('pointerdown',close);
 },[]);
 const choose=(option:Choice)=>{
  setSelectedId(String(option.id));
  setQuery('');
  setOpen(false);
  setShowAll(false);
  setActive(0);
 };
 const menuId='s27d-spec-options';
 return <div ref={root} className="relative">
  <input type="hidden" name="targetSpecId" value={selectedId}/>
  <div className="relative">
   <input ref={input} type="search" role="combobox"
    aria-label="Pesquisar spec canônico por código ou descrição"
    aria-autocomplete="list" aria-expanded={open} aria-controls={menuId}
    aria-activedescendant={open&&matches.length?menuId+'-'+active:undefined}
    autoComplete="off" disabled={pending}
    value={open?query:selected?selected.code+' · '+selected.label:query}
    placeholder={loaded?'Buscar por nome ou código (ex.: Bluetooth, CO_0007)':'Carregando catálogo...'}
    className="w-full rounded-md border border-[#BCCAD0] bg-white py-2 pl-3 pr-9 text-xs outline-none focus:border-[#EF7732] focus:ring-1 focus:ring-[#EF7732]"
    onFocus={()=>{setQuery('');setOpen(true);setActive(0)}}
    onChange={e=>{setQuery(e.target.value);setSelectedId('');setOpen(true);setActive(0)}}
    onKeyDown={e=>{
     if(e.key==='Escape'){setOpen(false);e.stopPropagation()}
     if(e.key==='ArrowDown'){e.preventDefault();setOpen(true);setActive(i=>Math.min(matches.length-1,Math.max(0,i+1)))}
     if(e.key==='ArrowUp'){e.preventDefault();setActive(i=>Math.max(0,i-1))}
     if(e.key==='Enter'&&open){e.preventDefault();if(matches[active])choose(matches[active])}
    }}
   />
   <button type="button" aria-label={selected?'Limpar spec selecionado':'Mostrar lista de specs'}
    disabled={pending} onClick={()=>{
     if(selected){setSelectedId('');setQuery('');setOpen(true);input.current?.focus()}
     else{input.current?.focus();setOpen(true);setShowAll(true)}
    }} className="absolute right-2 top-1/2 -translate-y-1/2 px-1 text-[#526670]">
    {selected?'×':'⌄'}
   </button>
  </div>
  {open&&!pending?<div id={menuId} role="listbox"
   aria-label="Resultados de specs canônicos"
   className="absolute inset-x-0 z-40 mt-1 max-h-60 overflow-y-auto rounded-md border border-[#BCCAD0] bg-white p-1 shadow-lg">
   {matches.length?matches.map((option,i)=><button type="button" role="option"
    id={menuId+'-'+i} key={option.id} aria-selected={String(option.id)===selectedId}
    onMouseDown={e=>e.preventDefault()} onMouseEnter={()=>setActive(i)}
    onClick={()=>choose(option)}
    className={'block w-full rounded px-3 py-2 text-left text-xs '+
     (i===active?'bg-[#EDF4F6] text-[#293D47]':'hover:bg-[#EDF4F6]')}>
    <strong>{option.code}</strong> · {option.label}
    {option.unit?<span className="ml-1 text-[#526670]">({option.unit})</span>:null}
    {suggestedCodes.includes(option.code)?<span className="ml-1 text-[#A9541B]">· Sugestão</span>:null}
   </button>):<p className="px-3 py-2 text-xs text-[#526670]">
    {tokens.length?'Nenhum spec encontrado.':'Digite para buscar ou abra o catálogo completo.'}
   </p>}
   {!tokens.length&&!showAll?<button type="button" onMouseDown={e=>e.preventDefault()}
    onClick={()=>{setShowAll(true);setActive(0)}}
    className="w-full border-t border-[#EAF1F4] px-3 py-2 text-left text-xs font-medium text-[#A9541B]">
    Pesquisar também nos demais specs
   </button>:null}
   {available.length>matches.length?<p className="px-3 py-2 text-[11px] text-[#526670]">
    Refine a busca para ver os outros resultados.
   </p>:null}
  </div>:null}
  {selected?<p className="mt-1 text-[11px] text-[#526670]">
   Destino selecionado: <strong>{selected.code}</strong> · {selected.label}
  </p>:null}
  
 </div>;
}
export function SpecValueReviewControls({findingId,fingerprint,revision,proposal,
 payload,status}:{
 findingId:string;fingerprint:string;revision:number;
 proposal:Record<string,unknown>|null;payload:Record<string,unknown>;
 status:ReviewStatus;
}){
 const router=useRouter();
 const [state,action,pending]=useActionState(reviewSpecValueAction,{
  status:'idle' as const,message:''
 });
 const [mode,setMode]=useState<'MERGE'|'CREATE'>('MERGE');
 const [choices,setChoices]=useState<Choice[]>([]);
 const [loaded,setLoaded]=useState(false);
 const suggestions=Array.isArray(proposal?.candidateCodes)?proposal.candidateCodes.filter((x):x is string=>typeof x==='string'):[];
 const kind=typeof proposal?.kind==='string'?proposal.kind:'';
 const available=typeof proposal?.availability==='string'?proposal.availability:'';
 const inputUnit=typeof proposal?.inputUnit==='string'?proposal.inputUnit:null;
 const rawValue=typeof proposal?.rawValue==='string'?proposal.rawValue:null;
 const evidence=Array.isArray(payload.sourceEvidence)?
  payload.sourceEvidence.filter((x):x is Evidence=>x!==null&&typeof x==='object'):[];
 useEffect(()=>{
  if(state.status==='success')router.refresh();
 },[state.status,router]);
 useEffect(()=>{
  let disposed=false;
  fetch('/admin/agents/spec-catalog-options',{cache:'no-store'})
   .then(r=>r.ok?r.json():Promise.reject(new Error('CATALOG_UNAVAILABLE')))
   .then((data:{items?:Choice[]})=>{
    if(!disposed)setChoices(Array.isArray(data.items)?data.items:[]);
   }).catch(()=>{if(!disposed)setChoices([])})
   .finally(()=>{if(!disposed)setLoaded(true)});
  return ()=>{disposed=true};
 },[]);
 const options=choices.filter(c=>c.type===kind&&
  (kind!=='numeric'||!inputUnit||!c.unit||
   c.unit.toLowerCase()===inputUnit.toLowerCase()));
 return <div className="mt-3 space-y-3" onClick={e=>e.stopPropagation()}>
  <section className="rounded-md border border-[#C4D8CF] bg-white p-3" aria-label="Valor identificado para aprovação">
   <p className="text-xs font-semibold uppercase tracking-wide text-[#526670]">Valor identificado para a Ranger XLS MY2027</p>
   <p className="mt-1 text-2xl font-bold leading-tight text-[#293D47]">
    {displaySpecValue(rawValue,inputUnit,available,kind)}
   </p>
   <p className="mt-2 text-xs text-[#526670]">
    {kind==='numeric'?'Especificação numérica':kind==='binary'?'Equipamento binário':'Especificação de escala'}
    {' · '}Evidência corroborada por PDF e HTML
   </p>
   <p className="mt-2 text-xs text-[#526670]">
    Este é o valor que será gravado no veículo ao confirmar Merge ou CREATE.
    A operação também registra a correspondência canônica e o histórico da decisão.
   </p>
  </section>
  {evidence.length?<details className="rounded border p-2 text-xs">
   <summary className="cursor-pointer font-semibold">Conferir PDF e HTML ({evidence.length} fontes)</summary>
   {evidence.map((e,i)=><div key={i} className="mt-2 border-t pt-2">
    <p className="font-semibold">{e.scope==='XLS_MATRIX_CELL'?'Ficha PDF':'Página HTML MY2027'}</p>
    <p className="whitespace-pre-wrap break-words text-[#526670]">{e.evidenceExcerpt??'Sem transcrição.'}</p>
    {e.sourceUrl?.startsWith('https://www.ford.com.br/')?
      <a className="underline" href={e.sourceUrl} target="_blank" rel="noopener noreferrer">Abrir fonte oficial</a>:null}
   </div>)}
  </details>:null}
  {status==='WAITING'||status==='POSTPONED'?<form action={action} className="space-y-3">
   <input type="hidden" name="findingId" value={findingId}/>
   <input type="hidden" name="fingerprint" value={fingerprint}/>
   <input type="hidden" name="caseRevision" value={revision}/>
   <div className="flex gap-2">
    <button type="button" onClick={()=>setMode('MERGE')} aria-pressed={mode==='MERGE'}
     className="ui-button ui-button--secondary ui-button--action">Merge existente</button>
    <button type="button" onClick={()=>setMode('CREATE')} aria-pressed={mode==='CREATE'}
     className="ui-button ui-button--secondary ui-button--action">CREATE novo spec</button>
   </div>
   {mode==='MERGE'?<div className="space-y-1">
    <label className="block text-xs font-semibold">Spec canônico de destino</label>
    <CanonicalSpecSearch options={options} loaded={loaded} pending={pending} suggestedCodes={suggestions}/>
   </div>:<div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
    {[
     ['code','Código único'],['detail','Nome técnico'],['display_pt','Nome PT'],
     ['detail_pt','Detalhe PT'],['group_name','Grupo'],['equipment_group','Subgrupo'],
     ['spec_set','Categoria / spec set'],['group_name_pt','Grupo PT'],
     ['equipment_group_pt','Subgrupo PT'],['spec_set_pt','Categoria PT'],
     ['unit','Unidade'],['display_order','Ordem'],
     ['relative_value','Preço relativo'],['unit_perceived_value','Valor unitário percebido']
    ].map(([name,label])=><label key={name} className="text-xs font-semibold">
     {label}
     <input name={name} type="text" required={['code','detail','group_name','equipment_group','spec_set'].includes(name)}
      defaultValue={name==='unit'?inputUnit??'':name==='relative_value'||name==='unit_perceived_value'?'0':''}
      className="mt-1 w-full rounded border border-[#CDD9DF] bg-white p-2"/>
    </label>)}
    <input type="hidden" name="type" value={kind}/>
   </div>}
   <div className="flex flex-wrap gap-2">
    <button type="submit" name="decision" value={mode} disabled={pending||mode==='MERGE'&&!options.length}
     className="ui-button ui-button--primary ui-button--action">
     {mode==='MERGE'?'Confirmar Merge + salvar valor':'CREATE + salvar valor'}
    </button>
    <button type="submit" name="decision" value="REJECT" formNoValidate disabled={pending}
     className="ui-button ui-button--destructive ui-button--action">Rejeitar</button>
    <button type="submit" name="decision" value="POSTPONE" formNoValidate disabled={pending}
     className="ui-button ui-button--secondary ui-button--action">Adiar</button>
   </div>
   {state.message?<p role={state.status==='error'?'alert':'status'} className="text-xs">{state.message}</p>:null}
  </form>:<p className="text-xs font-medium text-[#526670]">Decisão finalizada; alterações exigem novo ciclo de revisão.</p>}
 </div>;
}
