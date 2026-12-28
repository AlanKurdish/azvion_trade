import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { PrismaService } from '../prisma/prisma.service';
import {
  DEFAULT_USD_TO_IQD,
  ExchangeRateService,
  UpdateExchangeRateDto,
} from './exchange-rate.service';

describe('ExchangeRateService', () => {
  let rows: { key: string; value: string }[];
  let service: ExchangeRateService;

  beforeEach(() => {
    rows = [];
    service = new ExchangeRateService({
      appSetting: {
        findMany: async () => rows,
        upsert: async ({ where, update }: any) => {
          rows = [...rows.filter((r) => r.key !== where.key), { key: where.key, value: update.value }];
        },
      },
      $transaction: (ops: Promise<unknown>[]) => Promise.all(ops),
    } as unknown as PrismaService);
  });

  it('is 1615 dinars until an admin sets one', async () => {
    await service.load();
    expect(DEFAULT_USD_TO_IQD).toBe(1615);
    expect(service.view()).toEqual({ usdToIqd: 1615, updatedAt: null });
  });

  it('keeps the new rate, tells the listeners, and has it after a restart', async () => {
    await service.load();
    const heard = jest.fn();
    service.onChange(heard);
    const view = await service.update(1620.5);
    expect(view.usdToIqd).toBe(1620.5);
    expect(Date.now() - new Date(view.updatedAt!).getTime()).toBeLessThan(5000);
    expect(heard).toHaveBeenCalledTimes(1);

    const restarted = new ExchangeRateService({ appSetting: { findMany: async () => rows } } as unknown as PrismaService);
    await restarted.load();
    expect(restarted.view()).toEqual(view);
  });

  it('uses the default instead of a stored value that is no rate', async () => {
    for (const value of ['', 'abc', '0', '-5', '161500']) {
      rows = [{ key: 'usd_to_iqd', value }];
      await service.load();
      expect(service.usdToIqd).toBe(1615);
    }
  });

  it('gives dinars with two decimals, like every price', () => {
    expect(service.toIqd(2)).toBe(3230);
    expect(service.toIqd(1.0001)).toBe(1615.16);
    expect(service.toIqd(2130.6789)).toBe(3441046.42);
  });

  it('gives a price in both currencies, and in neither when its own is unknown', () => {
    expect(service.both(2, 'USD')).toEqual({ priceUsd: 2, priceIqd: 3230 });
    expect(service.both(500000, ' iqd')).toEqual({ priceUsd: 309.6, priceIqd: 500000 });
    expect(service.both(2, '$')).toEqual(service.both(2, 'USD'));
    expect(service.both(2, 'د.ع')).toEqual(service.both(2, 'IQD'));
    expect(service.both(2, '0')).toEqual({ priceUsd: null, priceIqd: null });
  });

  // Every price of the app follows this number: one for 100 dollars, or a slip, must not get through.
  it.each([
    [1615, true],
    ['1620.25', true],
    [161500, false],
    [16.15, false],
    [0, false],
    [-1615, false],
    [1615.123, false],
    ['abc', false],
    [null, false],
    [undefined, false],
  ])('takes %s: %s', async (usdToIqd, ok) => {
    const errors = await validate(plainToInstance(UpdateExchangeRateDto, { usdToIqd }));
    expect(errors.length === 0).toBe(ok);
  });
});
