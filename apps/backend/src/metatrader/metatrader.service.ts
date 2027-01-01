import {
  Injectable,
  Logger,
  OnModuleInit,
  OnModuleDestroy,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import { v4 as uuidv4 } from 'uuid';
import WebSocket from 'ws';
import { isMetalPair, METAL_PAIRS, MetalPair } from '../common/price-formula';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';

export interface MtTradeResult {
  orderId: string;
  positionId: string;
  openPrice: number;
  closePrice: number;
  profit: number;
}

export interface MtSymbol {
  symbol: string;
  description: string;
  digits: number;
}

/** The last bid and ask of gold or silver. */
export interface MetalQuote {
  /** The broker's name for it, e.g. XAUUSD.ecn. */
  symbol: string;
  bid: number;
  ask: number;
  /** When it was last live (ms); 0 when that is not known. */
  at: number;
}

/** One symbol in the bridge's `prices` message. */
interface BridgePrice {
  symbol: string;
  bid: number;
  ask: number;
  /** The broker's clock, in seconds. */
  time: number;
  trade_mode?: number;
}

/** The last quote of an MT5 symbol. */
interface LastQuote {
  bid: number;
  ask: number;
  time: number;
  mode: number;
  /** When it came to be (ms); null when that is not known. */
  at: number | null;
}

/** Where the last quotes are stored, to start from after a restart. */
const LAST_QUOTES_KEY = 'last_quotes';
/** Not live any more when nothing was heard of it for this long: the bridge is away. */
const HEARD_MS = 30_000;
/** Nor when it stood still for this long: the bridge goes on repeating the last quote of a closed market. */
const STILL_MS = 10 * 60_000;
const KEEP_EVERY_MS = 10_000;
const SAVE_EVERY_MS = 60_000;
/** The broker's clock is some quarters of an hour away from UTC, never more than this. */
const QUARTER_MS = 15 * 60_000;
const MAX_AHEAD_MS = 14 * 3600_000;

/** What the price of a pair is worked out from. */
interface PairPrice {
  mtSymbol: string;
  /** Null: the ask as it is. */
  formula: string | null;
}

/** A pair whose price is streamed to customers. */
interface StreamedPair extends PairPrice {
  id: string;
  /** Whose price is shown under it: another pair's id, or gold or silver. */
  compareWith: string | null;
}

@Injectable()
export class MetatraderService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(MetatraderService.name);
  private bridgeUrl: string;
  private connected = false;
  private priceWs: WebSocket | null = null;
  private positionPollTimer: NodeJS.Timeout | null = null;
  private priceReconnectTimer: NodeJS.Timeout | null = null;
  private priceWatchdogTimer: NodeJS.Timeout | null = null;
  private lastPriceAt = 0;
  private expectPrices = false;
  private static readonly PRICE_STALE_MS = 30_000;
  private static readonly PRICE_WATCHDOG_INTERVAL_MS = 15_000;
  private static readonly PRICE_RECONNECT_DELAY_MS = 5_000;

  /** The tradable pairs by their MT5 symbol; many custom pairs can follow one symbol. */
  private streamedPairs = new Map<string, StreamedPair[]>();
  /** The pairs that others are compared with, by id. They need not be tradable themselves. */
  private comparedPairs = new Map<string, PairPrice>();
  /** MT5 symbols of compared pairs only: not sent to users on their own. */
  private comparedOnly = new Set<string>();
  private lastQuotes = new Map<string, LastQuote>();
  /** When the bridge last sent a quote of a symbol (ms). */
  private heardAt = new Map<string, number>();
  /** How far the broker's clock is ahead of UTC (ms); null until a quote is seen to change. */
  private brokerAhead: number | null = null;
  /** The symbols that the apps were last told are live. */
  private saidLive = new Set<string>();
  private keepTimer: NodeJS.Timeout | null = null;
  private stopRates: (() => void) | null = null;
  private savedAt = 0;
  private unsaved = false;
  private simulated = false;

  // Gold and silver, which always stream because gold prices can follow them.
  private metalSymbols = new Map<MetalPair, string>(); // pair -> the broker's name
  private metalListeners = new Set<() => void>();
  /** Streamed only for the gold prices: not a tradable symbol, so not sent to users. */
  private quoteOnly = new Set<string>();

  constructor(
    private configService: ConfigService,
    private prisma: PrismaService,
    private wsGateway: WsGateway,
    private rates: ExchangeRateService,
  ) {
    this.bridgeUrl = this.configService.get<string>(
      'MT5_BRIDGE_URL',
      'http://127.0.0.1:8010',
    );
  }

  async onModuleInit() {
    this.simulated = this.configService.get<string>('MT_BRIDGE_MODE', 'mock') !== 'mt5';
    await this.startFromLastQuotes();
    if (!this.simulated) {
      await this.checkAndConnect();
    } else {
      this.logger.log(
        'MetaTrader running in MOCK mode (set MT_BRIDGE_MODE=mt5 to connect)',
      );
    }
  }

  async onModuleDestroy() {
    if (this.keepTimer) clearInterval(this.keepTimer);
    this.stopRates?.();
    this.disconnectPriceStream();
    this.stopPositionPolling();
  }

  private async checkAndConnect() {
    try {
      const status = await this.callBridge<any>('GET', '/status');
      this.connected = status.connected;
      if (this.connected) {
        this.logger.log(
          `MT5 Bridge connected: login=${status.login} server=${status.server}`,
        );
        await this.connectPriceStream();
        this.startPositionPolling();
        await this.prisma.mtAccount.upsert({
          where: { accountId: 'mt5-direct' },
          update: {
            isConnected: true,
            login: String(status.login),
            brokerServer: status.server,
          },
          create: {
            accountId: 'mt5-direct',
            isConnected: true,
            platform: 'mt5',
            login: String(status.login),
            brokerServer: status.server,
          },
        });
      } else {
        this.scheduleBridgeRetry();
      }
    } catch {
      this.logger.warn(
        'MT5 Bridge not reachable. Retrying in 5s...',
      );
      this.scheduleBridgeRetry();
    }
  }

  /** Keep retrying until the bridge comes up (e.g. bridge starts after backend). */
  private scheduleBridgeRetry() {
    if (this.priceWs) return; // already connected via another path
    setTimeout(() => {
      if (!this.priceWs || (this.priceWs as WebSocket).readyState !== WebSocket.OPEN) {
        this.checkAndConnect();
      }
    }, 5000);
  }

  // --- Price WebSocket ---

  private async connectPriceStream() {
    if (this.priceReconnectTimer) {
      clearTimeout(this.priceReconnectTimer);
      this.priceReconnectTimer = null;
    }
    if (
      this.priceWs &&
      (this.priceWs.readyState === WebSocket.OPEN ||
        this.priceWs.readyState === WebSocket.CONNECTING)
    ) {
      return;
    }

    const wsUrl = this.bridgeUrl.replace('http', 'ws') + '/ws/prices';

    try {
      const ws = new WebSocket(wsUrl);
      this.priceWs = ws;
      this.expectPrices = false;

      ws.onopen = async () => {
        if (this.priceWs !== ws) {
          // Superseded while connecting — don't let a stale socket take over.
          try {
            ws.close();
          } catch {
            /* ignore */
          }
          return;
        }
        this.logger.log('Price stream connected');
        try {
          await this.refreshFormulaCache();
          await this.subscribeToTradableSymbols();
          await this.subscribeToOpenPositions();
          this.lastPriceAt = Date.now();
          this.startPriceWatchdog();
        } catch (err) {
          this.logger.error(
            'Price stream setup failed, forcing reconnect',
            err as Error,
          );
          try {
            ws.close();
          } catch {
            /* ignore */
          }
        }
      };

      ws.onmessage = (event: any) => {
        if (this.priceWs !== ws) return;
        try {
          const msg = JSON.parse(
            typeof event.data === 'string'
              ? event.data
              : event.data.toString(),
          );
          if (msg.type === 'prices') {
            this.lastPriceAt = Date.now();
            this.handlePrices(msg.data);
          } else if (msg.type === 'positions') {
            this.handlePositionUpdate(msg.data);
          }
        } catch (err) {
          this.logger.warn(
            `Price stream parse error: ${(err as Error).message}`,
          );
        }
      };

      ws.onclose = (event: any) => {
        // A replaced socket's close event can arrive up to 30s late (ws close
        // timeout) — it must not touch the current connection's state.
        if (this.priceWs !== ws) return;
        this.logger.warn(
          `Price stream disconnected (code=${event?.code} reason=${event?.reason || 'n/a'}), reconnecting in ${MetatraderService.PRICE_RECONNECT_DELAY_MS}ms...`,
        );
        this.stopPriceWatchdog();
        this.priceWs = null;
        this.scheduleReconnect();
      };

      ws.onerror = (event: any) => {
        if (this.priceWs !== ws) return;
        this.logger.error(
          `Price stream error: ${event?.message || event?.error?.message || 'unknown'}`,
        );
      };
    } catch (error) {
      this.logger.error('Failed to connect price stream', error as Error);
      this.scheduleReconnect();
    }
  }

  private scheduleReconnect() {
    if (this.priceReconnectTimer) return;
    this.priceReconnectTimer = setTimeout(() => {
      this.priceReconnectTimer = null;
      this.connectPriceStream();
    }, MetatraderService.PRICE_RECONNECT_DELAY_MS);
  }

  private startPriceWatchdog() {
    this.stopPriceWatchdog();
    this.priceWatchdogTimer = setInterval(() => {
      if (!this.expectPrices) return;
      const idle = Date.now() - this.lastPriceAt;
      if (idle > MetatraderService.PRICE_STALE_MS) {
        this.logger.warn(
          `Price stream stale (${Math.round(idle / 1000)}s since last tick) — forcing reconnect`,
        );
        const ws = this.priceWs;
        this.priceWs = null;
        this.stopPriceWatchdog();
        try {
          ws?.close();
        } catch {
          /* ignore */
        }
        this.scheduleReconnect();
      }
    }, MetatraderService.PRICE_WATCHDOG_INTERVAL_MS);
  }

  private stopPriceWatchdog() {
    if (this.priceWatchdogTimer) {
      clearInterval(this.priceWatchdogTimer);
      this.priceWatchdogTimer = null;
    }
  }

  private disconnectPriceStream() {
    this.stopPriceWatchdog();
    if (this.priceReconnectTimer) {
      clearTimeout(this.priceReconnectTimer);
      this.priceReconnectTimer = null;
    }
    if (this.priceWs) {
      try {
        this.priceWs.close();
      } catch {
        /* ignore */
      }
      this.priceWs = null;
    }
  }

  /** The tradable pairs, and the ones they are compared with. */
  private async loadPairs() {
    const pairs = await this.prisma.symbol.findMany({
      where: { isTradable: true, isDeleted: false },
      select: { id: true, mtSymbol: true, formula: true, compareWith: true },
    });
    const ids = pairs
      .map((p) => p.compareWith)
      .filter((c): c is string => !!c && !isMetalPair(c));
    const compared = ids.length
      ? await this.prisma.symbol.findMany({
          where: { id: { in: ids }, isDeleted: false },
          select: { id: true, mtSymbol: true, formula: true },
        })
      : [];
    return { pairs, compared };
  }

  /**
   * Reads again how the streamed prices are worked out.
   * Called on startup and whenever symbols are created/updated.
   */
  async refreshFormulaCache() {
    const { pairs, compared } = await this.loadPairs();
    this.streamedPairs = new Map();
    for (const pair of pairs) {
      const list = this.streamedPairs.get(pair.mtSymbol) ?? [];
      list.push(pair);
      this.streamedPairs.set(pair.mtSymbol, list);
    }
    this.comparedPairs = new Map(compared.map((p) => [p.id, p]));
    this.comparedOnly = new Set(compared.map((p) => p.mtSymbol).filter((s) => !this.streamedPairs.has(s)));
    this.logger.log(`Pairs refreshed: ${pairs.length} streamed, ${compared.length} compared with`);
    // While the market is closed no price comes that would bring the change.
    this.sendLastPrices();
  }

  /** The price of a pair at a quote of its MT5 symbol; null when its formula gives none. */
  private pairPrice(pair: PairPrice, quote: { bid: number; ask: number }): number | null {
    return pair.formula ? this.evaluateFormula(pair.formula, quote.bid, quote.ask) : quote.ask;
  }

  /** The price shown under a pair, at the last quote; undefined while there is none. */
  private comparePrice(compareWith: string | null): { price: number; priceIqd: number } | undefined {
    if (!compareWith) return undefined;
    let price: number | null | undefined;
    if (isMetalPair(compareWith)) {
      price = this.metalQuote(compareWith)?.ask;
    } else {
      const pair = this.comparedPairs.get(compareWith);
      const quote = pair && this.lastQuotes.get(pair.mtSymbol);
      price = quote && this.pairPrice(pair, quote);
    }
    if (price === undefined || price === null) return undefined;
    return { price, priceIqd: this.rates.toIqd(price) };
  }

  /**
   * Safely evaluate a price formula. Variables: ask, bid.
   * Example formula: "(ask*2/3.1)" or "ask*0.97" or "(bid+ask)/2*1000"
   */
  private evaluateFormula(formula: string, bid: number, ask: number): number | null {
    try {
      // Only allow: numbers, operators, parentheses, dots, spaces, and the words 'ask'/'bid'
      const sanitized = formula.replace(/\s/g, '');
      if (!/^[0-9+\-*/().askbid]+$/i.test(sanitized)) {
        this.logger.warn(`Invalid formula rejected: ${formula}`);
        return null;
      }

      // Replace ask/bid with values (case-insensitive)
      const expr = sanitized
        .replace(/ask/gi, String(ask))
        .replace(/bid/gi, String(bid));

      // Evaluate using Function (safe since we validated the chars)
      const result = new Function(`return (${expr})`)();
      if (typeof result !== 'number' || !isFinite(result)) return null;
      return result;
    } catch {
      return null;
    }
  }

  /**
   * Subscribe all tradable symbols to the bridge WS for price streaming.
   * Public so it can be called when symbols are added/updated.
   */
  async subscribeToTradableSymbols() {
    if (!this.priceWs || this.priceWs.readyState !== WebSocket.OPEN) {
      this.logger.warn(
        'subscribeToTradableSymbols skipped: price stream not OPEN',
      );
      return;
    }

    const { pairs, compared } = await this.loadPairs();
    const symbolNames = [...new Set(pairs.map((s) => s.mtSymbol))];
    this.comparedOnly = new Set(
      compared.map((s) => s.mtSymbol).filter((name) => !symbolNames.includes(name)),
    );
    // Not awaited: it may ask the bridge, and the tradable prices must not wait for that.
    void this.subscribeToMetals(symbolNames);
    if (symbolNames.length === 0) {
      this.logger.warn(
        'No tradable symbols found — price stream will receive nothing. Mark symbols isTradable=true to start streaming.',
      );
      return;
    }
    const names = [...symbolNames, ...this.comparedOnly];
    this.priceWs.send(JSON.stringify({ action: 'subscribe', symbols: names }));
    this.expectPrices = true;
    this.logger.log(`Subscribed to prices: ${names.join(', ')}`);
  }

  /**
   * Subscribe gold and silver, under the names this broker gives them: the
   * tradable symbols' own when there is one, else looked up in its symbol list.
   */
  private async subscribeToMetals(tradable: string[]) {
    const ws = this.priceWs;
    const find = (names: string[], pair: MetalPair) =>
      names
        .filter((n) => n.toUpperCase().startsWith(pair))
        .sort((a, b) => a.length - b.length || a.localeCompare(b))[0];
    const found = new Map<MetalPair, string>();
    for (const pair of METAL_PAIRS) {
      const name = find(tradable, pair);
      if (name) found.set(pair, name);
    }
    if (found.size < METAL_PAIRS.length) {
      let names: string[] = [];
      try {
        names = (await this.callBridge<MtSymbol[]>('GET', '/symbols')).map(
          (s) => s.symbol,
        );
      } catch (err) {
        this.logger.warn(
          `Could not look up gold and silver at the broker: ${(err as Error).message}`,
        );
      }
      for (const pair of METAL_PAIRS) {
        if (!found.has(pair)) found.set(pair, find(names, pair) ?? this.metalSymbols.get(pair) ?? pair);
      }
    }
    if (!ws || this.priceWs !== ws || ws.readyState !== WebSocket.OPEN) return;

    this.metalSymbols = found;
    this.quoteOnly = new Set(
      [...found.values()].filter((name) => !tradable.includes(name)),
    );
    const names = [...found.values()];
    ws.send(JSON.stringify({ action: 'subscribe', symbols: names }));
    this.logger.log(`Gold prices follow: ${names.join(', ')}`);
  }

  // --- The last prices, for while no new ones come ---

  /** Reads the stored quotes, and keeps them stored and the apps informed from here on. */
  private async startFromLastQuotes() {
    this.wsGateway.lastPrices = () => this.lastPrices();
    try {
      await this.refreshFormulaCache();
      await this.readLastQuotes();
    } catch (err) {
      this.logger.warn(`Starting without the last prices: ${(err as Error).message}`);
    }
    this.stopRates = this.rates.onChange(() => this.sendLastPrices());
    this.keepTimer = setInterval(() => void this.keepLast(), KEEP_EVERY_MS);
    this.keepTimer.unref();
  }

  private async readLastQuotes() {
    const row = await this.prisma.appSetting.findUnique({ where: { key: LAST_QUOTES_KEY } });
    if (!row?.value) return;
    const { ahead, metals, quotes } = JSON.parse(row.value);
    const number = (n: unknown): n is number => typeof n === 'number' && isFinite(n);
    for (const [symbol, q] of Object.entries<any>(quotes ?? {})) {
      if (!(number(q?.bid) && q.bid > 0 && number(q?.ask) && q.ask > 0)) continue;
      this.lastQuotes.set(symbol, {
        bid: q.bid,
        ask: q.ask,
        time: number(q.time) ? q.time : 0,
        mode: number(q.mode) ? q.mode : 4,
        at: number(q.at) ? q.at : null,
      });
    }
    this.brokerAhead = number(ahead) ? ahead : null;
    for (const pair of METAL_PAIRS) {
      if (typeof metals?.[pair] === 'string') this.metalSymbols.set(pair, metals[pair]);
    }
    this.quoteOnly = new Set([...this.metalSymbols.values()].filter((s) => !this.streamedPairs.has(s)));
    this.logger.log(`Last prices known of: ${[...this.lastQuotes.keys()].join(', ')}`);
  }

  private async saveLastQuotes() {
    const value = JSON.stringify({
      ahead: this.brokerAhead,
      metals: Object.fromEntries(this.metalSymbols),
      quotes: Object.fromEntries(this.lastQuotes),
    });
    this.savedAt = Date.now();
    this.unsaved = false;
    try {
      await this.prisma.appSetting.upsert({
        where: { key: LAST_QUOTES_KEY },
        update: { value },
        create: { key: LAST_QUOTES_KEY, value },
      });
    } catch (err) {
      this.unsaved = true;
      this.logger.warn(`Could not store the last prices: ${(err as Error).message}`);
    }
  }

  /** Tells the apps when a price is not live any more, and stores the quotes now and then. */
  private async keepLast() {
    const ended = [...this.saidLive].filter((symbol) => !this.isLive(symbol));
    if (ended.length > 0) {
      for (const symbol of ended) this.saidLive.delete(symbol);
      this.wsGateway.broadcastToAll('price:update:all', ended.flatMap((s) => this.pricesOf(s)));
    }
    if (this.unsaved && (ended.length > 0 || Date.now() - this.savedAt >= SAVE_EVERY_MS)) {
      await this.saveLastQuotes();
    }
  }

  private recordQuotes(prices: BridgePrice[]) {
    const now = Date.now();
    for (const { symbol, bid, ask, time, trade_mode } of prices) {
      // The bridge sends 0 for a symbol that has no quote yet.
      if (!(bid > 0) || !(ask > 0)) continue;
      const last = this.lastQuotes.get(symbol);
      const followed = now - (this.heardAt.get(symbol) ?? 0) < HEARD_MS;
      this.heardAt.set(symbol, now);
      const same = last && last.bid === bid && last.ask === ask && last.time === time;
      let at: number | null;
      if (same) {
        at = last.at;
      } else if (last && followed) {
        at = now; // it changed before our eyes
        const ahead = time * 1000 - now;
        const rounded = Math.round(ahead / QUARTER_MS) * QUARTER_MS;
        if (Math.abs(ahead - rounded) < 60_000 && Math.abs(rounded) <= MAX_AHEAD_MS) this.brokerAhead = rounded;
      } else {
        at = null; // the first one in a while: it may be from before the market closed
      }
      if (at === null && this.brokerAhead !== null) at = Math.min(now, time * 1000 - this.brokerAhead);
      this.lastQuotes.set(symbol, { bid, ask, time, mode: trade_mode ?? 4, at });
      if (!same) this.unsaved = true;
    }
  }

  /** Whether the price follows the market right now. */
  private isLive(symbol: string): boolean {
    const now = Date.now();
    const at = this.lastQuotes.get(symbol)?.at ?? null;
    return at !== null && now - at < STILL_MS && now - (this.heardAt.get(symbol) ?? 0) < HEARD_MS;
  }

  /**
   * What users get for an MT5 symbol: the last price of each of its pairs; nothing before its first
   * quote. `live` is false once the price does not follow the market any more, and `at` is when it
   * did. `tradeMode` is the broker's, whatever `live` says: apps up to 1.0.2+9 hide a pair by it.
   * `formulaPrice` is in dollars, as apps that do not know dinars yet expect.
   */
  private pricesOf(symbol: string): any[] {
    const quote = this.lastQuotes.get(symbol);
    if (!quote || this.quoteOnly.has(symbol) || this.comparedOnly.has(symbol)) return [];
    const price = (formulaPrice: number | null, more: object) => ({
      symbol,
      formulaPrice,
      formulaPriceIqd: formulaPrice === null ? null : this.rates.toIqd(formulaPrice),
      usdToIqd: this.rates.usdToIqd,
      timestamp: quote.time,
      tradeMode: quote.mode,
      live: this.isLive(symbol),
      at: quote.at === null ? null : new Date(quote.at).toISOString(),
      ...more,
    });
    const pairs = this.streamedPairs.get(symbol);
    // Still subscribed, although none of its pairs is tradable any more: open trades follow it.
    if (!pairs) return [price(quote.ask, {})];
    return pairs.map((pair) =>
      price(this.pairPrice(pair, quote), {
        symbolId: pair.id,
        compare: this.comparePrice(pair.compareWith),
      }),
    );
  }

  private lastPrices(): any[] {
    return [...this.lastQuotes.keys()].flatMap((symbol) => this.pricesOf(symbol));
  }

  private sendLastPrices() {
    const prices = this.lastPrices();
    if (prices.length > 0) this.wsGateway.broadcastToAll('price:update:all', prices);
  }

  /** The last quote of gold (XAUUSD) or silver (XAGUSD), or null before the first one. */
  metalQuote(pair: MetalPair): MetalQuote | null {
    const symbol = this.metalSymbols.get(pair);
    const quote = symbol && this.lastQuotes.get(symbol);
    if (!quote) return null;
    // A quote that only stands still for a moment is still live.
    const at = this.isLive(symbol) ? this.heardAt.get(symbol)! : (quote.at ?? 0);
    return { symbol, bid: quote.bid, ask: quote.ask, at };
  }

  /** Calls `listener` on every new gold or silver quote; returns how to stop it. */
  onMetalQuotes(listener: () => void): () => void {
    this.metalListeners.add(listener);
    return () => this.metalListeners.delete(listener);
  }

  /**
   * Subscribe the bridge WS to stream position updates for all open trades.
   */
  private async subscribeToOpenPositions() {
    if (!this.priceWs || this.priceWs.readyState !== WebSocket.OPEN) return;

    const openTrades = await this.prisma.trade.findMany({
      where: { status: 'OPEN', mtOrderId: { not: null } },
      select: { mtOrderId: true },
    });

    const tickets = openTrades
      .map((t) => t.mtOrderId)
      .filter((id): id is string => !!id && !id.startsWith('mock-'));

    if (tickets.length > 0) {
      this.priceWs.send(
        JSON.stringify({ action: 'subscribe_positions', tickets }),
      );
      this.logger.log(
        `Subscribed to ${tickets.length} position updates from MT5`,
      );
    }
  }

  /**
   * Subscribe a single new position ticket to the bridge WS.
   */
  subscribePositionTicket(ticket: string) {
    if (
      !this.priceWs ||
      this.priceWs.readyState !== WebSocket.OPEN ||
      ticket.startsWith('mock-')
    )
      return;
    this.priceWs.send(
      JSON.stringify({ action: 'subscribe_positions', tickets: [ticket] }),
    );
  }

  /**
   * Unsubscribe a position ticket from the bridge WS.
   */
  unsubscribePositionTicket(ticket: string) {
    if (!this.priceWs || this.priceWs.readyState !== WebSocket.OPEN) return;
    this.priceWs.send(
      JSON.stringify({
        action: 'unsubscribe_positions',
        tickets: [ticket],
      }),
    );
  }

  /** New quotes from the bridge, a few times a second. */
  private handlePrices(prices: BridgePrice[]) {
    // All of them first: a pair can be compared with one of another symbol.
    this.recordQuotes(prices);

    const metals = [...this.metalSymbols.values()];
    if (prices.some((p) => metals.includes(p.symbol) && p.bid > 0 && p.ask > 0)) {
      for (const listener of this.metalListeners) {
        try {
          listener();
        } catch (err) {
          this.logger.error('A gold price listener failed', err as Error);
        }
      }
    }

    const userPrices = prices.flatMap((p) => this.pricesOf(p.symbol));
    for (const price of userPrices) {
      this.wsGateway.emitPriceUpdate(price.symbol, price);
      if (price.live) this.saidLive.add(price.symbol);
      else this.saidLive.delete(price.symbol);
    }
    // Broadcast to ALL user clients
    this.wsGateway.broadcastToAll('price:update:all', userPrices);

    // Admin always gets raw bid/ask (no formula applied). `pair` marks gold and silver.
    const pairOf = new Map([...this.metalSymbols].map(([pair, name]) => [name, pair]));
    this.wsGateway.emitAdminPriceUpdate(
      prices.map((p) => ({
        symbol: p.symbol,
        pair: pairOf.get(p.symbol),
        bid: p.bid,
        ask: p.ask,
        time: p.time,
        tradeMode: p.trade_mode ?? 4,
      })),
    );
  }

  /**
   * Handle real MT5 position updates — stream actual profit to users.
   */
  private async handlePositionUpdate(
    positions: Array<{
      ticket: string;
      status?: string;
      profit?: number;
      current_price?: number;
      swap?: number;
      symbol?: string;
      open_price?: number;
    }>,
  ) {
    for (const pos of positions) {
      try {
        const trade = await this.prisma.trade.findFirst({
          where: { mtOrderId: pos.ticket, status: 'OPEN' },
          select: { id: true, userId: true, commission: true },
        });

        if (!trade) continue;

        if (pos.status === 'CLOSED') {
          this.wsGateway.emitTradePnl(trade.id, {
            tradeId: trade.id,
            currentPrice: 0,
            unrealizedPnl: 0,
            netPnl: 0,
            mtProfit: 0,
            status: 'CLOSED_ON_MT5',
            timestamp: Date.now(),
          });
          continue;
        }

        // Bake the fee into the user-facing P/L: the trade is shown at
        // (real MT5 profit − fee), so it starts at −fee and stays fee-adjusted.
        // `mtProfit` stays the raw broker number (the admin app reads it).
        const fee = Number(trade.commission ?? 0);
        const rawProfit = pos.profit ?? 0;
        const netPnl = rawProfit - fee;
        const pnlData = {
          tradeId: trade.id,
          currentPrice: pos.current_price ?? 0,
          unrealizedPnl: netPnl,
          netPnl,
          fee,
          mtProfit: rawProfit,
          swap: pos.swap ?? 0,
          openPrice: pos.open_price,
          timestamp: Date.now(),
        };
        this.wsGateway.emitTradePnl(trade.id, pnlData);
        this.wsGateway.emitToUser(trade.userId, 'trade:pnl', pnlData);
        this.wsGateway.emitAdminTradePnl(pnlData);
      } catch {
        // Silently handle DB lookup errors
      }
    }
  }

  // --- Position Polling (fallback + ensures data flows even without WS positions) ---

  private startPositionPolling() {
    this.positionPollTimer = setInterval(
      () => this.pollPositionsForOpenTrades(),
      2000,
    );
    this.logger.log('Position polling started (2s interval)');
  }

  private stopPositionPolling() {
    if (this.positionPollTimer) {
      clearInterval(this.positionPollTimer);
      this.positionPollTimer = null;
    }
  }

  /**
   * Poll MT5 bridge for positions matching our open trades,
   * and stream the real profit to users.
   */
  private async pollPositionsForOpenTrades() {
    if (!this.connected) return;

    try {
      const openTrades = await this.prisma.trade.findMany({
        where: { status: 'OPEN', mtOrderId: { not: null } },
        select: { id: true, userId: true, mtOrderId: true, commission: true },
      });

      if (openTrades.length === 0) return;

      const mtPositions = await this.callBridge<any[]>('GET', '/positions');
      const posMap = new Map<string, any>();
      for (const p of mtPositions) {
        posMap.set(p.ticket, p);
      }

      for (const trade of openTrades) {
        if (!trade.mtOrderId || trade.mtOrderId.startsWith('mock-')) continue;

        const mtPos = posMap.get(trade.mtOrderId);
        if (mtPos) {
          // Fee baked into the user-facing P/L (see handlePositionUpdate).
          const fee = Number(trade.commission ?? 0);
          const rawProfit = mtPos.profit ?? 0;
          const netPnl = rawProfit - fee;
          const pnlData = {
            tradeId: trade.id,
            currentPrice: mtPos.current_price,
            unrealizedPnl: netPnl,
            netPnl,
            fee,
            mtProfit: rawProfit,
            swap: mtPos.swap ?? 0,
            timestamp: Date.now(),
          };

          // Emit to trade-specific room (Flutter subscribes here)
          this.wsGateway.emitTradePnl(trade.id, pnlData);

          // Also emit to user room so the app receives it even without trade subscription
          this.wsGateway.emitToUser(trade.userId, 'trade:pnl', pnlData);

          // Stream to admin room
          this.wsGateway.emitAdminTradePnl(pnlData);
        }
      }

      // Also send all MT5 positions to admins for the MT5 Positions tab
      this.wsGateway.emitAdminMtPositions(mtPositions);
    } catch {
      // Bridge not reachable, skip this poll
    }
  }

  // --- HTTP calls to Python bridge ---

  private async callBridge<T>(
    method: string,
    path: string,
    body?: any,
  ): Promise<T> {
    const url = `${this.bridgeUrl}${path}`;
    const options: RequestInit = {
      method,
      headers: { 'Content-Type': 'application/json' },
    };
    if (body) options.body = JSON.stringify(body);

    const response = await fetch(url, options);

    if (!response.ok) {
      const errorData = await response.json().catch(() => ({}));
      throw new Error(
        errorData.detail || `Bridge error: ${response.status}`,
      );
    }

    return response.json() as Promise<T>;
  }

  // --- Public API ---

  async connect(login: string, password: string, server: string): Promise<any> {
    try {
      const result = await this.callBridge<any>('POST', '/connect', {
        login: parseInt(login),
        password,
        server,
      });
      this.connected = true;
      await this.connectPriceStream();
      this.startPositionPolling();

      await this.prisma.mtAccount.upsert({
        where: { accountId: 'mt5-direct' },
        update: {
          isConnected: true,
          login,
          brokerServer: server,
        },
        create: {
          accountId: 'mt5-direct',
          isConnected: true,
          platform: 'mt5',
          login,
          brokerServer: server,
        },
      });

      return result;
    } catch (error) {
      throw error;
    }
  }

  async autoConnect(): Promise<any> {
    try {
      const result = await this.callBridge<any>('POST', '/auto-connect');
      this.connected = true;
      await this.connectPriceStream();
      this.startPositionPolling();

      await this.prisma.mtAccount.upsert({
        where: { accountId: 'mt5-direct' },
        update: {
          isConnected: true,
          login: String(result.login),
          brokerServer: result.server,
        },
        create: {
          accountId: 'mt5-direct',
          isConnected: true,
          platform: 'mt5',
          login: String(result.login),
          brokerServer: result.server,
        },
      });

      return result;
    } catch (error) {
      throw error;
    }
  }

  async disconnect(): Promise<void> {
    this.disconnectPriceStream();
    this.stopPositionPolling();
    try {
      await this.callBridge('POST', '/disconnect');
    } catch {
      // ignore
    }
    this.connected = false;
    await this.prisma.mtAccount.updateMany({ data: { isConnected: false } });
  }

  async getConnectionStatus() {
    try {
      const status = await this.callBridge<any>('GET', '/status');
      this.connected = status.connected;

      const dbAccount = await this.prisma.mtAccount.findFirst();
      return {
        connected: status.connected,
        accountId: dbAccount?.accountId ?? null,
        platform: dbAccount?.platform ?? null,
        login: status.login
          ? String(status.login)
          : (dbAccount?.login ?? null),
        brokerServer: status.server ?? (dbAccount?.brokerServer ?? null),
        balance: status.balance ?? null,
        equity: status.equity ?? null,
      };
    } catch {
      return {
        connected: false,
        accountId: null,
        platform: null,
        login: null,
        brokerServer: null,
      };
    }
  }

  async loadSymbols(): Promise<MtSymbol[]> {
    try {
      const symbols = await this.callBridge<MtSymbol[]>('GET', '/symbols');
      if (symbols && symbols.length > 0) {
        return symbols;
      }
    } catch {
      // Bridge not reachable, fall back to mock
    }

    return [
      { symbol: 'XAUUSD', description: 'Gold vs US Dollar', digits: 2 },
      { symbol: 'XAGUSD', description: 'Silver vs US Dollar', digits: 3 },
      { symbol: 'EURUSD', description: 'Euro vs US Dollar', digits: 5 },
    ];
  }

  async getPrice(
    symbol: string,
  ): Promise<{ bid: number; ask: number }> {
    try {
      return await this.callBridge<{ bid: number; ask: number }>(
        'GET',
        `/price/${symbol}`,
      );
    } catch {
      return { bid: 0, ask: 0 };
    }
  }

  /**
   * Check if the bridge is reachable and update connected flag.
   */
  private async ensureConnected(): Promise<boolean> {
    if (this.connected) return true;

    // Try to reach the bridge dynamically
    try {
      const status = await this.callBridge<any>('GET', '/status');
      if (status.connected) {
        this.connected = true;
        this.logger.log('MT5 Bridge reconnected dynamically');
        // Start streaming if not already
        if (!this.priceWs || this.priceWs.readyState !== WebSocket.OPEN) {
          await this.connectPriceStream();
        }
        if (!this.positionPollTimer) {
          this.startPositionPolling();
        }
        return true;
      }
    } catch {
      // Bridge not reachable
    }
    return false;
  }

  async openPosition(
    symbol: string,
    lot: number,
    type: 'buy' | 'sell',
    userName?: string,
  ): Promise<MtTradeResult> {
    this.logger.log(`Opening ${type} position: ${symbol} lot=${lot} for ${userName || 'unknown'}`);

    const isConnected = await this.ensureConnected();
    if (!isConnected) {
      if (!this.simulated) throw new Error('MetaTrader is not connected');
      this.logger.warn('MT5 not connected, returning mock trade');
      const mockId = `mock-${Date.now()}`;
      return {
        orderId: mockId,
        positionId: mockId,
        openPrice: 0,
        closePrice: 0,
        profit: 0,
      };
    }

    const requestId = uuidv4();
    const comment = userName ? `${userName}` : 'AzinFX';
    const result = await this.callBridge<any>('POST', '/trade/open', {
      symbol,
      lot,
      type,
      request_id: requestId,
      comment,
    });

    const positionId = result.position_id || result.order_id;

    // Subscribe to this position's updates
    this.subscribePositionTicket(positionId);

    return {
      orderId: result.order_id,
      positionId,
      openPrice: result.open_price ?? result.price ?? 0,
      closePrice: 0,
      profit: 0,
    };
  }

  async closePosition(mtOrderId: string): Promise<MtTradeResult> {
    this.logger.log(`Closing position: ${mtOrderId}`);

    const isConnected = await this.ensureConnected();
    if (!isConnected) {
      // Only a simulated trade gets a simulated result. That of a real one goes to the balance.
      if (!this.simulated || !mtOrderId.startsWith('mock-')) throw new Error('MetaTrader is not connected');
      return {
        orderId: mtOrderId,
        positionId: mtOrderId,
        openPrice: 0,
        closePrice: 2000 + Math.random() * 100,
        profit: Math.random() * 200 - 100,
      };
    }

    const requestId = uuidv4();
    const result = await this.callBridge<any>('POST', '/trade/close', {
      position_id: parseInt(mtOrderId),
      request_id: requestId,
    });

    // Unsubscribe from position updates
    this.unsubscribePositionTicket(mtOrderId);

    return {
      orderId: result.order_id ?? mtOrderId,
      positionId: mtOrderId,
      openPrice: 0,
      closePrice: result.close_price,
      profit: result.profit ?? 0,
    };
  }

  async getPositions() {
    try {
      return await this.callBridge<any[]>('GET', '/positions');
    } catch {
      return [];
    }
  }
}
