import type { ManualPriceBatchProductOptionDto, MmvResolutionMatch } from '@compra-car/contracts';

const part = (value: string) => value.normalize('NFKC').trim().replace(/\s+/gu, ' ').toLowerCase();
const key = (match: MmvResolutionMatch) =>
  JSON.stringify([part(match.brand), part(match.model), part(match.version)]);

function preferred(left: MmvResolutionMatch, right: MmvResolutionMatch): boolean {
  if (left.compatible !== right.compatible) return left.compatible;
  const leftCatalog = left.kind === 'CATALOG_RECORD';
  const rightCatalog = right.kind === 'CATALOG_RECORD';
  if (leftCatalog !== rightCatalog) return !leftCatalog;
  return left.id < right.id;
}

/** Only the MMV review's LINK selector groups products across MYs. Keep one
 * original handle/token pair; the backend still validates and canonicalizes it. */
export function mmvLinkOptions(
  matches: readonly MmvResolutionMatch[],
): readonly ManualPriceBatchProductOptionDto[] {
  const commercial = new Map<string, MmvResolutionMatch>();
  for (const match of matches) {
    const identity = key(match);
    const previous = commercial.get(identity);
    if (!previous || preferred(match, previous)) commercial.set(identity, match);
  }
  return [...commercial.values()].map((match) => ({
    id: match.id,
    displayName: [match.brand, match.model, match.version]
      .map((value) => value.trim())
      .filter(Boolean)
      .join(' · '),
    isActive: true,
    isPublic: true,
  }));
}
