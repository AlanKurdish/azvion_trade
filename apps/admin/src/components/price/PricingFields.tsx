import { useTranslation } from 'react-i18next';
import { Activity, Tag } from 'lucide-react';
import { ITEM_CURRENCIES, knownCurrency, type PriceMode, type PricingDraft } from '../../lib/gold';
import type { LiveQuotes } from '../../lib/liveQuotes';
import { FormulaError, listPrice, METAL_PAIRS, parseFormula, type Quote } from '../../lib/priceFormula';
import FormulaEditor from './FormulaEditor';

interface Props {
  value: PricingDraft;
  onChange: (value: PricingDraft) => void;
  quotes: LiveQuotes;
  /** What the item has now; none for a new one. The price is for switching to fixed while there is no live price. */
  saved?: { price: number; currency: string };
}

const MODES: { mode: PriceMode; icon: typeof Tag; label: string }[] = [
  { mode: 'FIXED', icon: Tag, label: 'priceFormula.fixed' },
  { mode: 'FORMULA', icon: Activity, label: 'priceFormula.live' },
];

function priceNow(formula: string, quote: Quote | undefined): number | null {
  try {
    return quote ? listPrice(parseFormula(formula), quote) : null;
  } catch (e) {
    if (e instanceof FormulaError) return null;
    throw e;
  }
}

/** How an item is priced: a typed price, or a formula on the live gold or silver price. */
export default function PricingFields({ value, onChange, quotes, saved }: Props) {
  const { t } = useTranslation();
  const quote = quotes.metals[value.pair];
  const currency = value.currency ?? saved?.currency ?? '';
  const currencyChanged = !!saved && !!value.currency && value.currency !== knownCurrency(saved.currency);

  const setMode = (mode: PriceMode) => {
    // A live price that becomes fixed starts from where it is now.
    const now = mode === 'FIXED' && value.price === '' ? (priceNow(value.formula, quote) ?? saved?.price) : null;
    onChange({ ...value, mode, price: now ? String(now) : value.price });
  };

  const segment = (on: boolean) =>
    `flex items-center justify-center gap-1.5 px-3 py-1.5 rounded text-xs font-semibold ${
      on ? 'bg-[#D4AF37] text-black' : 'text-gray-400 hover:text-white'
    }`;

  return (
    <div className="space-y-2.5">
      <div className="flex flex-wrap items-center gap-2">
        <div role="radiogroup" aria-label={t('goldPrices.price')} className="inline-flex bg-[#0f172a] border border-[#334155] rounded-lg p-0.5">
          {MODES.map(({ mode, icon: Icon, label }) => (
            <button
              key={mode}
              type="button"
              role="radio"
              aria-checked={value.mode === mode}
              onClick={() => setMode(mode)}
              className={segment(value.mode === mode)}
            >
              <Icon size={14} /> {t(label)}
            </button>
          ))}
        </div>
        {value.mode === 'FORMULA' && (
          <div role="radiogroup" aria-label={t('priceFormula.follows')} className="inline-flex bg-[#0f172a] border border-[#334155] rounded-lg p-0.5">
            {METAL_PAIRS.map((pair) => (
              <button
                key={pair}
                type="button"
                role="radio"
                aria-checked={value.pair === pair}
                onClick={() => onChange({ ...value, pair })}
                className={segment(value.pair === pair)}
              >
                {t(`priceFormula.metals.${pair}`)}
              </button>
            ))}
          </div>
        )}
        <div role="radiogroup" aria-label={t('goldPrices.itemCurrency')} dir="ltr" className="inline-flex bg-[#0f172a] border border-[#334155] rounded-lg p-0.5">
          {ITEM_CURRENCIES.map((c) => (
            <button
              key={c}
              type="button"
              role="radio"
              aria-checked={value.currency === c}
              onClick={() => onChange({ ...value, currency: c })}
              className={segment(value.currency === c)}
            >
              {c}
            </button>
          ))}
        </div>
      </div>

      {value.mode === 'FIXED' ? (
        <div className="flex items-center gap-2">
          <input
            type="number"
            min="0"
            step="0.01"
            value={value.price}
            onChange={(e) => onChange({ ...value, price: e.target.value })}
            dir="ltr"
            placeholder={`${t('goldPrices.price')} *`}
            aria-label={t('goldPrices.price')}
            className="w-full max-w-xs px-3 py-2 bg-[#0f172a] border border-[#334155] rounded text-sm text-white focus:outline-none focus:border-[#D4AF37]"
          />
          <span className="text-xs text-gray-400">{currency}</span>
        </div>
      ) : (
        <>
          <FormulaEditor
            value={value.formula}
            onChange={(formula) => onChange({ ...value, formula })}
            quote={quote ?? null}
            currency={currency}
            priceOf={listPrice}
          />
          <p className="text-xs text-gray-500">{t('priceFormula.help')}</p>
        </>
      )}
      {currencyChanged && (
        <p className="text-xs text-amber-400">
          {t(value.mode === 'FIXED' ? 'goldPrices.currencyCheckPrice' : 'goldPrices.currencyCheckFormula', { currency: value.currency })}
        </p>
      )}
    </div>
  );
}
