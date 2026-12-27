'use client';
import { useState } from 'react';
import { MmvResolutionControls } from './mmv-resolution-controls';
export function CanonicalModelReview({ id }: { readonly id: string }) {
  const [open, setOpen] = useState(false);
  return (
    <div>
      <button
        className="ui-button ui-button--secondary"
        type="button"
        onClick={() => setOpen((v) => !v)}
      >
        {open ? 'Fechar revisão' : 'Revisar versões'}
      </button>
      {open ? <MmvResolutionControls findingId={id} /> : null}
    </div>
  );
}
