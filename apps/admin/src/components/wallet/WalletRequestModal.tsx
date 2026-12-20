import { useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import {
  AlertTriangle, ArrowDownToLine, ArrowUpFromLine, Check, Copy, History, ImageOff, RotateCcw, Save, X, XCircle,
} from 'lucide-react';
import api from '../../lib/api';
import { apiErrorBody, apiErrorMessage } from '../../lib/apiError';
import { useAdminEvent, WALLET_UPDATED, type WalletUpdatedDetail } from '../../lib/adminEvents';
import {
  ADMIN_STATUSES, MAX_AMOUNT, NOTE_MAX, balanceEffect, formatMoney, ltr, parseAmount, round2, userName,
  type AdminStatus, type WalletLog, type WalletRequestDetail,
} from '../../lib/wallet';
import WalletStatusPill from './WalletStatusPill';

interface Props {
  id: string;
  onClose: () => void;
  /** Called after the admin changed the request, so the list can refresh. */
  onChanged: () => void;
}

interface Payload {
  status: AdminStatus;
  amount: number;
  adminNote: string;
  version: number;
}

interface NegativeAsk {
  payload: Payload;
  balance: number;
  needed: number;
}

const ACTION_STYLES: Record<AdminStatus, string> = {
  APPROVED: 'bg-green-600 hover:bg-green-700 text-white',
  DECLINED: 'bg-red-600 hover:bg-red-700 text-white',
  PENDING: 'bg-[#0f172a] border border-[#334155] hover:bg-white/5 text-gray-200',
};

const ACTION_ICONS = { APPROVED: Check, DECLINED: XCircle, PENDING: RotateCcw };

const inputClass =
  'w-full px-4 py-2.5 bg-[#0f172a] border border-[#334155] rounded-lg text-white focus:outline-none focus:border-[#D4AF37]';

export default function WalletRequestModal({ id, onClose, onChanged }: Props) {
  const { t } = useTranslation();
  const [detail, setDetail] = useState<WalletRequestDetail | null>(null);
  /** null = no error; '' = failed without a server message. */
  const [loadError, setLoadError] = useState<string | null>(null);
  const [amountInput, setAmountInput] = useState('');
  const [noteInput, setNoteInput] = useState('');
  const [busy, setBusy] = useState<AdminStatus | null>(null);
  const [error, setError] = useState('');
  const [success, setSuccess] = useState('');
  const [outdated, setOutdated] = useState(false);
  const [askNegative, setAskNegative] = useState<NegativeAsk | null>(null);
  const [receiptUrl, setReceiptUrl] = useState<string | null>(null);
  const [receiptFailed, setReceiptFailed] = useState(false);
  const [receiptLarge, setReceiptLarge] = useState(false);
  const [copied, setCopied] = useState(false);

  const load = useCallback(async () => {
    const { data } = await api.get<WalletRequestDetail>(`/wallet/admin/requests/${id}`);
    setDetail(data);
    setAmountInput(String(data.amount));
    setNoteInput(data.adminNote ?? '');
    setOutdated(false);
  }, [id]);

  // Not tied to the language, so switching it does not reset what the admin typed.
  useEffect(() => {
    load().catch((err) => setLoadError(apiErrorMessage(err, '')));
  }, [load]);

  // The receipt needs the token, so it is fetched as a blob and shown through an object URL.
  const hasReceipt = !!detail?.hasReceipt;
  useEffect(() => {
    if (!hasReceipt) return;
    let url: string | null = null;
    let cancelled = false;
    api.get<Blob>(`/wallet/requests/${id}/receipt`, { responseType: 'blob' })
      .then(({ data }) => {
        if (cancelled) return;
        url = URL.createObjectURL(data);
        setReceiptUrl(url);
      })
      .catch(() => { if (!cancelled) setReceiptFailed(true); });
    return () => {
      cancelled = true;
      if (url) URL.revokeObjectURL(url);
    };
  }, [id, hasReceipt]);

  const dirty = !!detail && (parseAmount(amountInput) !== detail.amount || noteInput.trim() !== (detail.adminNote ?? ''));

  // Someone else changed this request: reload it, unless the admin is in the middle of editing.
  const onWalletUpdated = useCallback((d: WalletUpdatedDetail) => {
    if (busy) return;
    if (d?.id !== id) {
      // Another request may have moved this user's balance (a new withdrawal holds money):
      // refresh the figures the buttons preview, and keep what the admin typed.
      api.get<WalletRequestDetail>(`/wallet/admin/requests/${id}`)
        .then(({ data }) => setDetail(data))
        .catch(() => { /* keep what is shown */ });
      return;
    }
    if (dirty) setOutdated(true);
    else load().catch(() => { /* keep what is shown */ });
  }, [id, busy, dirty, load]);
  useAdminEvent<WalletUpdatedDetail>(WALLET_UPDATED, onWalletUpdated);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      if (receiptLarge) setReceiptLarge(false);
      else onClose();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [receiptLarge, onClose]);

  const send = async (payload: Payload, allowNegative: boolean) => {
    setBusy(payload.status);
    setError('');
    setSuccess('');
    setAskNegative(null);
    try {
      const { data } = await api.post<WalletRequestDetail>(`/wallet/admin/requests/${id}/status`, {
        ...payload,
        ...(allowNegative ? { allowNegative: true } : {}),
      });
      setDetail(data);
      setAmountInput(String(data.amount));
      setNoteInput(data.adminNote ?? '');
      setOutdated(false);
      setSuccess(t('wallet.changeSaved'));
      onChanged();
    } catch (err) {
      const body = apiErrorBody(err);
      if (body?.code === 'stale') {
        await load().catch(() => { /* the message below still applies */ });
        setError(t('wallet.staleReloaded'));
      } else if (body?.code === 'insufficient_balance') {
        setAskNegative({ payload, balance: Number(body.balance), needed: Number(body.needed) });
      } else {
        setError(apiErrorMessage(err, t('wallet.updateFailed')));
      }
    } finally {
      setBusy(null);
    }
  };

  const submit = (status: AdminStatus) => {
    if (!detail) return;
    const amount = parseAmount(amountInput);
    if (amount === null) {
      setError(t('wallet.invalidAmount', { max: MAX_AMOUNT.toLocaleString('en-US') }));
      return;
    }
    send({ status, amount, adminNote: noteInput.trim(), version: detail.version }, false);
  };

  const copyAccount = async (value: string) => {
    try {
      await navigator.clipboard.writeText(value);
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch {
      // clipboard not available: the number is on screen to copy by hand
    }
  };

  const isDeposit = detail?.type === 'DEPOSIT';
  const parsedAmount = parseAmount(amountInput);
  const effectAmount = parsedAmount ?? detail?.amount ?? 0;
  const canSaveSameStatus = detail && detail.status !== 'CANCELLED';
  const actions = detail ? ADMIN_STATUSES.filter((s) => s !== detail.status) : [];

  const effectLine = (status: AdminStatus) => {
    if (!detail) return null;
    const delta = balanceEffect(detail, status, effectAmount);
    if (delta === 0) return <span className="text-gray-400">{t('wallet.effectNone')}</span>;
    const after = round2(detail.userBalance + delta);
    return (
      <span className={delta > 0 ? 'text-green-400' : 'text-red-400'}>
        <span dir="ltr">{formatMoney(delta, true)}</span>
        {' · '}
        <span className={after < 0 ? 'text-red-400 font-semibold' : 'text-gray-400'}>
          {t('wallet.effectBalanceAfter', { amount: ltr(formatMoney(after)) })}
        </span>
      </span>
    );
  };

  return (
    <div className="fixed inset-0 bg-black/60 flex items-center justify-center z-50 p-4" onClick={onClose}>
      <div
        className="bg-[#1e293b] rounded-xl border border-[#334155] w-full max-w-4xl max-h-[92vh] overflow-y-auto"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="flex items-center justify-between gap-4 px-6 py-4 border-b border-[#334155] sticky top-0 bg-[#1e293b] z-10">
          <div className="flex items-center gap-3 min-w-0">
            {detail && (isDeposit
              ? <ArrowDownToLine size={22} className="text-green-400 shrink-0" />
              : <ArrowUpFromLine size={22} className="text-amber-400 shrink-0" />)}
            <h3 className="text-xl font-bold truncate">
              {detail ? (isDeposit ? t('wallet.depositRequest') : t('wallet.withdrawalRequest')) : t('wallet.loading')}
            </h3>
            {detail && <WalletStatusPill status={detail.status} />}
          </div>
          <button onClick={onClose} className="text-gray-400 hover:text-white" title={t('wallet.close')}>
            <X size={20} />
          </button>
        </div>

        {!detail ? (
          <div className="p-10 flex justify-center">
            {loadError !== null ? (
              <p className="text-red-400 text-sm">{loadError || t('wallet.loadFailed')}</p>
            ) : (
              <div className="w-8 h-8 border-2 border-[#D4AF37] border-t-transparent rounded-full animate-spin" />
            )}
          </div>
        ) : (
          <div className="p-6 space-y-6">
            {outdated && (
              <div className="p-3 bg-amber-500/10 border border-amber-500/30 rounded-lg text-amber-400 text-sm flex items-center justify-between gap-3">
                <span>{t('wallet.changedElsewhere')}</span>
                <button
                  onClick={() => load().catch(() => { /* keep what is shown */ })}
                  className="px-3 py-1 rounded bg-amber-500/20 hover:bg-amber-500/30 shrink-0"
                >
                  {t('wallet.reload')}
                </button>
              </div>
            )}

            <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
              {/* What the user sent / asked for */}
              <div className="space-y-4">
                <div className="bg-[#0f172a] rounded-lg border border-[#334155] p-4">
                  <p className="text-xs text-gray-400 mb-1">{t('wallet.user')}</p>
                  <div className="flex items-start justify-between gap-3">
                    <div className="min-w-0">
                      <p className="font-semibold truncate">{userName(detail.user) || '—'}</p>
                      <p className="text-sm text-gray-400"><span dir="ltr">{detail.user?.phone}</span></p>
                    </div>
                    <Link to={`/dashboard/users/${detail.userId}`} className="text-[#D4AF37] hover:underline text-sm shrink-0">
                      {t('wallet.viewUser')}
                    </Link>
                  </div>
                  <div className="mt-3 pt-3 border-t border-[#334155] flex items-center justify-between">
                    <span className="text-sm text-gray-400">{t('wallet.currentBalance')}</span>
                    <span className={`font-semibold ${detail.userBalance < 0 ? 'text-red-400' : 'text-[#D4AF37]'}`} dir="ltr">
                      {formatMoney(detail.userBalance)}
                    </span>
                  </div>
                </div>

                <div className="grid grid-cols-3 gap-3">
                  <div className="bg-[#0f172a] rounded-lg border border-[#334155] p-3">
                    <p className="text-xs text-gray-400">{t('wallet.requestedAmount')}</p>
                    <p className="font-semibold mt-1"><span dir="ltr">{formatMoney(detail.requestedAmount)}</span></p>
                  </div>
                  <div className="bg-[#0f172a] rounded-lg border border-[#334155] p-3">
                    <p className="text-xs text-gray-400">{t('wallet.settledAmount')}</p>
                    <p className={`font-semibold mt-1 ${detail.amount !== detail.requestedAmount ? 'text-[#D4AF37]' : ''}`}>
                      <span dir="ltr">{formatMoney(detail.amount)}</span>
                    </p>
                  </div>
                  <div className="bg-[#0f172a] rounded-lg border border-[#334155] p-3">
                    <p className="text-xs text-gray-400">{isDeposit ? t('wallet.creditedNow') : t('wallet.heldNow')}</p>
                    <p className="font-semibold mt-1"><span dir="ltr">{formatMoney(detail.appliedAmount)}</span></p>
                  </div>
                </div>

                {!isDeposit && (
                  <div className="bg-[#0f172a] rounded-lg border border-[#334155] p-4 space-y-2">
                    <p className="text-xs text-gray-400">{t('wallet.payTo')}</p>
                    <div className="flex items-center justify-between gap-3">
                      <span className="font-mono text-lg" dir="ltr">{detail.payoutAccount || '—'}</span>
                      {detail.payoutAccount && (
                        <button
                          onClick={() => copyAccount(detail.payoutAccount!)}
                          className="flex items-center gap-1 text-xs text-gray-400 hover:text-white shrink-0"
                        >
                          {copied ? <Check size={14} className="text-green-400" /> : <Copy size={14} />}
                          {copied ? t('wallet.copied') : t('wallet.copy')}
                        </button>
                      )}
                    </div>
                    <p className="text-sm">
                      <span className="text-gray-400">{t('wallet.payoutName')}: </span>
                      {detail.payoutName || '—'}
                    </p>
                  </div>
                )}

                {isDeposit && (
                  <div className="bg-[#0f172a] rounded-lg border border-[#334155] p-4 space-y-2">
                    <p className="text-xs text-gray-400">{t('wallet.paymentNumber')}</p>
                    <div className="flex items-center justify-between gap-3">
                      <span className="font-mono text-lg break-all" dir="ltr">{detail.paymentNumber || '—'}</span>
                      {detail.paymentNumber && (
                        <button
                          onClick={() => copyAccount(detail.paymentNumber!)}
                          className="flex items-center gap-1 text-xs text-gray-400 hover:text-white shrink-0"
                        >
                          {copied ? <Check size={14} className="text-green-400" /> : <Copy size={14} />}
                          {copied ? t('wallet.copied') : t('wallet.copy')}
                        </button>
                      )}
                    </div>
                  </div>
                )}

                {isDeposit && (
                  <div>
                    <p className="text-xs text-gray-400 mb-1">{t('wallet.receipt')}</p>
                    {!detail.hasReceipt || receiptFailed ? (
                      <div className="h-40 bg-[#0f172a] rounded-lg border border-[#334155] flex flex-col items-center justify-center text-gray-500 text-sm gap-2">
                        <ImageOff size={24} />
                        {detail.hasReceipt ? t('wallet.receiptFailed') : t('wallet.noReceipt')}
                      </div>
                    ) : receiptUrl ? (
                      <button
                        type="button"
                        onClick={() => setReceiptLarge(true)}
                        className="block w-full bg-[#0f172a] rounded-lg border border-[#334155] overflow-hidden hover:border-[#D4AF37]/60"
                        title={t('wallet.receiptOpen')}
                      >
                        <img src={receiptUrl} alt={t('wallet.receipt')} className="w-full max-h-72 object-contain" />
                      </button>
                    ) : (
                      <div className="h-40 bg-[#0f172a] rounded-lg border border-[#334155] flex items-center justify-center">
                        <div className="w-6 h-6 border-2 border-[#D4AF37] border-t-transparent rounded-full animate-spin" />
                      </div>
                    )}
                  </div>
                )}

                <div>
                  <p className="text-xs text-gray-400 mb-1">{t('wallet.userNote')}</p>
                  <p className="text-sm bg-[#0f172a] rounded-lg border border-[#334155] p-3 whitespace-pre-wrap break-words min-h-[2.75rem]">
                    {detail.userNote || <span className="text-gray-500">{t('wallet.noNote')}</span>}
                  </p>
                </div>

                <p className="text-xs text-gray-500">
                  {t('wallet.createdAt', { date: new Date(detail.createdAt).toLocaleString() })}
                  {detail.reviewedAt && <> · {t('wallet.reviewedAt', { date: new Date(detail.reviewedAt).toLocaleString() })}</>}
                </p>
              </div>

              {/* The admin's decision */}
              <div className="space-y-4">
                <div>
                  <label className="block text-sm text-gray-400 mb-1">
                    {isDeposit ? t('wallet.amountToCredit') : t('wallet.amountToPay')}
                  </label>
                  <div className="relative">
                    <span className="absolute start-3 top-2.5 text-gray-400">$</span>
                    <input
                      type="number"
                      step="0.01"
                      min="0.01"
                      max={MAX_AMOUNT}
                      value={amountInput}
                      onChange={(e) => setAmountInput(e.target.value)}
                      className={`${inputClass} ps-8 ${parsedAmount === null ? 'border-red-500 focus:border-red-500' : ''}`}
                    />
                  </div>
                  <p className="text-xs text-gray-500 mt-1">
                    {t('wallet.userWrote', { amount: formatMoney(detail.requestedAmount) })}
                    {parsedAmount !== null && parsedAmount !== detail.requestedAmount && (
                      <button
                        type="button"
                        onClick={() => setAmountInput(String(detail.requestedAmount))}
                        className="ms-2 text-[#D4AF37] hover:underline"
                      >
                        {t('wallet.useWritten')}
                      </button>
                    )}
                  </p>
                </div>

                <div>
                  <label className="block text-sm text-gray-400 mb-1">{t('wallet.adminNote')}</label>
                  <textarea
                    value={noteInput}
                    onChange={(e) => setNoteInput(e.target.value)}
                    maxLength={NOTE_MAX}
                    rows={3}
                    placeholder={t('wallet.adminNotePlaceholder')}
                    className={`${inputClass} resize-y`}
                  />
                  <p className="text-xs text-gray-500 mt-1">
                    {t('wallet.adminNoteHelp')} · {noteInput.length}/{NOTE_MAX}
                  </p>
                </div>

                {/* Balance rules */}
                <div className="p-3 bg-[#0f172a] rounded-lg border border-[#334155] text-xs text-gray-400 space-y-1.5">
                  <p>{isDeposit ? t('wallet.rulesDeposit') : t('wallet.rulesWithdrawal')}</p>
                  <p>{t('wallet.rulesAnyTime')}</p>
                  {detail.status === 'CANCELLED' && <p className="text-amber-400">{t('wallet.cancelledHint')}</p>}
                </div>

                {error && (
                  <div className="p-3 bg-red-500/20 border border-red-500/30 rounded-lg text-red-400 text-sm">{error}</div>
                )}
                {success && !error && (
                  <div className="p-3 bg-green-500/10 border border-green-500/30 rounded-lg text-green-400 text-sm">{success}</div>
                )}

                {askNegative ? (
                  <div className="p-4 bg-amber-500/10 border border-amber-500/40 rounded-lg space-y-3">
                    <p className="text-sm text-amber-300 flex gap-2">
                      <AlertTriangle size={18} className="shrink-0 mt-0.5" />
                      <span>
                        {t('wallet.negativeAsk', {
                          balance: ltr(formatMoney(askNegative.balance)),
                          needed: ltr(formatMoney(askNegative.needed)),
                          after: ltr(formatMoney(round2(askNegative.balance - askNegative.needed))),
                        })}
                      </span>
                    </p>
                    <div className="flex gap-3">
                      <button
                        onClick={() => setAskNegative(null)}
                        className="flex-1 py-2 border border-[#334155] rounded-lg text-gray-300 hover:bg-white/5"
                      >
                        {t('wallet.cancel')}
                      </button>
                      <button
                        onClick={() => send(askNegative.payload, true)}
                        disabled={!!busy}
                        className="flex-1 py-2 bg-amber-500 text-black rounded-lg font-semibold hover:bg-amber-400 disabled:opacity-50"
                      >
                        {t('wallet.continueAnyway')}
                      </button>
                    </div>
                  </div>
                ) : (
                  <div className="space-y-2">
                    {actions.map((status) => {
                      const Icon = ACTION_ICONS[status];
                      return (
                        <button
                          key={status}
                          onClick={() => submit(status)}
                          disabled={!!busy}
                          className={`w-full flex items-center justify-between gap-3 px-4 py-2.5 rounded-lg font-semibold disabled:opacity-50 ${ACTION_STYLES[status]}`}
                        >
                          <span className="flex items-center gap-2">
                            {busy === status
                              ? <span className="w-4 h-4 border-2 border-current border-t-transparent rounded-full animate-spin" />
                              : <Icon size={18} />}
                            {t(`wallet.action.${status}`)}
                          </span>
                          <span className="text-xs font-normal bg-[#0f172a] rounded px-2 py-0.5">{effectLine(status)}</span>
                        </button>
                      );
                    })}
                    {canSaveSameStatus && (
                      <button
                        onClick={() => submit(detail.status as AdminStatus)}
                        disabled={!!busy || !dirty}
                        className="w-full flex items-center justify-between gap-3 px-4 py-2.5 rounded-lg font-semibold bg-[#D4AF37] text-black hover:bg-[#c4a030] disabled:opacity-40"
                        title={t('wallet.saveSameHelp')}
                      >
                        <span className="flex items-center gap-2">
                          {busy === detail.status
                            ? <span className="w-4 h-4 border-2 border-current border-t-transparent rounded-full animate-spin" />
                            : <Save size={18} />}
                          {t('wallet.saveKeepStatus', { status: t(`wallet.status.${detail.status}`) })}
                        </span>
                        {dirty && (
                          <span className="text-xs font-normal bg-[#0f172a] rounded px-2 py-0.5">
                            {effectLine(detail.status as AdminStatus)}
                          </span>
                        )}
                      </button>
                    )}
                  </div>
                )}
              </div>
            </div>

            {/* Change history */}
            <div>
              <h4 className="font-semibold mb-3 flex items-center gap-2">
                <History size={18} className="text-[#D4AF37]" /> {t('wallet.history')}
              </h4>
              {detail.logs.length === 0 ? (
                <p className="text-sm text-gray-500">{t('wallet.noHistory')}</p>
              ) : (
                <ol className="space-y-2">
                  {detail.logs.map((log) => <LogRow key={log.id} log={log} />)}
                </ol>
              )}
            </div>
          </div>
        )}
      </div>

      {receiptLarge && receiptUrl && (
        <div
          className="fixed inset-0 bg-black/90 z-[60] flex items-center justify-center p-6 cursor-zoom-out"
          onClick={(e) => { e.stopPropagation(); setReceiptLarge(false); }}
        >
          <img src={receiptUrl} alt={t('wallet.receipt')} className="max-w-full max-h-full object-contain" />
          <button className="absolute top-4 end-4 p-2 bg-black/60 rounded-full text-white" title={t('wallet.close')}>
            <X size={20} />
          </button>
        </div>
      )}
    </div>
  );
}

function LogRow({ log }: { log: WalletLog }) {
  const { t } = useTranslation();
  const actor = log.actor ? userName(log.actor) || log.actor.phone : t('wallet.unknownActor');
  return (
    <li className="bg-[#0f172a] rounded-lg border border-[#334155] px-4 py-3 text-sm">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="text-xs text-gray-500">{new Date(log.createdAt).toLocaleString()}</span>
        <span
          className={`px-1.5 py-0.5 rounded text-[10px] font-semibold ${
            log.actorRole === 'ADMIN' ? 'bg-yellow-500/20 text-yellow-400' : 'bg-blue-500/20 text-blue-400'
          }`}
        >
          {log.actorRole === 'ADMIN' ? t('wallet.byAdmin') : t('wallet.byUser')}
        </span>
        <span className="text-gray-300">{actor}</span>
      </div>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1 mt-2">
        <span className="text-gray-400">
          {log.fromStatus ? t(`wallet.status.${log.fromStatus}`) : t('wallet.logCreated')}
        </span>
        <span className="inline-block text-gray-500 rtl:rotate-180">→</span>
        <span className="font-semibold">{t(`wallet.status.${log.toStatus}`)}</span>
        <span className="text-gray-400">
          {t('wallet.logAmount')}: <span className="text-white" dir="ltr">{formatMoney(log.amount)}</span>
        </span>
        <span className="text-gray-400">
          {t('wallet.logBalance')}:{' '}
          {log.balanceDelta === 0 ? (
            <span className="text-gray-500">{t('wallet.logNoChange')}</span>
          ) : (
            <span className={log.balanceDelta > 0 ? 'text-green-400' : 'text-red-400'} dir="ltr">
              {formatMoney(log.balanceDelta, true)}
            </span>
          )}
        </span>
      </div>
      {log.note && (
        <p className="mt-2 text-gray-300 whitespace-pre-wrap break-words">
          <span className="text-gray-500">{t('wallet.logNote')}: </span>
          {log.note}
        </p>
      )}
    </li>
  );
}
