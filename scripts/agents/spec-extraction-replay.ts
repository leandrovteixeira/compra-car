import { extractionReviewOptions27, replaySpecExtraction27, type SpecExtractionRule27 } from '@compra-car/core/agents';

export function replayVerifiedExcerpt(
 rules: readonly SpecExtractionRule27[],
 input: {method:SpecExtractionRule27['method'];structure:string;sha256:string;url:string;
  locator:string;excerpt:string;standard:boolean},
) {
 if (!input.standard) return [];
 return extractionReviewOptions27(input.method,input.excerpt).flatMap(option =>
  replaySpecExtraction27(rules.filter(rule=>rule.target.code===option.target.code &&
    rule.transform===option.transform && rule.option===('option' in option?option.option:undefined))
   .map(rule=>rule.target.code==='DM_0003'&&rule.anchor==='Altura do veículo'
    ?{...rule,anchor:option.anchor}:rule),{
   evidence:{sha256:input.sha256,url:input.url,locator:input.locator},
   method:input.method,structure:input.structure,label:option.anchor,literal:option.literal,
   identityVerified:true,availability:input.method==='HTML_CAPTURE'?'STANDARD':'TECHNICAL_DATA',
  }));
}
