'use client';

import { useId } from 'react';

export function FlightBudgetScale({
  label,
  value,
  initialScale,
  unit,
}: {
  label: string;
  value: number | null;
  initialScale: number | null;
  unit: string;
}) {
  const id = useId();
  const maximum = value === null ? null : Math.max(1, value, initialScale ?? value);
  return (
    <div className="ui-surface space-y-3 p-4">
      <label className="ui-label" htmlFor={id}>
        {label}
      </label>
      {value === null ? (
        <p>Indisponível</p>
      ) : (
        <>
          <div className="flex items-center gap-2">
            <span>{unit}</span>
            <input id={id} type="number" readOnly value={value} className="ui-field" />
          </div>
          {maximum === null ? (
            <p className="text-xs text-text-secondary">
              Escala depende da elegibilidade paga verificada.
            </p>
          ) : (
            <>
              <input
                aria-label={label + ' — escala somente leitura'}
                type="range"
                min={0}
                max={maximum}
                step="any"
                value={value}
                disabled
                className="w-full"
              />
              <p className="text-xs text-text-secondary">
                {initialScale === null ? (
                  'Elegibilidade paga indisponível. Escala provisória pelo valor vigente.'
                ) : (
                  <>
                    Escala visual até {maximum} {unit}
                  </>
                )}
              </p>
            </>
          )}
        </>
      )}
    </div>
  );
}
