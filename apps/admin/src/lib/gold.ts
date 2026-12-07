/** Types and helpers for the admin's gold prices page. */

export const GOLD_UNITS = ['GRAM', 'MITHQAL', 'OUNCE', 'KG', 'PIECE'] as const;
export type GoldUnit = (typeof GOLD_UNITS)[number];

export const GOLD_LANGS = ['en', 'ar', 'ckb'] as const;
export type GoldLang = (typeof GOLD_LANGS)[number];

export const MAX_PRICE = 1_000_000_000;
export const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
export const IMAGE_MAX_BYTES = 5 * 1024 * 1024;

export interface GoldNames {
  nameEn: string;
  nameAr: string | null;
  nameCkb: string | null;
}

export interface GoldItem extends GoldNames {
  id: string;
  price: number;
  /** Product picture for the app's card, or null. */
  imageUrl: string | null;
  isActive: boolean;
  order: number;
  updatedAt: string;
}

export interface GoldGroup extends GoldNames {
  id: string;
  unit: GoldUnit;
  isActive: boolean;
  order: number;
  items: GoldItem[];
}

export interface GoldAdminView {
  imageUrl: string | null;
  currency: string;
  updatedAt: string | null;
  groups: GoldGroup[];
}

/** Parses a typed price: >= 0, at most 2 decimals, at most MAX_PRICE. Null when invalid. */
export function parsePrice(input: string): number | null {
  const v = input.trim();
  if (!/^\d+(\.\d{1,2})?$/.test(v)) return null;
  const n = Number(v);
  return n <= MAX_PRICE ? n : null;
}

/** "1,250,000" or "85.50", the way the app shows prices. */
export function formatPrice(n: number): string {
  const digits = Number.isInteger(n) ? 0 : 2;
  return n.toLocaleString('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits });
}

/** What the app shows: active groups with their active items, and no empty groups. */
export function visibleGroups(groups: GoldGroup[]): GoldGroup[] {
  return groups
    .filter((g) => g.isActive)
    .map((g) => ({ ...g, items: g.items.filter((i) => i.isActive) }))
    .filter((g) => g.items.length > 0);
}

/** "21K" from a group name such as "Gold 21K", for the drawn bar when a price has no picture. */
export function karatOf(name: string): string | null {
  const m = /(\d{1,2})\s*(?:k|kt|karat)(?![a-z])/i.exec(name) ?? /(?:^|\D)(24|22|21|18|14)(?!\d)/.exec(name);
  return m ? `${m[1]}K` : null;
}

/** The name in `lang`, falling back to English like the app does. */
export function nameIn(x: GoldNames, lang: GoldLang): string {
  if (lang === 'ar') return x.nameAr || x.nameEn;
  if (lang === 'ckb') return x.nameCkb || x.nameEn;
  return x.nameEn;
}

/** Moves the element at `index` one place up (-1) or down (+1); returns the new id order. */
export function moveId(ids: string[], index: number, dir: -1 | 1): string[] {
  const next = [...ids];
  const target = index + dir;
  if (target < 0 || target >= next.length) return next;
  [next[index], next[target]] = [next[target], next[index]];
  return next;
}
