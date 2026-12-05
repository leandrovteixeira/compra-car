import { describe, expect, it } from 'vitest';
import { previewConfiguratorCanonicalMatches } from './configurator-catalog-preview';
import { normalizeConfiguratorObservation } from './configurator-evidence';

function evidence(label: string, availability = 'de série') {
  return normalizeConfiguratorObservation({
    identity: { market:'BR',brand:'Jeep',model:'Compass',
      version:'COMPASS LONGITUDE FLEX 2027',modelYear:2027 },
    sourceUrl:'https://www.jeep.com.br/compass/monte.html',
    observedAt:'2026-12-04T12:00:00Z',
    navigationPath:['Compass','Longitude','Itens de Série'],
    itemLabel:label,rawAvailability:availability,evidenceText:label,
  });
}
const catalog = [
  {code:'CO_0017',displayLabel:'Painel de instrumentos digital',type:'numeric',unit:'inch',active:true},
  {code:'CO_0019',displayLabel:'Central multimídia com tela touchscreen de alta resolução',type:'numeric',unit:'inch',active:true},
  {code:'SF_0043',displayLabel:'Sensor de chuva com acionamento automático do limpador de para-brisa',type:'binary',active:true},
];
describe('read-only candidate preview against current canonical catalog shapes',()=>{
  it('does not incorrectly match similar-but-different equipment labels',()=>{
    const result=previewConfiguratorCanonicalMatches({
      evidences:[evidence('Sensor de chuva'),evidence('Central multimídia de 10,1"')],
      catalog,approvedAliases:[],
    });
    expect(result.counts.UNMATCHED).toBe(2);
    expect(result.canonicalWrites).toBe(0);
  });
  it('requires a confirmed alias scoped to BR and Jeep before proposing spec link',()=>{
    const alias = {rawLabel:'Sensor de chuva',targetSpecCode:'SF_0043',
      status:'CONFIRMED' as const,market:'BR',brand:'Jeep',model:'Compass'};
    const eligible=previewConfiguratorCanonicalMatches({
      evidences:[evidence('Sensor de chuva')], catalog, approvedAliases:[alias],
    });
    expect(eligible.rows[0]?.candidateCodes).toEqual(['SF_0043']);
    expect(eligible.rows[0]?.classification).toBe('CONFIRMED_SCOPED_ALIAS');
    const wrong=previewConfiguratorCanonicalMatches({
      evidences:[evidence('Sensor de chuva')], catalog,
      approvedAliases:[{...alias,brand:'Peugeot'}],
    });
    expect(wrong.rows[0]?.classification).toBe('UNMATCHED');
  });
  it('sends unknown source status to review regardless of aliases',()=>{
    const result=previewConfiguratorCanonicalMatches({
      evidences:[evidence('Sensor de chuva','não informado')],
      catalog,
      approvedAliases:[{rawLabel:'Sensor de chuva',targetSpecCode:'SF_0043',
        status:'CONFIRMED',market:'BR',brand:null,model:null}],
    });
    expect(result.counts.SOURCE_REVIEW).toBe(1);
    expect(result.rows[0]?.candidateCodes).toEqual([]);
  });
});
