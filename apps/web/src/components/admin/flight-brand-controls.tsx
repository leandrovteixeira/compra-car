'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import type { FlightPolicy, createFlightControlAdapter } from '@compra-car/adapter-supabase';
import { setFlightSwitch } from '@/application/admin/flight-switch-actions';

type Brand = Awaited<
  ReturnType<ReturnType<typeof createFlightControlAdapter>['readBrands']>
>[number];
export function FlightBrandControls({
  brands,
  policy,
  editable,
}: {
  brands: Brand[] | null;
  policy: FlightPolicy | null;
  editable: boolean;
}) {
  const router = useRouter();
  const [pending, startTransition] = useTransition();
  const [message, setMessage] = useState('');
  const settings = (policy?.profiles.brandControls ?? {}) as Record<string, { enabled?: boolean }>;
  return (
    <section className="space-y-3" aria-label="Marcas">
      <h2 className="font-semibold">Marcas</h2>
      <p role="status">{message}</p>
      {!brands || !policy ? (
        <p>Configuração de marcas indisponível.</p>
      ) : (
        <ul className="divide-y divide-border">
          {brands.map((brand) => (
            <li key={brand.key} className="flex items-center justify-between gap-4 p-3">
              <span>{brand.name}</span>
              <span>{settings[brand.key]?.enabled ? 'ON' : 'OFF'}</span>
              <input
                type="checkbox"
                role="switch"
                aria-label={brand.name}
                checked={settings[brand.key]?.enabled === true}
                disabled={!editable || pending}
                onChange={(e) => {
                  const enabled = e.target.checked;
                  startTransition(async () => {
                    try {
                      const result = await setFlightSwitch({
                        kind: 'brand',
                        key: brand.key,
                        enabled,
                        expected: policy.version,
                      });
                      setMessage(
                        result.ok
                          ? 'Alteração salva.'
                          : 'Não foi possível salvar. Atualize e tente novamente.',
                      );
                    } catch {
                      setMessage('Não foi possível confirmar a gravação.');
                    }
                    router.refresh();
                  });
                }}
              />
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
