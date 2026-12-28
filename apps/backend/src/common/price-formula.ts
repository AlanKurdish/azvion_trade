/**
 * Price formulas the admin writes, e.g. `ask*32.154/24*21/200` or `(ask+bid)/2 + 5`:
 * numbers, `ask`, `bid`, + - * / and parentheses.
 *
 * The admin panel previews formulas with its own copy, apps/admin/src/lib/priceFormula.ts.
 * Keep the two the same: price-formula.spec.ts runs its cases against both.
 */

/** The metals a price can follow. The broker may add a suffix, e.g. XAUUSD.ecn. */
export const METAL_PAIRS = ['XAUUSD', 'XAGUSD'] as const;
export type MetalPair = (typeof METAL_PAIRS)[number];
export const isMetalPair = (v: unknown): v is MetalPair => METAL_PAIRS.includes(v as MetalPair);

export const FORMULA_MAX_LENGTH = 500;
/** The most a price can be; the same limit as a typed price. */
export const MAX_PRICE = 1_000_000_000;

export interface Quote {
  bid: number;
  ask: number;
}

export type FormulaProblem = 'empty' | 'tooLong' | 'unknown' | 'missingOperator' | 'incomplete';

export class FormulaError extends Error {
  constructor(
    readonly problem: FormulaProblem,
    /** The part of the formula that is wrong, when there is one. */
    readonly near = '',
  ) {
    super(FormulaError.text(problem, near));
  }

  private static text(problem: FormulaProblem, near: string): string {
    switch (problem) {
      case 'empty':
        return 'Write a formula, e.g. ask*2.5';
      case 'tooLong':
        return `The formula is longer than ${FORMULA_MAX_LENGTH} characters`;
      case 'unknown':
        return `"${near}" is not allowed in a formula. Use numbers, ask, bid, + - * / and parentheses.`;
      case 'missingOperator':
        return `An operation is missing before "${near}" in the formula, e.g. ask*1000 and not ask1000`;
      case 'incomplete':
        return near
          ? `The formula is not complete at "${near}"`
          : 'The formula is not complete';
    }
  }
}

export interface PriceFormula {
  /** False for a formula of plain numbers, whose result never moves. */
  usesPrice: boolean;
  /** The result, or null when it is not a number (e.g. a division by zero). */
  evaluate(quote: Quote): number | null;
}

/**
 * The same formula in plain characters, for the custom currencies: trades price them with an
 * older evaluator that knows only * / - and reads 010 as 8.
 */
export function tidyFormula(text: string): string {
  return text
    .trim()
    .replace(/×/g, '*')
    .replace(/÷/g, '/')
    .replace(/−/g, '-')
    .replace(/(?<![\d.])0+(?=\d)/g, '');
}

type Node = (q: Quote) => number;

function tokenize(text: string): string[] {
  const tokens: string[] = [];
  const rest = text.replace(/×/g, '*').replace(/÷/g, '/').replace(/−/g, '-');
  const next = /\s*(?:(\d+(?:\.\d*)?|\.\d+)|([a-z]+)|([-+*/()]))/iy;
  while (next.lastIndex < rest.length) {
    const at = next.lastIndex;
    const m = next.exec(rest);
    if (!m) {
      const bad = rest.slice(at).trim();
      if (!bad) break; // only spaces were left
      throw new FormulaError('unknown', [...bad][0]);
    }
    const word = m[2]?.toLowerCase();
    if (word && word !== 'ask' && word !== 'bid') throw new FormulaError('unknown', m[2]);
    tokens.push(word ?? m[1] ?? m[3]);
  }
  return tokens;
}

/** Reads a formula, or throws a FormulaError that says what is wrong with it. */
export function parseFormula(text: string): PriceFormula {
  if (text.length > FORMULA_MAX_LENGTH) throw new FormulaError('tooLong');
  const tokens = tokenize(text);
  if (tokens.length === 0) throw new FormulaError('empty');
  let i = 0;

  const sum = (): Node => {
    let left = product();
    while (tokens[i] === '+' || tokens[i] === '-') {
      const op = tokens[i++];
      const a = left;
      const b = product();
      left = op === '+' ? (q) => a(q) + b(q) : (q) => a(q) - b(q);
    }
    return left;
  };
  const product = (): Node => {
    let left = value();
    while (tokens[i] === '*' || tokens[i] === '/') {
      const op = tokens[i++];
      const a = left;
      const b = value();
      left = op === '*' ? (q) => a(q) * b(q) : (q) => a(q) / b(q);
    }
    return left;
  };
  const value = (): Node => {
    const t = tokens[i++];
    if (t === undefined) throw new FormulaError('incomplete');
    if (t === '-') {
      if (tokens[i - 2] === '-') throw new FormulaError('incomplete', '-'); // "5--ask"
      const v = value();
      return (q) => -v(q);
    }
    if (t === '(') {
      const v = sum();
      if (tokens[i] === undefined) throw new FormulaError('incomplete');
      if (tokens[i] !== ')') throw new FormulaError('missingOperator', tokens[i]);
      i++;
      return v;
    }
    if (t === 'ask') return (q) => q.ask;
    if (t === 'bid') return (q) => q.bid;
    if (/^[\d.]/.test(t)) {
      const n = Number(t);
      return () => n;
    }
    throw new FormulaError('incomplete', t);
  };

  const root = sum();
  if (i < tokens.length) {
    throw new FormulaError(tokens[i] === ')' ? 'incomplete' : 'missingOperator', tokens[i]);
  }
  return {
    usesPrice: tokens.includes('ask') || tokens.includes('bid'),
    evaluate: (quote) => {
      const n = root(quote);
      return Number.isFinite(n) ? n : null;
    },
  };
}

/** A formula's result as a price: 2 decimals, above 0 and at most MAX_PRICE. Null when it is not one. */
export function formulaPrice(formula: PriceFormula, quote: Quote): number | null {
  const n = formula.evaluate(quote);
  if (n === null) return null;
  const price = Math.round(n * 100) / 100;
  return price > 0 && price <= MAX_PRICE ? price : null;
}

/** A formula's result as shown on the gold page: big prices (dinars) without decimals. */
export function listPrice(formula: PriceFormula, quote: Quote): number | null {
  const price = formulaPrice(formula, quote);
  return price !== null && price >= 10_000 ? Math.round(price) : price;
}
