import { Outlet, NavLink, useNavigate, useLocation } from 'react-router-dom';
import { useAuthStore } from '../stores/auth-store';
import { LayoutDashboard, Users, TrendingUp, Settings, LogOut, BarChart3, Globe, History, Image, Layers, CreditCard, Activity, FileText, Wallet, Coins } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { LANGUAGES, isRtl } from '../i18n';
import { useCallback, useEffect, useState, useRef } from 'react';
import { io, Socket } from 'socket.io-client';
import api from '../lib/api';
import { emitAdminEvent, WALLET_UPDATED } from '../lib/adminEvents';
import type { WalletSummary } from '../lib/wallet';

const navKeys = [
  { to: '/dashboard', icon: LayoutDashboard, key: 'dashboard', end: true },
  { to: '/dashboard/users', icon: Users, key: 'users' },
  { to: '/dashboard/wallet', icon: Wallet, key: 'wallet' },
  { to: '/dashboard/trades', icon: TrendingUp, key: 'trades' },
  { to: '/dashboard/history', icon: History, key: 'history' },
  { to: '/dashboard/symbols', icon: BarChart3, key: 'symbols' },
  { to: '/dashboard/categories', icon: Layers, key: 'categories' },
  { to: '/dashboard/slideshow', icon: Image, key: 'slideshow' },
  { to: '/dashboard/gold-prices', icon: Coins, key: 'goldPrices' },
  { to: '/dashboard/debit-cards', icon: CreditCard, key: 'debitCards' },
  { to: '/dashboard/active-debits', icon: Activity, key: 'activeDebits' },
  { to: '/dashboard/blog', icon: FileText, key: 'blog' },
  { to: '/dashboard/settings', icon: Settings, key: 'settings' },
];

export default function DashboardLayout() {
  const logout = useAuthStore((s) => s.logout);
  const navigate = useNavigate();
  const { t, i18n } = useTranslation();
  const [showLangMenu, setShowLangMenu] = useState(false);
  const [onlineCount, setOnlineCount] = useState(0);
  const [walletPending, setWalletPending] = useState(0);
  const socketRef = useRef<Socket | null>(null);
  const { pathname } = useLocation();

  // Pending deposits + withdrawals, for the badge on the wallet nav entry
  const loadWalletSummary = useCallback(() => {
    api.get<WalletSummary>('/wallet/admin/summary')
      .then(({ data }) => setWalletPending((data.pendingDeposits ?? 0) + (data.pendingWithdrawals ?? 0)))
      .catch(() => { /* keep the last count */ });
  }, []);

  useEffect(() => { loadWalletSummary(); }, [pathname, loadWalletSummary]);

  const currentLang = LANGUAGES.find((l) => l.code === i18n.language) || LANGUAGES[0];
  const rtl = isRtl(i18n.language);

  useEffect(() => {
    document.documentElement.dir = rtl ? 'rtl' : 'ltr';
    document.documentElement.lang = i18n.language;
  }, [i18n.language, rtl]);

  // Socket.IO for online user count
  useEffect(() => {
    const token = localStorage.getItem('admin_token');
    if (!token) return;
    const socket = io('/ws', { auth: { token }, transports: ['websocket'] });
    socketRef.current = socket;
    socket.on('admin:online-users', (data: { count: number }) => {
      setOnlineCount(data.count);
    });
    // A deposit/withdrawal was created or changed: refresh the badge and tell open pages
    socket.on(WALLET_UPDATED, (data: unknown) => {
      loadWalletSummary();
      emitAdminEvent(WALLET_UPDATED, data);
    });
    return () => { socket.disconnect(); socketRef.current = null; };
  }, [loadWalletSummary]);

  const changeLang = (code: string) => {
    i18n.changeLanguage(code);
    localStorage.setItem('admin_lang', code);
    setShowLangMenu(false);
  };

  return (
    <div className="flex h-screen" style={{ direction: rtl ? 'rtl' : 'ltr' }}>
      {/* Sidebar */}
      <aside className={`w-64 bg-[#1e293b] flex flex-col shrink-0 ${rtl ? 'border-l border-[#334155]' : 'border-r border-[#334155]'}`}>
        <div className="p-6 border-b border-[#334155]">
          <h1 className="text-xl font-bold text-[#D4AF37]">{t('brand')}</h1>
          <p className="text-sm text-gray-400">{t('adminPanel')}</p>
        </div>
        <nav className="flex-1 p-4 space-y-1 overflow-y-auto [scrollbar-width:thin] [scrollbar-color:#334155_transparent]">
          {navKeys.map((item) => (
            <NavLink
              key={item.to}
              to={item.to}
              end={item.end}
              className={({ isActive }) =>
                `flex items-center gap-3 px-4 py-3 rounded-lg text-sm transition-colors ${
                  isActive
                    ? 'bg-[#D4AF37]/10 text-[#D4AF37]'
                    : 'text-gray-400 hover:text-white hover:bg-white/5'
                }`
              }
            >
              <item.icon size={20} />
              <span className="flex-1">{t(`nav.${item.key}`)}</span>
              {item.key === 'users' && onlineCount > 0 && (
                <span className="bg-green-500 text-white text-[10px] font-bold rounded-full min-w-[18px] h-[18px] flex items-center justify-center px-1">
                  {onlineCount}
                </span>
              )}
              {item.key === 'wallet' && walletPending > 0 && (
                <span
                  title={t('wallet.pendingBadge', { count: walletPending })}
                  className="bg-[#D4AF37] text-black text-[10px] font-bold rounded-full min-w-[18px] h-[18px] flex items-center justify-center px-1"
                >
                  {walletPending > 99 ? '99+' : walletPending}
                </span>
              )}
            </NavLink>
          ))}
        </nav>

        {/* Language Switcher */}
        <div className="px-4 pb-2 relative">
          <button
            onClick={() => setShowLangMenu(!showLangMenu)}
            className="flex items-center gap-3 px-4 py-3 rounded-lg text-sm text-gray-400 hover:text-white hover:bg-white/5 w-full transition-colors"
          >
            <Globe size={20} />
            <span>{currentLang.label}</span>
          </button>
          {showLangMenu && (
            <div className={`absolute bottom-14 ${rtl ? 'right-4' : 'left-4'} bg-[#0f172a] border border-[#334155] rounded-lg shadow-xl overflow-hidden z-50 min-w-[140px]`}>
              {LANGUAGES.map((lang) => (
                <button
                  key={lang.code}
                  onClick={() => changeLang(lang.code)}
                  className={`block w-full px-4 py-2.5 text-sm transition-colors ${
                    rtl ? 'text-right' : 'text-left'
                  } ${
                    i18n.language === lang.code
                      ? 'bg-[#D4AF37]/10 text-[#D4AF37]'
                      : 'text-gray-400 hover:text-white hover:bg-white/5'
                  }`}
                >
                  {lang.label}
                </button>
              ))}
            </div>
          )}
        </div>

        <div className="p-4 border-t border-[#334155]">
          <button
            onClick={() => { logout(); navigate('/'); }}
            className="flex items-center gap-3 px-4 py-3 rounded-lg text-sm text-red-400 hover:bg-red-400/10 w-full transition-colors"
          >
            <LogOut size={20} />
            <span>{t('nav.logout')}</span>
          </button>
        </div>
      </aside>

      {/* Main content */}
      <main className="flex-1 overflow-auto p-8" style={{ direction: rtl ? 'rtl' : 'ltr' }}>
        <Outlet />
      </main>
    </div>
  );
}
