import { useTranslation } from 'react-i18next';
import { MAX_NOTE, type NoteDraft } from '../../lib/gold';

const FIELDS = [
  { key: 'noteEn', label: 'goldPrices.english', dir: 'ltr' },
  { key: 'noteAr', label: 'goldPrices.arabic', dir: 'rtl' },
  { key: 'noteCkb', label: 'goldPrices.kurdish', dir: 'rtl' },
] as const;

/** The text shown under a product in the app, in three languages. */
export default function NoteFields({ value, onChange }: { value: NoteDraft; onChange: (note: NoteDraft) => void }) {
  const { t } = useTranslation();
  return (
    <fieldset>
      <legend className="text-xs text-gray-400 mb-1">{t('goldPrices.note')}</legend>
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
        {FIELDS.map((f) => (
          <textarea
            key={f.key}
            value={value[f.key]}
            onChange={(e) => onChange({ ...value, [f.key]: e.target.value })}
            maxLength={MAX_NOTE}
            rows={3}
            dir={f.dir}
            aria-label={`${t('goldPrices.note')} (${t(f.label)})`}
            placeholder={t(f.label)}
            className="w-full px-3 py-2 bg-[#0f172a] border border-[#334155] rounded text-sm text-white resize-y focus:outline-none focus:border-[#D4AF37]"
          />
        ))}
      </div>
      <p className="text-xs text-gray-500 mt-1">{t('goldPrices.noteHelp')}</p>
    </fieldset>
  );
}
