// The BR FIPE manufacturer list uses a combined short and long label.
export function matchesFipeBrand(request: string, provider: string) {
  if (['volkswagen', 'vw'].includes(request)) {
    return ['vw', 'volkswagen', 'vw volkswagen', 'volkswagen vw'].includes(provider);
  }
  return (
    provider === request || provider.startsWith(request + ' ') || request.startsWith(provider + ' ')
  );
}

// Only the reconciled BR automatic variants. Reject other generations, trims and gearboxes.
export function compatibleVolkswagenLabel(
  model: string,
  version: string,
  engine: string,
  label: string,
) {
  const family = model.toLowerCase();
  const trim = version
    .toLowerCase()
    .replace(/^tera /u, '')
    .replace(/ (170|200|250|350) tsi$/u, '');
  const power = engine.toLowerCase();
  const litres: Record<string, string> = {
    '170 tsi': '1 0',
    '200 tsi': '1 0',
    '250 tsi': '1 4',
    '350 tsi': '2 0',
  };
  const displacement = litres[power];
  if (!displacement) return false;
  const normalized = label
    .toLowerCase()
    .replace(/[^a-z0-9]+/gu, ' ')
    .trim();
  const expected = [family, trim.replaceAll('-', ' '), displacement, power].join(' ');
  if (!normalized.startsWith(expected + ' ')) return false;
  const suffix = normalized.slice(expected.length + 1);
  if (family === 'tiguan') return suffix === '4motion aut';
  return /^(?:flex )?(?:12v )?(?:5p )?aut$/u.test(suffix);
}

export function isVolkswagenPilotVariant(model: string, version: string) {
  const variants: Record<string, string[]> = {
    Tera: ['Tera Comfort', 'Tera High'],
    Taos: ['Comfortline 250 TSI', 'Highline 250 TSI'],
    Tiguan: ['R-Line 350 TSI'],
    Nivus: ['Highline 200 TSI', 'Comfortline 200 TSI', 'Sense 200 TSI', 'GTS 250 TSI'],
  };
  return variants[model]?.includes(version) ?? false;
}
