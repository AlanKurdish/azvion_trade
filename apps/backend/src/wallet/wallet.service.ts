import { HttpException, HttpStatus, Injectable, Logger } from '@nestjs/common';
import { createReadStream, promises as fs } from 'fs';
import { join } from 'path';
import {
  Prisma,
  WalletRequest,
  WalletRequestStatus,
  WalletRequestType,
} from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import { detectImage, isStoredName, MIME_BY_EXT, receiptsDir, saveImage } from '../common/storage';
import {
  AdminListQueryDto,
  AdminSetStatusDto,
  CreateDepositDto,
  CreateWithdrawalDto,
  FibSettingsDto,
} from './dto/wallet.dto';
import {
  appliedFor,
  balanceChange,
  MAX_PENDING_PER_TYPE,
  transactionNote,
  ZERO,
} from './wallet.rules';

export type WalletErrorCode =
  | 'not_found'
  | 'receipt_required'
  | 'receipt_invalid'
  | 'payment_number_used'
  | 'too_many_pending'
  | 'insufficient_balance'
  | 'not_pending'
  | 'stale'
  | 'deposits_closed'
  | 'withdrawals_closed';

export class WalletError extends HttpException {
  constructor(code: WalletErrorCode, message: string, status: HttpStatus, extra: Record<string, unknown> = {}) {
    super({ statusCode: status, code, message, ...extra }, status);
  }
}

const err = {
  notFound: () => new WalletError('not_found', 'Request not found.', HttpStatus.NOT_FOUND),
  receiptRequired: () =>
    new WalletError('receipt_required', 'Attach a picture of the transfer.', HttpStatus.UNPROCESSABLE_ENTITY),
  receiptInvalid: () =>
    new WalletError(
      'receipt_invalid',
      'The receipt must be a JPEG, PNG or WebP picture.',
      HttpStatus.UNPROCESSABLE_ENTITY,
    ),
  paymentNumberUsed: () =>
    new WalletError(
      'payment_number_used',
      'A deposit with this payment number was already sent.',
      HttpStatus.CONFLICT,
    ),
  tooManyPending: () =>
    new WalletError(
      'too_many_pending',
      `You already have ${MAX_PENDING_PER_TYPE} requests waiting. Wait for them to be checked.`,
      HttpStatus.TOO_MANY_REQUESTS,
      { limit: MAX_PENDING_PER_TYPE },
    ),
  insufficient: (balance: Prisma.Decimal, needed: Prisma.Decimal) =>
    new WalletError('insufficient_balance', 'Not enough balance.', HttpStatus.CONFLICT, {
      balance: Number(balance),
      needed: Number(needed),
    }),
  notPending: () =>
    new WalletError('not_pending', 'Only a request that is still waiting can be cancelled.', HttpStatus.CONFLICT),
  stale: () =>
    new WalletError('stale', 'This request was changed meanwhile. Reload it and try again.', HttpStatus.CONFLICT),
  depositsClosed: () =>
    new WalletError('deposits_closed', 'Deposits are not available right now.', HttpStatus.SERVICE_UNAVAILABLE),
  withdrawalsClosed: () =>
    new WalletError('withdrawals_closed', 'Withdrawals are not available right now.', HttpStatus.SERVICE_UNAVAILABLE),
};

const SETTING_KEYS = {
  account: 'wallet_fib_account',
  name: 'wallet_fib_name',
  note: 'wallet_fib_note',
  depositsOpen: 'wallet_deposits_open',
  withdrawalsOpen: 'wallet_withdrawals_open',
} as const;

type Actor = { id: string | null; role: 'USER' | 'ADMIN' };

const userSelect = { id: true, phone: true, firstName: true, lastName: true } as const;

/** Up to five words of a search box, so a full name finds the user. */
function searchWords(search?: string): string[] {
  return (search ?? '').trim().split(/\s+/).filter(Boolean).slice(0, 5);
}

@Injectable()
export class WalletService {
  private readonly logger = new Logger('Wallet');

  constructor(
    private readonly prisma: PrismaService,
    private readonly ws: WsGateway,
  ) {}

  // ── Settings ──────────────────────────────────────────────

  /** The settings as the admin saved them; both switches are on unless switched off. */
  async adminSettings() {
    const rows = await this.prisma.appSetting.findMany({
      where: { key: { in: Object.values(SETTING_KEYS) } },
    });
    const get = (key: string) => rows.find((r) => r.key === key)?.value ?? '';
    return {
      account: get(SETTING_KEYS.account),
      name: get(SETTING_KEYS.name),
      note: get(SETTING_KEYS.note),
      depositsOpen: get(SETTING_KEYS.depositsOpen) !== 'false',
      withdrawalsOpen: get(SETTING_KEYS.withdrawalsOpen) !== 'false',
    };
  }

  /** What is in effect: deposits also need a number to send to. */
  async settings() {
    const s = await this.adminSettings();
    return { ...s, depositsOpen: s.depositsOpen && s.account !== '' };
  }

  async updateSettings(dto: FibSettingsDto) {
    const values: Record<string, string> = {
      [SETTING_KEYS.account]: dto.account,
      [SETTING_KEYS.name]: dto.name,
      [SETTING_KEYS.note]: dto.note,
      [SETTING_KEYS.depositsOpen]: String(dto.depositsOpen),
      [SETTING_KEYS.withdrawalsOpen]: String(dto.withdrawalsOpen),
    };
    await this.prisma.$transaction(
      Object.entries(values).map(([key, value]) =>
        this.prisma.appSetting.upsert({ where: { key }, update: { value }, create: { key, value } }),
      ),
    );
    return this.adminSettings();
  }

  // ── User side ─────────────────────────────────────────────

  /** Balance figures, where to send money, and the latest requests. */
  async overview(userId: string) {
    const now = new Date();
    const [balance, cards, held, requests, settings] = await Promise.all([
      this.prisma.balance.findUnique({ where: { userId } }),
      this.prisma.userDebitCard.findMany({
        where: { userId, expiresAt: { gt: now } },
        select: { bonusAmount: true },
      }),
      this.prisma.walletRequest.aggregate({
        where: { userId, type: 'WITHDRAWAL', status: 'PENDING' },
        _sum: { appliedAmount: true },
      }),
      this.prisma.walletRequest.findMany({
        where: { userId },
        orderBy: { createdAt: 'desc' },
        take: 30,
      }),
      this.settings(),
    ]);
    const amount = Number(balance?.amount ?? 0);
    const bonus = cards.reduce((sum, c) => sum + Number(c.bonusAmount), 0);
    return {
      balance: amount,
      effectiveBalance: amount + bonus,
      // Card bonus can be traded with but not taken out.
      withdrawable: Math.max(0, amount),
      onHold: Number(held._sum.appliedAmount ?? 0),
      fib: settings,
      requests: requests.map((r) => this.userView(r)),
    };
  }

  async listMine(userId: string, page = 1, limit = 20) {
    const [rows, total] = await Promise.all([
      this.prisma.walletRequest.findMany({
        where: { userId },
        orderBy: { createdAt: 'desc' },
        skip: (page - 1) * limit,
        take: limit,
      }),
      this.prisma.walletRequest.count({ where: { userId } }),
    ]);
    return { requests: rows.map((r) => this.userView(r)), total, page, limit };
  }

  async createDeposit(userId: string, dto: CreateDepositDto, file?: { buffer: Buffer }) {
    if (!(await this.settings()).depositsOpen) throw err.depositsClosed();
    if (!file?.buffer?.length) throw err.receiptRequired();
    const kind = detectImage(file.buffer);
    if (!kind) throw err.receiptInvalid();
    await this.checkPendingLimit(userId, 'DEPOSIT');
    if (dto.paymentNumber) await this.checkPaymentNumber(dto.paymentNumber);

    const receiptFile = await saveImage(receiptsDir(), file.buffer, kind);
    try {
      const amount = new Prisma.Decimal(dto.amount);
      const created = await this.prisma.$transaction(async (tx) => {
        const req = await tx.walletRequest.create({
          data: {
            userId,
            type: 'DEPOSIT',
            requestedAmount: amount,
            amount,
            receiptFile,
            paymentNumber: dto.paymentNumber ?? null,
            userNote: dto.note ?? null,
          },
        });
        await tx.walletRequestLog.create({
          data: {
            requestId: req.id,
            actorId: userId,
            actorRole: 'USER',
            fromStatus: null,
            toStatus: 'PENDING',
            amount,
            balanceDelta: ZERO,
          },
        });
        return req;
      });
      this.ws.emitToAdmins('admin:wallet:updated', { id: created.id, type: created.type });
      return this.userView(created);
    } catch (e) {
      await fs.unlink(join(receiptsDir(), receiptFile)).catch(() => undefined);
      throw e;
    }
  }

  /** The amount is taken off the balance now and returned if the request is declined or cancelled. */
  async createWithdrawal(userId: string, dto: CreateWithdrawalDto) {
    if (!(await this.settings()).withdrawalsOpen) throw err.withdrawalsClosed();
    await this.checkPendingLimit(userId, 'WITHDRAWAL');
    const amount = new Prisma.Decimal(dto.amount);

    const created = await this.prisma.$transaction(async (tx) => {
      const held = await tx.balance.updateMany({
        where: { userId, amount: { gte: amount } },
        data: { amount: { decrement: amount } },
      });
      if (held.count === 0) {
        const balance = await tx.balance.findUnique({ where: { userId } });
        throw err.insufficient(balance?.amount ?? ZERO, amount);
      }
      const req = await tx.walletRequest.create({
        data: {
          userId,
          type: 'WITHDRAWAL',
          requestedAmount: amount,
          amount,
          appliedAmount: amount,
          payoutAccount: dto.payoutAccount,
          payoutName: dto.payoutName ?? null,
          userNote: dto.note ?? null,
        },
      });
      const change = amount.negated();
      await tx.transaction.create({
        data: {
          userId,
          type: 'WITHDRAWAL',
          amount: change,
          walletRequestId: req.id,
          note: transactionNote('WITHDRAWAL', null, 'PENDING', change),
        },
      });
      await tx.walletRequestLog.create({
        data: {
          requestId: req.id,
          actorId: userId,
          actorRole: 'USER',
          fromStatus: null,
          toStatus: 'PENDING',
          amount,
          balanceDelta: change,
        },
      });
      return req;
    });
    await this.announce(created, true);
    return this.userView(created);
  }

  async cancelMine(userId: string, id: string) {
    const req = await this.prisma.walletRequest.findUnique({ where: { id } });
    if (!req || req.userId !== userId) throw err.notFound();
    if (req.status !== 'PENDING') throw err.notPending();
    const updated = await this.transition(id, {
      actor: { id: userId, role: 'USER' },
      status: 'CANCELLED',
      expectedVersion: req.version,
      onlyFrom: 'PENDING',
    });
    return this.userView(updated);
  }

  /** The receipt picture, for its owner or an admin. */
  async receipt(id: string, viewer: { id: string; role: string }) {
    const req = await this.prisma.walletRequest.findUnique({ where: { id } });
    if (!req || (viewer.role !== 'ADMIN' && req.userId !== viewer.id)) throw err.notFound();
    if (!isStoredName(req.receiptFile)) throw err.notFound();
    const path = join(receiptsDir(), req.receiptFile);
    try {
      await fs.access(path);
    } catch {
      throw err.notFound();
    }
    const ext = req.receiptFile.split('.').pop()!;
    return { stream: createReadStream(path), mime: MIME_BY_EXT[ext] ?? 'application/octet-stream' };
  }

  // ── Admin side ────────────────────────────────────────────

  async adminList(q: AdminListQueryDto) {
    const page = q.page ?? 1;
    const limit = q.limit ?? 25;
    const where: Prisma.WalletRequestWhereInput = {
      ...(q.type ? { type: q.type } : {}),
      ...(q.status ? { status: q.status } : {}),
      // Every word must match the phone, a name or the payment number: "Wallet Tester", "0750".
      ...(searchWords(q.search).length
        ? {
            AND: searchWords(q.search).map((w) => ({
              OR: [
                { paymentNumber: { contains: w } },
                {
                  user: {
                    OR: [{ phone: { contains: w } }, { firstName: { contains: w } }, { lastName: { contains: w } }],
                  },
                },
              ],
            })),
          }
        : {}),
    };
    const [rows, total] = await Promise.all([
      this.prisma.walletRequest.findMany({
        where,
        include: { user: { select: userSelect } },
        orderBy: { createdAt: 'desc' },
        skip: (page - 1) * limit,
        take: limit,
      }),
      this.prisma.walletRequest.count({ where }),
    ]);
    return { requests: rows.map((r) => this.adminView(r)), total, page, limit };
  }

  async adminSummary() {
    const groups = await this.prisma.walletRequest.groupBy({
      by: ['type'],
      where: { status: 'PENDING' },
      _count: { _all: true },
    });
    const count = (t: WalletRequestType) => groups.find((g) => g.type === t)?._count._all ?? 0;
    return { pendingDeposits: count('DEPOSIT'), pendingWithdrawals: count('WITHDRAWAL') };
  }

  async adminGet(id: string) {
    const req = await this.prisma.walletRequest.findUnique({
      where: { id },
      include: {
        user: { select: { ...userSelect, balance: { select: { amount: true } } } },
        logs: { orderBy: { createdAt: 'desc' } },
      },
    });
    if (!req) throw err.notFound();
    const actorIds = [...new Set(req.logs.map((l) => l.actorId).filter((x): x is string => !!x))];
    const actors = actorIds.length
      ? await this.prisma.user.findMany({ where: { id: { in: actorIds } }, select: userSelect })
      : [];
    return {
      ...this.adminView(req),
      userBalance: Number(req.user.balance?.amount ?? 0),
      logs: req.logs.map((l) => ({
        id: l.id,
        actorRole: l.actorRole,
        actor: actors.find((a) => a.id === l.actorId) ?? null,
        fromStatus: l.fromStatus,
        toStatus: l.toStatus,
        amount: Number(l.amount),
        balanceDelta: Number(l.balanceDelta),
        note: l.note,
        createdAt: l.createdAt,
      })),
    };
  }

  async adminSetStatus(adminId: string, id: string, dto: AdminSetStatusDto) {
    await this.transition(id, {
      actor: { id: adminId, role: 'ADMIN' },
      status: dto.status,
      amount: dto.amount,
      adminNote: dto.adminNote,
      allowNegative: dto.allowNegative === true,
      expectedVersion: dto.version,
    });
    return this.adminGet(id);
  }

  // ── The one place that changes a request and the balance ──

  /**
   * Moves a request to `status` (and `amount`), and moves the balance by
   * whatever that changes in what the request adds or holds. The request,
   * the balance, a transaction and a log row change together or not at all.
   */
  async transition(
    id: string,
    opts: {
      actor: Actor;
      status: WalletRequestStatus;
      amount?: number;
      adminNote?: string;
      allowNegative?: boolean;
      expectedVersion?: number;
      onlyFrom?: WalletRequestStatus;
    },
  ): Promise<WalletRequest> {
    const result = await this.prisma.$transaction(async (tx) => {
      const req = await tx.walletRequest.findUnique({ where: { id } });
      if (!req) throw err.notFound();
      if (opts.expectedVersion !== undefined && opts.expectedVersion !== req.version) throw err.stale();
      if (opts.onlyFrom && req.status !== opts.onlyFrom) throw err.notPending();

      const amount = opts.amount !== undefined ? new Prisma.Decimal(opts.amount) : req.amount;
      const adminNote = opts.adminNote === undefined ? req.adminNote : opts.adminNote || null;
      const applied = appliedFor(req.type, opts.status, amount);
      const change = balanceChange(req.type, req.appliedAmount, applied);

      if (opts.status === req.status && amount.equals(req.amount) && adminNote === req.adminNote) {
        return { req, change: ZERO };
      }

      // Claims the row: a second change made from the same version finds nothing.
      const claimed = await tx.walletRequest.updateMany({
        where: { id, version: req.version },
        data: {
          status: opts.status,
          amount,
          appliedAmount: applied,
          adminNote,
          ...(opts.actor.role === 'ADMIN' ? { reviewedById: opts.actor.id, reviewedAt: new Date() } : {}),
          version: { increment: 1 },
        },
      });
      if (claimed.count === 0) throw err.stale();

      if (change.isNegative()) {
        const take = change.negated();
        const taken = await tx.balance.updateMany({
          where: opts.allowNegative ? { userId: req.userId } : { userId: req.userId, amount: { gte: take } },
          data: { amount: { decrement: take } },
        });
        if (taken.count === 0) {
          const balance = await tx.balance.findUnique({ where: { userId: req.userId } });
          throw err.insufficient(balance?.amount ?? ZERO, take);
        }
      } else if (!change.isZero()) {
        await tx.balance.upsert({
          where: { userId: req.userId },
          update: { amount: { increment: change } },
          create: { userId: req.userId, amount: change },
        });
      }

      if (!change.isZero()) {
        await tx.transaction.create({
          data: {
            userId: req.userId,
            type: req.type,
            amount: change,
            walletRequestId: req.id,
            note: transactionNote(req.type, req.status, opts.status, change),
          },
        });
      }

      await tx.walletRequestLog.create({
        data: {
          requestId: req.id,
          actorId: opts.actor.id,
          actorRole: opts.actor.role,
          fromStatus: req.status,
          toStatus: opts.status,
          amount,
          balanceDelta: change,
          note: adminNote !== req.adminNote ? adminNote : null,
        },
      });

      const updated = await tx.walletRequest.findUnique({ where: { id } });
      return { req: updated!, change };
    });

    await this.announce(result.req, !result.change.isZero());
    if (opts.actor.role === 'ADMIN') {
      this.logger.log(
        `Request ${id} (${result.req.type}) -> ${result.req.status} ${result.req.amount} by admin ${opts.actor.id}`,
      );
    }
    return result.req;
  }

  private async checkPendingLimit(userId: string, type: WalletRequestType) {
    const pending = await this.prisma.walletRequest.count({ where: { userId, type, status: 'PENDING' } });
    if (pending >= MAX_PENDING_PER_TYPE) throw err.tooManyPending();
  }

  /** One transfer is credited once: its number is free again only if that deposit was declined or cancelled. */
  private async checkPaymentNumber(paymentNumber: string) {
    const used = await this.prisma.walletRequest.count({
      where: { type: 'DEPOSIT', paymentNumber, status: { in: ['PENDING', 'APPROVED'] } },
    });
    if (used > 0) throw err.paymentNumberUsed();
  }

  private async announce(req: WalletRequest, balanceMoved: boolean) {
    this.ws.emitToUser(req.userId, 'wallet:updated', { id: req.id, status: req.status });
    if (balanceMoved) {
      const balance = await this.prisma.balance.findUnique({ where: { userId: req.userId } });
      this.ws.emitToUser(req.userId, 'balance:updated', { balance: balance?.amount });
    }
    this.ws.emitToAdmins('admin:wallet:updated', { id: req.id, type: req.type, status: req.status });
  }

  private userView(r: WalletRequest) {
    return {
      id: r.id,
      type: r.type,
      status: r.status,
      requestedAmount: Number(r.requestedAmount),
      amount: Number(r.amount),
      hasReceipt: !!r.receiptFile,
      paymentNumber: r.paymentNumber,
      payoutAccount: r.payoutAccount,
      payoutName: r.payoutName,
      userNote: r.userNote,
      adminNote: r.adminNote,
      createdAt: r.createdAt,
      reviewedAt: r.reviewedAt,
    };
  }

  private adminView(r: WalletRequest & { user?: Record<string, unknown> }) {
    return {
      ...this.userView(r),
      userId: r.userId,
      user: r.user ?? null,
      appliedAmount: Number(r.appliedAmount),
      reviewedById: r.reviewedById,
      version: r.version,
      updatedAt: r.updatedAt,
    };
  }
}
