'use client';

import { useId, useRef, type ReactNode } from 'react';

export function FlightReadDrawer({
  label,
  title,
  children,
}: {
  label: string;
  title: string;
  children: ReactNode;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const heading = useId();
  return (
    <>
      <button
        type="button"
        className="text-left font-medium underline underline-offset-2"
        onClick={() => dialog.current?.showModal()}
      >
        {label}
      </button>
      <dialog
        ref={dialog}
        aria-labelledby={heading}
        style={{
          inset: '0 0 0 auto',
          margin: 0,
          width: 'min(100vw,36rem)',
          maxWidth: '100vw',
          height: '100dvh',
          maxHeight: '100dvh',
          whiteSpace: 'normal',
          textAlign: 'left',
        }}
        className="fixed inset-y-0 right-0 left-auto m-0 h-dvh max-h-dvh w-full max-w-xl overflow-y-auto border-l border-border bg-surface p-5 text-text-primary shadow-xl backdrop:bg-black/40 sm:p-7"
      >
        <header className="flex items-start justify-between gap-4 border-b border-border pb-3">
          <h2 id={heading} className="text-lg font-semibold">
            {title}
          </h2>
          <button
            type="button"
            className="ui-button ui-button--secondary ui-button--action"
            onClick={() => dialog.current?.close()}
          >
            Fechar
          </button>
        </header>
        <div className="mt-4 space-y-3 text-sm">{children}</div>
      </dialog>
    </>
  );
}
