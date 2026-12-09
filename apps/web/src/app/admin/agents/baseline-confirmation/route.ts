import { requireRole } from '@/auth/authorization';
import { getAuthClientConfig } from '@/auth/config';

const qaProject = 'shfsjyjxmgwnlexmdkcs';
const qaOrigin = 'https://compra-carqa.up.railway.app';
const qaSupabase = `https://${qaProject}.supabase.co`;
const operatorId = 'ec3c98e1-7f24-4710-9dbb-58872cee44dd';
const reference = 'BOOTSY-S28A-QA-20261209-R1-7e34c429';
const cutKey = 'e1b2dec3-c041-4444-9658-4f2e954e8979';
const fingerprint = '7e34c429b2089a5e04d8b903652d35ed';
const sqlSha256 = '10251a4660e0cb568addda792237edd4084529891d161251c5b85ca9c3c5ef7c';
const reason =
  'Corte operacional excepcional QA autorizado pelo Product Owner. Preservar reservas UNKNOWN, ledger e custos tardios. Aceitar apenas chamadas históricas sem identificador e executores externos não identificados.';

export const dynamic = 'force-dynamic';

const headers = {
  'Cache-Control': 'no-store',
  'Content-Security-Policy': "default-src 'none'; form-action 'self'; frame-ancestors 'none'",
  'X-Content-Type-Options': 'nosniff',
  'X-Robots-Tag': 'noindex, nofollow',
};

function isQa() {
  return (
    process.env.APP_ENV === 'qa' &&
    process.env.SUPABASE_URL?.replace(/\/$/u, '') === qaSupabase &&
    getAuthClientConfig().url.replace(/\/$/u, '') === qaSupabase
  );
}

async function requireOperator() {
  const { user, profile } = await requireRole('admin');
  return user.id === operatorId && profile.id === user.id ? profile : null;
}

export async function GET() {
  if (!isQa()) return new Response(null, { status: 404, headers });
  if (!(await requireOperator())) return new Response(null, { status: 403, headers });

  return new Response(
    `<!doctype html><html lang="pt-BR"><meta charset="utf-8">
    <title>Confirmação administrativa QA</title>
    <h1>Confirmar operador do marco zero QA</h1>
    <p>Pacote ${reference}. Esta confirmação identifica o operador para um único corte administrativo.</p>
    <p>O backend ainda precisa renovar o preflight e verificar o isolamento antes de executar o corte.</p>
    <form method="post">
      <input type="hidden" name="package" value="${reference}">
      <button type="submit">Confirmar como Admin de QA</button>
    </form></html>`,
    { headers: { ...headers, 'Content-Type': 'text/html; charset=utf-8' } },
  );
}

export async function POST(request: Request) {
  if (!isQa()) return new Response(null, { status: 404, headers });
  if (request.headers.get('origin') !== qaOrigin) {
    return new Response(null, { status: 403, headers });
  }

  const profile = await requireOperator();
  if (!profile) return new Response(null, { status: 403, headers });

  const form = await request.formData().catch(() => null);
  if (form?.get('package') !== reference) {
    return new Response(null, { status: 400, headers });
  }

  // The executor reads this event from the authenticated Railway deployment log.
  // Reconfirmations retain the same cut key. The database singleton consumes it once.
  console.info(
    'QA_S28_BASELINE_OPERATOR_CONFIRMATION ' +
      JSON.stringify({
        actorId: profile.id,
        actorRole: profile.role,
        cutKey,
        sqlSha256,
        approval: {
          reference,
          approvedBy: profile.id,
          approvedAt: new Date().toISOString(),
          reason,
          operation: 's28a-exceptional-baseline',
          projectRef: qaProject,
          policyVersion: 1,
          ledgerFingerprint: fingerprint,
          acceptedRisks: ['legacy_web_unidentified_requests', 'unidentified_external_executors'],
        },
      }),
  );

  return new Response('Confirmacao administrativa QA registrada.', {
    headers: { ...headers, 'Content-Type': 'text/plain; charset=utf-8' },
  });
}
