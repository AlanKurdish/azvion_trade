import { Logger } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { TradesService } from './trades.service';
import { PrismaService } from '../prisma/prisma.service';
import { MetatraderService } from '../metatrader/metatrader.service';
import { WsGateway } from '../websocket/websocket.gateway';

// Ships as ES modules only, which jest does not load; the MT5 client here is a fake.
jest.mock('uuid', () => ({ v4: () => 'request-id' }));

const D = (v: Prisma.Decimal.Value) => new Prisma.Decimal(v);

describe('TradesService.openTrade', () => {
  let balance: Prisma.Decimal;
  let bonus: number;
  let trades: any[];
  let failCreate: boolean;
  let mt: { getPrice: jest.Mock; openPosition: jest.Mock; closePosition: jest.Mock };
  let ws: { emitToUser: jest.Mock; emitAdminTradeOpened: jest.Mock };
  let service: TradesService;

  beforeEach(() => {
    jest.spyOn(Logger.prototype, 'warn').mockImplementation();
    jest.spyOn(console, 'log').mockImplementation();
    balance = D(2000);
    bonus = 0;
    trades = [];
    failCreate = false;
    mt = {
      getPrice: jest.fn().mockResolvedValue({ bid: 1894, ask: 1895 }),
      openPosition: jest.fn().mockResolvedValue({ orderId: '1', positionId: '777', openPrice: 1895 }),
      closePosition: jest.fn().mockResolvedValue({ closePrice: 1894, profit: -1 }),
    };
    ws = { emitToUser: jest.fn(), emitAdminTradeOpened: jest.fn() };
    const prisma: any = {
      symbol: {
        findUnique: async () => ({
          id: 's', mtSymbol: 'XAUUSD', displayName: 'Gold', isTradable: true, isReadOnly: false,
          formula: null, lotSize: D('0.01'), commission: D(5), commissionUser: D(5), commissionShop: D(5),
        }),
      },
      user: { findUnique: async () => ({ firstName: 'A', lastName: 'B', phone: '1', role: 'USER' }) },
      userDebitCard: { findMany: async () => (bonus ? [{ bonusAmount: D(bonus) }] : []) },
      balance: {
        findUnique: async () => ({ amount: balance }),
        updateMany: async ({ where, data }: any) => {
          if (balance.lt(where.amount.gte)) return { count: 0 };
          balance = balance.minus(data.amount.decrement);
          return { count: 1 };
        },
      },
      trade: {
        create: async ({ data }: any) => {
          if (failCreate) throw new Error('database went away');
          trades.push(data);
          return { id: 't1', ...data };
        },
      },
      transaction: { create: async () => ({}) },
    };
    prisma.$transaction = async (run: any) => {
      const before = balance;
      try {
        return await run(prisma);
      } catch (e) {
        balance = before;
        throw e;
      }
    };
    service = new TradesService(
      prisma as PrismaService,
      mt as unknown as MetatraderService,
      ws as unknown as WsGateway,
    );
  });
  afterEach(() => jest.restoreAllMocks());

  it('holds the buy price and keeps the position', async () => {
    await service.openTrade('u', 's');
    expect(balance.toNumber()).toBe(100);
    expect(trades).toHaveLength(1);
    expect(mt.closePosition).not.toHaveBeenCalled();
  });

  it('closes the position when a withdrawal took the money meanwhile', async () => {
    mt.openPosition.mockImplementation(async () => {
      balance = D(0);
      return { orderId: '1', positionId: '777', openPrice: 1895 };
    });
    await expect(service.openTrade('u', 's')).rejects.toThrow('Insufficient balance');
    expect(mt.closePosition).toHaveBeenCalledWith('777');
    expect(balance.toNumber()).toBe(0);
    expect(trades).toHaveLength(0);
    expect(ws.emitAdminTradeOpened).not.toHaveBeenCalled();
  });

  it('closes the position and gives the money back when the trade cannot be saved', async () => {
    failCreate = true;
    await expect(service.openTrade('u', 's')).rejects.toThrow('database went away');
    expect(mt.closePosition).toHaveBeenCalledWith('777');
    expect(balance.toNumber()).toBe(2000);
  });

  it('says so in the log when that position cannot be closed, and keeps the first error', async () => {
    const error = jest.spyOn(Logger.prototype, 'error').mockImplementation();
    failCreate = true;
    mt.closePosition.mockRejectedValue(new Error('Close failed'));
    await expect(service.openTrade('u', 's')).rejects.toThrow('database went away');
    expect(error).toHaveBeenCalledWith(expect.stringContaining('777'));
  });

  it('is refused without a live price, instead of costing only the fee', async () => {
    mt.getPrice.mockResolvedValue({ bid: 0, ask: 0 });
    await expect(service.openTrade('u', 's')).rejects.toThrow('no live price');
    expect(mt.openPosition).not.toHaveBeenCalled();
    expect(balance.toNumber()).toBe(2000);
  });

  it('has nothing to close for a simulated position', async () => {
    failCreate = true;
    mt.openPosition.mockResolvedValue({ orderId: 'mock-1', positionId: 'mock-1', openPrice: 0 });
    await expect(service.openTrade('u', 's')).rejects.toThrow('database went away');
    expect(mt.closePosition).not.toHaveBeenCalled();
  });

  it('still lets an active card cover the buy price', async () => {
    balance = D(900);
    bonus = 1000;
    await service.openTrade('u', 's');
    expect(balance.toNumber()).toBe(-1000);
  });
});

describe('TradesService while MetaTrader is away', () => {
  it.each([
    ['the customer', (s: TradesService) => s.closeTrade('u', 't')],
    ['an admin', (s: TradesService) => s.adminCloseTrade('t')],
  ])('leaves the trade of %s open and the balance as it is', async (_who, close) => {
    const $transaction = jest.fn();
    const emitToUser = jest.fn();
    const service = new TradesService(
      {
        trade: { findUnique: async () => ({ id: 't', userId: 'u', status: 'OPEN', mtOrderId: '777', symbol: {} }) },
        $transaction,
      } as unknown as PrismaService,
      { closePosition: async () => { throw new Error('MetaTrader is not connected'); } } as unknown as MetatraderService,
      { emitToUser } as unknown as WsGateway,
    );
    await expect(close(service)).rejects.toThrow('MetaTrader is not connected');
    expect($transaction).not.toHaveBeenCalled();
    expect(emitToUser).not.toHaveBeenCalled();
  });
});

describe('TradesService close prices', () => {
  const GRAM = 'ask/31.1035';
  let trade: any;
  let mt: { getPrice: jest.Mock; closePosition: jest.Mock };
  let service: TradesService;
  let aggregate: jest.Mock;

  beforeEach(() => {
    aggregate = jest.fn().mockResolvedValue({ _sum: { profitLoss: null } });
    // One gram of gold, bought with a $25 fee while an ounce was 4700.00 / 4700.50.
    trade = {
      id: 't1', userId: 'u', symbolId: 's', status: 'OPEN', mtOrderId: '777',
      openPrice: D('4700.5'), openBid: D(4700), openAsk: D('4700.5'),
      customerPrice: D('176.13'), commission: D(25), openDebit: D('176.13'),
      closePrice: null, customerClosePrice: null, profitLoss: null,
      symbol: { displayName: 'Gold / g', mtSymbol: 'XAUUSD', name: 'GOLDG', formula: GRAM },
    };
    mt = {
      getPrice: jest.fn().mockResolvedValue({ bid: 4710, ask: 4710.5 }),
      closePosition: jest.fn().mockResolvedValue({ closePrice: 4710, profit: 0.31 }),
    };
    const prisma: any = {
      trade: {
        findUnique: async () => trade,
        findMany: async () => [trade],
        count: async () => 1,
        aggregate,
        update: async ({ data }: any) => Object.assign(trade, data),
      },
      balance: { update: async () => ({}), findUnique: async () => ({ amount: D(0) }) },
      transaction: { create: async () => ({}) },
    };
    prisma.$transaction = (run: any) => run(prisma);
    const ws = { emitToUser: jest.fn(), emitAdminTradeClosed: jest.fn() };
    service = new TradesService(
      prisma as PrismaService,
      mt as unknown as MetatraderService,
      ws as unknown as WsGateway,
    );
  });

  const closers: [string, () => Promise<any>][] = [
    ['the customer', () => service.closeTrade('u', 't1')],
    ['the admin', () => service.adminCloseTrade('t1')],
  ];

  it.each(closers)('keeps the price of the pair when %s closes', async (_who, close) => {
    await close();
    expect(Number(trade.closePrice)).toBe(4710);
    expect(Number(trade.customerClosePrice)).toBeCloseTo(4710.5 / 31.1035, 6);
  });

  it.each(closers)('works it out from the MT5 close when no price can be read and %s closes', async (_who, close) => {
    mt.getPrice.mockResolvedValue({ bid: 0, ask: 0 }); // what a failed lookup answers
    await close();
    expect(Number(trade.customerClosePrice)).toBeCloseTo(4710.5 / 31.1035, 6);
  });

  // Formulas saved before they were checked: one is short of an operator but gives a price
  // (42.05 is read as 42.051000), the other gives none.
  describe.each([
    ['ask1000*32.154*1.555', 42.051 * 32.154 * 1.555],
    ['ask*', null],
  ])('with the old formula %s', (formula, price) => {
    beforeEach(() => {
      trade.symbol.formula = formula;
      mt.getPrice.mockResolvedValue({ bid: 42, ask: 42.05 });
      mt.closePosition.mockResolvedValue({ closePrice: 42, profit: 0.31 });
    });

    it.each(closers)('%s can still close the trade', async (_who, close) => {
      await close();
      expect(trade.status).toBe('CLOSED');
      if (price === null) expect(trade.customerClosePrice ?? null).toBeNull();
      else expect(Number(trade.customerClosePrice)).toBeCloseTo(price, 0);
    });

    it('the history still opens', async () => {
      Object.assign(trade, { status: 'CLOSED', closePrice: D(42) });
      const { trades } = await service.getTradeHistory('u');
      expect(trades).toHaveLength(1);
    });
  });

  it('the history adds up the profit of the days that were asked for', async () => {
    aggregate.mockResolvedValue({ _sum: { profitLoss: D('-24.6') } });
    const history = await service.getTradeHistory('u', 1, 20, '2026-12-01', '2026-12-20');
    expect(history.totalPnl).toBe(-24.6);
    const { where } = aggregate.mock.calls[0][0];
    expect(where).toMatchObject({ userId: 'u', status: 'CLOSED' });
    expect(where.closedAt.gte).toEqual(new Date('2026-12-01'));
    expect(where.closedAt.lte.getTime()).toBeGreaterThan(new Date('2026-12-20').getTime());

    aggregate.mockResolvedValue({ _sum: { profitLoss: null } });
    expect((await service.getTradeHistory('u')).totalPnl).toBe(0);
  });

  describe('in the history', () => {
    const shown = async () => {
      const { trades } = await service.getTradeHistory('u');
      const price = trades[0].customerClosePrice;
      return price === null ? null : Number(Number(price).toFixed(2));
    };
    beforeEach(() => {
      trade.status = 'CLOSED';
      trade.closePrice = D(4710);
    });

    it('is the stored one when there is one', async () => {
      trade.customerClosePrice = D('151.40');
      expect(await shown()).toBe(151.4);
    });

    it.each([[null], [D(0)]])('is worked out for a trade stored with %s', async (stored) => {
      trade.customerClosePrice = stored;
      expect(await shown()).toBe(151.45);
    });

    it('is worked out for a trade from before the fee was part of the price', async () => {
      trade.customerPrice = D('151.13');
      expect(await shown()).toBe(151.45);
    });

    it('is the MT5 price for a pair without a formula', async () => {
      trade.symbol.formula = null;
      trade.customerPrice = D('4725.5');
      expect(await shown()).toBe(4710.5);
    });

    it('is left out when the formula was changed after the trade', async () => {
      trade.symbol.formula = 'ask*32.1507';
      expect(await shown()).toBeNull();
    });

    it('does not send the formula along', async () => {
      const { trades } = await service.getTradeHistory('u');
      expect(trades[0].symbol).toEqual({ displayName: 'Gold / g', mtSymbol: 'XAUUSD', name: 'GOLDG' });
    });
  });
});
