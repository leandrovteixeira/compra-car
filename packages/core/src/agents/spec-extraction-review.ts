import { normalizeExtractionAnchor as normalizeAliasLabel } from './spec-extraction-learning';
import type { SpecExtractionRule27 } from './spec-extraction-learning';

export type ExtractionOption27 = Pick<SpecExtractionRule27, 'anchor' | 'transform' | 'target' | 'option'>;

const numeric = (code: string, unit: string) => ({ code, unit, kind: 'numeric' as const });
const scale = (code: string) => ({ code, unit: null, kind: 'scale' as const });

export function readVehicleHeightLiteral27(excerpt: string): string | undefined {
  const fields = excerpt.split(/[\/\r\n;|]+/u);
  const matches = fields.flatMap(field => {
    const match = /^altura do ve[ií]culo\s*\(mm\.?\)\s*:\s*([1-9](?:\.\d{3}|\d{3}))$/iu.exec(field.trim());
    return match?.[1] ? [match[1]] : [];
  });
  return matches.length === 1 ? matches[0] : undefined;
}

/** Derive bounded options from a verified source, independently of the proposed value. */
export function extractionReviewOptions27(method: SpecExtractionRule27['method'], excerpt: string) {
  const label = normalizeAliasLabel(excerpt);
  if (method === 'PDF_VERIFIED_TEXT') {
    const height = readVehicleHeightLiteral27(excerpt);
    if (height) return [{ anchor: 'ALTURA DO VEÍCULO (MM)', literal: height,
      transform: 'PT_INTEGER', target: numeric('DM_0003', 'mm') }] as const;
  }
  const options: (ExtractionOption27 & { literal: string })[] = [];
  const excerptText = excerpt.trim();
  if (label === 'farois full led')
    options.push({anchor: excerptText,literal: excerptText,transform:'SCALE_OPTION',target:scale('EX_0009'),option:'Full LED'});
  if (label === 'camera de estacionamento traseira' || label === 'camera de re')
    options.push({anchor: excerptText,literal: excerptText,transform:'SCALE_OPTION',target:scale('SF_0034'),option:'Câmera de ré'});
  const wheels = /^(rodas (?:em liga aro|de liga leve de))\s+(\d{2}(?:"|'')(?=\s|$).*)$/iu.exec(excerptText);
  if (wheels) {
    options.push({anchor:wheels[1]!,literal:wheels[2]!,transform:'WHEEL_DIAMETER',target:numeric('EX_0002','inch')});
    if (/\bpneus?\s+\d{3}\/\d{2}(?![\d/])/iu.test(wheels[2]!))
      options.push({anchor:wheels[1]!,literal:wheels[2]!,transform:'TIRE_WIDTH',target:numeric('EX_0004','mm')});
  }
  return options;
}
