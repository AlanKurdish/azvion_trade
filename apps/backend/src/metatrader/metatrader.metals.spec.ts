import { ConfigService } from '@nestjs/config';
import WebSocket from 'ws';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import { MetatraderService } from './metatrader.service';

// An ES module, which Jest cannot load; the MetaTrader service imports it.
jest.mock('uuid', () => ({ v4: () => 'uuid' }));

/** Gold and silver always stream, whatever the broker calls them. */
describe('MetatraderService gold and silver quotes', () => {
  let tradable: string[];
  let brokerNames: string[] | Error;
  let subscribed: string[][];
  let gateway: { broadcastToAll: jest.Mock; emitPriceUpdate: jest.Mock; emitAdminPriceUpdate: jest.Mock };
  let service: any;

  beforeEach(() => {
    tradable = [];
    brokerNames = [];
    subscribed = [];
    gateway = {
      broadcastToAll: jest.fn(),
      emitPriceUpdate: jest.fn(),
      emitAdminPriceUpdate: jest.fn(),
    };
    service = new MetatraderService(
      { get: (_k: string, d: string) => d } as unknown as ConfigService,
      {
        symbol: { findMany: async () => tradable.map((mtSymbol) => ({ mtSymbol })) },
      } as unknown as PrismaService,
      gateway as unknown as WsGateway,
      new ExchangeRateService({} as PrismaService),
    );
    service.logger = { log: jest.fn(), warn: jest.fn(), error: jest.fn() };
    service.priceWs = {
      readyState: WebSocket.OPEN,
      send: (m: string) => subscribed.push(JSON.parse(m).symbols),
    };
    service.callBridge = jest.fn(async () => {
      if (brokerNames instanceof Error) throw brokerNames;
      return brokerNames.map((symbol) => ({ symbol }));
    });
  });

  const start = async () => {
    await service.subscribeToTradableSymbols();
    await new Promise((r) => setImmediate(r));
  };
  const tick = async (symbol: string, bid: number, ask: number) => {
    const prices = [{ symbol, bid, ask, time: 1 }];
    service.handleMetalQuotes(prices);
    await service.handlePriceUpdate(prices);
  };

  it('uses the names of the tradable symbols without asking the broker', async () => {
    tradable = ['XAUUSD.ecn', 'XAGUSD.ecn', 'EURUSD.ecn'];
    await start();
    expect(service.callBridge).not.toHaveBeenCalled();
    expect(subscribed).toContainEqual(['XAUUSD.ecn', 'XAGUSD.ecn']);
    expect(subscribed).toContainEqual(tradable);
    const heard = jest.fn();
    service.onMetalQuotes(heard);
    await tick('XAUUSD.ecn', 4000, 4001);
    expect(heard).toHaveBeenCalledTimes(1);
    expect(service.metalQuote('XAUUSD')).toMatchObject({ symbol: 'XAUUSD.ecn', bid: 4000, ask: 4001 });
    expect(service.metalQuote('XAGUSD')).toBeNull();
  });

  it('looks up a metal nobody trades, and does not send it to users', async () => {
    tradable = ['XAUUSD.ecn'];
    brokerNames = ['EURUSD.ecn', 'XAGUSD.ecn.swapfree', 'XAGUSD.ecn'];
    await start();
    expect(subscribed).toEqual([['XAUUSD.ecn'], ['XAUUSD.ecn', 'XAGUSD.ecn']]);
    await tick('XAGUSD.ecn', 58, 58.1);
    expect(service.metalQuote('XAGUSD')).toMatchObject({ bid: 58, ask: 58.1 });
    expect(gateway.emitPriceUpdate).not.toHaveBeenCalled();
    expect(gateway.broadcastToAll).toHaveBeenCalledWith('price:update:all', []);
    expect(gateway.emitAdminPriceUpdate).toHaveBeenCalledWith([
      expect.objectContaining({ symbol: 'XAGUSD.ecn', pair: 'XAGUSD' }),
    ]);
    await tick('XAUUSD.ecn', 4000, 4001);
    expect(gateway.emitPriceUpdate).toHaveBeenCalledTimes(1);
  });

  it('subscribes the tradable symbols even when the lookup fails', async () => {
    tradable = ['EURUSD'];
    brokerNames = new Error('bridge down');
    await start();
    expect(subscribed).toEqual([['EURUSD'], ['XAUUSD', 'XAGUSD']]);
  });

  it('works with no tradable symbol at all', async () => {
    brokerNames = ['XAUUSD', 'XAGUSD'];
    await start();
    expect(subscribed).toEqual([['XAUUSD', 'XAGUSD']]);
  });

  it('ignores empty quotes, and a failing listener does not stop the stream', async () => {
    tradable = ['XAUUSD', 'XAGUSD'];
    await start();
    await tick('XAUUSD', 0, 0);
    expect(service.metalQuote('XAUUSD')).toBeNull();
    service.onMetalQuotes(() => {
      throw new Error('boom');
    });
    const heard = jest.fn();
    const stop = service.onMetalQuotes(heard);
    await tick('XAUUSD', 4000, 4001);
    expect(heard).toHaveBeenCalledTimes(1);
    stop();
    await tick('XAUUSD', 4001, 4002);
    expect(heard).toHaveBeenCalledTimes(1);
  });
});
