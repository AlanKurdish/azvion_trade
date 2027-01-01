import { ConfigService } from '@nestjs/config';
import WebSocket from 'ws';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import { MetatraderService } from './metatrader.service';

// An ES module, which Jest cannot load; the MetaTrader service imports it.
jest.mock('uuid', () => ({ v4: () => 'uuid' }));

const START = Date.UTC(2026, 11, 30, 17, 0, 0);
const MINUTE = 60_000;
/** The broker's clock is two hours ahead of UTC. */
const broker = (ms: number) => Math.floor(ms / 1000) + 2 * 3600;

const PAIRS = [
  { id: 'kilo', mtSymbol: 'XAGUSD', formula: 'ask*32', compareWith: 'XAUUSD' },
  { id: 'lira', mtSymbol: 'XAUUSD', formula: 'ask/4', compareWith: null },
];

/** What an app gets while no prices come in: the market is closed, or MetaTrader is away. */
describe('MetatraderService last prices', () => {
  let now: number;
  let settings: Map<string, string>;
  let broadcast: any[][];
  let pairs: any[];
  let compared: any[];
  let rates: any;
  let gateway: any;
  let service: any;

  const start = (mode = 'mock') => {
    broadcast = [];
    gateway = {
      lastPrices: () => [],
      broadcastToAll: (event: string, prices: any[]) => event === 'price:update:all' && broadcast.push(prices),
      emitPriceUpdate: jest.fn(),
      emitAdminPriceUpdate: jest.fn(),
    };
    rates = new ExchangeRateService({ appSetting: { upsert: async () => ({}) }, $transaction: async () => [] } as unknown as PrismaService);
    const prisma = {
      symbol: { findMany: async ({ where }: any) => (where.id ? compared : pairs) },
      appSetting: {
        findUnique: async ({ where }: any) => (settings.has(where.key) ? { value: settings.get(where.key) } : null),
        upsert: async ({ where, update }: any) => void settings.set(where.key, update.value),
      },
    };
    service = new MetatraderService(
      { get: (k: string, d: string) => (k === 'MT_BRIDGE_MODE' ? mode : d) } as unknown as ConfigService,
      prisma as unknown as PrismaService,
      gateway as unknown as WsGateway,
      rates,
    );
    service.logger = { log: jest.fn(), warn: jest.fn(), error: jest.fn() };
    service.callBridge = jest.fn(async () => {
      throw new Error('connect ETIMEDOUT');
    });
    service.scheduleBridgeRetry = jest.fn();
  };

  /** The bridge is there and streams. */
  const connect = async () => {
    service.priceWs = { readyState: WebSocket.OPEN, send: jest.fn(), close: jest.fn() };
    await service.refreshFormulaCache();
    await service.subscribeToTradableSymbols();
    await new Promise((r) => setImmediate(r));
  };
  const tick = async (quotes: Record<string, number>, { at = now, mode = 4 } = {}) => {
    const prices = Object.entries(quotes).map(([symbol, ask]) => ({ symbol, bid: ask, ask, time: broker(at), trade_mode: mode }));
    service.handlePrices(prices);
  };
  /** What an app that has just opened gets. */
  const opened = () => Object.fromEntries(gateway.lastPrices().map((p: any) => [p.symbolId, p]));

  beforeEach(async () => {
    now = START;
    jest.spyOn(Date, 'now').mockImplementation(() => now);
    settings = new Map();
    pairs = PAIRS;
    compared = [];
    start();
    await service.onModuleInit();
  });
  afterEach(async () => {
    await service.onModuleDestroy();
    jest.restoreAllMocks();
  });

  it('gives an app that opens the last price at once, with dinars and the comparison', async () => {
    await connect();
    expect(gateway.lastPrices()).toEqual([]); // nothing known yet, and nothing made up
    await tick({ XAUUSD: 4000, XAGUSD: 40 });
    const { kilo, lira } = opened();
    expect(kilo).toMatchObject({ symbol: 'XAGUSD', formulaPrice: 1280, formulaPriceIqd: 2067200, usdToIqd: 1615, tradeMode: 4 });
    expect(kilo.compare).toEqual({ price: 4000, priceIqd: 6460000 });
    expect(lira.formulaPrice).toBe(1000);
  });

  it('is live while the price moves, and not any more once it stands still for ten minutes', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    expect(opened().lira.live).toBe(false); // it may be an old price: not seen moving yet
    now += 1000;
    await tick({ XAUUSD: 4001 });
    expect(opened().lira.live).toBe(true);
    const moved = now;
    // The market closes: MetaTrader goes on repeating the last quote.
    for (let i = 0; i < 9; i++) {
      now += MINUTE - 30_000;
      await tick({ XAUUSD: 4001 }, { at: moved });
      now += 29_000;
      await tick({ XAUUSD: 4001 }, { at: moved });
    }
    expect(broadcast.at(-1)![0].live).toBe(true);
    for (let i = 0; i < 6; i++) {
      now += 20_000;
      await tick({ XAUUSD: 4001 }, { at: moved });
    }
    expect(broadcast.at(-1)![0]).toMatchObject({ formulaPrice: 1000.25, live: false, at: new Date(moved).toISOString() });
    // Products do not call it live either.
    expect(now - service.metalQuote('XAUUSD').at).toBeGreaterThan(30_000);
    // It opens again.
    now += 1000;
    await tick({ XAUUSD: 4050 });
    expect(broadcast.at(-1)![0]).toMatchObject({ formulaPrice: 1012.5, live: true });
  });

  it('tells the open apps once when the prices stop coming', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    now += 1000;
    await tick({ XAUUSD: 4001 });
    broadcast.length = 0;
    now += 20_000;
    await service.keepLast();
    expect(broadcast).toEqual([]);
    now += 20_000;
    await service.keepLast();
    await service.keepLast();
    expect(broadcast).toHaveLength(1);
    expect(broadcast[0]).toEqual([expect.objectContaining({ symbolId: 'lira', formulaPrice: 1000.25, live: false })]);
  });

  it('still has the last prices after a restart without MetaTrader', async () => {
    await connect();
    await tick({ XAUUSD: 4000, XAGUSD: 40 });
    now += 1000;
    await tick({ XAUUSD: 4001, XAGUSD: 41 });
    const moved = now;
    now += 2 * MINUTE;
    await service.keepLast();
    await service.onModuleDestroy();

    now += 30 * 60 * MINUTE;
    start('mt5');
    await service.onModuleInit();
    const { kilo, lira } = opened();
    expect(kilo).toMatchObject({ formulaPrice: 1312, live: false, at: new Date(moved).toISOString() });
    expect(kilo.compare).toEqual({ price: 4001, priceIqd: 6461615 });
    expect(lira.formulaPrice).toBe(1000.25);
    expect(service.metalQuote('XAGUSD')).toMatchObject({ symbol: 'XAGUSD', ask: 41, at: moved });
  });

  it('does not list what is only compared with after a restart either', async () => {
    pairs = [{ ...PAIRS[1], compareWith: 'euro' }];
    compared = [{ id: 'euro', mtSymbol: 'EURUSD', formula: null }];
    settings.set('last_quotes', JSON.stringify({ quotes: { XAUUSD: { bid: 4000, ask: 4000 }, EURUSD: { bid: 1.2, ask: 1.2 } } }));
    start('mt5');
    await service.onModuleInit();
    expect(gateway.lastPrices()).toEqual([expect.objectContaining({ symbolId: 'lira', compare: { price: 1.2, priceIqd: 1938 } })]);
  });

  it('dates a price that came while it was away by the clock of the broker', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    now += 1000;
    await tick({ XAUUSD: 4001 }); // seen moving, which tells how far ahead the broker's clock is
    const closed = now + 5 * 60 * MINUTE;
    now += 9 * 60 * MINUTE;
    await tick({ XAUUSD: 4100 }, { at: closed });
    expect(opened().lira).toMatchObject({ formulaPrice: 1025, live: false });
    expect(Math.abs(Date.parse(opened().lira.at) - closed)).toBeLessThan(1000);
  });

  it('ignores a quote of 0 and unreadable stored prices', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    await tick({ XAUUSD: 0 });
    expect(opened().lira.formulaPrice).toBe(1000);
    for (const broken of ['', 'nonsense', '[]', '{"quotes":{"XAUUSD":{"bid":"x"}}}']) {
      settings.set('last_quotes', broken);
      start();
      await service.onModuleInit();
      expect(gateway.lastPrices()).toEqual([]);
      await service.onModuleDestroy();
    }
  });

  it('does not date a price it cannot date', async () => {
    // After the very first start, with the market closed: MetaTrader repeats its last quote.
    await connect();
    await tick({ XAUUSD: 4000 }, { at: now - 30 * 60 * MINUTE });
    now += 1000;
    await tick({ XAUUSD: 4000 }, { at: now - 30 * 60 * MINUTE - 1000 });
    expect(opened().lira).toMatchObject({ formulaPrice: 1000, live: false, at: null });
  });

  it('keeps the products live while gold only stands still for a moment', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    now += 1000;
    await tick({ XAUUSD: 4001 });
    const moved = now;
    for (let i = 0; i < 4; i++) {
      now += 10_000;
      await tick({ XAUUSD: 4001 }, { at: moved });
    }
    expect(service.metalQuote('XAUUSD')).toMatchObject({ ask: 4001, at: now });
  });

  it('passes the trade mode on as the broker gives it', async () => {
    await connect();
    await tick({ XAUUSD: 4000 }, { mode: 0 });
    expect(opened().lira).toMatchObject({ formulaPrice: 1000, tradeMode: 0 });
    now += 60 * MINUTE; // not heard of since: only `live` tells
    await tick({ XAGUSD: 40 }, { mode: 4 });
    now += 60 * MINUTE;
    expect(opened().kilo).toMatchObject({ tradeMode: 4, live: false });
  });

  it('goes on with the last price when MetaTrader only has a 0', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    broadcast.length = 0;
    await tick({ XAUUSD: 0, XAGUSD: 0 });
    expect(broadcast.at(-1)).toEqual([expect.objectContaining({ symbolId: 'lira', formulaPrice: 1000 })]);
  });

  it('works the last prices out again when the rate or a formula changes while the market is closed', async () => {
    await connect();
    await tick({ XAUUSD: 4000 });
    broadcast.length = 0;
    await rates.update(1700);
    expect(broadcast).toHaveLength(1);
    expect(broadcast[0][0]).toMatchObject({ formulaPrice: 1000, formulaPriceIqd: 1700000, usdToIqd: 1700, live: false });
    pairs = [{ ...PAIRS[1], formula: 'ask/2' }];
    await service.refreshFormulaCache();
    expect(broadcast.at(-1)).toEqual([expect.objectContaining({ symbolId: 'lira', formulaPrice: 2000 })]);
  });

  describe('while MetaTrader is away', () => {
    beforeEach(async () => {
      start('mt5');
      await service.onModuleInit();
    });

    it('refuses to close a trade instead of making up its result', async () => {
      await expect(service.closePosition('71973341')).rejects.toThrow('MetaTrader is not connected');
    });

    it('refuses to open one', async () => {
      await expect(service.openPosition('XAUUSD', 0.01, 'buy')).rejects.toThrow('MetaTrader is not connected');
    });

    it('never makes up the result of a real trade, not even in mock mode', async () => {
      start('mock');
      await service.onModuleInit();
      await expect(service.closePosition('71973341')).rejects.toThrow('MetaTrader is not connected');
      const { positionId } = await service.openPosition('XAUUSD', 0.01, 'buy');
      expect(positionId).toMatch(/^mock-/);
      await expect(service.closePosition(positionId)).resolves.toMatchObject({ positionId });
    });
  });
});
