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
 const unitKey=unit?.trim().toLowerCase();
 // A Brazilian manufacturer's "1.885 mm" is 1885 millimeters, NOT 1.885.
 // Only recognize a thousands-group pattern for integer-distance/capacity
 // units. Never use that rule for power, battery energy or acceleration.
 const thousands=['mm','l','kg','km'].includes(unitKey??'')&&
   /^-?\d{1,3}(?:\.\d{3})+$/u.test(normalized);
 const numericText=thousands?normalized.replace(/\./gu,''):
   normalized.replace(',','.');
 const numericPattern=thousands||/^-?\d+(?:[.,]\d+)?$/u.test(normalized);
 const number=Number(numericText);
 const display=numericPattern&&Number.isFinite(number)?
   number.toLocaleString('pt-BR',{maximumFractionDigits:4}):normalized;
 const unitLabels:Record<string,string>={
  inch:number===1?'polegada':'polegadas',
  in:number===1?'polegada':'polegadas',
  mm:'mm',cm:'cm',km:'km',kg:'kg',l:'litros',
  cv:'cv',nm:'Nm',unit:'unidades'
 };
 return display+(unitKey?' '+(unitLabels[unitKey]??unit!.trim()):'');
}
