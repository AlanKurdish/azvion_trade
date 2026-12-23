import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { X } from 'lucide-react';
import { GOLD_UNITS, pricingBody, pricingProblem, type GoldUnit, type NoteDraft, type PricingDraft } from '../../lib/gold';
import type { LiveQuotes } from '../../lib/liveQuotes';
import PricingFields from '../price/PricingFields';
import NoteFields from './NoteFields';

export interface GoldNamesValues {
  nameEn: string;
  nameAr: string;
  nameCkb: string;
  unit: GoldUnit;
  isActive: boolean;
  /** Items only: how the price is made. */
  pricing?: PricingDraft;
  /** Items only: the text under the product. */
  note?: NoteDraft;
}

interface Props {
  title: string;
  initial: GoldNamesValues;
  /** Groups have a unit; prices do not. */
  withUnit: boolean;
  /** What the price fields need, when `initial` has a pricing. */
  live?: { quotes: LiveQuotes; saved: { price: number; currency: string } };
  submitLabel: string;
  onClose: () => void;
  /** Resolves to an error message, or null when saved. */
  onSubmit: (values: GoldNamesValues) => Promise<string | null>;
}

const inputClass = 'w-full px-3 py-2 bg-[#0f172a] border border-[#334155] rounded text-sm text-white focus:outline-none focus:border-[#D4AF37]';

/** Create or edit the three names (and unit / price / text / active) of a group or an item. */
export default function GoldNamesModal({ title, initial, withUnit, live, submitLabel, onClose, onSubmit }: Props) {
  const { t } = useTranslation();
  const [form, setForm] = useState(initial);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    const values = { ...form, nameEn: form.nameEn.trim(), nameAr: form.nameAr.trim(), nameCkb: form.nameCkb.trim() };
    if (!values.nameEn) {
      setError(t('goldPrices.nameEnRequired'));
      return;
    }
    const priced = values.pricing && pricingBody(values.pricing);
    if (priced && 'problem' in priced) {
      setError(pricingProblem(t, priced.problem, priced.near));
      return;
    }
    setSaving(true);
    setError('');
    const err = await onSubmit(values);
    setSaving(false);
    if (err) setError(err);
    else onClose();
  };

  return (
    <div className="fixed inset-0 bg-black/60 flex items-center justify-center z-50 p-4" onClick={onClose}>
      <div className="bg-[#1e293b] p-6 rounded-xl border border-[#334155] w-full max-w-lg max-h-full overflow-y-auto" onClick={(e) => e.stopPropagation()}>
        <div className="flex items-center justify-between mb-4">
          <h3 className="text-xl font-bold">{title}</h3>
          <button onClick={onClose} className="text-gray-400 hover:text-white" title={t('goldPrices.close')}><X size={20} /></button>
        </div>
        {error && (
          <div className="mb-4 p-3 bg-red-500/20 border border-red-500/30 rounded-lg text-red-400 text-sm">{error}</div>
        )}
        <form onSubmit={submit} className="space-y-3">
          <div>
            <label className="block text-xs text-gray-400 mb-1">{t('goldPrices.nameEn')} *</label>
            <input
              autoFocus
              value={form.nameEn}
              onChange={(e) => setForm({ ...form, nameEn: e.target.value })}
              maxLength={100}
              dir="ltr"
              placeholder={withUnit ? t('goldPrices.groupNamePlaceholder') : t('goldPrices.itemNamePlaceholder')}
              className={inputClass}
            />
          </div>
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="block text-xs text-gray-400 mb-1">{t('goldPrices.nameAr')}</label>
              <input
                value={form.nameAr}
                onChange={(e) => setForm({ ...form, nameAr: e.target.value })}
                maxLength={100}
                dir="rtl"
                className={inputClass}
              />
            </div>
            <div>
              <label className="block text-xs text-gray-400 mb-1">{t('goldPrices.nameCkb')}</label>
              <input
                value={form.nameCkb}
                onChange={(e) => setForm({ ...form, nameCkb: e.target.value })}
                maxLength={100}
                dir="rtl"
                className={inputClass}
              />
            </div>
          </div>
          <p className="text-xs text-gray-500">{t('goldPrices.namesFallback')}</p>
          {withUnit && (
            <div>
              <label className="block text-xs text-gray-400 mb-1">{t('goldPrices.unit')}</label>
              <select
                value={form.unit}
                onChange={(e) => setForm({ ...form, unit: e.target.value as GoldUnit })}
                className={inputClass}
              >
                {GOLD_UNITS.map((u) => (
                  <option key={u} value={u}>{t(`goldPrices.units.${u}`)}</option>
                ))}
              </select>
              <p className="text-xs text-gray-500 mt-1">{t('goldPrices.unitHelp')}</p>
            </div>
          )}
          {form.pricing && live && (
            <div>
              <p className="text-xs text-gray-400 mb-1">{t('goldPrices.price')} *</p>
              <PricingFields
                value={form.pricing}
                onChange={(pricing) => setForm((prev) => ({ ...prev, pricing }))}
                quotes={live.quotes}
                saved={live.saved}
              />
            </div>
          )}
          {form.note && <NoteFields value={form.note} onChange={(note) => setForm((prev) => ({ ...prev, note }))} />}
          <label className="flex items-center gap-2 text-sm text-gray-300 cursor-pointer">
            <input
              type="checkbox"
              checked={form.isActive}
              onChange={(e) => setForm({ ...form, isActive: e.target.checked })}
              className="w-4 h-4 accent-[#D4AF37]"
            />
            {t('goldPrices.activeVisible')}
          </label>
          <div className="flex gap-3 pt-2">
            <button type="button" onClick={onClose} className="flex-1 py-2 border border-[#334155] rounded-lg text-gray-300 hover:bg-white/5">
              {t('goldPrices.cancel')}
            </button>
            <button type="submit" disabled={saving} className="flex-1 py-2 bg-[#D4AF37] text-black rounded-lg font-semibold hover:bg-[#c4a030] disabled:opacity-50">
              {saving ? t('goldPrices.saving') : submitLabel}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
