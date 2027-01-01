import { NextResponse } from 'next/server';
import { CanonicalIdentitySupabaseAdapter, MmvResolutionError } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { loadExistingCatalogBrands } from '@/server/admin-catalog-brands';
import { revalidatePath } from 'next/cache';
import {
  mmvResolutionMessages,
  parseMmvIdentity,
  mmvUuid,
} from '@/application/admin/mmv-resolution-request';

export const dynamic = 'force-dynamic';
export async function POST(request: Request) {
  if (process.env.APP_ENV !== 'qa')
    return NextResponse.json({ error: 'Disponível apenas em QA.' }, { status: 404 });
  try {
    const { profile } = await requireFeatureIdentity23C('vehicle-administration', 'write');
    const input = await request.json();
    const identity = parseMmvIdentity(input.identity);
    if (
      !identity ||
      !mmvUuid(input.commandId) ||
      !(await loadExistingCatalogBrands()).includes(identity.brand)
    )
      return NextResponse.json(
        { error: 'Informe uma marca cadastrada e um modelo válido.' },
        { status: 400 },
      );
    const receipt = await new CanonicalIdentitySupabaseAdapter(
      createPrivilegedAdminClient(),
    ).register(identity, profile.id, input.commandId);
    for (const path of ['/admin/products', '/admin/products/identities', '/admin/agents'])
      revalidatePath(path);
    return NextResponse.json({ receipt }, { headers: { 'Cache-Control': 'no-store' } });
  } catch {
    return NextResponse.json(
      { error: 'Não foi possível salvar a identidade. Confira os dados e tente novamente.' },
      { status: 400 },
    );
  }
}
export async function GET(request: Request) {
  if (process.env.APP_ENV !== 'qa')
    return NextResponse.json({ error: 'Disponível apenas em QA.' }, { status: 404 });
  try {
    const { profile } = await requireFeatureIdentity23C('vehicle-administration', 'write');
    const url = new URL(request.url);
    const adapter = new CanonicalIdentitySupabaseAdapter(createPrivilegedAdminClient());
    const productId = url.searchParams.get('productId');
    if (productId && !/^[1-9][0-9]*$/u.test(productId))
      return NextResponse.json({ error: 'Produto inválido.' }, { status: 400 });
    const identity = parseMmvIdentity(JSON.parse(url.searchParams.get('identity') ?? '{}'));
    if (!identity && !productId)
      return NextResponse.json({ error: 'Informe marca e modelo.' }, { status: 400 });
    const [search, product] = await Promise.all([
      identity ? adapter.search(identity, url.searchParams.get('q') ?? '') : null,
      productId ? adapter.productContext(productId, profile.id) : null,
    ]);
    return NextResponse.json({ search, product }, { headers: { 'Cache-Control': 'no-store' } });
  } catch (e) {
    const code = e instanceof MmvResolutionError ? e.code : 'MMV_REQUEST_FAILED';
    return NextResponse.json(
      { error: mmvResolutionMessages[code] ?? 'Não foi possível consultar as identidades.' },
      { status: 400, headers: { 'Cache-Control': 'no-store' } },
    );
  }
}
