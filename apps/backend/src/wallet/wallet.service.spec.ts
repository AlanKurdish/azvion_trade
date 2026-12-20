import 'reflect-metadata';
import { mkdtempSync, readdirSync, rmSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';
import { Prisma, WalletRequestStatus, WalletRequestType } from '@prisma/client';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { WalletService } from './wallet.service';
import { appliedFor } from './wallet.rules';
import { AdminSetStatusDto, CreateDepositDto } from './dto/wallet.dto';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';

const D = (v: number | string | Prisma.Decimal) => new Prisma.Decimal(v);
type Row = Record<string, any>;

/** Just enough of Prisma for the wallet, in memory, with rollback on a thrown transaction. */
class FakePrisma {
  requests: Row[] = [];
  balances: Row[] = [];
  transactions: Row[] = [];
  logs: Row[] = [];
  settings: Row[] = [{ key: 'wallet_fib_account', value: '0750 000 0000' }];
  private seq = 0;

  private id(prefix: string) {
    this.seq += 1;
    return `${prefix}-${String(this.seq).padStart(4, '0')}-0000-0000-000000000000`.slice(0, 36);
  }

  private matches(row: Row, where: Row): boolean {
    return Object.entries(where).every(([key, cond]) => {
      const value = row[key];
      if (cond && typeof cond === 'object' && 'gte' in cond) return D(value).gte(cond.gte);
      if (cond && typeof cond === 'object' && 'in' in cond) return cond.in.includes(value);
      return value === cond;
    });
  }

  private apply(row: Row, data: Row) {
    for (const [key, value] of Object.entries(data)) {
      if (value && typeof value === 'object' && 'increment' in value) {
        row[key] = typeof row[key] === 'number' ? row[key] + value.increment : D(row[key]).plus(value.increment);
      } else if (value && typeof value === 'object' && 'decrement' in value) {
        row[key] = D(row[key]).minus(value.decrement);
      } else row[key] = value;
    }
    row.updatedAt = new Date();
  }

  private snapshot() {
    const copy = (rows: Row[]) => rows.map((r) => ({ ...r }));
    return {
      requests: copy(this.requests),
      balances: copy(this.balances),
      transactions: copy(this.transactions),
      logs: copy(this.logs),
    };
  }

  $transaction = async (arg: any) => {
    if (Array.isArray(arg)) return Promise.all(arg);
    const saved = this.snapshot();
    try {
      return await arg(this);
    } catch (e) {
      Object.assign(this, saved);
      throw e;
    }
  };

  appSetting = {
    findMany: async () => this.settings.map((r) => ({ ...r })),
  };

  walletRequest = {
    findUnique: async ({ where }: Row) => {
      const row = this.requests.find((r) => r.id === where.id);
      return row ? { ...row } : null;
    },
    create: async ({ data }: Row) => {
      const row = {
        id: this.id('req'),
        status: 'PENDING',
        appliedAmount: D(0),
        receiptFile: null,
        paymentNumber: null,
        payoutAccount: null,
        payoutName: null,
        userNote: null,
        adminNote: null,
        reviewedById: null,
        reviewedAt: null,
        version: 0,
        createdAt: new Date(),
        updatedAt: new Date(),
        ...data,
      };
      this.requests.push(row);
      return { ...row };
    },
    updateMany: async ({ where, data }: Row) => {
      const rows = this.requests.filter((r) => this.matches(r, where));
      rows.forEach((r) => this.apply(r, data));
      return { count: rows.length };
    },
    count: async ({ where }: Row) => this.requests.filter((r) => this.matches(r, where)).length,
  };

  balance = {
    findUnique: async ({ where }: Row) => {
      const row = this.balances.find((r) => r.userId === where.userId);
      return row ? { ...row } : null;
    },
    updateMany: async ({ where, data }: Row) => {
      const rows = this.balances.filter((r) => this.matches(r, where));
      rows.forEach((r) => this.apply(r, data));
      return { count: rows.length };
    },
    upsert: async ({ where, update, create }: Row) => {
      const row = this.balances.find((r) => r.userId === where.userId);
      if (row) this.apply(row, update);
      else this.balances.push({ ...create, amount: D(create.amount) });
      return {};
    },
  };

  transaction = {
    create: async ({ data }: Row) => {
      this.transactions.push({ ...data, amount: D(data.amount) });
      return data;
    },
  };

  walletRequestLog = {
    create: async ({ data }: Row) => {
      this.logs.push({ ...data });
      return data;
    },
  };
}

const ws = { emitToUser: jest.fn(), emitToAdmins: jest.fn(), broadcastToAll: jest.fn() };
const USER = 'user-1';
const ADMIN = { id: 'admin-1', role: 'ADMIN' as const };
const START = 1000;

function setup(balance = START) {
  const prisma = new FakePrisma();
  prisma.balances.push({ userId: USER, amount: D(balance) });
  const service = new WalletService(prisma as unknown as PrismaService, ws as unknown as WsGateway);
  return { prisma, service };
}

const balanceOf = (p: FakePrisma) => Number(p.balances.find((b) => b.userId === USER)!.amount);

/** Balance, what each request says it applied, and the transactions must all agree. */
function expectConsistent(p: FakePrisma, start = START) {
  const txSum = p.transactions.reduce((s, t) => s.plus(t.amount), D(0));
  expect(balanceOf(p)).toBeCloseTo(start + Number(txSum), 2);
  for (const r of p.requests) {
    expect(Number(r.appliedAmount)).toBe(Number(appliedFor(r.type, r.status, D(r.amount))));
    const own = p.transactions.filter((t) => t.walletRequestId === r.id).reduce((s, t) => s.plus(t.amount), D(0));
    const expected = r.type === 'DEPOSIT' ? Number(r.appliedAmount) : -Number(r.appliedAmount);
    expect(Number(own)).toBeCloseTo(expected, 2);
  }
}

const PNG = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');

async function codeOf(p: Promise<unknown>) {
  try {
    await p;
  } catch (e: any) {
    return e.getResponse?.() ?? e;
  }
  throw new Error('expected an error');
}

describe('WalletService', () => {
  let storage: string;
  beforeAll(() => {
    storage = mkdtempSync(join(tmpdir(), 'azin-wallet-'));
    process.env.STORAGE_DIR = storage;
  });
  afterAll(() => {
    delete process.env.STORAGE_DIR;
    rmSync(storage, { recursive: true, force: true });
  });

  async function makeRequest(service: WalletService, type: WalletRequestType) {
    if (type === 'DEPOSIT') return service.createDeposit(USER, { amount: 100 }, { buffer: PNG });
    return service.createWithdrawal(USER, { amount: 100, payoutAccount: '07501234567' });
  }

  const statuses: WalletRequestStatus[] = ['PENDING', 'APPROVED', 'DECLINED'];

  describe.each<WalletRequestType>(['DEPOSIT', 'WITHDRAWAL'])('%s: every admin move with an amount change', (type) => {
    for (const from of statuses) {
      for (const to of statuses) {
        it(`${from} -> ${to}, 100 -> 80`, async () => {
          const { prisma, service } = setup();
          const req = await makeRequest(service, type);
          if (from !== 'PENDING') await service.transition(req.id, { actor: ADMIN, status: from });
          expectConsistent(prisma);

          await service.transition(req.id, { actor: ADMIN, status: to, amount: 80 });
          expectConsistent(prisma);

          const counted = type === 'DEPOSIT' ? (to === 'APPROVED' ? 80 : 0) : to === 'DECLINED' ? 0 : -80;
          expect(balanceOf(prisma)).toBeCloseTo(START + counted, 2);
          expect(prisma.requests[0]).toMatchObject({ status: to });
          expect(Number(prisma.requests[0].requestedAmount)).toBe(100); // what the user wrote stays
        });
      }
    }
  });

  it('approve, decline, undo, approve again: the balance follows every time', async () => {
    const { prisma, service } = setup();
    const req = await makeRequest(service, 'DEPOSIT');
    const steps: [WalletRequestStatus, number][] = [
      ['APPROVED', START + 100],
      ['DECLINED', START],
      ['PENDING', START],
      ['APPROVED', START + 100],
      ['APPROVED', START + 100], // same again: no-op
    ];
    for (const [status, balance] of steps) {
      await service.transition(req.id, { actor: ADMIN, status });
      expect(balanceOf(prisma)).toBeCloseTo(balance, 2);
      expectConsistent(prisma);
    }
    expect(prisma.transactions).toHaveLength(3);
  });

  it('changing the amount of an approved deposit moves only the difference', async () => {
    const { prisma, service } = setup();
    const req = await makeRequest(service, 'DEPOSIT');
    await service.transition(req.id, { actor: ADMIN, status: 'APPROVED' });
    await service.transition(req.id, { actor: ADMIN, status: 'APPROVED', amount: 150 });
    expect(balanceOf(prisma)).toBeCloseTo(START + 150, 2);
    expect(prisma.transactions.map((t) => Number(t.amount))).toEqual([100, 50]);
    expectConsistent(prisma);
  });

  it('a withdrawal is held at once and returned when declined or cancelled', async () => {
    const { prisma, service } = setup();
    const w1 = await makeRequest(service, 'WITHDRAWAL');
    expect(balanceOf(prisma)).toBe(900);
    await service.transition(w1.id, { actor: ADMIN, status: 'DECLINED' });
    expect(balanceOf(prisma)).toBe(1000);

    const w2 = await makeRequest(service, 'WITHDRAWAL');
    await service.cancelMine(USER, w2.id);
    expect(balanceOf(prisma)).toBe(1000);
    expect(prisma.requests[1].status).toBe('CANCELLED');
    expect(await codeOf(service.cancelMine(USER, w2.id))).toMatchObject({ code: 'not_pending' });
    expect(await codeOf(service.cancelMine('someone-else', w1.id))).toMatchObject({ code: 'not_found' });
    expectConsistent(prisma);
  });

  it('refuses a withdrawal larger than the balance and keeps nothing', async () => {
    const { prisma, service } = setup(50);
    const e = await codeOf(service.createWithdrawal(USER, { amount: 100, payoutAccount: '0750' }));
    expect(e).toMatchObject({ code: 'insufficient_balance', balance: 50, needed: 100 });
    expect(prisma.requests).toHaveLength(0);
    expect(balanceOf(prisma)).toBe(50);
  });

  it('undoing an approved deposit the user already spent needs allowNegative', async () => {
    const { prisma, service } = setup(0);
    const req = await makeRequest(service, 'DEPOSIT');
    await service.transition(req.id, { actor: ADMIN, status: 'APPROVED' });
    prisma.balances[0].amount = D(30); // spent 70 on trades

    const e = await codeOf(service.transition(req.id, { actor: ADMIN, status: 'DECLINED' }));
    expect(e).toMatchObject({ code: 'insufficient_balance', balance: 30, needed: 100 });
    // Rolled back: still approved, nothing moved.
    expect(prisma.requests[0]).toMatchObject({ status: 'APPROVED', version: 1 });
    expect(balanceOf(prisma)).toBe(30);

    await service.transition(req.id, { actor: ADMIN, status: 'DECLINED', allowNegative: true });
    expect(balanceOf(prisma)).toBe(-70);
  });

  it('putting a declined withdrawal back needs the money again', async () => {
    const { prisma, service } = setup(100);
    const w = await makeRequest(service, 'WITHDRAWAL');
    await service.transition(w.id, { actor: ADMIN, status: 'DECLINED' });
    prisma.balances[0].amount = D(20);
    expect(await codeOf(service.transition(w.id, { actor: ADMIN, status: 'APPROVED' }))).toMatchObject({
      code: 'insufficient_balance',
    });
    expect(prisma.requests[0].status).toBe('DECLINED');
  });

  it('a second admin acting on an old version is refused', async () => {
    const { prisma, service } = setup();
    const req = await makeRequest(service, 'DEPOSIT');
    await service.transition(req.id, { actor: ADMIN, status: 'APPROVED', expectedVersion: 0 });
    const e = await codeOf(service.transition(req.id, { actor: ADMIN, status: 'DECLINED', expectedVersion: 0 }));
    expect(e).toMatchObject({ code: 'stale' });
    expect(balanceOf(prisma)).toBe(START + 100);
  });

  it('keeps the admin note and records who decided', async () => {
    const { prisma, service } = setup();
    const req = await makeRequest(service, 'DEPOSIT');
    await service.transition(req.id, { actor: ADMIN, status: 'DECLINED', adminNote: 'Receipt is unreadable' });
    expect(prisma.requests[0]).toMatchObject({ adminNote: 'Receipt is unreadable', reviewedById: 'admin-1' });
    expect(prisma.logs.at(-1)).toMatchObject({ fromStatus: 'PENDING', toStatus: 'DECLINED', actorRole: 'ADMIN' });
  });

  describe('deposits', () => {
    it('needs a receipt that really is a picture', async () => {
      const { service } = setup();
      expect(await codeOf(service.createDeposit(USER, { amount: 10 }))).toMatchObject({ code: 'receipt_required' });
      const fake = { buffer: Buffer.from('<html>this is not an image</html>') };
      expect(await codeOf(service.createDeposit(USER, { amount: 10 }, fake))).toMatchObject({
        code: 'receipt_invalid',
      });
    });

    it('keeps the payment number and refuses the same transfer twice', async () => {
      const { service } = setup();
      const deposit = (user: string, paymentNumber?: string) =>
        service.createDeposit(user, { amount: 10, paymentNumber }, { buffer: PNG });
      const first = await deposit(USER, 'FIB123');
      expect(first.paymentNumber).toBe('FIB123');
      expect(await codeOf(deposit(USER, 'FIB123'))).toMatchObject({ statusCode: 409, code: 'payment_number_used' });
      expect(await codeOf(deposit('user-2', 'FIB123'))).toMatchObject({ code: 'payment_number_used' });

      await service.transition(first.id, { actor: ADMIN, status: 'APPROVED' });
      expect(await codeOf(deposit(USER, 'FIB123'))).toMatchObject({ code: 'payment_number_used' });
      // A declined request may be sent again, for example with a better picture.
      await service.transition(first.id, { actor: ADMIN, status: 'DECLINED' });
      await expect(deposit(USER, 'FIB123')).resolves.toMatchObject({ status: 'PENDING' });
      // Version 1.0.2 sends no number.
      await expect(deposit(USER)).resolves.toMatchObject({ paymentNumber: null });
    });

    it('stores the receipt under a new name and serves it to the owner and admins only', async () => {
      const { service } = setup();
      const req = await makeRequest(service, 'DEPOSIT');
      const files = readdirSync(join(storage, 'receipts'));
      expect(files.some((f) => /^[0-9a-f-]{36}\.png$/.test(f))).toBe(true);
      const own = await service.receipt(req.id, { id: USER, role: 'USER' });
      own.stream.destroy();
      expect(own.mime).toBe('image/png');
      const admin = await service.receipt(req.id, { id: 'admin-1', role: 'ADMIN' });
      admin.stream.destroy();
      expect(await codeOf(service.receipt(req.id, { id: 'other', role: 'USER' }))).toMatchObject({
        code: 'not_found',
      });
    });

    it('allows only a few waiting requests', async () => {
      const { service } = setup();
      for (let i = 0; i < 3; i++) await makeRequest(service, 'DEPOSIT');
      expect(await codeOf(makeRequest(service, 'DEPOSIT'))).toMatchObject({ code: 'too_many_pending' });
    });

    it('is closed until the admin sets a FIB number', async () => {
      const { prisma, service } = setup();
      prisma.settings = [];
      expect(await codeOf(makeRequest(service, 'DEPOSIT'))).toMatchObject({ code: 'deposits_closed' });
      // The admin still sees the switch as saved, so saving the form keeps it on.
      expect((await service.adminSettings()).depositsOpen).toBe(true);
      expect((await service.settings()).depositsOpen).toBe(false);
    });
  });

  describe('input', () => {
    it('reads the multipart amount as a number', async () => {
      const dto = plainToInstance(CreateDepositDto, { amount: '250.5', note: '  ' });
      expect(await validate(dto)).toHaveLength(0);
      expect(dto.amount).toBe(250.5);
      expect(dto.note).toBeUndefined();
      const bad = plainToInstance(CreateDepositDto, { amount: '0.5' });
      expect((await validate(bad)).map((e) => e.property)).toEqual(['amount']);
    });

    it('reads a payment number in one spelling', async () => {
      const read = (paymentNumber: string) => plainToInstance(CreateDepositDto, { amount: '10', paymentNumber });
      expect(read(' 1234 5678 ').paymentNumber).toBe('12345678');
      expect(read('١٢٣۴').paymentNumber).toBe('1234');
      expect(read('FIB-9a').paymentNumber).toBe('FIB-9a');
      expect(read('   ').paymentNumber).toBeUndefined();
      expect((await validate(read('9'.repeat(51)))).map((e) => e.property)).toEqual(['paymentNumber']);
    });

    it('lets the admin pick only pending, approved or declined', async () => {
      const ok = plainToInstance(AdminSetStatusDto, { status: 'APPROVED', amount: '80', version: 2 });
      expect(await validate(ok)).toHaveLength(0);
      const bad = plainToInstance(AdminSetStatusDto, { status: 'CANCELLED' });
      expect((await validate(bad)).map((e) => e.property)).toEqual(['status']);
    });
  });
});
