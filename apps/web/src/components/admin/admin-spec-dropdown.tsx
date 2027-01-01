'use client';
import Image from 'next/image';

import { useEffect, useRef, useState, useId } from 'react';
import { createPortal } from 'react-dom';

interface Option {
  readonly value: string;
  readonly label: string;
  readonly icon?: 'spec_available' | 'spec_optional' | 'spec_not_available';
  readonly disabled?: boolean;
}
interface Props {
  readonly label: string;
  readonly value: string;
  readonly options: readonly Option[];
  readonly onChange: (value: string) => void;
}

export function AdminSpecDropdown({ label, value, options, onChange }: Props) {
  const [open, setOpen] = useState(false);
  const [placement, setPlacement] = useState({ left: 0, top: 0, width: 0, maxHeight: 220 });
  const ref = useRef<HTMLDivElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const menuId = useId();
  const selected = options.find((option) => option.value === value);

  useEffect(() => {
    if (!open) return;
    function position() {
      const bounds = ref.current?.getBoundingClientRect();
      if (!bounds) return;
      const scrollFrame = ref.current?.closest('[data-spec-scroll-frame]');
      const frame = scrollFrame?.getBoundingClientRect();
      const topLimit = Math.max(4, frame?.top ?? 4);
      const bottomLimit = Math.min(window.innerHeight - 4, frame?.bottom ?? window.innerHeight - 4);
      const below = Math.max(0, bottomLimit - bounds.bottom - 4);
      const above = Math.max(0, bounds.top - topLimit - 4);
      // Use the available space inside the specifications frame, not the full viewport.
      // Flip upward when the menu would be clipped by the frame's bottom edge.
      const idealHeight = Math.min(220, options.length * 40 + 8);
      const showBelow = below >= idealHeight || (below >= 120 && below >= above);
      const available = showBelow ? below : above;
      const maxHeight = Math.max(0, Math.min(idealHeight, available));
      setPlacement({
        left: bounds.left,
        top: showBelow ? bounds.bottom + 4 : bounds.top - maxHeight - 4,
        width: bounds.width,
        maxHeight,
      });
    }
    function onPointer(event: PointerEvent) {
      if (!(event.target instanceof Node)) return;
      if (!ref.current?.contains(event.target) && !menuRef.current?.contains(event.target))
        setOpen(false);
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === 'Escape') {
        setOpen(false);
        ref.current?.querySelector('button')?.focus();
      }
    }
    const onScroll = () => position();
    position();
    window.addEventListener('resize', position);
    window.addEventListener('scroll', onScroll, true);
    document.addEventListener('pointerdown', onPointer);
    document.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('resize', position);
      window.removeEventListener('scroll', onScroll, true);
      document.removeEventListener('pointerdown', onPointer);
      document.removeEventListener('keydown', onKey);
    };
  }, [open, options.length]);

  return (
    <div ref={ref} className="relative min-w-0 w-full">
      <button
        type="button"
        aria-label={label}
        aria-haspopup="listbox"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        onClick={() => setOpen((prev) => !prev)}
        className="flex h-9 w-full items-center justify-between gap-2 rounded-md border border-[#D6DEE3] bg-white px-3 text-left font-sans text-[13px] leading-tight font-normal text-[#1A1D21] focus-visible:outline-2 focus-visible:outline-[#9ABCC8]"
      >
        <span className="flex min-w-0 items-center gap-2">
          {selected?.icon && (
            <Image
              unoptimized
              loading="eager"
              width={16}
              height={16}
              src={`/carboot/${selected.icon}.svg`}
              alt=""
              aria-hidden="true"
              className="size-4 shrink-0"
            />
          )}
          <span className="truncate">{selected?.label ?? 'Indisponível'}</span>
        </span>
        <Image
          unoptimized
          loading="eager"
          width={16}
          height={16}
          alt=""
          src="/carboot/arrow-graphite.svg"
          className={`size-3.5 shrink-0 transition-transform ${open ? 'rotate-180' : ''}`}
        />
      </button>
      {open &&
        createPortal(
          <div
            id={menuId}
            ref={menuRef}
            role="listbox"
            aria-label={label}
            style={{
              position: 'fixed',
              left: placement.left,
              top: placement.top,
              width: placement.width,
              maxHeight: placement.maxHeight,
              zIndex: 9999,
            }}
            className="overflow-y-auto rounded-md border border-[#D6DEE3] bg-white py-1 shadow-xl"
          >
            {options.map((option) => (
              <button
                key={option.value}
                role="option"
                aria-selected={option.value === value}
                aria-disabled={option.disabled}
                disabled={option.disabled}
                type="button"
                onClick={() => {
                  onChange(option.value);
                  setOpen(false);
                }}
                className={`block min-h-9 w-full px-3 py-2 text-left font-sans text-[13px] leading-snug hover:bg-[#EAF1F4] disabled:cursor-not-allowed disabled:opacity-45 ${option.value === value ? 'bg-[#EAF1F4] font-medium text-[#1A1D21]' : 'text-[#526670]'}`}
              >
                <span className="flex items-center gap-2">
                  {option.icon && (
                    <Image
                      unoptimized
                      loading="eager"
                      width={16}
                      height={16}
                      src={`/carboot/${option.icon}.svg`}
                      alt=""
                      aria-hidden="true"
                      className="size-4 shrink-0"
                    />
                  )}
                  {option.label}
                </span>
              </button>
            ))}
          </div>,
          document.body,
        )}
    </div>
  );
}
