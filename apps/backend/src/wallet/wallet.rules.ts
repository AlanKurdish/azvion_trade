import { Prisma, WalletRequestStatus, WalletRequestType } from '@prisma/client';

export const ZERO = new Prisma.Decimal(0);

/** A user may have at most this many requests of one type waiting. */
export const MAX_PENDING_PER_TYPE = 3;
export const MIN_AMOUNT = 1;
export const MAX_AMOUNT = 1_000_000;

/** Statuses an admin can put a request in. CANCELLED is the user's own. */
export const ADMIN_STATUSES: WalletRequestStatus[] = ['PENDING', 'APPROVED', 'DECLINED'];

/**
 * What a request in this state does to the balance: a deposit adds its
 * amount while approved; a withdrawal holds its amount from the moment it
 * is asked for until it is declined or cancelled.
 */
export function appliedFor(
  type: WalletRequestType,
  status: WalletRequestStatus,
  amount: Prisma.Decimal,
): Prisma.Decimal {
  if (type === 'DEPOSIT') return status === 'APPROVED' ? amount : ZERO;
  return status === 'PENDING' || status === 'APPROVED' ? amount : ZERO;
}

/**
 * The change to the user's balance when the applied amount moves from
 * `before` to `after`: positive adds money, negative takes it.
 */
export function balanceChange(
  type: WalletRequestType,
  before: Prisma.Decimal,
  after: Prisma.Decimal,
): Prisma.Decimal {
  const diff = after.minus(before);
  return type === 'DEPOSIT' ? diff : diff.negated();
}

/** Note for the balance transaction a change writes. */
export function transactionNote(
  type: WalletRequestType,
  from: WalletRequestStatus | null,
  to: WalletRequestStatus,
  change: Prisma.Decimal,
): string {
  const sameStatus = from === to;
  if (type === 'DEPOSIT') {
    if (sameStatus) return 'Deposit amount changed';
    return change.isPositive() ? 'Deposit approved' : `Deposit approval undone (${to.toLowerCase()})`;
  }
  if (from === null) return 'Withdrawal requested, amount on hold';
  if (sameStatus) return 'Withdrawal amount changed';
  if (change.isPositive()) return `Withdrawal ${to.toLowerCase()}, amount returned`;
  return `Withdrawal ${to.toLowerCase()}, amount on hold again`;
}
