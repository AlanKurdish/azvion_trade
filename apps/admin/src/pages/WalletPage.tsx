import { useCallback, useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ArrowDownToLine, ArrowUpFromLine, ImageIcon, RefreshCw, Search, Wallet } from 'lucide-react';
import api from '../lib/api';
import { apiErrorMessage } from '../lib/apiError';
import { useAdminEvent, WALLET_UPDATED } from '../lib/adminEvents';
import {
  WALLET_STATUSES, formatMoney, userName,
  type WalletList, type WalletStatus, type WalletSummary, type WalletType,
} from '../lib/wallet';
import FibSettingsCard from '../components/wallet/FibSettingsCard';
import WalletRequestModal from '../components/wallet/WalletRequestModal';
import WalletStatusPill from '../components/wallet/WalletStatusPill';

const PAGE_SIZE = 25;
type StatusFilter = WalletStatus | 'ALL';

export default function WalletPage() {
  const { t } = useTranslation();
  const [type, setType] = useState<WalletType>('DEPOSIT');
  const [status, setStatus] = useState<StatusFilter>('PENDING');
  const [search, setSearch] = useState('');
  const [query, setQuery] = useState('');
  const [page, setPage] = useState(1);
  const [reloadKey, setReloadKey] = useState(0);
  const [list, setList] = useState<WalletList | null>(null);
  const [loadedKey, setLoadedKey] = useState('');
  const [listError, setListError] = useState('');
  const [summary, setSummary] = useState<WalletSummary | null>(null);
  const [openId, setOpenId] = useState<string | null>(null);

  // Wait for the admin to stop typing before searching
  useEffect(() => {
    const timer = setTimeout(() => {
      setQuery(search.trim());
      setPage(1);
    }, 300);
    return () => clearTimeout(timer);
  }, [search]);

  const key = `${type}|${status}|${query}|${page}|${reloadKey}`;
  const loading = loadedKey !== key;

  useEffect(() => {
    let cancelled = false;
    const params: Record<string, string | number> = { type, page, limit: PAGE_SIZE };
    if (status !== 'ALL') params.status = status;
    if (query) params.search = query;
    api.get<WalletList>('/wallet/admin/requests', { params })
      .then(({ data }) => {
        if (cancelled) return;
        // The page emptied out (e.g. its last pending request was decided): go to the last page that has rows
        if (data.requests.length === 0 && data.total > 0 && page > 1) {
          setPage(Math.ceil(data.total / PAGE_SIZE));
          return;
        }
        setList(data);
        setListError('');
      })
      .catch((err) => { if (!cancelled) setListError(apiErrorMessage(err, t('wallet.loadFailed'))); })
      .finally(() => { if (!cancelled) setLoadedKey(key); });
    return () => { cancelled = true; };
  }, [type, status, query, page, reloadKey, key, t]);

  useEffect(() => {
    api.get<WalletSummary>('/wallet/admin/summary')
      .then(({ data }) => setSummary(data))
      .catch(() => { /* the tabs just show no count */ });
  }, [reloadKey]);

  const reload = useCallback(() => setReloadKey((k) => k + 1), []);
  useAdminEvent(WALLET_UPDATED, reload);

  const pickType = (next: WalletType) => { setType(next); setPage(1); };
  const pickStatus = (next: StatusFilter) => { setStatus(next); setPage(1); };

  const requests = list?.requests ?? [];
  const total = list?.total ?? 0;
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  const from = total === 0 ? 0 : (page - 1) * PAGE_SIZE + 1;
  const to = Math.min(page * PAGE_SIZE, total);
  const isDeposit = type === 'DEPOSIT';

  const tabs: { value: WalletType; label: string; icon: typeof Wallet; pending?: number }[] = [
    { value: 'DEPOSIT', label: t('wallet.deposits'), icon: ArrowDownToLine, pending: summary?.pendingDeposits },
    { value: 'WITHDRAWAL', label: t('wallet.withdrawals'), icon: ArrowUpFromLine, pending: summary?.pendingWithdrawals },
  ];

  return (
    <div>
      <div className="flex items-center justify-between gap-4 mb-6">
        <div>
          <h2 className="text-2xl font-bold flex items-center gap-2">
            <Wallet className="text-[#D4AF37]" size={26} /> {t('wallet.title')}
          </h2>
          <p className="text-sm text-gray-400 mt-1">{t('wallet.subtitle')}</p>
        </div>
        <button
          onClick={reload}
          className="flex items-center gap-2 px-4 py-2 bg-[#1e293b] border border-[#334155] rounded-lg text-gray-300 hover:text-white shrink-0"
        >
          <RefreshCw size={16} className={loading ? 'animate-spin' : ''} /> {t('wallet.refresh')}
        </button>
      </div>

      <FibSettingsCard />

      {/* Deposits / withdrawals */}
      <div className="flex flex-wrap items-center gap-3 mb-4">
        <div className="flex bg-[#1e293b] border border-[#334155] rounded-lg p-1">
          {tabs.map((tab) => (
            <button
              key={tab.value}
              onClick={() => pickType(tab.value)}
              className={`flex items-center gap-2 px-4 py-2 rounded-md text-sm font-medium transition-colors ${
                type === tab.value ? 'bg-[#D4AF37] text-black' : 'text-gray-400 hover:text-white'
              }`}
            >
              <tab.icon size={16} />
              {tab.label}
              {!!tab.pending && (
                <span
                  className={`text-[10px] font-bold rounded-full min-w-[18px] h-[18px] flex items-center justify-center px-1 ${
                    type === tab.value ? 'bg-black/20 text-black' : 'bg-[#D4AF37] text-black'
                  }`}
                  title={t('wallet.pendingBadge', { count: tab.pending })}
                >
                  {tab.pending}
                </span>
              )}
            </button>
          ))}
        </div>

        <div className="flex flex-wrap gap-1">
          {(['ALL', ...WALLET_STATUSES] as StatusFilter[]).map((s) => (
            <button
              key={s}
              onClick={() => pickStatus(s)}
              className={`px-3 py-1.5 rounded-lg text-xs font-medium border transition-colors ${
                status === s
                  ? 'border-[#D4AF37] text-[#D4AF37] bg-[#D4AF37]/10'
                  : 'border-[#334155] text-gray-400 hover:text-white'
              }`}
            >
              {s === 'ALL' ? t('wallet.all') : t(`wallet.status.${s}`)}
            </button>
          ))}
        </div>

        <div className="relative flex-1 min-w-[220px]">
          <Search size={18} className="absolute start-3 top-2.5 text-gray-400" />
          <input
            type="text"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            maxLength={50}
            placeholder={t('wallet.searchPlaceholder')}
            className="w-full ps-10 pe-4 py-2 bg-[#1e293b] border border-[#334155] rounded-lg text-white focus:outline-none focus:border-[#D4AF37]"
          />
        </div>
      </div>

      {listError && (
        <div className="mb-4 p-3 bg-red-500/20 border border-red-500/30 rounded-lg text-red-400 text-sm">{listError}</div>
      )}

      <div className={`bg-[#1e293b] rounded-xl border border-[#334155] overflow-x-auto transition-opacity ${loading && list ? 'opacity-60' : ''}`}>
        <table className="w-full">
          <thead>
            <tr className="border-b border-[#334155]">
              <th className="text-start px-6 py-3 text-sm text-gray-400">{t('wallet.user')}</th>
              <th className="text-start px-6 py-3 text-sm text-gray-400">{t('wallet.requestedAmount')}</th>
              <th className="text-start px-6 py-3 text-sm text-gray-400">{t('wallet.settledAmount')}</th>
              <th className="text-start px-6 py-3 text-sm text-gray-400">{isDeposit ? t('wallet.paymentNumber') : t('wallet.payTo')}</th>
              <th className="text-start px-6 py-3 text-sm text-gray-400">{t('wallet.statusLabel')}</th>
              <th className="text-start px-6 py-3 text-sm text-gray-400">{t('wallet.date')}</th>
            </tr>
          </thead>
          <tbody>
            {requests.map((r) => (
              <tr
                key={r.id}
                onClick={() => setOpenId(r.id)}
                className="border-b border-[#334155]/50 hover:bg-white/5 cursor-pointer"
              >
                <td className="px-6 py-3">
                  <p className="font-medium">{userName(r.user) || '—'}</p>
                  <p className="text-xs text-gray-400"><span dir="ltr">{r.user?.phone}</span></p>
                </td>
                <td className="px-6 py-3 text-gray-300"><span dir="ltr">{formatMoney(r.requestedAmount)}</span></td>
                <td className={`px-6 py-3 font-semibold ${r.amount !== r.requestedAmount ? 'text-[#D4AF37]' : 'text-white'}`}>
                  <span dir="ltr">{formatMoney(r.amount)}</span>
                </td>
                <td className="px-6 py-3 text-sm text-gray-300">
                  {isDeposit ? (
                    <span className="flex items-center gap-2">
                      {r.hasReceipt && (
                        <ImageIcon size={16} className="text-green-400 shrink-0" aria-label={t('wallet.hasReceipt')} />
                      )}
                      <span className="font-mono" dir="ltr">{r.paymentNumber || '—'}</span>
                    </span>
                  ) : (
                    <span className="font-mono" dir="ltr">{r.payoutAccount || '—'}</span>
                  )}
                </td>
                <td className="px-6 py-3"><WalletStatusPill status={r.status} /></td>
                <td className="px-6 py-3 text-xs text-gray-400 whitespace-nowrap">{new Date(r.createdAt).toLocaleString()}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {!list && loading && (
          <div className="flex justify-center py-10">
            <div className="w-8 h-8 border-2 border-[#D4AF37] border-t-transparent rounded-full animate-spin" />
          </div>
        )}
        {list && requests.length === 0 && (
          <p className="text-center py-8 text-gray-400">
            {isDeposit ? t('wallet.noDeposits') : t('wallet.noWithdrawals')}
          </p>
        )}
      </div>

      <div className="flex justify-between items-center mt-4 text-sm text-gray-400">
        <span>{t('wallet.showing', { from, to, total })}</span>
        <div className="flex items-center gap-2">
          <button
            disabled={page <= 1}
            onClick={() => setPage(page - 1)}
            className="px-3 py-1 bg-[#1e293b] rounded disabled:opacity-30"
          >
            {t('wallet.prev')}
          </button>
          <span>{t('wallet.pageOf', { page, pages })}</span>
          <button
            disabled={page >= pages}
            onClick={() => setPage(page + 1)}
            className="px-3 py-1 bg-[#1e293b] rounded disabled:opacity-30"
          >
            {t('wallet.next')}
          </button>
        </div>
      </div>

      {openId && (
        <WalletRequestModal key={openId} id={openId} onClose={() => setOpenId(null)} onChanged={reload} />
      )}
    </div>
  );
}
