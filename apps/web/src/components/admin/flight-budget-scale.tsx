'use client';

import { useId, useState } from 'react';

export function FlightBudgetScale({
  label,
  value,
  initialScale,
  unit,
  name,
  editable = false,
}: {
  label: string;
  value: number | null;
  initialScale: number | null;
  unit: string;
  name?: string;
  editable?: boolean;
}) {
  const id = useId();
  const [draft, setDraft] = useState(value === null ? '' : String(value));
  const numeric = Number(draft);
  const shown = editable ? draft : (value ?? '');
  const hardMaximum = name
    ? (
        { monthUsd: 10, dayUsd: 1, agentDayUsd: 0.5, jobUsd: 0.5, globalSlots: 1 } as Record<
          string,
          number
        >
      )[name]
    : undefined;
  const maximum =
    value === null
      ? null
      : Math.min(
          hardMaximum ?? Infinity,
          Math.max(
            1,
            value,
            initialScale ?? value,
            editable && Number.isFinite(numeric) ? numeric : 0,
          ),
        );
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
            <input
              id={id}
              name={name}
              type="number"
              readOnly={!editable}
              required={editable}
              min={unit === 'jobs' ? 1 : 0.000001}
              max={hardMaximum}
              step={unit === 'jobs' ? 1 : 0.000001}
              value={shown}
              onChange={(event) => setDraft(event.target.value)}
              className="ui-field"
            />
          </div>
          {maximum === null ? (
            <p className="text-xs text-text-secondary">
              Escala depende da elegibilidade paga verificada.
            </p>
          ) : (
            <>
              <input
                aria-label={label + ' — escala'}
                type="range"
                min={unit === 'jobs' ? 1 : 0}
                max={maximum}
                step={unit === 'jobs' ? 1 : 0.000001}
                value={editable ? numeric || 0 : value}
                disabled={!editable}
                onChange={(event) => setDraft(event.target.value)}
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
