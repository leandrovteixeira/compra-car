/**
 * Conservative decomposition of composite vehicle equipment phrases.
 * Every derived value is a reviewable hint, never a canonical spec write.
 * The original manufacturer label remains the primary evidence.
 */
export type EquipmentComponentHint = {
  readonly key: string;
  readonly value: string | number;
  readonly unit?: string;
  readonly status: 'CANDIDATE_REQUIRES_CANONICAL_MATCH';
  readonly originalLabel: string;
};

function hint(label: string, key: string, value: string | number, unit?: string): EquipmentComponentHint {
  return {
    key, value, ...(unit ? { unit } : {}),
    status: 'CANDIDATE_REQUIRES_CANONICAL_MATCH',
    originalLabel: label,
  };
}
export function suggestEquipmentComponents(label: string): EquipmentComponentHint[] {
  const suggestions: EquipmentComponentHint[] = [];
  const wheel = label.match(/rodas?\s+em\s+liga\s+aro\s+(\d{2})(?:''|["″])\s+e\s+pneus?\s+(\d{3})\/(\d{2})/iu);
  if (wheel) {
    suggestions.push(hint(label, 'WHEEL_MATERIAL', 'alloy'));
    suggestions.push(hint(label, 'WHEEL_DIAMETER', Number(wheel[1]), 'in'));
    suggestions.push(hint(label, 'TIRE_SECTION_WIDTH', Number(wheel[2]), 'mm'));
    suggestions.push(hint(label, 'TIRE_ASPECT_RATIO', Number(wheel[3]), '%'));
  }
  const airbags = label.match(/\b(seis|6)\s+airbags\s*\(([^)]+)\)/iu);
  if (airbags) {
    suggestions.push(hint(label, 'AIRBAG_COUNT', 6));
    const types = airbags[2]!.toLocaleLowerCase('pt-BR');
    if (/frontais/u.test(types)) suggestions.push(hint(label, 'FRONT_AIRBAGS', true.toString()));
    if (/laterais/u.test(types)) suggestions.push(hint(label, 'SIDE_AIRBAGS', true.toString()));
    if (/cortina/u.test(types)) suggestions.push(hint(label, 'CURTAIN_AIRBAGS', true.toString()));
  }
  const media = label.match(/central\s+multim[ií]dia\s+de\s+(\d{1,2}[,.]\d)\s*["″]/iu);
  if (media) suggestions.push(hint(label, 'MULTIMEDIA_SCREEN_DIAGONAL', Number(media[1]!.replace(',', '.')), 'in'));
  const cluster = label.match(/painel\s+de\s+instrumentos\s+full\s+digital.*?\s+de\s+(\d{1,2}[,.]\d{1,2})\s*["″]/iu);
  if (cluster) suggestions.push(hint(label, 'INSTRUMENT_CLUSTER_DIAGONAL', Number(cluster[1]!.replace(',', '.')), 'in'));
  const gears = label.match(/c[aâ]mbio\s+autom[aá]tico\s+de\s+(\d+)\s+marchas/iu);
  if (gears) suggestions.push(hint(label, 'TRANSMISSION_GEARS', Number(gears[1])));
  return suggestions;
}
