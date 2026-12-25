export interface SellerEligibleProductLike {
  readonly brand: string;
  readonly model: string;
  readonly version: string;
  readonly modelYear?: number | string;
  readonly model_year?: number | string;
}
function identity(p: SellerEligibleProductLike) {
  return [p.brand, p.model, p.version].map((v) => v.trim().toLocaleLowerCase('pt-BR')).join('|');
}
function year(p: SellerEligibleProductLike) {
  const n = Number(p.modelYear ?? p.model_year);
  return Number.isFinite(n) ? n : Number.NEGATIVE_INFINITY;
}
export function keepLatestSellerProducts<T extends SellerEligibleProductLike>(
  products: readonly T[],
): readonly T[] {
  const latest = new Map<string, number>();
  for (const p of products)
    latest.set(identity(p), Math.max(latest.get(identity(p)) ?? Number.NEGATIVE_INFINITY, year(p)));
  return products.filter((p) => year(p) === latest.get(identity(p)));
}
