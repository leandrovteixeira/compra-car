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
 it.each([
  ['retrovisor interno eletrocromico','present','binary',null,['IN_0049']],
  ['rodas de liga leve','18','numeric','inch',['EX_0002']],
  ['central multimídia com comando de voz avançado e GPS','present','binary',null,['CO_0024']],
  ['carregador de celular por indução','present','binary',null,[]],
 ] as const)('keeps only evidence-backed options for %s',(label,rawValue,kind,unit,codes)=>{
  const actual=[
   {id:'mirror-out',code:'EX_0033',label:'Retrovisor externo eletrocrômico',kind:'binary' as const},
   {id:'mirror-in',code:'IN_0049',label:'Espelho retrovisor interno eletrocrômico',kind:'binary' as const},
   {id:'wheel',code:'EX_0001',label:'Rodas de liga leve',kind:'binary' as const},
   {id:'rim',code:'EX_0002',label:'Diâmetro das rodas',kind:'numeric' as const,unit:'inch'},
   {id:'screen',code:'CO_0019',label:'Central multimídia',kind:'numeric' as const,unit:'inch'},
   {id:'gps',code:'CO_0024',label:'Sistema built-in de navegação GPS',kind:'binary' as const},
   ...['CO_0014','CO_0015','CO_1014'].map(code=>({id:code,code,label:'Carregador de celular por indução',kind:'scale' as const})),
  ];
  const [result]=classifySupervisedSpecClaims27({...basis,catalog:actual,
   claims:[{ordinal:1,page:1,label,rawValue,kind,unit}]});
  expect(result).toMatchObject({candidateCodes:codes,requiresReview:true});
 });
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
 it('matches an explanatory acronym or bilingual name without learning an alias',()=>{
  const hill={id:'hill',code:'SF_0023',label:'Assistente de partida em rampa (HAC)',kind:'binary' as const};
  const claim={ordinal:1,page:1,label:'Hill Start Assist Control (HAC)',rawValue:'STANDARD',kind:'binary' as const};
  const [result]=classifySupervisedSpecClaims27({...basis,catalog:[hill],claims:[claim]});
  expect(result).toMatchObject({candidateCodes:['SF_0023'],requiresReview:true,matchCode:null});
  const [badUnit]=classifySupervisedSpecClaims27({...basis,catalog:[hill],claims:[{...claim,unit:'mm'}]});
  expect(badUnit).toMatchObject({candidateCodes:[],requiresReview:true});
  const [unknownValue]=classifySupervisedSpecClaims27({...basis,catalog:[hill],claims:[{...claim,rawValue:'—'}]});
  expect(unknownValue).toMatchObject({candidateCodes:[],requiresReview:true});
  const other={...hill,id:'descent',code:'SF_0024',label:'Assistente de descida'};
  const [conflict]=classifySupervisedSpecClaims27({...basis,catalog:[hill,other],claims:[claim],
   aliases:[{label:claim.label,specCode:other.code,approved:true}]});
  expect(conflict).toMatchObject({candidateCodes:['SF_0023','SF_0024'],requiresReview:true,matchCode:null});
 });
 it.each([
  ['transmission','6','marchas automático','numeric',['PW_0020','PW_1045']],
  ['Transmissão','CVT automático',null,'scale',['PW_0018']],
  ['Câmbio','manual',null,'scale',['PW_0016']],
  ['Número de marchas','6','marchas','numeric',['PW_0020']],
  ['Transmissão','6',null,'numeric',[]],
  ['motorization','Turbo Flex',null,'binary',['PW_0006','PW_FUEL_003']],
  ['Motorização','Turbo com injeção direta',null,'scale',['PW_0007']],
  ['Motorização','Turbo sem injeção direta',null,'scale',['PW_0006']],
  ['Tipo de combustível','diesel',null,'scale',['PW_FUEL_004']],
  ['Tipo de combustível','gasolina ou etanol',null,'scale',[]],
  ['peso máximo rebocável (reboque sem freio)','400','kg','numeric',[]],
 ] as const)('uses explicit evidence and canonical options for %s (%s)',(label,rawValue,unit,kind,codes)=>{
  const scale=[
   ['PW_1045','Transmissão'],['PW_0016','Transmissão'],['PW_0017','Transmissão'],
   ['PW_0018','Transmissão'],['PW_0019','Transmissão'],['PW_0006','Turbo'],
   ['PW_0007','Turbo'],['PW_FUEL_001','Tipo de combustível'],
   ['PW_FUEL_002','Tipo de combustível'],['PW_FUEL_003','Tipo de combustível'],
   ['PW_FUEL_004','Tipo de combustível'],
  ].map(([code,name])=>({id:code!,code:code!,label:name!,kind:'scale' as const}));
  const [result]=classifySupervisedSpecClaims27({...basis,catalog:[
   ...scale,{id:'PW_0020',code:'PW_0020',label:'Número de velocidades',kind:'numeric',unit:'unit'},
   {id:'DM_0011',code:'DM_0011',label:'Capacidade máxima de tração (kg)',kind:'numeric',unit:'kg'},
  ],claims:[{ordinal:1,page:1,label,rawValue,unit,kind}]});
  expect(result).toMatchObject({candidateCodes:codes,requiresReview:true,matchCode:null});
 });
});
