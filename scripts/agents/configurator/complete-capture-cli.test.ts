import { describe, expect, it } from 'vitest';
import { buildCompleteCaptureBatchReport } from './complete-capture-cli';
import { LONGITUDE_MY2027_EQUIPMENT } from './configurator-longitude-full-equipment.test';

function capture(version: string, labels: readonly string[]) {
  return {
    identity:{brand:'Jeep',model:'Compass',version,modelYear:2027,market:'BR'},
    sourceUrl:'https://www.jeep.com.br/compass/monte.html?mvs=675CA21#versao',
    observedAt:'2026-12-04T12:00:00Z',equipmentLabels:labels,
    selectedTrimConfirmed:true,equipmentRefreshConfirmed:true,
    locationCity:'São Paulo', vehiclePriceText:'VALOR INDISPONÍVEL NO MOMENTO',
  };
}
describe('full local capture JSON import — dry-run only',()=>{
  it('accepts two confirmed versions and preserves full Longitude 52 items',()=>{
    const report=buildCompleteCaptureBatchReport({
      schemaVersion:'configurator-full-capture-v1',
      captures:[
        capture('COMPASS SPORT FLEX 2027',['Seis airbags','Sensor de chuva']),
        capture('COMPASS LONGITUDE FLEX 2027',LONGITUDE_MY2027_EQUIPMENT),
      ],
    });
    expect(report.captureCount).toBe(2);
    expect(report.sourceLines).toBe(55);
    expect(report.equipmentObservations).toBe(54);
    expect(report.metadataLines).toBe(1);
    expect(report.canonicalWrites).toBe(0);
    expect(report.reports[1]?.equipmentCount).toBe(52);
  });
  it('rejects duplicate MMVs and unverified capture',()=>{
    const sample=capture('COMPASS LONGITUDE FLEX 2027',['Sensor de chuva']);
    expect(()=>buildCompleteCaptureBatchReport({
      schemaVersion:'configurator-full-capture-v1',
      captures:[sample,sample],
    })).toThrow('CONFIGURATOR_CAPTURE_DUPLICATE_MMV');
    expect(()=>buildCompleteCaptureBatchReport({
      schemaVersion:'configurator-full-capture-v1',
      captures:[{...sample,equipmentRefreshConfirmed:false}],
    })).toThrow('CONFIGURATOR_CAPTURE_NOT_VERIFIED');
  });
  it('rejects schema drift and other market',()=>{
    const sample=capture('COMPASS SPORT FLEX 2027',['Seis airbags']);
    expect(()=>buildCompleteCaptureBatchReport({
      schemaVersion:'wrong',captures:[sample],
    })).toThrow('CONFIGURATOR_CAPTURE_SCHEMA_INVALID');
    expect(()=>buildCompleteCaptureBatchReport({
      schemaVersion:'configurator-full-capture-v1',
      captures:[{...sample,identity:{...sample.identity,market:'US'}}],
    })).toThrow('CONFIGURATOR_CAPTURE_MARKET_MISMATCH');
  });
});
