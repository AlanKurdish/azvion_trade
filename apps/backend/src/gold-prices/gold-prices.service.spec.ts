import 'reflect-metadata';
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { GoldPricesService } from './gold-prices.service';
import { UpdateItemDto } from './dto/gold-prices.dto';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';

type Row = Record<string, any>;

const url = (n: number) =>
  `/uploads/gold/${String(n).padStart(8, '0')}-0000-4000-8000-000000000000.jpg`;
const file = (u: string) =>
  join(process.env.STORAGE_DIR!, 'public', 'gold', u.split('/').pop()!);

/** Just enough of Prisma for the gold prices pages, in memory. */
class FakePrisma {
  settings: Row[] = [];
  groups: Row[] = [];
  items: Row[] = [];

  appSetting = {
    findMany: async ({ where }: Row) =>
      this.settings.filter((s) => where.key.in.includes(s.key)),
    upsert: async ({ where, update, create }: Row) => {
      const row = this.settings.find((s) => s.key === where.key);
      if (row) Object.assign(row, update);
      else this.settings.push({ ...create });
    },
  };

  goldPriceGroup = {
    findUnique: async ({ where }: Row) =>
      this.groups.find((g) => g.id === where.id) ?? null,
    findMany: async () =>
      this.groups.map((g) => ({
        ...g,
        items: this.items.filter((i) => i.groupId === g.id),
      })),
    delete: async ({ where }: Row) => {
      this.groups = this.groups.filter((g) => g.id !== where.id);
      this.items = this.items.filter((i) => i.groupId !== where.id); // ON DELETE CASCADE
    },
  };

  goldPriceItem = {
    findUnique: async ({ where }: Row) => {
      const row = this.items.find((i) => i.id === where.id);
      return row ? { ...row } : null; // a copy, like Prisma
    },
    findMany: async ({ where }: Row) =>
      this.items.filter((i) =>
        where.groupId !== undefined
          ? i.groupId === where.groupId
          : where.imageUrl.in.includes(i.imageUrl),
      ),
    update: async ({ where, data }: Row) =>
      Object.assign(this.items.find((i) => i.id === where.id)!, data),
    delete: async ({ where }: Row) => {
      this.items = this.items.filter((i) => i.id !== where.id);
    },
  };

  $transaction = (ops: Promise<unknown>[]) => Promise.all(ops);
}

describe('GoldPricesService pictures', () => {
  let prisma: FakePrisma;
  let service: GoldPricesService;
  let storage: string;

  const now = new Date('2026-12-07T10:00:00Z');
  const group = (id: string) => ({
    id,
    nameEn: id,
    nameAr: null,
    nameCkb: null,
    unit: 'PIECE',
    order: 0,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  });
  const item = (id: string, groupId: string, imageUrl: string | null) => ({
    id,
    groupId,
    nameEn: id,
    nameAr: null,
    nameCkb: null,
    price: 100,
    imageUrl,
    order: 0,
    isActive: true,
    createdAt: now,
    updatedAt: now,
  });
  const store = (...urls: string[]) =>
    urls.forEach((u) => writeFileSync(file(u), 'x'));

  beforeEach(() => {
    storage = mkdtempSync(join(tmpdir(), 'gold-'));
    process.env.STORAGE_DIR = storage;
    mkdirSync(join(storage, 'public', 'gold'), { recursive: true });
    prisma = new FakePrisma();
    const ws = { broadcastToAll: jest.fn() } as unknown as WsGateway;
    service = new GoldPricesService(prisma as unknown as PrismaService, ws);
  });

  afterEach(() => {
    rmSync(storage, { recursive: true, force: true });
    delete process.env.STORAGE_DIR;
  });

  it('shows each price with its picture', async () => {
    prisma.groups = [group('coins')];
    prisma.items = [item('lira', 'coins', url(1)), item('half', 'coins', null)];
    const view = await service.publicView();
    expect(view.groups[0].items.map((i) => i.imageUrl)).toEqual([url(1), null]);
  });

  it('deletes the old file when a picture is replaced or removed', async () => {
    prisma.groups = [group('coins')];
    prisma.items = [item('lira', 'coins', url(1))];
    store(url(1), url(2));

    await service.updateItem('lira', { imageUrl: url(2) });
    expect(existsSync(file(url(1)))).toBe(false);
    expect(existsSync(file(url(2)))).toBe(true);

    await service.updateItem('lira', { imageUrl: null });
    expect(existsSync(file(url(2)))).toBe(false);
    expect(prisma.items[0].imageUrl).toBeNull();
  });

  it('keeps the file when only the price changes', async () => {
    prisma.groups = [group('coins')];
    prisma.items = [item('lira', 'coins', url(1))];
    store(url(1));
    await service.updateItem('lira', { price: 200 });
    expect(existsSync(file(url(1)))).toBe(true);
  });

  it('deletes an item picture with the item', async () => {
    prisma.groups = [group('coins')];
    prisma.items = [item('lira', 'coins', url(1))];
    store(url(1));
    await service.deleteItem('lira');
    expect(existsSync(file(url(1)))).toBe(false);
  });

  it('deleting a group removes its pictures but not ones still used elsewhere', async () => {
    prisma.settings = [{ key: 'gold_page_image', value: url(9) }];
    prisma.groups = [group('coins'), group('bars')];
    prisma.items = [
      item('lira', 'coins', url(1)),
      item('half', 'coins', url(2)), // the same picture as a bar below
      item('odd', 'coins', url(9)), // the same picture as the page header
      item('bar', 'bars', url(2)),
    ];
    store(url(1), url(2), url(9));

    await service.deleteGroup('coins');

    expect(existsSync(file(url(1)))).toBe(false);
    expect(existsSync(file(url(2)))).toBe(true);
    expect(existsSync(file(url(9)))).toBe(true);
    expect(prisma.items.map((i) => i.id)).toEqual(['bar']);
  });

  it('a new header picture deletes the old one unless a price uses it', async () => {
    prisma.settings = [{ key: 'gold_page_image', value: url(1) }];
    prisma.groups = [group('coins')];
    prisma.items = [item('lira', 'coins', url(2))];
    store(url(1), url(2), url(3));

    await service.updatePage({ imageUrl: url(2) });
    expect(existsSync(file(url(1)))).toBe(false);

    await service.updatePage({ imageUrl: url(3) });
    expect(existsSync(file(url(2)))).toBe(true); // still the lira's picture
  });

  it('accepts only pictures stored by the upload route', async () => {
    const check = async (imageUrl: unknown) =>
      (await validate(plainToInstance(UpdateItemDto, { imageUrl }))).length ===
      0;
    expect(await check(url(1))).toBe(true);
    expect(await check('')).toBe(true); // removes the picture
    expect(await check(null)).toBe(true);
    expect(await check('https://example.com/x.jpg')).toBe(false);
    expect(await check('/uploads/gold/../../secret.jpg')).toBe(false);
    expect(
      plainToInstance(UpdateItemDto, { imageUrl: '' }).imageUrl,
    ).toBeNull();
  });
});
