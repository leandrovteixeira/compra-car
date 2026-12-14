import { priceSourceFingerprint } from './deterministic-price-research';
export const fordBuilder =
  'https://www.ford.com.br/compre-o-seu/monte-o-seu-novo/?nameplate=Ranger_FBR';
type Row = { key: string; label: string; price: string };
export function fordOffers(html: string) {
  const rows: Row[] = [];
  for (const match of html.matchAll(/data-json="([^"]+)"/gu)) {
    let data;
    try {
      data = JSON.parse(match[1]!.replace(/&#34;|&quot;/gu, '"').replace(/&amp;/gu, '&'));
    } catch {
      continue;
    }
    if (
      data?.key !== 'Ranger_FBR' ||
      data.nameplateStatus !== 'Active' ||
      !Array.isArray(data.models)
    )
      continue;
    for (const row of data.models)
      if (
        typeof row?.label === 'string' &&
        typeof row.key === 'string' &&
        typeof row.price === 'string'
      )
        rows.push(row);
  }
  return rows.flatMap((row) => {
    const id = /^XL_2_0_(CH|CD|CS)_4x4_(MT|AT)_FBR$/iu.exec(row.key);
    const label = /^XL 2\.0 (CH|CD|CS) Diesel 4x4 (MT|AT) (20\d\d)$/u.exec(row.label);
    if (
      !id ||
      !label ||
      id[1] !== label[1] ||
      id[2] !== label[2] ||
      !/^[1-9]\d{4,6}$/u.test(row.price) ||
      rows.filter((r) => r.key.toUpperCase() === row.key.toUpperCase() || r.label === row.label)
        .length !== 1
    )
      return [];
    const version = row.label.slice(0, -5),
      modelYear = Number(label[3]);
    const evidence = 'Ranger ' + row.label,
      msrpAmount = row.price + '.00';
    return [
      {
        contentHash: priceSourceFingerprint(render(evidence, msrpAmount)),
        model: 'Ranger',
        version,
        modelYear,
        yearObservations: [modelYear],
        locator: row.key,
        evidence: 'Ranger ' + row.label,
        msrpAmount: row.price + '.00',
      },
    ];
  });
}
export function fordPriceBody(
  html: string,
  target: { brand: string; model: string; version: string; modelYear: number },
) {
  const rows = fordOffers(html).filter(
    (r) =>
      target.brand === 'Ford' &&
      target.model === r.model &&
      target.version === r.version &&
      target.modelYear === r.modelYear,
  );
  if (rows.length !== 1) return null;
  const r = rows[0]!;
  return render(r.evidence, r.msrpAmount);
}
function render(evidence: string, msrpAmount: string) {
  return (
    '<h1>Ford ' +
    evidence +
    '</h1><p>Preço sugerido R$ ' +
    Number(msrpAmount).toLocaleString('pt-BR') +
    '</p>'
  );
}
