import {
  Injectable,
  Logger,
  OnModuleDestroy,
  OnModuleInit,
} from '@nestjs/common';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';
import { MetatraderService } from '../metatrader/metatrader.service';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import {
  listPrice,
  MetalPair,
  parseFormula,
  PriceFormula,
} from '../common/price-formula';

/** The page's currency, for the products without their own. */
export const PAGE_CURRENCY = { key: 'gold_page_currency', default: 'IQD' };

/** Prices go out at most this often, however fast the market ticks. */
const SEND_EVERY_MS = 1_000;
/** Sent this often even when nothing moved, so apps know the prices are still live. */
const REPEAT_EVERY_MS = 10_000;
/** The last prices are stored this often, to start from after a restart. */
const SAVE_EVERY_MS = 5 * 60_000;
/** A quote older than this is no longer live (MetaTrader is disconnected). */
const FRESH_MS = 30_000;

interface LiveItem {
  id: string;
  pair: MetalPair;
  text: string;
  formula: PriceFormula;
  currency: string;
  /** Shown in the app: the item and its group are both active. */
  visible: boolean;
  /** The price in the database. */
  saved: number;
}

/**
 * Works out the gold prices that follow the market (formula items) and streams them:
 * `gold:prices` { at, prices: [{ id, price, priceUsd, priceIqd }] } goes to every app with the shown items whose
 * quote is fresh. A price that cannot be worked out keeps its last good value.
 */
@Injectable()
export class GoldLiveService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(GoldLiveService.name);
  private items: LiveItem[] = [];
  private readonly prices = new Map<string, number>();
  private moved = false;
  private sentAt = 0;
  private savedAt = Date.now();
  private loads = 0;
  private timer: NodeJS.Timeout | null = null;
  private stopQuotes: (() => void) | null = null;
  private stopRates: (() => void) | null = null;

  constructor(
    private readonly prisma: PrismaService,
    private readonly ws: WsGateway,
    private readonly mt: MetatraderService,
    private readonly rates: ExchangeRateService,
  ) {}

  async onModuleInit() {
    await this.reload();
    this.stopQuotes = this.mt.onMetalQuotes(() => this.compute());
    this.stopRates = this.rates.onChange(() => {
      this.moved = true;
      // The fixed prices are not streamed: the apps have to load them.
      this.ws.broadcastToAll('gold:updated', { at: new Date().toISOString() });
    });
    this.timer = setInterval(() => void this.flush(), SEND_EVERY_MS);
    this.timer.unref();
  }

  onModuleDestroy() {
    this.stopQuotes?.();
    this.stopRates?.();
    if (this.timer) clearInterval(this.timer);
  }

  /** Reads the formula items again; call it after any change to groups or items. */
  async reload() {
    const load = ++this.loads;
    const [rows, settings] = await Promise.all([
      this.prisma.goldPriceItem.findMany({
        where: { priceMode: 'FORMULA' },
        include: { group: { select: { isActive: true } } },
      }),
      this.prisma.appSetting.findMany({
        where: { key: { in: [PAGE_CURRENCY.key] } },
      }),
    ]);
    const pageCurrency = settings[0]?.value || PAGE_CURRENCY.default;
    if (load !== this.loads) return; // a later change is already being read

    const before = new Map(this.items.map((i) => [i.id, i]));
    this.items = [];
    for (const row of rows) {
      if (!row.formula || !row.pair) continue;
      try {
        this.items.push({
          id: row.id,
          pair: row.pair as MetalPair,
          text: row.formula,
          formula: parseFormula(row.formula),
          currency: row.currency ?? pageCurrency,
          visible: row.isActive && row.group.isActive,
          saved: Number(row.price),
        });
      } catch (err) {
        this.logger.warn(
          `Formula of gold price ${row.id} skipped: ${(err as Error).message}`,
        );
      }
    }
    // A price worked out by an older formula, or of an item that is now fixed, is void.
    const same = new Set(
      this.items
        .filter((i) => {
          const old = before.get(i.id);
          return old?.text === i.text && old.pair === i.pair;
        })
        .map((i) => i.id),
    );
    for (const id of this.prices.keys()) {
      if (!same.has(id)) this.prices.delete(id);
    }
    this.compute();
  }

  /** What `text` gives at the last quote of `pair`; undefined while there is no quote. */
  priceNow(pair: MetalPair, formula: PriceFormula): number | null | undefined {
    const quote = this.mt.metalQuote(pair);
    return quote ? listPrice(formula, quote) : undefined;
  }

  /** The live price of a formula item, or undefined when it has none (yet). */
  priceOf(id: string): number | undefined {
    return this.prices.get(id);
  }

  /** Whether the item's price is following the market right now. */
  isLive(id: string): boolean {
    const item = this.items.find((i) => i.id === id);
    return !!item && this.prices.has(id) && this.isFresh(item.pair);
  }

  /** When a shown live price was last worked out, or null when none is live. */
  liveAt(): Date | null {
    const at = this.items
      .filter((i) => i.visible && this.isLive(i.id))
      .map((i) => this.mt.metalQuote(i.pair)!.at);
    return at.length ? new Date(Math.max(...at)) : null;
  }

  private isFresh(pair: MetalPair): boolean {
    const quote = this.mt.metalQuote(pair);
    return !!quote && Date.now() - quote.at < FRESH_MS;
  }

  private compute() {
    let first = false;
    for (const item of this.items) {
      const price = this.priceNow(item.pair, item.formula);
      if (price === undefined || price === null) continue;
      const old = this.prices.get(item.id);
      if (old === price) continue;
      this.prices.set(item.id, price);
      this.moved = true;
      // Hidden until now for want of a price: the apps have to load it.
      if (old === undefined && item.saved === 0 && item.visible) first = true;
    }
    if (first) {
      this.ws.broadcastToAll('gold:updated', { at: new Date().toISOString() });
    }
  }

  /** Sends the prices when one moved, or to say that they are still live. */
  private async flush() {
    const now = Date.now();
    if (this.moved || now - this.sentAt >= REPEAT_EVERY_MS) {
      const prices = this.items
        .filter((i) => i.visible && this.isLive(i.id))
        .map((i) => {
          const price = this.prices.get(i.id)!;
          return { id: i.id, price, ...this.rates.both(price, i.currency) };
        });
      this.moved = false;
      this.sentAt = now;
      if (prices.length > 0) {
        this.ws.broadcastToAll('gold:prices', {
          at: new Date(now).toISOString(),
          prices,
        });
      }
    }
    if (now - this.savedAt >= SAVE_EVERY_MS) {
      this.savedAt = now;
      await this.save();
    }
  }

  private async save() {
    for (const item of this.items) {
      const price = this.prices.get(item.id);
      if (price === undefined || price === item.saved) continue;
      try {
        // Only while it is still this formula: the admin may be changing it right now.
        await this.prisma.goldPriceItem.updateMany({
          where: { id: item.id, priceMode: 'FORMULA', formula: item.text },
          data: { price },
        });
        item.saved = price;
      } catch (err) {
        this.logger.warn(
          `Could not store a live gold price: ${(err as Error).message}`,
        );
      }
    }
  }
}
