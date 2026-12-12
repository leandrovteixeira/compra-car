import { createHash } from 'node:crypto';
import type { SupervisedSpecClaim27 } from './spec-agent-supervised-candidates';

export const JEEP_SPEC_BINDINGS = {
  1240: {
    mmvId: '1c1ab753-6d5e-4268-b34b-2370fa760629',
    version: 'BLACKHAWK HURRICANE FLEX 2027',
    mvs: '6751LZ1',
    file: 'blackhawk-hurricane-flex-my27.pdf',
    pdfSha256: 'cd516de7fa1a8749150b62f76140cb9e6478c1fb85484e7ae7566df8968c118c',
  },
  1241: {
    mmvId: 'b2a5d794-0095-4248-bdab-5bc532ccb3ed',
    version: 'SERIE S MHEV 2027',
    mvs: '675CJ01',
    file: 'serie-s-mhev-my27.pdf',
    pdfSha256: '9bc4e088085a94c6e71ba351bf0306043f37bbb75bdcb305b3acc972a68dd970',
  },
} as const;
export type JeepSpecProduct = keyof typeof JEEP_SPEC_BINDINGS;
export type JeepSpecSnapshot = {
  productId: JeepSpecProduct;
  mmvId: string;
  modelYear: 2027;
  version: string;
  mvs: string;
  pdfUrl: string;
  pdfSha256: string;
  htmlUrl: string;
  htmlSha256: string;
  technicalSha256: string;
  row: {
    versionName: string;
    year: string;
    mvsCode: string;
    aemDescription: string;
    featureLeft: string;
    featureCenter: string;
    featureRight: string;
    sheetDownloadFile: string;
  };
};
export const jeepSpecHash = (value: string) => createHash('sha256').update(value).digest('hex');
const identity = (s: string) =>
  s
    .normalize('NFKD')
    .replace(/\p{M}/gu, '')
    .toUpperCase()
    .replace(/[^A-Z0-9]+/gu, ' ')
    .trim();
export function readJeepSpecSnapshot(html: string, productId: JeepSpecProduct): JeepSpecSnapshot {
  const binding = JEEP_SPEC_BINDINGS[productId];
  if (!binding) throw Error('SPEC_SOURCE_SCOPE_INVALID');
  const raw = html.match(/\bversions-data="([^"]*)"/u)?.[1];
  if (!raw) throw Error('SPEC_SOURCE_IDENTITY_UNVERIFIED');
  const rows: Record<string, unknown>[] = JSON.parse(
    raw.replaceAll('&#34;', '"').replaceAll('&quot;', '"').replaceAll('&amp;', '&'),
  );
  const matches = rows.filter((r) => r.mvsCode === binding.mvs);
  const r = matches[0];
  if (
    matches.length !== 1 ||
    !r ||
    r.year !== '2027' ||
    identity(String(r.versionName)) !== identity('COMPASS ' + binding.version) ||
    r.sheetDownloadFile !==
      '/content/dam/jeep/products/675/receptiva/2027/ficha-tecnica/' + binding.file
  )
    throw Error('SPEC_SOURCE_IDENTITY_UNVERIFIED');
  const row = {
    versionName: String(r.versionName),
    year: String(r.year),
    mvsCode: String(r.mvsCode),
    aemDescription: String(r.aemDescription ?? ''),
    featureLeft: String(r.featureLeft ?? ''),
    featureCenter: String(r.featureCenter ?? ''),
    featureRight: String(r.featureRight ?? ''),
    sheetDownloadFile: String(r.sheetDownloadFile),
  };
  return {
    productId,
    mmvId: binding.mmvId,
    modelYear: 2027,
    version: binding.version,
    mvs: binding.mvs,
    pdfUrl: 'https://www.jeep.com.br' + row.sheetDownloadFile,
    pdfSha256: binding.pdfSha256,
    htmlUrl: 'https://www.jeep.com.br/compass.html',
    htmlSha256: jeepSpecHash(html),
    technicalSha256: jeepSpecHash(JSON.stringify(row)),
    row,
  };
}
export type JeepSpecClaim = SupervisedSpecClaim27 & { sourceExcerpt: string; locator: string };
/** Explicit published values only; no inheritance from another trim or PDF OCR guess. */
export function extractJeepVersionClaims(snapshot: JeepSpecSnapshot): readonly JeepSpecClaim[] {
  const { row } = snapshot;
  const claims: JeepSpecClaim[] = [];
  const add = (
    label: string,
    kind: JeepSpecClaim['kind'],
    rawValue: string,
    unit: string | null,
    field: keyof typeof row,
  ) => {
    claims.push({
      ordinal: claims.length + 1,
      page: 1,
      label,
      rawLabel: label,
      kind,
      rawValue,
      unit,
      sourceExcerpt: row[field],
      locator: 'embedded:versions-data:' + snapshot.mvs + ':' + field,
    });
  };
  const fields = ['aemDescription', 'featureLeft', 'featureCenter', 'featureRight'] as const;
  const seen = new Set<string>();
  for (const field of fields) {
    const text = row[field];
    const power = /(\d{2,3})\s*cv\b/iu.exec(text);
    if (power && !seen.has('power')) {
      add('Potência máxima', 'numeric', power[1]!, 'cv', field);
      seen.add('power');
    }
    const gears = /(\d{1,2})\s*marchas\b/iu.exec(text);
    if (gears && !seen.has('gears')) {
      add('Número de marchas', 'numeric', gears[1]!, 'unit', field);
      seen.add('gears');
    }
    const wheels = /rodas\s+de\s+(\d{2})/iu.exec(text);
    if (wheels && !seen.has('wheels')) {
      add('Diâmetro das rodas', 'numeric', wheels[1]!, 'inch', field);
      seen.add('wheels');
    }
    if (/teto\s+solar\s+panor[aâ]mico/iu.test(text) && !seen.has('roof')) {
      add('Teto solar panorâmico', 'binary', 'presente', null, field);
      seen.add('roof');
    }
    if (/tra[cç][aã]o\s+4x4/iu.test(text) && !seen.has('traction')) {
      add('Tração', 'scale', '4x4', null, field);
      seen.add('traction');
    }
    if (/motor\s+turbo\s+flex\s+mhev/iu.test(text) && !seen.has('hybrid')) {
      add('Tipo de propulsão', 'scale', 'MHEV', null, field);
      seen.add('hybrid');
    }
    if (/tecnologias\s+semiaut[oô]nomas\s+de\s+n[ií]vel\s+II/iu.test(text))
      add('Tecnologias semiautônomas de nível II', 'scale', 'Nível II', null, field);
  }
  if (!claims.length) throw Error('SPEC_SOURCE_NO_EXPLICIT_CLAIMS');
  return claims;
}
