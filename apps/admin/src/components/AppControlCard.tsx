import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { AlertTriangle, Smartphone, Wrench } from 'lucide-react';
import api from '../lib/api';
import { apiErrorMessage } from '../lib/apiError';
import Toggle from './Toggle';

/** GET/PUT /settings/app-config */
interface AppConfig {
  androidVersion: string | null;
  iosVersion: string | null;
  forceUpdate: boolean;
  maintenance: boolean;
  maintenanceMessageEn: string;
  maintenanceMessageAr: string;
  maintenanceMessageCkb: string;
  androidStoreUrl: string;
  iosStoreUrl: string | null;
}

type Form = {
  androidVersion: string;
  iosVersion: string;
  forceUpdate: boolean;
  maintenance: boolean;
  maintenanceMessageEn: string;
  maintenanceMessageAr: string;
  maintenanceMessageCkb: string;
  androidStoreUrl: string;
  iosStoreUrl: string;
};

const VERSION = /^\d{1,4}(\.\d{1,4}){0,3}$/;

const toForm = (c: AppConfig): Form => ({
  androidVersion: c.androidVersion ?? '',
  iosVersion: c.iosVersion ?? '',
  forceUpdate: c.forceUpdate,
  maintenance: c.maintenance,
  maintenanceMessageEn: c.maintenanceMessageEn,
  maintenanceMessageAr: c.maintenanceMessageAr,
  maintenanceMessageCkb: c.maintenanceMessageCkb,
  androidStoreUrl: c.androidStoreUrl,
  iosStoreUrl: c.iosStoreUrl ?? '',
});

const input =
  'w-full px-3 py-2.5 bg-[#0f172a] border border-[#334155] rounded-lg text-white placeholder:text-gray-600 focus:border-[#D4AF37] outline-none';
const label = 'block text-xs font-medium text-gray-400 mb-1.5';

/**
 * Released app version per store, force update and maintenance mode. The app
 * runs with full trading only when its version is the one set here.
 */
export default function AppControlCard() {
  const { t } = useTranslation();
  const [saved, setSaved] = useState<Form | null>(null);
  const [form, setForm] = useState<Form | null>(null);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [justSaved, setJustSaved] = useState(false);

  useEffect(() => {
    api
      .get<AppConfig>('/settings/app-config')
      .then(({ data }) => {
        setSaved(toForm(data));
        setForm(toForm(data));
      })
      .catch((err) => setError(apiErrorMessage(err, t('appControl.loadFailed'))));
  }, [t]);

  if (!form || !saved) {
    return (
      <div className="bg-[#1e293b] p-6 rounded-xl border border-[#334155] text-sm text-gray-400">
        {error || t('common.loading')}
      </div>
    );
  }

  const set = <K extends keyof Form>(key: K, value: Form[K]) => {
    setForm({ ...form, [key]: value });
    setJustSaved(false);
  };
  const dirty = (Object.keys(form) as (keyof Form)[]).some((k) => form[k] !== saved[k]);
  const badVersion = (v: string) => v.trim() !== '' && !VERSION.test(v.trim());
  const invalid = badVersion(form.androidVersion) || badVersion(form.iosVersion);

  const save = async () => {
    setSaving(true);
    setError('');
    try {
      const { data } = await api.put<AppConfig>('/settings/app-config', form);
      setSaved(toForm(data));
      setForm(toForm(data));
      setJustSaved(true);
    } catch (err) {
      setError(apiErrorMessage(err, t('appControl.saveFailed')));
    } finally {
      setSaving(false);
    }
  };

  const versionField = (key: 'androidVersion' | 'iosVersion', text: string) => (
    <div>
      <label className={label} htmlFor={key}>{text}</label>
      <input
        id={key}
        dir="ltr"
        inputMode="decimal"
        value={form[key]}
        onChange={(e) => set(key, e.target.value)}
        placeholder="1.0.3"
        className={`${input} ${badVersion(form[key]) ? 'border-red-500' : ''}`}
      />
      {badVersion(form[key]) && <p className="text-xs text-red-400 mt-1">{t('appControl.versionFormat')}</p>}
    </div>
  );

  return (
    <div className="bg-[#1e293b] p-6 rounded-xl border border-[#334155] space-y-6">
      <div>
        <h3 className="text-lg font-semibold mb-1 flex items-center gap-2">
          <Smartphone size={18} className="text-[#D4AF37]" />
          {t('appControl.title')}
        </h3>
        <p className="text-sm text-gray-400">{t('appControl.help')}</p>
      </div>

      {/* Released version */}
      <section className="space-y-3">
        <h4 className="text-sm font-semibold text-white">{t('appControl.versionTitle')}</h4>
        <div className="grid sm:grid-cols-2 gap-3">
          {versionField('androidVersion', t('appControl.androidVersion'))}
          {versionField('iosVersion', t('appControl.iosVersion'))}
        </div>
        <ul className="text-xs text-gray-400 space-y-1 list-disc ps-5">
          <li>{t('appControl.ruleSame')}</li>
          <li>{t('appControl.ruleOther')}</li>
          <li>{t('appControl.ruleEmpty')}</li>
        </ul>
      </section>

      {/* Force update */}
      <section className="space-y-3 pt-5 border-t border-[#334155]">
        <div className="flex items-start justify-between gap-4">
          <div>
            <h4 className="text-sm font-semibold text-white">{t('appControl.forceUpdate')}</h4>
            <p className="text-xs text-gray-400 mt-1">{t('appControl.forceUpdateHelp')}</p>
          </div>
          <Toggle size="md" checked={form.forceUpdate} onChange={(v) => set('forceUpdate', v)} title={t('appControl.forceUpdate')} />
        </div>
        <div className="grid sm:grid-cols-2 gap-3">
          <div>
            <label className={label} htmlFor="androidStoreUrl">{t('appControl.androidStoreUrl')}</label>
            <input id="androidStoreUrl" dir="ltr" value={form.androidStoreUrl} onChange={(e) => set('androidStoreUrl', e.target.value)} className={input} />
          </div>
          <div>
            <label className={label} htmlFor="iosStoreUrl">{t('appControl.iosStoreUrl')}</label>
            <input
              id="iosStoreUrl"
              dir="ltr"
              value={form.iosStoreUrl}
              onChange={(e) => set('iosStoreUrl', e.target.value)}
              placeholder="https://apps.apple.com/app/id…"
              className={input}
            />
          </div>
        </div>
        {form.forceUpdate && form.iosVersion.trim() && !form.iosStoreUrl.trim() && (
          <p className="flex items-start gap-2 text-xs text-amber-400">
            <AlertTriangle size={14} className="shrink-0 mt-0.5" />
            {t('appControl.iosLinkMissing')}
          </p>
        )}
      </section>

      {/* Maintenance */}
      <section className="space-y-3 pt-5 border-t border-[#334155]">
        <div className="flex items-start justify-between gap-4">
          <div>
            <h4 className="text-sm font-semibold text-white flex items-center gap-2">
              <Wrench size={15} className="text-gray-400" />
              {t('appControl.maintenance')}
            </h4>
            <p className="text-xs text-gray-400 mt-1">{t('appControl.maintenanceHelp')}</p>
          </div>
          <Toggle size="md" checked={form.maintenance} onChange={(v) => set('maintenance', v)} title={t('appControl.maintenance')} />
        </div>
        {form.maintenance && (
          <div className="p-3 bg-red-500/10 border border-red-500/30 rounded-lg text-red-300 text-sm">
            {t('appControl.maintenanceOn')}
          </div>
        )}
        <div className="grid sm:grid-cols-3 gap-3">
          {(
            [
              ['maintenanceMessageEn', 'English'],
              ['maintenanceMessageAr', 'العربية'],
              ['maintenanceMessageCkb', 'کوردی'],
            ] as const
          ).map(([key, name]) => (
            <div key={key}>
              <label className={label} htmlFor={key}>{t('appControl.message', { language: name })}</label>
              <textarea
                id={key}
                dir="auto"
                rows={3}
                maxLength={500}
                value={form[key]}
                onChange={(e) => set(key, e.target.value)}
                placeholder={t('appControl.messagePlaceholder')}
                className={`${input} resize-y`}
              />
            </div>
          ))}
        </div>
      </section>

      <div className="flex flex-wrap items-center gap-4 pt-5 border-t border-[#334155]">
        <button
          onClick={save}
          disabled={saving || !dirty || invalid}
          className="px-6 py-2.5 bg-[#D4AF37] text-black rounded-lg font-semibold disabled:opacity-50"
        >
          {saving ? t('appControl.saving') : t('settings.save')}
        </button>
        {justSaved && !dirty && <span className="text-green-400 text-sm">{t('settings.saved')}</span>}
        {dirty && !saving && <span className="text-amber-400 text-sm">{t('appControl.unsaved')}</span>}
        {error && <span className="text-red-400 text-sm">{error}</span>}
      </div>
      <p className="text-xs text-gray-500">{t('appControl.oldBuildsNote')}</p>
    </div>
  );
}
