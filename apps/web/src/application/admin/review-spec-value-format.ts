/** Presentation-only: values remain scoped to their observed vehicle/version. */
export function formatReviewSpecValue(proposal:unknown):string|null{
 if(!proposal||typeof proposal!=='object'||Array.isArray(proposal))return null;
 const p=proposal as Record<string,unknown>;
 if(p.kind!=='numeric'&&p.kind!=='scale')return null;
 const raw=typeof p.rawValue==='string'?p.rawValue:
   typeof p.observedValue==='string'?p.observedValue:null;
 if(!raw||!raw.trim()||['UNKNOWN','STANDARD','OPTIONAL','NOT_AVAILABLE']
   .includes(raw.trim().toUpperCase()))return null;
 const unit=typeof p.inputUnit==='string'?p.inputUnit:
   typeof p.observedUnit==='string'?p.observedUnit:
   typeof p.unit==='string'?p.unit:null;
 const normalized=raw.trim();
 const number=Number(normalized.replace(',','.'));
 const display=Number.isFinite(number)&&/^-?\d+(?:[.,]\d+)?$/u.test(normalized)?
   number.toLocaleString('pt-BR',{maximumFractionDigits:4}):normalized;
 const unitKey=unit?.trim().toLowerCase();
 const unitLabels:Record<string,string>={
  inch:number===1?'polegada':'polegadas',
  in:number===1?'polegada':'polegadas',
  mm:'mm',cm:'cm',km:'km',kg:'kg',l:'litros',
  cv:'cv',nm:'Nm',unit:'unidades'
 };
 return display+(unitKey?' '+(unitLabels[unitKey]??unit!.trim()):'');
}
