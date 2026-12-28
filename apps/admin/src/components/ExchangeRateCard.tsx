import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Banknote } from 'lucide-react';
import api from '../lib/api';
import { apiErrorMessage } from '../lib/apiError';
import { MAX_RATE, MIN_RATE, parseRate, type ExchangeRate } from '../lib/exchangeRate';
import { formatPrice } from '../lib/gold';

/** The price of the dollar, which the admin sets each day: every price in dinars follows it. */
export default function ExchangeRateCard() {
  const { t, i18n } = useTranslation();
  const [saved, setSaved] = useState<ExchangeRate | null>(null);
  const [text, setText] = useState('');
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [justSaved, setJustSaved] = useState(false);

  useEffect(() => {
    api
      .get<ExchangeRate>('/settings/exchange-rate')
      .then(({ data }) => {
        setSaved(data);
        setText(String(data.usdToIqd));
      })
      .catch((err) => setError(apiErrorMessage(err, t('exchangeRate.loadFailed'))));
  }, [t]);

  const rate = parseRate(text);
  const invalid = saved !== null && rate === null;

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    if (rate === null) return;
    setSaving(true);
    setError('');
    try {
      const { data } = await api.put<ExchangeRate>('/settings/exchange-rate', { usdToIqd: rate });
      setSaved(data);
      setText(String(data.usdToIqd));
      setJustSaved(true);
    } catch (err) {
      setError(apiErrorMessage(err, t('exchangeRate.saveFailed')));
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="bg-[#1e293b] p-6 rounded-xl border border-[#D4AF37]/50">
      <h3 className="text-lg font-semibold mb-1 flex items-center gap-2">
        <Banknote size={18} className="text-[#D4AF37]" />
        {t('exchangeRate.title')}
      </h3>
      <p className="text-sm text-gray-400 mb-4">{t('exchangeRate.help')}</p>

      <form onSubmit={save} className="flex flex-wrap items-center gap-3">
        <div dir="ltr" className="flex items-center gap-3">
          <label htmlFor="usdToIqd" className="text-xl font-bold">$1 =</label>
          <input
            id="usdToIqd"
            inputMode="decimal"
            autoComplete="off"
            value={text}
            disabled={!saved}
            onChange={(e) => { setText(e.target.value); setJustSaved(false); }}
            aria-invalid={invalid}
            className={`w-36 px-3 py-2.5 bg-[#0f172a] border rounded-lg text-white text-xl font-bold tabular-nums outline-none ${
              invalid ? 'border-red-500' : 'border-[#334155] focus:border-[#D4AF37]'
            }`}
          />
          <span className="text-xl font-bold">IQD</span>
        </div>
        <button
          type="submit"
          disabled={saving || rate === null || rate === saved?.usdToIqd}
          className="px-6 py-2.5 bg-[#D4AF37] text-black rounded-lg font-semibold disabled:opacity-50"
        >
          {t('settings.save')}
        </button>
        {justSaved && <span className="text-green-400 text-sm">{t('exchangeRate.saved')}</span>}
      </form>

      <div className="mt-3 text-sm text-gray-400 flex flex-wrap gap-x-6 gap-y-1">
        {invalid && <span className="text-red-400">{t('exchangeRate.invalid', { min: MIN_RATE, max: MAX_RATE })}</span>}
        {rate !== null && <span dir="ltr" className="tabular-nums">$100 = {formatPrice(rate * 100)} IQD</span>}
        {saved && (
          <span>
            {saved.updatedAt
              ? t('exchangeRate.changedAt', { date: new Date(saved.updatedAt).toLocaleString(i18n.language === 'en' ? 'en-GB' : i18n.language) })
              : t('exchangeRate.isDefault')}
          </span>
        )}
      </div>
      {error && <p className="mt-3 text-sm text-red-400">{error}</p>}
    </div>
  );
}
