/** Types and helpers for the admin's gold prices page. */
import type { TFunction } from 'i18next';
import { FormulaError, listPrice, parseFormula, type FormulaProblem, type MetalPair } from './priceFormula';
import type { LiveQuotes } from './liveQuotes';

export const GOLD_UNITS = ['GRAM', 'MITHQAL', 'OUNCE', 'KG', 'PIECE'] as const;
export type GoldUnit = (typeof GOLD_UNITS)[number];

export const GOLD_LANGS = ['en', 'ar', 'ckb'] as const;
export type GoldLang = (typeof GOLD_LANGS)[number];

export const MAX_PRICE = 1_000_000_000;
export const IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
export const IMAGE_MAX_BYTES = 5 * 1024 * 1024;

/** FIXED: the price as typed. FORMULA: a formula applied to the live gold or silver price. */
export type PriceMode = 'FIXED' | 'FORMULA';

/** What a product's price can be in. */
export const ITEM_CURRENCIES = ['USD', 'IQD'] as const;
export type ItemCurrency = (typeof ITEM_CURRENCIES)[number];

/** The currency a typed page label such as "$" stands for, or null for any other text. */
export function knownCurrency(label: string): ItemCurrency | null {
  const v = label.trim().toUpperCase();
  if (v === 'USD' || v === '$') return 'USD';
  return v === 'IQD' || v === 'د.ع' ? 'IQD' : null;
}

/** A price being typed: both modes keep their text, so switching back and forth loses nothing. */
export interface PricingDraft {
  mode: PriceMode;
  price: string;
  pair: MetalPair;
  formula: string;
  /** Null: not chosen. */
  currency: ItemCurrency | null;
}

export const emptyPricing: PricingDraft = { mode: 'FIXED', price: '', pair: 'XAUUSD', formula: '', currency: null };

export interface GoldNames {
  nameEn: string;
  nameAr: string | null;
  nameCkb: string | null;
}

/** The text shown under a product, e.g. that its price follows the gold price. */
export interface GoldNote {
  noteEn: string | null;
  noteAr: string | null;
  noteCkb: string | null;
}

/** A note being typed. */
export type NoteDraft = { [K in keyof GoldNote]: string };

export const emptyNote: NoteDraft = { noteEn: '', noteAr: '', noteCkb: '' };

/** As long as the server accepts. */
export const MAX_NOTE = 300;

export interface GoldItem extends GoldNames, GoldNote {
  id: string;
  /** The fixed price, or the last price the formula gave (0: none yet, so the app does not show it). */
  price: number;
  /** USD or IQD, or the page's own text when the product has none of its own. */
  currency: string;
  priceMode: PriceMode;
  /** Kept while the price is fixed, to switch back to it. */
  pair: MetalPair | null;
  formula: string | null;
  /** Following the market right now. */
  isLive: boolean;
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
  /** For products without a currency of their own. */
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

export type PricingBody =
  | { priceMode: 'FIXED'; price: number }
  | { priceMode: 'FORMULA'; pair: MetalPair; formula: string };

/** What to send for a typed price, or why it cannot be sent. */
export function pricingBody(d: PricingDraft):
  | { body: PricingBody }
  | { problem: 'price' | 'needsPrice' | FormulaProblem; near?: string } {
  if (d.mode === 'FIXED') {
    const price = parsePrice(d.price);
    return price === null ? { problem: 'price' } : { body: { priceMode: 'FIXED', price } };
  }
  const formula = d.formula.trim();
  try {
    if (!parseFormula(formula).usesPrice) return { problem: 'needsPrice' };
  } catch (e) {
    if (e instanceof FormulaError) return { problem: e.problem, near: e.near };
    throw e;
  }
  return { body: { priceMode: 'FORMULA', pair: d.pair, formula } };
}

/** The translated text for a problem pricingBody or a FormulaError found. */
export function pricingProblem(t: TFunction, problem: 'price' | 'needsPrice' | FormulaProblem, near = ''): string {
  if (problem === 'price') return t('goldPrices.invalidPrice');
  if (problem === 'needsPrice') return t('priceFormula.needsPrice');
  return t(`priceFormula.problems.${problem}`, { near });
}

/** The view with every formula worked out at the live quotes, the way the app is seeing it. */
export function withLivePrices(view: GoldAdminView, quotes: LiveQuotes): GoldAdminView {
  const price = (item: GoldItem): GoldItem => {
    if (item.priceMode !== 'FORMULA') return item;
    const quote = item.pair ? quotes.metals[item.pair] : undefined;
    if (!quote) return { ...item, isLive: false };
    try {
      const now = listPrice(parseFormula(item.formula ?? ''), quote);
      return now === null ? { ...item, isLive: false } : { ...item, price: now, isLive: true };
    } catch {
      return { ...item, isLive: false };
    }
  };
  return { ...view, groups: view.groups.map((g) => ({ ...g, items: g.items.map(price) })) };
}

/** "1,250,000.00" or "85.50", the way the app shows prices: always two decimals. */
export function formatPrice(n: number): string {
  return n.toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

/** What the app shows: active groups with their active items, and no empty groups. */
export function visibleGroups(groups: GoldGroup[]): GoldGroup[] {
  return groups
    .filter((g) => g.isActive)
    // A formula that has not given a price yet has nothing to show.
    .map((g) => ({ ...g, items: g.items.filter((i) => i.isActive && (i.priceMode === 'FIXED' || i.price > 0)) }))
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

/** The note in `lang`, or in a language it was written in, like the app does. */
export function noteIn(x: GoldNote, lang: GoldLang): string | null {
  const own = { en: x.noteEn, ar: x.noteAr, ckb: x.noteCkb }[lang];
  return own || x.noteEn || x.noteCkb || x.noteAr || null;
}

/** Moves the element at `index` one place up (-1) or down (+1); returns the new id order. */
export function moveId(ids: string[], index: number, dir: -1 | 1): string[] {
  const next = [...ids];
  const target = index + dir;
  if (target < 0 || target >= next.length) return next;
  [next[index], next[target]] = [next[target], next[index]];
  return next;
}
