import {describe,it,expect} from 'vitest';
import {classifySupervisedSpecClaims27} from '../src/agents/spec-agent-supervised-candidates';
import {suggestDocumentSemanticCandidates27} from '../src/agents/spec-document-semantic-hints';
const catalog=[
 {id:'1',code:'PW_0037',label:'Aceleração 0-100 km/h (s)',kind:'numeric' as const,unit:'s'},
 {id:'2',code:'PW_0028',label:'Capacidade da bateria (kW/h)',kind:'numeric' as const,unit:'kWh'},
 {id:'3',code:'DM_0001',label:'Comprimento (mm)',kind:'numeric' as const,unit:'mm'},
 {id:'4',code:'IN_0008',label:'Banco do motorista com ajustes elétricos',kind:'binary' as const,unit:null},
 {id:'5',code:'SF_0029',label:'Freio de estacionamento com acionamento eletrônico',kind:'binary' as const,unit:null},
 {id:'6',code:'OW_0002',label:'Consumo urbano gasolina',kind:'numeric' as const,unit:'km/L'},
 {id:'7',code:'PW_0001',label:'Potência do motor diesel',kind:'numeric' as const,unit:'cv'},
 {id:'8',code:'AD_0004',label:'Frenagem automática de emergência AEB',kind:'binary' as const,unit:null},
];
const basis={brand:'Leapmotor',model:'B10',version:'Ultra-Híbrido',
 modelYear:2027,documentSha256:'a'.repeat(64),catalog,aliases:[]};
describe('document semantic candidate reconciliation',()=>{
 it('finds code candidates for real B10 labels without creating new specs',()=>{
  const claims=[
   {ordinal:1,page:19,label:'0 – 100 km/h',kind:'numeric' as const,unit:'s',rawValue:'7,8'},
   {ordinal:2,page:20,label:'bateria',kind:'numeric' as const,unit:'kWh',rawValue:'18,8'},
   {ordinal:3,page:20,label:'comprimento',kind:'numeric' as const,unit:'mm',rawValue:'4.530'},
   {ordinal:4,page:23,label:'freio de estacionamento eletrônico',kind:'binary' as const,rawValue:'presente'},
  ];
  const result=classifySupervisedSpecClaims27({...basis,claims});
  expect(result.map(x=>x.status)).toEqual(Array(4).fill('SPEC_AMBIGUOUS'));
  expect(result.map(x=>x.candidateCodes)).toEqual([
   ['PW_0037'],['PW_0028'],['DM_0001'],['SF_0029']
  ]);
  expect(result.every(x=>x.requiresReview&&x.matchCode===null)).toBe(true);
 });
 it('suggests different canonical type only for review, never applies it',()=>{
  const claim={ordinal:1,page:21,label:'banco do motorista com ajustes elétricos',
   kind:'numeric' as const,unit:'posições',rawValue:'6'};
  const result=classifySupervisedSpecClaims27({...basis,claims:[claim]})[0]!;
  expect(result).toMatchObject({status:'SPEC_AMBIGUOUS',candidateCodes:['IN_0008'],requiresReview:true});
  expect(suggestDocumentSemanticCandidates27({claim,catalog})[0]?.reason)
   .toBe('TYPE_MISMATCH_REVIEW');
 });
 it('does not manufacture a candidate for total airbags or unrelated specs',()=>{
  for(const claim of [
   {ordinal:1,page:23,label:'airbags',kind:'numeric' as const,unit:'airbags',rawValue:'7'},
   {ordinal:1,page:23,label:'câmera solar ultra power',kind:'binary' as const,rawValue:'presente'},
  ]){
   const [result]=classifySupervisedSpecClaims27({...basis,claims:[claim]});
   expect(result?.status).toBe('SPEC_NEW');
   expect(result?.candidateCodes).toEqual([]);
  }
 });
 it('keeps incompatible fuel and unit family out of candidates',()=>{
  const claim={ordinal:1,page:19,label:'consumo urbano diesel',
   kind:'numeric' as const,unit:'km/L',rawValue:'10'};
  expect(suggestDocumentSemanticCandidates27({claim,catalog})).toEqual([]);
 });
 it('preserves approved exact aliases as the only automatic matches',()=>{
  const claim={ordinal:1,page:23,label:'freio de estacionamento eletrônico',
   kind:'binary' as const,rawValue:'presente'};
  const [result]=classifySupervisedSpecClaims27({...basis,claims:[claim],
   aliases:[{label:claim.label,specCode:'SF_0029',approved:true}]});
  expect(result).toMatchObject({
   status:'MATCHED_ALIAS',matchCode:'SF_0029',requiresReview:false
  });
 });
});