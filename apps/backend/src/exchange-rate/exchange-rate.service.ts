import { Injectable, OnModuleInit } from '@nestjs/common';
import { Type } from 'class-transformer';
import { IsNumber, Max, Min } from 'class-validator';
import { PrismaService } from '../prisma/prisma.service';

/** Dinars for one dollar until an admin sets the rate. */
export const DEFAULT_USD_TO_IQD = 1615;

// Iraqis also quote the rate for 100 dollars (161,500), which must not become the rate of one.
const MIN = 500;
const MAX = 10_000;

const KEYS = { rate: 'usd_to_iqd', changedAt: 'usd_to_iqd_changed_at' } as const;

export class UpdateExchangeRateDto {
  @Type(() => Number)
  @IsNumber(
    { maxDecimalPlaces: 2 },
    { message: 'The rate must be a number with at most two decimals' },
  )
  @Min(MIN, { message: `The dinars for 1 dollar must be at least ${MIN}` })
  @Max(MAX, { message: `The dinars for 1 dollar must be at most ${MAX}` })
  usdToIqd: number;
}

export interface ExchangeRateView {
  usdToIqd: number;
  /** When an admin last set it; null while it is the default. */
  updatedAt: string | null;
}

/** A price in both currencies; null where it is in neither. */
export interface BothPrices {
  priceUsd: number | null;
  priceIqd: number | null;
}

const cents = (n: number) => Math.round(n * 100) / 100;

/** The admin's daily rate, 1 dollar in dinars. Kept in memory: every streamed price uses it. */
@Injectable()
export class ExchangeRateService implements OnModuleInit {
  private rate = DEFAULT_USD_TO_IQD;
  private changedAt: string | null = null;
  private listeners = new Set<() => void>();

  constructor(private prisma: PrismaService) {}

  async onModuleInit() {
    await this.load();
  }

  async load() {
    const rows = await this.prisma.appSetting.findMany({
      where: { key: { in: Object.values(KEYS) } },
    });
    const value = (key: string) => rows.find((r) => r.key === key)?.value;
    const rate = Number(value(KEYS.rate));
    const valid = rate >= MIN && rate <= MAX;
    this.rate = valid ? rate : DEFAULT_USD_TO_IQD;
    this.changedAt = (valid && value(KEYS.changedAt)) || null;
  }

  get usdToIqd() {
    return this.rate;
  }

  view(): ExchangeRateView {
    return { usdToIqd: this.rate, updatedAt: this.changedAt };
  }

  async update(usdToIqd: number): Promise<ExchangeRateView> {
    const changedAt = new Date().toISOString();
    await this.prisma.$transaction(
      [
        [KEYS.rate, String(usdToIqd)],
        [KEYS.changedAt, changedAt],
      ].map(([key, value]) =>
        this.prisma.appSetting.upsert({
          where: { key },
          update: { value },
          create: { key, value },
        }),
      ),
    );
    this.rate = usdToIqd;
    this.changedAt = changedAt;
    for (const listener of this.listeners) listener();
    return this.view();
  }

  /** Calls `listener` after every change of the rate; returns how to stop it. */
  onChange(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  toIqd(usd: number): number {
    return cents(usd * this.rate);
  }

  /** `price`, which is in `currency`, in dollars and in dinars. */
  both(price: number, currency: string): BothPrices {
    switch (currency.trim().toUpperCase()) {
      case 'USD':
      case '$':
        return { priceUsd: price, priceIqd: this.toIqd(price) };
      case 'IQD':
      case 'د.ع':
        return { priceUsd: cents(price / this.rate), priceIqd: price };
      default:
        return { priceUsd: null, priceIqd: null };
    }
  }
}
