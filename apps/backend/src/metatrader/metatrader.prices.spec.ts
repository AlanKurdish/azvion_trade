import { ConfigService } from '@nestjs/config';
import WebSocket from 'ws';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import { MetatraderService } from './metatrader.service';

// An ES module, which Jest cannot load; the MetaTrader service imports it.
jest.mock('uuid', () => ({ v4: () => 'uuid' }));

interface Row {
  id: string;
  mtSymbol: string;
  formula?: string | null;
  compareWith?: string | null;
  isTradable?: boolean;
  isDeleted?: boolean;
}

/** What customers are streamed for the custom pairs. */
describe('MetatraderService customer prices', () => {
  let rows: Row[];
  let sent: Record<string, any>;
  let subscribed: string[][];
  let rates: ExchangeRateService;
  let service: any;

  beforeEach(() => {
    rows = [];
    sent = {};
    subscribed = [];
    rates = new ExchangeRateService({} as PrismaService);
    service = new MetatraderService(
      { get: (_k: string, d: string) => d } as unknown as ConfigService,
      {
        symbol: {
          findMany: async ({ where }: any) =>
            rows
              .map((r) => ({ formula: null, compareWith: null, isTradable: true, isDeleted: false, ...r }))
              .filter((r) => !r.isDeleted && (where.isTradable === undefined || r.isTradable === where.isTradable))
              .filter((r) => !where.id || where.id.in.includes(r.id)),
        },
      } as unknown as PrismaService,
      {
        broadcastToAll: (event: string, prices: any[]) => {
          if (event === 'price:update:all') for (const p of prices) sent[p.symbolId] = p;
        },
        emitPriceUpdate: jest.fn(),
        emitAdminPriceUpdate: jest.fn(),
      } as unknown as WsGateway,
      rates,
    );
    service.logger = { log: jest.fn(), warn: jest.fn(), error: jest.fn() };
    service.priceWs = { readyState: WebSocket.OPEN, send: (m: string) => subscribed.push(JSON.parse(m).symbols) };
    service.callBridge = async () => [];
  });

  const load = async (...pairs: Row[]) => {
    rows = pairs;
    await service.refreshFormulaCache();
    await service.subscribeToTradableSymbols();
    await new Promise((r) => setImmediate(r));
  };
  const tick = async (quotes: Record<string, number>) => {
    sent = {};
    const prices = Object.entries(quotes).map(([symbol, ask]) => ({ symbol, bid: ask, ask, time: 1 }));
    service.handleMetalQuotes(prices);
    await service.handlePriceUpdate(prices);
  };

  it('streams every price in dollars and in dinars', async () => {
    await load({ id: 'kilo', mtSymbol: 'XAGUSD', formula: 'ask*32' });
    await tick({ XAGUSD: 40.5 });
    expect(sent.kilo).toMatchObject({ formulaPrice: 1296, formulaPriceIqd: 2093040, usdToIqd: 1615 });
    // A new rate is in the very next price.
    (rates as any).rate = 1600;
    await tick({ XAGUSD: 40.5 });
    expect(sent.kilo).toMatchObject({ formulaPrice: 1296, formulaPriceIqd: 2073600, usdToIqd: 1600 });
  });

  it('streams a pair without a formula too, also beside one that has a formula', async () => {
    await load({ id: 'ounce', mtSymbol: 'XAUUSD' }, { id: 'lira', mtSymbol: 'XAUUSD', formula: 'ask/4' });
    await tick({ XAUUSD: 4000 });
    expect(sent.ounce).toMatchObject({ symbol: 'XAUUSD', formulaPrice: 4000, formulaPriceIqd: 6460000 });
    expect(sent.lira).toMatchObject({ formulaPrice: 1000 });
  });

  it('puts the price of the pair to compare with beside it', async () => {
    await load(
      { id: 'bar', mtSymbol: 'XAGUSD', formula: 'ask*50', compareWith: 'kilo' },
      { id: 'kilo', mtSymbol: 'XAGUSD', formula: 'ask*32' },
    );
    await tick({ XAGUSD: 40 });
    expect(sent.bar.compare).toEqual({ price: 1280, priceIqd: 2067200 });
    expect(sent.kilo.compare).toBeUndefined();
  });

  it('streams a pair that is only compared with, without listing it', async () => {
    await load(
      { id: 'lira', mtSymbol: 'XAUUSD', formula: 'ask/4', compareWith: 'hidden' },
      { id: 'hidden', mtSymbol: 'EURUSD', isTradable: false },
    );
    expect(subscribed.flat()).toContain('EURUSD');
    await tick({ XAUUSD: 4000, EURUSD: 1.2 });
    expect(sent.lira.compare).toEqual({ price: 1.2, priceIqd: 1938 });
    expect(Object.keys(sent)).toEqual(['lira']);
  });

  it('compares with the market price of an ounce of gold or silver, whatever ticks first', async () => {
    await load({ id: 'lira', mtSymbol: 'XAUUSD.ecn', formula: 'ask/4', compareWith: 'XAGUSD' });
    service.metalSymbols.set('XAGUSD', 'XAGUSD.ecn');
    await tick({ 'XAUUSD.ecn': 4000 });
    expect(sent.lira.formulaPrice).toBe(1000);
    expect(sent.lira.compare).toBeUndefined(); // no price of silver yet
    await tick({ 'XAUUSD.ecn': 4000, 'XAGUSD.ecn': 40 });
    expect(sent.lira.compare).toEqual({ price: 40, priceIqd: 64600 });
    await tick({ 'XAUUSD.ecn': 4100 });
    expect(sent.lira.compare).toEqual({ price: 40, priceIqd: 64600 });
  });

  it('leaves the comparison out when its pair is deleted, broken or without a price', async () => {
    await load(
      { id: 'a', mtSymbol: 'XAUUSD', compareWith: 'gone' },
      { id: 'gone', mtSymbol: 'XAUUSD', isDeleted: true },
      { id: 'b', mtSymbol: 'XAUUSD', compareWith: 'broken' },
      { id: 'broken', mtSymbol: 'XAUUSD', formula: 'ask*/2' },
      { id: 'c', mtSymbol: 'XAUUSD', compareWith: 'quiet' },
      { id: 'quiet', mtSymbol: 'EURUSD' },
    );
    await tick({ XAUUSD: 4000, EURUSD: 0 });
    for (const id of ['a', 'b', 'c']) {
      expect(sent[id].formulaPrice).toBe(4000);
      expect(sent[id].compare).toBeUndefined();
    }
    expect(sent.broken).toMatchObject({ formulaPrice: null, formulaPriceIqd: null });
  });
});
