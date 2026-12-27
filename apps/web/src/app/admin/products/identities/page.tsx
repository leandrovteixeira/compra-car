import Link from 'next/link';
import { notFound } from 'next/navigation';
import { CanonicalIdentitySupabaseAdapter } from '@compra-car/adapter-supabase';
import { requireFeatureIdentity23C } from '@/auth/account-tier-server';
import { createPrivilegedAdminClient } from '@/auth/admin-client';
import { MmvResolutionControls } from '@/components/admin/mmv-resolution-controls';
import { CanonicalModelReview } from '@/components/admin/canonical-model-review';

export const dynamic = 'force-dynamic';
export default async function CanonicalModelsPage() {
  if (process.env.APP_ENV !== 'qa') notFound();
  await requireFeatureIdentity23C('vehicle-administration', 'write');
  const data = await new CanonicalIdentitySupabaseAdapter(createPrivilegedAdminClient()).registry();
  return (
    <main className="mx-auto max-w-5xl space-y-5 p-4">
      <Link className="ui-button ui-button--ghost" href="/admin/products">
        Voltar ao cadastro
      </Link>
      <h1 className="text-xl font-semibold">Modelos e identidades</h1>
      <p className="text-sm">
        Um modelo pode existir antes de suas versões comerciais e anos-modelo.
      </p>
      <section className="ui-surface p-4">
        <h2 className="font-semibold">Modelos reconhecidos</h2>
        <ul className="mt-3 grid gap-3 sm:grid-cols-2">
          {data.models.map((m) => (
            <li key={m.id}>
              <p>
                {m.brand} · {m.model}
              </p>
              <p className="text-xs text-text-secondary">
                Modelo reconhecido · {m.commercialVersions} versões comerciais · {m.confirmedYears}{' '}
                anos-modelo confirmados
              </p>
              <CanonicalModelReview id={m.id} />
            </li>
          ))}
        </ul>
      </section>
      <section className="space-y-3">
        <h2 className="font-semibold">Modelos observados pelo Watcher</h2>
        {data.pendingModels.length ? (
          data.pendingModels.map((m) => (
            <article key={m.id} className="ui-surface p-3">
              <MmvResolutionControls findingId={m.id} />
            </article>
          ))
        ) : (
          <p className="text-sm">Nenhuma observação aguardando decisão.</p>
        )}
      </section>
    </main>
  );
}
