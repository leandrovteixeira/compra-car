'use client';
import Image from 'next/image';

import Link from 'next/link';
import { useEffect, useRef, useState } from 'react';
import { getAccountMenuItems } from './account-menu-policy';
import type { AccountTier } from '@/auth/entitlements-23c';
import { LogoutControl } from './logout-control';
import { PwaInstallInstructions } from './pwa-install-instructions';
import { canOfferPwaInstall, usePwaInstall } from './use-pwa-install';

interface MenuLink {
  readonly href: string;
  readonly label: string;
}

const itemClass =
  'touch-target mt-1 flex min-h-8 w-full items-center rounded-md px-2 text-left text-[0.8125rem] font-medium text-text-secondary hover:bg-surface-muted hover:text-text-primary';

export function UserMenu({
  displayName,
  logoutAction,
  roleLabel,
  navigationLinks = [],
  showInvite = false,
  sidebar = false,
  tier = 'admin',
}: {
  readonly displayName: string;
  readonly logoutAction: () => Promise<never>;
  readonly roleLabel: string;
  readonly navigationLinks?: readonly MenuLink[];
  readonly showInvite?: boolean;
  readonly sidebar?: boolean;
  readonly tier?: AccountTier;
}) {
  const menu = useRef<HTMLDetailsElement>(null);
  const { availability, requestNativeInstall } = usePwaInstall({ desktopManual: true });
  const [requestingInstall, setRequestingInstall] = useState(false);
  const [showInstallInstructions, setShowInstallInstructions] = useState(false);
  const canInstall = canOfferPwaInstall(availability);
  const manualInstall = availability === 'ios-manual' || availability === 'browser-manual';
  const instructionsId = 'user-menu-install-instructions';

  useEffect(() => {
    const outside = (event: PointerEvent) => {
      if (menu.current?.open && !menu.current.contains(event.target as Node)) {
        menu.current.removeAttribute('open');
      }
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') menu.current?.removeAttribute('open');
    };
    document.addEventListener('pointerdown', outside);
    document.addEventListener('keydown', escape);
    return () => {
      document.removeEventListener('pointerdown', outside);
      document.removeEventListener('keydown', escape);
    };
  }, []);

  const close = () => menu.current?.removeAttribute('open');
  const install = async () => {
    if (manualInstall) {
      setShowInstallInstructions((current) => !current);
      return;
    }
    setRequestingInstall(true);
    const result = await requestNativeInstall();
    setRequestingInstall(false);
    if (result === 'completed') close();
    else setShowInstallInstructions(true);
  };

  return (
    <details
      className={sidebar ? 'group relative w-full min-w-0' : 'group relative min-w-0 shrink-0'}
      ref={menu}
    >
      <summary
        aria-label={sidebar ? 'Conta' : 'Menu'}
        className={
          sidebar
            ? 'flex h-11 w-full cursor-pointer list-none items-center gap-3 rounded-md px-4 text-sm text-white/85 hover:bg-white/10'
            : 'ui-button ui-button--ghost ui-button--compact cursor-pointer list-none'
        }
      >
        {sidebar ? (
          <Image
            unoptimized
            loading="eager"
            width={16}
            height={16}
            alt=""
            src="/carboot/account2.svg"
            className="size-[22px] shrink-0"
          />
        ) : (
          <svg aria-hidden="true" className="size-4" fill="none" viewBox="0 0 16 16">
            <path
              d="M2.5 4h11M2.5 8h11M2.5 12h11"
              stroke="currentColor"
              strokeLinecap="round"
              strokeWidth="1.5"
            />
          </svg>
        )}
        <span>{sidebar ? 'Conta' : 'Menu'}</span>
        {sidebar ? (
          <span aria-hidden="true" className="ml-auto text-[#9ABCC8]">
            ⌃
          </span>
        ) : null}
      </summary>
      <section
        aria-label="Menu"
        className={
          sidebar
            ? 'absolute bottom-full left-0 z-50 mb-1 w-full rounded-md border border-white/15 bg-[#1A1D21] p-2 text-white shadow-xl'
            : 'absolute right-0 z-50 mt-2 w-64 rounded-lg border border-border bg-surface p-2 shadow-lg'
        }
      >
        <div className={sidebar ? 'hidden' : 'border-b border-border px-2 pb-2'}>
          <p className="truncate text-sm font-semibold">{displayName}</p>
          <p className="mt-0.5 text-xs text-text-muted">{roleLabel}</p>
        </div>

        {navigationLinks.length ? (
          <nav className="my-1 border-b border-border pb-1 lg:hidden">
            {navigationLinks.map((link) => (
              <Link className={itemClass} href={link.href} key={link.href} onClick={close}>
                {link.label}
              </Link>
            ))}
          </nav>
        ) : null}

        {getAccountMenuItems(tier).map((item) => (
          <Link
            key={item.href}
            className={`${sidebar ? 'flex min-h-10 items-center rounded-md px-3 text-sm text-white/85 hover:bg-white/10' : itemClass} ${item.highlight ? 'text-[#EF7732]' : ''}`}
            href={item.href}
            onClick={close}
          >
            {item.label}
          </Link>
        ))}
        {canInstall ? (
          <>
            <button
              className={
                sidebar
                  ? 'flex min-h-10 w-full items-center rounded-md px-3 text-sm hover:bg-white/10'
                  : itemClass
              }
              disabled={requestingInstall}
              onClick={install}
              type="button"
            >
              <span className="text-[#EF7732]">
                {requestingInstall ? 'Abrindo instalação…' : 'Instalar aplicativo'}
              </span>
            </button>
            {showInstallInstructions ? (
              <div className="px-1 py-1" role="status">
                <PwaInstallInstructions id={instructionsId} ios={availability === 'ios-manual'} />
              </div>
            ) : null}
          </>
        ) : null}

        {showInvite ? (
          <Link className={itemClass} href="/invite-requests" onClick={close}>
            Convidar
          </Link>
        ) : null}

        <LogoutControl
          action={logoutAction}
          className={
            sidebar
              ? 'flex min-h-10 w-full items-center rounded-md px-3 text-sm text-white/85 hover:bg-white/10'
              : itemClass
          }
        />
      </section>
    </details>
  );
}
