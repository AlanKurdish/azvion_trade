import { useEffect } from 'react';

/**
 * DashboardLayout owns the admin socket. It passes on the events pages care
 * about through this in-page bus, so a page never opens a second socket.
 */
export const WALLET_UPDATED = 'admin:wallet:updated';
/** The live bid and ask of every streamed symbol, about three times a second (see liveQuotes.ts). */
export const ADMIN_PRICES = 'admin:prices';

export interface WalletUpdatedDetail {
  id?: string;
  type?: string;
  status?: string;
}

const bus = new EventTarget();

export function emitAdminEvent(name: string, detail?: unknown) {
  bus.dispatchEvent(new CustomEvent(name, { detail }));
}

/** Calls `handler` each time the layout's socket receives `name`. Pass a stable handler (useCallback). */
export function useAdminEvent<T = unknown>(name: string, handler: (detail: T) => void) {
  useEffect(() => {
    const listener = (e: Event) => handler((e as CustomEvent<T>).detail);
    bus.addEventListener(name, listener);
    return () => bus.removeEventListener(name, listener);
  }, [name, handler]);
}
