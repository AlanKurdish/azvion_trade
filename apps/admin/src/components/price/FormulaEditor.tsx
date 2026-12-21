import { useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { formatPrice } from '../../lib/gold';
import { FORMULA_MAX_LENGTH, FormulaError, formulaPrice, parseFormula, type PriceFormula, type Quote } from '../../lib/priceFormula';
import LiveDot from './LiveDot';

interface Props {
  value: string;
  onChange: (formula: string) => void;
  /** The live price the formula works on, or null while there is none. */
  quote: Quote | null;
  /** Shown after the result. */
  currency?: string;
  /** How the result becomes a price. */
  priceOf?: (formula: PriceFormula, quote: Quote) => number | null;
  /** Whether a formula without ask or bid is fine, and what an empty one means. */
  optional?: { emptyHint: string };
}

const KEYS = [
  { label: '×', insert: '*' },
  { label: '÷', insert: '/' },
  { label: '+', insert: '+' },
  { label: '−', insert: '-' },
  { label: '(', insert: '(' },
  { label: ')', insert: ')' },
];
const keyBtn = 'h-8 min-w-8 px-2 rounded border border-[#334155] bg-[#0f172a] text-sm text-gray-200 hover:border-[#D4AF37] hover:text-white';

/** The formula box, buttons for ask, bid and the operations, and the price it gives right now. */
export default function FormulaEditor({ value, onChange, quote, currency = '', priceOf = formulaPrice, optional }: Props) {
  const { t } = useTranslation();
  const box = useRef<HTMLInputElement>(null);

  const insert = (text: string) => {
    const el = box.current;
    const from = el?.selectionStart ?? value.length;
    const to = el?.selectionEnd ?? value.length;
    const next = value.slice(0, from) + text + value.slice(to);
    if (next.length > FORMULA_MAX_LENGTH) return;
    onChange(next);
    // After React has written the new value
    requestAnimationFrame(() => {
      el?.focus();
      el?.setSelectionRange(from + text.length, from + text.length);
    });
  };

  let result: { kind: 'hint' | 'error' | 'price'; text: string };
  try {
    const formula = parseFormula(value);
    const price = quote && priceOf(formula, quote);
    if (!formula.usesPrice && !optional) result = { kind: 'error', text: t('priceFormula.needsPrice') };
    else if (!quote) result = { kind: 'hint', text: t('priceFormula.noQuote') };
    else if (price === null) result = { kind: 'error', text: t('priceFormula.notAPrice') };
    else result = { kind: 'price', text: `${formatPrice(price)} ${currency}`.trim() };
  } catch (e) {
    if (!(e instanceof FormulaError)) throw e;
    result = e.problem === 'empty'
      ? { kind: 'hint', text: optional?.emptyHint ?? t('priceFormula.problems.empty') }
      : { kind: 'error', text: t(`priceFormula.problems.${e.problem}`, { near: e.near }) };
  }

  return (
    <div>
      <input
        ref={box}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        maxLength={FORMULA_MAX_LENGTH}
        dir="ltr"
        spellCheck={false}
        autoComplete="off"
        placeholder="ask*32.154/24*21/200"
        aria-label={t('priceFormula.formula')}
        aria-invalid={result.kind === 'error'}
        className={`w-full px-3 py-2 bg-[#0f172a] border rounded text-sm text-white font-mono focus:outline-none ${
          result.kind === 'error' ? 'border-red-500' : 'border-[#334155] focus:border-[#D4AF37]'
        }`}
      />
      <div dir="ltr" className="flex flex-wrap gap-1.5 mt-2">
        {(['ask', 'bid'] as const).map((name) => (
          <button key={name} type="button" onClick={() => insert(name)} className={`${keyBtn} font-mono`}>
            <span className="text-[#D4AF37] font-semibold">{name}</span>
            {quote && <span className="ms-1.5 text-xs text-gray-400 tabular-nums">{quote[name]}</span>}
          </button>
        ))}
        {KEYS.map((k) => (
          <button key={k.label} type="button" onClick={() => insert(k.insert)} className={keyBtn}>{k.label}</button>
        ))}
      </div>
      <div className="mt-2 min-h-5 text-xs" aria-live="off">
        {result.kind === 'price' ? (
          <p className="flex items-center gap-2 text-gray-400">
            <LiveDot />
            {t('priceFormula.priceNow')}
            <span dir="ltr" className="text-sm font-bold text-[#D4AF37] tabular-nums">{result.text}</span>
          </p>
        ) : (
          <p className={result.kind === 'error' ? 'text-red-400' : 'text-gray-500'}>{result.text}</p>
        )}
      </div>
    </div>
  );
}
