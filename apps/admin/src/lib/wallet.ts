/** Types and balance rules for the admin's deposits & withdrawals page (mirrors backend wallet.rules.ts). */

export const WALLET_TYPES = ['DEPOSIT', 'WITHDRAWAL'] as const;
export type WalletType = (typeof WALLET_TYPES)[number];

export const WALLET_STATUSES = ['PENDING', 'APPROVED', 'DECLINED', 'CANCELLED'] as const;
export type WalletStatus = (typeof WALLET_STATUSES)[number];

/** Statuses the admin can set. CANCELLED is the user's own. */
export const ADMIN_STATUSES = ['PENDING', 'APPROVED', 'DECLINED'] as const;
export type AdminStatus = (typeof ADMIN_STATUSES)[number];

export const MAX_AMOUNT = 1_000_000;
export const NOTE_MAX = 500;

export interface WalletUser {
  id: string;
  phone: string;
  firstName: string | null;
  lastName: string | null;
}

export interface WalletRequest {
  id: string;
  type: WalletType;
  status: WalletStatus;
  requestedAmount: number;
  amount: number;
  appliedAmount: number;
  hasReceipt: boolean;
  /** Deposit: the payment number from the FIB transfer. Missing on requests from app 1.0.2. */
  paymentNumber: string | null;
  payoutAccount: string | null;
  payoutName: string | null;
  userNote: string | null;
  adminNote: string | null;
  createdAt: string;
  reviewedAt: string | null;
  updatedAt: string;
  version: number;
  userId: string;
  user: WalletUser | null;
}

export interface WalletLog {
  id: string;
  actorRole: 'USER' | 'ADMIN';
  actor: WalletUser | null;
  fromStatus: WalletStatus | null;
  toStatus: WalletStatus;
  amount: number;
  balanceDelta: number;
  note: string | null;
  createdAt: string;
}

export interface WalletRequestDetail extends WalletRequest {
  userBalance: number;
  logs: WalletLog[];
}

export interface WalletList {
  requests: WalletRequest[];
  total: number;
  page: number;
  limit: number;
}

export interface WalletSummary {
  pendingDeposits: number;
  pendingWithdrawals: number;
}

export interface FibSettings {
  account: string;
  name: string;
  note: string;
  depositsOpen: boolean;
  withdrawalsOpen: boolean;
}

/** What a request in this state takes from or adds to the balance (always >= 0). */
export function appliedFor(type: WalletType, status: WalletStatus, amount: number): number {
  if (type === 'DEPOSIT') return status === 'APPROVED' ? amount : 0;
  return status === 'PENDING' || status === 'APPROVED' ? amount : 0;
}

/** How the user's balance moves if the request goes to `status` with `amount`: + adds, - takes. */
export function balanceEffect(req: WalletRequest, status: WalletStatus, amount: number): number {
  const diff = appliedFor(req.type, status, amount) - req.appliedAmount;
  return round2(req.type === 'DEPOSIT' ? diff : -diff);
}

export function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

/** Parses an amount the admin typed: > 0, at most 2 decimals, at most MAX_AMOUNT. Null when invalid. */
export function parseAmount(input: string): number | null {
  const v = input.trim();
  if (!/^\d+(\.\d{1,2})?$/.test(v)) return null;
  const n = Number(v);
  return n > 0 && n <= MAX_AMOUNT ? n : null;
}

export function formatMoney(n: number, signed = false): string {
  const abs = Math.abs(n).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  if (n < 0) return `-$${abs}`;
  return signed && n > 0 ? `+$${abs}` : `$${abs}`;
}

/**
 * Wraps text in a left-to-right isolate (LRI ... PDI) so a money value keeps
 * its shape (e.g. "-$60.00") inside an Arabic or Kurdish sentence.
 */
export function ltr(text: string): string {
  return `⁦${text}⁩`;
}

export function userName(u: WalletUser | null | undefined): string {
  if (!u) return '';
  return [u.firstName, u.lastName].filter(Boolean).join(' ');
}

export const STATUS_STYLES: Record<WalletStatus, string> = {
  PENDING: 'bg-amber-500/20 text-amber-400',
  APPROVED: 'bg-green-500/20 text-green-400',
  DECLINED: 'bg-red-500/20 text-red-400',
  CANCELLED: 'bg-gray-500/20 text-gray-400',
};
