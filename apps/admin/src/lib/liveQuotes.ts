import { useCallback, useEffect, useRef, useState } from 'react';
import { ADMIN_PRICES, useAdminEvent } from './adminEvents';
import type { MetalPair, Quote } from './priceFormula';

/** One entry of the socket's `admin:prices`. `pair` marks gold and silver, whatever the broker calls them. */
export interface AdminPrice extends Quote {
  symbol: string;
  pair?: MetalPair;
}

export interface LiveQuotes {
  /** Gold and silver, or missing while there is no live price. */
  metals: Partial<Record<MetalPair, AdminPrice>>;
  bySymbol: Record<string, AdminPrice>;
}

const NONE: LiveQuotes = { metals: {}, bySymbol: {} };
/** Without news for this long a quote is no longer live (MetaTrader is disconnected). */
const FRESH_MS = 30_000;

/** The live bid and ask of every streamed symbol, refreshed once a second. */
export function useLiveQuotes(): LiveQuotes {
  const [quotes, setQuotes] = useState(NONE);
  const heard = useRef(new Map<string, { price: AdminPrice; at: number }>());

  useAdminEvent<AdminPrice[]>(ADMIN_PRICES, useCallback((prices) => {
    const at = Date.now();
    // The broker sends 0 for a symbol that has no price yet.
    for (const p of prices) if (p.bid > 0 && p.ask > 0) heard.current.set(p.symbol, { price: p, at });
  }, []));

  useEffect(() => {
    let shown = '';
    const refresh = () => {
      const now = Date.now();
      const next: LiveQuotes = { metals: {}, bySymbol: {} };
      for (const { price, at } of heard.current.values()) {
        if (now - at > FRESH_MS) continue;
        next.bySymbol[price.symbol] = price;
        if (price.pair) next.metals[price.pair] = price;
      }
      const key = Object.values(next.bySymbol).map((p) => `${p.symbol}:${p.bid}:${p.ask}`).join();
      if (key === shown) return;
      shown = key;
      setQuotes(next);
    };
    const timer = setInterval(refresh, 1000);
    // The first price shows as soon as it is there, not up to a second later.
    const first = setTimeout(refresh, 400);
    return () => { clearInterval(timer); clearTimeout(first); };
  }, []);

  return quotes;
}
