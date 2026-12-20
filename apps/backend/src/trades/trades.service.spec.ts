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
  let mt: { getPrice: jest.Mock; openPosition: jest.Mock; closePosition: jest.Mock; isConnected: boolean };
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
      isConnected: true,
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

  it('does not take the simulated close of a lost connection for a real one', async () => {
    const error = jest.spyOn(Logger.prototype, 'error').mockImplementation();
    failCreate = true;
    mt.isConnected = false;
    await expect(service.openTrade('u', 's')).rejects.toThrow('database went away');
    expect(error).toHaveBeenCalledWith(expect.stringContaining('close it by hand'));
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
