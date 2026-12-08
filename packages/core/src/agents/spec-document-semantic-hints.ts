/** Deterministic review suggestions for documentary automotive vocabulary.
 * These are NOT approved aliases. No canonical writes or auto-application.
 * Explicit concepts and units outrank approximate token similarity.
 */
import {normalizeAliasLabel} from '../agent-platform/canonical-alias-contract';
import {suggestVocabularyMatches27} from './spec-vocabulary-hints';
import type {SupervisedSpecCatalog27,SupervisedSpecClaim27} from './spec-agent-supervised-candidates';

type Rule={pattern:RegExp;codes:readonly string[];note?:string};
export type DocumentSemanticCandidate27=Readonly<{
 code:string;reason:'CONCEPT_REVIEW'|'LEXICAL_REVIEW'|'TYPE_MISMATCH_REVIEW'|'UNIT_MISMATCH_REVIEW';
 score:number;
}>;

const equipmentEquivalences = [
 ['SF_0022', /^(?:controle eletronico de estabilidade(?: esc)?|electronic stability control(?: esc)?)$/u],
 ['SF_0023', /^(?:(?:assistente|assistencia) de partida em rampas?(?: hill start assist(?: control)?| hsa| hac)?|hill start assist(?: control)?(?: hsa| hac)?)$/u],
 ['SF_0017', /^(?:controle (?:eletronico de )?tracao(?: tcs)?|traction control system(?: tcs)?)$/u],
 ['SF_0042', /^(?:(?:sistema de )?monitoramento (?:da|de) pressao dos pneus(?: tpms)?|tire pressure monitoring system(?: tpms)?)$/u],
 ['EX_0011', /^(?:acendimento|acionamento) automatico dos farois$/u],
] as const;

export function documentedEquipmentEquivalence27(label:string):string|undefined {
 if(!/[a-z0-9]/iu.test(label.normalize('NFKD'))||label.length>250)return;
 const key=normalizeAliasLabel(label);
 return equipmentEquivalences.find(([,pattern])=>pattern.test(key))?.[0];
}
const rules:readonly Rule[]=[
 {pattern:/^(?:0\s+100\s+km\s+h|acelerac[aã]o\s*0\s*[-–]\s*100)/u,codes:['PW_0037']},
 {pattern:/^(?:altura minima do solo|altura livre do solo)/u,codes:['DM_0005']},
 {pattern:/^altura(?: total)?(?: do veiculo)?$/u,codes:['DM_0003']},
 {pattern:/^comprimento(?: do veiculo)?$/u,codes:['DM_0001']},
 {pattern:/^largura(?: do veiculo)?(?: sem espelhos)?$/u,codes:['DM_0002']},
 {pattern:/^(?:entre[- ]?eixos|distancia entre eixos)/u,codes:['DM_0004']},
 {pattern:/^peso em ordem de marcha/u,codes:['DM_0008']},
 {pattern:/^(?:dados do porta malas com bancos|porta malas expandido|(?:capacidade|volume) do porta malas com bancos?(?: traseiros?)? rebatidos?)/u,codes:['DM_0007']},
 {pattern:/^(?:(?:dados|capacidade|volume) do )?porta malas$/u,codes:['DM_0006']},
 {pattern:/^(?:bateria|capacidade da bateria)$/u,codes:['PW_0028']},
 {pattern:/^(?:tanque|capacidade do tanque de combustivel)/u,codes:['OW_0006']},
 {pattern:/^(?:velocidade maxima)/u,codes:['PW_0038']},
 {pattern:/^potencia de carregamento ac/u,codes:['PW_0029']},
 {pattern:/^potencia de carregamento dc/u,codes:['PW_0030']},
 {pattern:/^potencia (?:de |do )?motor eletrico/u,codes:['PW_0025'],note:'POSITION_NOT_PROVEN'},
 {pattern:/^torque (?:do )?motor eletrico/u,codes:['PW_0026'],note:'POSITION_NOT_PROVEN'},
 {pattern:/^potencia(?: maxima| motor a combustao)?$/u,codes:['PW_0011']},
 {pattern:/^torque(?: maximo| motor a combustao)?$/u,codes:['PW_0012']},
 {pattern:/^(?:numero|quantidade) de (?:marchas|velocidades)$/u,codes:['PW_0020']},
 {pattern:/^autonomia eletrica$/u,codes:['OW_0007'],note:'MEASUREMENT_CYCLE_NOT_PROVEN'},
 {pattern:/^autonomia combinada$/u,codes:['OW_0008'],note:'MEASUREMENT_CYCLE_NOT_PROVEN'},
 {pattern:/^central multimidia$/u,codes:['CO_0019']},
 {pattern:/^central multimidia(?: com tela)? com comando de voz avancado e gps$/u,codes:['CO_0024']},
 {pattern:/^painel de instrumentos (?:digital|lcd)/u,codes:['CO_0017']},
 {pattern:/^theater sound system/u,codes:['CO_0027'],note:'SPEAKER_COUNT_REQUIRES_CHECK'},
 {pattern:/^android auto e apple carplay/u,codes:['CO_0022','CO_0023','CO_1003']},
 {pattern:/^gps integrado/u,codes:['CO_0024']},
 {pattern:/^conexao 4g com atualizacoes remotas/u,codes:['CO_0025']},
 {pattern:/^leap connect/u,codes:['CO_0008']},
 {pattern:/^retrovisor interno eletrocromico$/u,codes:['IN_0049']},
 {pattern:/^a c digital com saida/u,codes:['CO_0041']},
 {pattern:/^auto hold/u,codes:['SF_0030']},
 {pattern:/^freio de estacionamento eletronico/u,codes:['SF_0029']},
 {pattern:/^freios dianteiros/u,codes:['SF_0025','SF_0026']},
 {pattern:/^freios traseiros/u,codes:['SF_0025','SF_0027']},
 {pattern:/^sistema antitravamento dos freios/u,codes:['SF_0018']},
 {pattern:/^controle eletronico de estabilidade/u,codes:['SF_0022']},
 {pattern:/^controle eletronico de tracao/u,codes:['SF_0017']},
 {pattern:/^controle de descida em rampas/u,codes:['SF_0024']},
 {pattern:/^assistente de partida em rampas/u,codes:['SF_0023']},
 {pattern:/^destravamento automatico em colisao/u,codes:['SF_0037']},
 {pattern:/^monitoramento direto da pressao dos pneus/u,codes:['SF_0042']},
 {pattern:/^sensores de estacionamento traseiros/u,codes:['SF_0032']},
 {pattern:/^c[aâ]mera 360/u,codes:['SF_0034','SF_0035','SF_0036','SF_1017']},
 {pattern:/^camera (?:de re|(?:de estacionamento )?traseira)$/u,codes:['SF_0034']},
 {pattern:/^alerta de abertura de porta/u,codes:['AD_0021']},
 {pattern:/^alerta de trafego cruzado traseiro/u,codes:['AD_0007','AD_0008']},
 {pattern:/^alerta de colisao frontal e traseira/u,codes:['AD_0002','AD_0006'],note:'COMPOSITE_CLAIM'},
 {pattern:/^frenagem automatica de emergencia/u,codes:['AD_0004']},
 {pattern:/^controle de cruzeiro adaptativo/u,codes:['AD_0009']},
 {pattern:/^controle de centralizacao de faixa/u,codes:['AD_0015'],note:'LCC_LFA_EQUIVALENCE_REVIEW'},
 {pattern:/^aviso de saida de faixa/u,codes:['AD_0013']},
 {pattern:/^assistencia de permanencia de emergencia na faixa/u,codes:['AD_0016']},
 {pattern:/^deteccao de ponto cego/u,codes:['AD_0018']},
 {pattern:/^alertas de distracao e fadiga/u,codes:['AD_0023'],note:'DMS_EQUIVALENCE_REVIEW'},
 {pattern:/^banco do motorista com ajustes eletricos/u,codes:['IN_0008']},
 {pattern:/^banco do passageiro com ajustes eletricos/u,codes:['IN_0009']},
 {pattern:/^bancos dianteiros ventilados/u,codes:['IN_0028','IN_0029']},
 {pattern:/^bancos traseiros rebativeis/u,codes:['IN_0022'],note:'VALUE_60_40'},
 {pattern:/^banco traseiro com apoio de braco/u,codes:['IN_0055']},
 {pattern:/^iluminacao ambiente/u,codes:['IN_0040']},
 {pattern:/^sistema de direcao/u,codes:['IN_0033']},
 {pattern:/^retrovisores eletricamente ajustaveis/u,codes:['EX_0027','EX_0028','EX_0032'],note:'COMPOSITE_CLAIM'},
 {pattern:/^farois full led automaticos/u,codes:['EX_0008','EX_0009','EX_0011'],note:'COMPOSITE_CLAIM'},
 {pattern:/^farois (?:dianteiros )?full led$/u,codes:['EX_0009']},
 {pattern:/^lanternas full led/u,codes:['EX_0022']},
 {pattern:/^porta malas (?:com abertura eletrica|eletrico)$/u,codes:['EX_0041'],note:'PROGRAMMABLE_OPENING_NOT_PROVEN'},
 {pattern:/^rodas (?:de liga leve)?/u,codes:['EX_0001','EX_0002'],note:'MATERIAL_DIAMETER_SPLIT'},
 {pattern:/^funcao vehicle to load/u,codes:['PW_0031']},
 {pattern:/^tipo de motor eletrico/u,codes:['PW_0021']},
 {pattern:/^suspensao dianteira/u,codes:['PW_0042']},
 {pattern:/^suspensao traseira/u,codes:['PW_0043','PW_0044']},
] as const;
const unit=(u:string|null|undefined)=>(u??'').toLowerCase().trim()
 .replace('kw/h','kwh').replace('km/h','km/h').replace('kg','kg')
 .replace(/^(?:litros?|liters?|litres?|l)$/u,'l')
 .replace(/^(?:marchas|velocidades|unidades?)$/u,'unit')
 .replace('polegadas','inch').replace('polegada','inch').replace('km/l','km/l');

export function isDocumentTractionLabel27(label:string):boolean {
 return /^tracao(?: (?:dianteira|traseira|integral))?$/u.test(normalizeAliasLabel(label));
}

export function isDocumentUnspecifiedCharger27(label:string):boolean {
 return /^(?:carregador de celular por inducao|carregamento de celular por inducao)$/u.test(normalizeAliasLabel(label));
}

const transmissionLabel = /^(?:transmissao|transmission|cambio|gearbox)$/u;
const engineLabel = /^(?:motorizacao|motorization|motorisation)$/u;
const fuelLabel = /^(?:tipo de combustivel|fuel type)$/u;

export function hasDocumentValueSpecificOptions27(label:string):boolean {
 const text=normalizeAliasLabel(label);
 return isDocumentTractionLabel27(text)||transmissionLabel.test(text)||
   engineLabel.test(text)||fuelLabel.test(text)||text==='turbo';
}

function documentedPowertrainOptions(claim:SupervisedSpecClaim27,text:string):readonly string[] {
 const value=normalizeAliasLabel(claim.rawValue+' '+(claim.unit??''));
 if(transmissionLabel.test(text)){
  const options=[
   [/\b(?:cvt|continuamente variavel)\b/u,'PW_0018'],
   [/\b(?:dct|dupla embreagem|dual clutch)\b/u,'PW_0017'],
   [/\b(?:dht|hibrida dedicada)\b/u,'PW_0019'],
   [/\b(?:manual|mt)\b/u,'PW_0016'],
  ] as const;
  const types=options.filter(([pattern])=>pattern.test(value)).map(([,code]):string=>code);
  if(!types.length&&/\b(?:automatic[ao]?|at)\b/u.test(value))types.push('PW_1045');
  const gears=claim.kind==='numeric'&&/^\d+$/u.test(claim.rawValue.trim())&&
    /\b(?:marchas|velocidades|gears|speeds)\b/u.test(value);
  return [...(types.length===1?types:[]),...(gears?['PW_0020']:[])];
 }
 const flex=/\bflex\b/u.test(value)?['PW_FUEL_003']:[];
 const hasTurbo=/\bturbo\b/u.test(value)&&!/\b(?:sem|without) turbo\b/u.test(value);
 const directInjection=/\b(?:injecao direta|direct injection)\b/u.test(value)&&
  !/\b(?:sem|without) (?:injecao direta|direct injection)\b/u.test(value);
 const turbo=hasTurbo?[directInjection?'PW_0007':'PW_0006']:[];
 if(engineLabel.test(text))return [...flex,...turbo];
 if(fuelLabel.test(text)){
  const fuels=[
   [/\b(?:gasolina|gasoline)\b/u,'PW_FUEL_001'],
   [/\b(?:etanol|ethanol)\b/u,'PW_FUEL_002'],
   [/\bflex\b/u,'PW_FUEL_003'],
   [/\bdiesel\b/u,'PW_FUEL_004'],
   [/\b(?:hidrogenio|hydrogen)\b/u,'PW_FUEL_005'],
   [/\b(?:eletric[ao]|electric)\b/u,'PW_FUEL_006'],
  ] as const;
  const matches=fuels.filter(([pattern])=>pattern.test(value)).map(([,code])=>code);
  return matches.length===1?matches:[];
 }
 return turbo.length?turbo:/^(?:aspirado|naturally aspirated)$/u.test(value)?['PW_1008']:[];
}
export function suggestDocumentSemanticCandidates27(input:{
 claim:SupervisedSpecClaim27;
 catalog:readonly SupervisedSpecCatalog27[];
 limit?:number;
}):readonly DocumentSemanticCandidate27[]{
 const limit=input.limit??7;
 if(!Number.isInteger(limit)||limit<1||limit>20)throw Error('SPEC_SEMANTIC_HINT_LIMIT');
 const text=normalizeAliasLabel(input.claim.label);
 const catalog=new Map(input.catalog.map(c=>[c.code,c]));
 if(isDocumentUnspecifiedCharger27(text))return [];
 if(input.claim.kind==='numeric'&&unit(input.claim.unit)==='inch'&&/^rodas(?: de liga leve)?$/u.test(text)){
  const diameter=catalog.get('EX_0002');
  return diameter?.kind==='numeric'&&unit(diameter.unit)==='inch'
   ?[{code:diameter.code,score:0.98,reason:'CONCEPT_REVIEW'}]:[];
 }
 const equivalent=documentedEquipmentEquivalence27(input.claim.label);
 if(equivalent){
  const spec=catalog.get(equivalent);
  const raw=input.claim.rawValue;
  const value=raw.length<=250&&/[a-z0-9]/iu.test(raw.normalize('NFKD'))
    ?normalizeAliasLabel(raw):'';
  return spec?.kind==='binary'&&!spec.unit&&
   documentedEquipmentEquivalence27(spec.label)===equivalent&&
   input.claim.kind==='binary'&&!input.claim.unit&&
   /^(?:s|sim|true|standard|presente|de serie|n|nao|false|ausente|not available)$/u.test(value)
    ? [{code:equivalent,reason:'CONCEPT_REVIEW',score:0.98}] : [];
 }
 const candidates=new Map<string,DocumentSemanticCandidate27>();
 const traction=isDocumentTractionLabel27(text);
 const value=normalizeAliasLabel(text+' '+input.claim.rawValue);
 const tractionOptions=[
  [/\b(?:dianteira|fwd)\b/u,'PW_0039'],
  [/\b(?:traseira|rwd)\b/u,'PW_0040'],
  [/\b(?:integral|awd)\b/u,'PW_0041'],
 ] as const;
 const axleCodes=traction
  ? tractionOptions.filter(([signal])=>signal.test(value)).map(([,code])=>code)
  : [];
 if(traction && (input.claim.kind!=='scale'||axleCodes.length!==1))return [];
 const rule=traction?{codes:axleCodes}:hasDocumentValueSpecificOptions27(text)
  ? {codes:documentedPowertrainOptions(input.claim,text)}
  : rules.find(r=>r.pattern.test(text));
 if(rule)for(const code of rule.codes){
  const target=catalog.get(code);if(!target)continue;
  if(traction&&target.kind!=='scale')continue;
  const mismatchedType=target.kind!==input.claim.kind;
  const mismatchedUnit=input.claim.kind==='numeric'&&target.kind==='numeric'&&
   !!unit(input.claim.unit)&&!!unit(target.unit)&&unit(input.claim.unit)!==unit(target.unit);
  candidates.set(code,{code,score:mismatchedType||mismatchedUnit?0.65:0.98,
   reason:mismatchedType?'TYPE_MISMATCH_REVIEW':
    mismatchedUnit?'UNIT_MISMATCH_REVIEW':'CONCEPT_REVIEW'});
 }
 if(!rule){
  const lexical=suggestVocabularyMatches27({
   label:input.claim.label,rawLabel:input.claim.rawLabel,
   kind:input.claim.kind,unit:input.claim.unit,
   catalog:input.catalog.map(c=>({code:c.code,label:c.label,
    kind:c.kind,unit:c.unit??null})),limit:limit,
  });
  for(const c of lexical.filter(x=>x.score>=0.42)){
   candidates.set(c.code,{code:c.code,score:c.score,reason:'LEXICAL_REVIEW'});
  }
 }
 return [...candidates.values()].sort((a,b)=>b.score-a.score||
  a.code.localeCompare(b.code)).slice(0,limit);
}
