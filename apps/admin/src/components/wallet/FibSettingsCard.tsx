import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ChevronDown, Landmark } from 'lucide-react';
import api from '../../lib/api';
import { apiErrorMessage } from '../../lib/apiError';
import type { FibSettings } from '../../lib/wallet';
import Toggle from '../Toggle';

const inputClass =
  'w-full px-4 py-2.5 bg-[#0f172a] border border-[#334155] rounded-lg text-white focus:outline-none focus:border-[#D4AF37]';

/** The company's FIB account users send deposits to, and whether deposits/withdrawals are open. */
export default function FibSettingsCard() {
  const { t } = useTranslation();
  const [open, setOpen] = useState(false);
  const [saved, setSaved] = useState<FibSettings | null>(null);
  const [form, setForm] = useState<FibSettings | null>(null);
  /** null = no error; '' = failed without a server message. */
  const [loadError, setLoadError] = useState<string | null>(null);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const [justSaved, setJustSaved] = useState(false);

  useEffect(() => {
    api.get<FibSettings>('/wallet/admin/settings')
      .then(({ data }) => {
        setSaved(data);
        setForm(data);
        // Without a number nobody can deposit: show the form straight away.
        if (!data.account) setOpen(true);
      })
      .catch((err) => setLoadError(apiErrorMessage(err, '')));
    // Load once: re-running on a language switch would throw away unsaved edits.
  }, []);

  const dirty = !!form && !!saved && JSON.stringify(form) !== JSON.stringify(saved);
  const accountEmpty = !form?.account.trim();
  // Users can only deposit while the switch is on and there is a number to send to.
  const depositsLive = !!saved?.depositsOpen && !!saved.account;

  const save = async () => {
    if (!form) return;
    setSaving(true);
    setError('');
    try {
      const { data } = await api.put<FibSettings>('/wallet/admin/settings', {
        account: form.account.trim(),
        name: form.name.trim(),
        note: form.note.trim(),
        depositsOpen: accountEmpty ? false : form.depositsOpen,
        withdrawalsOpen: form.withdrawalsOpen,
      });
      setSaved(data);
      setForm(data);
      setJustSaved(true);
      setTimeout(() => setJustSaved(false), 2000);
    } catch (err) {
      setError(apiErrorMessage(err, t('wallet.fib.saveFailed')));
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="bg-[#1e293b] rounded-xl border border-[#334155] mb-6">
      <button
        type="button"
        onClick={() => setOpen(!open)}
        className="w-full flex items-center gap-3 px-6 py-4 text-start"
      >
        <Landmark size={20} className="text-[#D4AF37] shrink-0" />
        <div className="flex-1 min-w-0">
          <h3 className="font-semibold">{t('wallet.fib.title')}</h3>
          {saved && (
            <p className="text-xs text-gray-400 mt-0.5 flex flex-wrap items-center gap-x-3 gap-y-1">
              {saved.account ? (
                <span dir="ltr" className="font-mono text-gray-300">{saved.account}</span>
              ) : (
                <span className="text-amber-400">{t('wallet.fib.noAccount')}</span>
              )}
              <span className={depositsLive ? 'text-green-400' : 'text-red-400'}>
                {depositsLive ? t('wallet.fib.depositsOpenShort') : t('wallet.fib.depositsClosedShort')}
              </span>
              <span className={saved.withdrawalsOpen ? 'text-green-400' : 'text-red-400'}>
                {saved.withdrawalsOpen ? t('wallet.fib.withdrawalsOpenShort') : t('wallet.fib.withdrawalsClosedShort')}
              </span>
            </p>
          )}
          {loadError !== null && <p className="text-xs text-red-400 mt-0.5">{loadError || t('wallet.fib.loadFailed')}</p>}
        </div>
        <ChevronDown size={18} className={`text-gray-400 shrink-0 transition-transform ${open ? 'rotate-180' : ''}`} />
      </button>

      {open && form && (
        <div className="px-6 pb-6 pt-2 border-t border-[#334155] space-y-4">
          <p className="text-sm text-gray-400">{t('wallet.fib.help')}</p>
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div>
              <label className="block text-sm text-gray-400 mb-1">{t('wallet.fib.account')}</label>
              <input
                value={form.account}
                onChange={(e) => setForm({ ...form, account: e.target.value })}
                maxLength={50}
                dir="ltr"
                placeholder="0750 000 0000"
                className={`${inputClass} font-mono`}
              />
            </div>
            <div>
              <label className="block text-sm text-gray-400 mb-1">{t('wallet.fib.name')}</label>
              <input
                value={form.name}
                onChange={(e) => setForm({ ...form, name: e.target.value })}
                maxLength={100}
                className={inputClass}
              />
            </div>
          </div>
          <div>
            <label className="block text-sm text-gray-400 mb-1">{t('wallet.fib.note')}</label>
            <textarea
              value={form.note}
              onChange={(e) => setForm({ ...form, note: e.target.value })}
              maxLength={500}
              rows={3}
              placeholder={t('wallet.fib.notePlaceholder')}
              className={`${inputClass} resize-y`}
            />
            <p className="text-xs text-gray-500 mt-1">{form.note.length}/500</p>
          </div>

          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            <div className="flex items-start justify-between gap-4 p-4 bg-[#0f172a] rounded-lg border border-[#334155]">
              <div>
                <p className="text-sm font-medium">{t('wallet.fib.depositsOpen')}</p>
                <p className="text-xs text-gray-400 mt-1">
                  {accountEmpty ? t('wallet.fib.depositsNeedAccount') : t('wallet.fib.depositsOpenHelp')}
                </p>
              </div>
              <Toggle
                size="md"
                checked={!accountEmpty && form.depositsOpen}
                disabled={accountEmpty}
                onChange={(v) => setForm({ ...form, depositsOpen: v })}
              />
            </div>
            <div className="flex items-start justify-between gap-4 p-4 bg-[#0f172a] rounded-lg border border-[#334155]">
              <div>
                <p className="text-sm font-medium">{t('wallet.fib.withdrawalsOpen')}</p>
                <p className="text-xs text-gray-400 mt-1">{t('wallet.fib.withdrawalsOpenHelp')}</p>
              </div>
              <Toggle
                size="md"
                checked={form.withdrawalsOpen}
                onChange={(v) => setForm({ ...form, withdrawalsOpen: v })}
              />
            </div>
          </div>

          {/* Saving without a number turns deposits off, so the switch may still be off after filling one in. */}
          {!accountEmpty && saved && !saved.account && !form.depositsOpen && (
            <div className="p-3 bg-amber-500/10 border border-amber-500/30 rounded-lg text-amber-400 text-sm">
              {t('wallet.fib.checkDepositsSwitch')}
            </div>
          )}
          {error && (
            <div className="p-3 bg-red-500/20 border border-red-500/30 rounded-lg text-red-400 text-sm">{error}</div>
          )}

          <div className="flex items-center gap-4">
            <button
              type="button"
              onClick={save}
              disabled={saving || !dirty}
              className="px-6 py-2.5 bg-[#D4AF37] text-black rounded-lg font-semibold hover:bg-[#c4a030] disabled:opacity-50"
            >
              {saving ? t('wallet.saving') : t('wallet.save')}
            </button>
            {justSaved && <span className="text-green-400 text-sm">{t('wallet.saved')}</span>}
          </div>
        </div>
      )}
    </div>
  );
}
