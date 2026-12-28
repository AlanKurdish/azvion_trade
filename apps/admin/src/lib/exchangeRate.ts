import { useEffect, useState } from 'react';
import api from './api';

/** GET/PUT /settings/exchange-rate */
export interface ExchangeRate {
  /** Dinars for 1 dollar. */
  usdToIqd: number;
  /** When an admin last set it; null while it is the default. */
  updatedAt: string | null;
}

// What the server accepts. 161,500 is the rate of 100 dollars, not of one.
export const MIN_RATE = 500;
export const MAX_RATE = 10_000;

/** Parses a typed rate such as "1615", "1,615" or "1620.5"; null when the server would refuse it. */
export function parseRate(input: string): number | null {
  const v = input.trim().replace(/^(\d{1,3}),(?=\d{3}(\.|$))/, '$1');
  if (!/^\d+(\.\d{1,2})?$/.test(v)) return null;
  const n = Number(v);
  return n >= MIN_RATE && n <= MAX_RATE ? n : null;
}

/** The rate every price in dinars is worked out with; null until it is loaded. */
export function useExchangeRate(): number | null {
  const [rate, setRate] = useState<number | null>(null);
  useEffect(() => {
    api.get<ExchangeRate>('/settings/exchange-rate').then(({ data }) => setRate(data.usdToIqd)).catch(() => {});
  }, []);
  return rate;
}
