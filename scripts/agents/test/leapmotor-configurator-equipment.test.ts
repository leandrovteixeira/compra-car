import {describe,expect,it} from 'vitest';
import {parseLeapmotorConfiguratorEquipment27} from '../leapmotor-configurator-equipment';
const items=[
 'Freio de estacionamento eletrônico (EPB) e Auto-Hold',
 'Frenagem automática de emergência (AEB)',
 'Alerta de colisão frontal (FCW)',
 'Assistente de partida em aclive (HHC)',
 'Assistência de descida em declive (HDC)',
 'Painel de instrumentos digital 8,8"',
 'Central Multimídia Leap One de 14,6 pol',
 'Piloto automático adaptativo (ACC)',
 'Controle eletrônico de estabilidade (ESC)',
 'Controle eletrônico de tração (TCS)',
 'Monitoramento de pressão dos pneus (TPMS)',
 'Android Auto e Apple CarPlay',
 'Câmera de estacionamento 360 graus',
];
function html(selected:string){
 return '<!doctype html><html><head><title>Monte o seu B10</title></head><body>'+
 '<div>1. Versão B10 Elétrico B10 Ultra-Híbrido</div>'+
 '<section>Seu carro '+selected+' Valor Total R$ 189.990</section>'+
 '<h2>Itens de Série</h2><ul>'+
 items.map(x=>'<li>'+x+'</li>').join('')+
 '</ul><h2>CORES DISPONÍVEIS</h2></body></html>';
}
describe('Leapmotor configurator — source-bound extraction',()=>{
 it('extracts only the selected BEV trim list, no LLM',()=>{
  const result=parseLeapmotorConfiguratorEquipment27({
   url:'https://www.leapmotor.com.br/b10/monte.html',
   expectedModel:'B10',expectedVersion:'BEV',html:html('B10 Eletrico')});
  expect(result.selectedVersion).toBe('BEV');
  expect(result.items).toHaveLength(items.length);
  expect(result.items[0]).toMatchObject({kind:'binary',rawValue:'presente'});
  expect(result.yearExplicit).toBeNull();
 });
 it('must never assign default BEV equipment to target REEV',()=>{
  expect(()=>parseLeapmotorConfiguratorEquipment27({
   url:'https://www.leapmotor.com.br/b10/monte.html',
   expectedModel:'B10',expectedVersion:'REEV',html:html('B10 Eletrico')}))
   .toThrow('SPEC_CONFIG_SELECTED_VERSION_MISMATCH');
 });
 it('extracts REEV only when the actually selected car is Ultra-Híbrido',()=>{
  const result=parseLeapmotorConfiguratorEquipment27({
   url:'https://www.leapmotor.com.br/b10/monte.html?mvs=ABCDE2&year=2027',
   expectedModel:'B10',expectedVersion:'REEV',html:html('B10 Ultra-Híbrido')});
  expect(result.selectedVersion).toBe('REEV');
  expect(result.yearExplicit).toBe(2027);
 });
 it('refuses unresolved parameter templates and wrong domains',()=>{
  for(const url of [
   'https://www.leapmotor.com.br/b10/monte.html?mvs=%40mvsCode&year=%40year',
   'https://bad.example/b10/monte.html',
   'https://www.leapmotor.com.br/c10/monte.html',
  ])expect(()=>parseLeapmotorConfiguratorEquipment27({
   url,expectedModel:'B10',expectedVersion:'BEV',html:html('B10 Eletrico')
  })).toThrow('SPEC_CONFIG_SOURCE_INVALID');
 });
 it('does not harvest navigation or tiny/empty lists as equipment',()=>{
  expect(()=>parseLeapmotorConfiguratorEquipment27({
   url:'https://www.leapmotor.com.br/b10/monte.html',
   expectedModel:'B10',expectedVersion:'BEV',
   html:html('B10 Eletrico').replace(/<li>[\s\S]*?<\/li>/gu,'')+
     '<!-- extra bounded markup without any equipment entries -->'.repeat(20),
  })).toThrow('SPEC_CONFIG_EQUIPMENT_COVERAGE_INVALID');
 });
});
