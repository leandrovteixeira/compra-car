import { NextResponse } from 'next/server';
import { revalidatePath } from 'next/cache';
import { MmvResolutionError, MmvResolutionSupabaseAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { trustedQaWriteOrigin } from '@/application/admin/trusted-qa-origin';
import {
  mmvResolutionMessages,
  mmvUuid,
  parseMmvCommand,
  parseMmvIdentity,
} from '@/application/admin/mmv-resolution-request';

export const dynamic = 'force-dynamic';
const response = (body: unknown, status = 200) =>
  NextResponse.json(body, { status, headers: { 'Cache-Control': 'no-store' } });

function failure(error: unknown) {
  const code = error instanceof MmvResolutionError ? error.code : 'MMV_REQUEST_FAILED';
  return response(
    {
      code,
      error:
        mmvResolutionMessages[code] ??
        'Não foi possível carregar ou salvar a revisão. Tente novamente.',
    },
    code.includes('STALE') ||
      code.includes('EXISTS') ||
      code.includes('ALREADY') ||
      code === 'MMV_REVIEW_NOT_ACTIVE'
      ? 409
      : 400,
  );
}

export async function GET(request: Request) {
  if (process.env.APP_ENV !== 'qa') return response({ error: 'Disponível apenas em QA.' }, 404);
  try {
    const { profile } = await requireFeatureIdentity23C('agents', 'write');
    const url = new URL(request.url);
    const finding = url.searchParams.get('findingId');
    const identityKey = url.searchParams.get('identityKey');
    if (!mmvUuid(finding) || (identityKey?.length ?? 0) > 2000)
      return response({ error: 'Revisão inválida.' }, 400);
    const adapter = new MmvResolutionSupabaseAdapter(createPrivilegedAdminClient());
    if (url.searchParams.has('identity')) {
      const identity = parseMmvIdentity(JSON.parse(url.searchParams.get('identity')!));
      if (!identity) return response({ error: 'Preencha marca, modelo e versão comercial.' }, 400);
      return response(
        await adapter.search(
          finding,
          identityKey,
          profile.id,
          identity,
          url.searchParams.get('q') ?? '',
        ),
      );
    }
    return response(await adapter.context(finding, identityKey, profile.id));
  } catch (error) {
    return failure(error);
  }
}

export async function POST(request: Request) {
  if (process.env.APP_ENV !== 'qa') return response({ error: 'Disponível apenas em QA.' }, 404);
  // Same-origin write endpoint. Privileged database access remains in the adapter.
  if (!trustedQaWriteOrigin(request)) return response({ error: 'Origem inválida.' }, 403);
  try {
    const { profile } = await requireFeatureIdentity23C('agents', 'write');
    const body = await request.json();
    const command = parseMmvCommand(body.command);
    if (
      !mmvUuid(body.findingId) ||
      !command ||
      (body.identityKey != null &&
        (typeof body.identityKey !== 'string' || body.identityKey.length > 2000))
    )
      return response({ error: 'Confira marca, modelo e versão antes de salvar.' }, 400);
    const receipt = await new MmvResolutionSupabaseAdapter(createPrivilegedAdminClient()).commit(
      body.findingId,
      body.identityKey ?? null,
      profile.id,
      command,
    );
    revalidatePath('/admin/agents');
    revalidatePath('/admin/products');
    return response(receipt);
  } catch (error) {
    return failure(error);
  }
}
