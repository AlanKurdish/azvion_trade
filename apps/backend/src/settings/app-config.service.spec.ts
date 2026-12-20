import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import {
  AppConfigService,
  DEFAULT_ANDROID_STORE_URL,
  UpdateAppConfigDto,
} from './app-config.service';
import { PrismaService } from '../prisma/prisma.service';

type Row = { key: string; value: string };

/** Just the AppSetting table, in memory. */
class FakePrisma {
  rows: Row[] = [];
  appSetting = {
    findMany: async ({ where }: { where: { key: { in: string[] } } }) =>
      this.rows.filter((r) => where.key.in.includes(r.key)),
    upsert: async ({
      where,
      update,
      create,
    }: {
      where: { key: string };
      update: { value: string };
      create: Row;
    }) => {
      const row = this.rows.find((r) => r.key === where.key);
      if (row) row.value = update.value;
      else this.rows.push({ ...create });
      return row ?? create;
    },
  };
  $transaction = async (ops: Promise<unknown>[]) => Promise.all(ops);
}

const errorsFor = async (body: object) => {
  const dto = plainToInstance(UpdateAppConfigDto, body);
  return (await validate(dto)).map((e) => e.property);
};

describe('AppConfigService', () => {
  let prisma: FakePrisma;
  let service: AppConfigService;

  beforeEach(() => {
    prisma = new FakePrisma();
    service = new AppConfigService(prisma as unknown as PrismaService);
  });

  it('starts with no versions, everything off and the Play Store link', async () => {
    expect(await service.get()).toEqual({
      androidVersion: null,
      iosVersion: null,
      forceUpdate: false,
      maintenance: false,
      maintenanceMessageEn: '',
      maintenanceMessageAr: '',
      maintenanceMessageCkb: '',
      androidStoreUrl: DEFAULT_ANDROID_STORE_URL,
      iosStoreUrl: null,
      legacyDemoMode: false,
    });
  });

  it('saves only the fields sent, and an empty string clears a value', async () => {
    await service.update({
      androidVersion: '1.0.3',
      iosVersion: '1.0.3',
      forceUpdate: true,
      iosStoreUrl: 'https://apps.apple.com/app/id123',
    });
    let view = await service.update({ maintenance: true });
    expect(view.androidVersion).toBe('1.0.3');
    expect(view.forceUpdate).toBe(true);
    expect(view.maintenance).toBe(true);

    view = await service.update({ iosVersion: '', iosStoreUrl: '' });
    expect(view.iosVersion).toBeNull();
    expect(view.iosStoreUrl).toBeNull();
    expect(view.androidVersion).toBe('1.0.3');
  });

  it('reports the old demo switch for builds 1.0.2 and older', async () => {
    prisma.rows.push({ key: 'demo_mode', value: 'true' });
    expect((await service.get()).legacyDemoMode).toBe(true);
  });

  it('accepts version numbers and https links, rejects anything else', async () => {
    expect(
      await errorsFor({
        androidVersion: ' 1.0.3 ',
        iosVersion: '2.10',
        androidStoreUrl: 'https://play.google.com/store/apps/details?id=x',
        iosStoreUrl: '',
        forceUpdate: false,
      }),
    ).toEqual([]);
    expect(await errorsFor({ androidVersion: '1.0.3+4' })).toEqual([
      'androidVersion',
    ]);
    expect(await errorsFor({ iosVersion: 'v1.0' })).toEqual(['iosVersion']);
    expect(await errorsFor({ iosStoreUrl: 'http://example.com' })).toEqual([
      'iosStoreUrl',
    ]);
    expect(await errorsFor({ forceUpdate: 'yes' })).toEqual(['forceUpdate']);
  });
});
