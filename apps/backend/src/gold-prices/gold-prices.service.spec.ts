import 'reflect-metadata';
import { existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { GoldLiveService } from './gold-live.service';
import { GoldPricesService } from './gold-prices.service';
import { MetatraderService } from '../metatrader/metatrader.service';
import { CreateItemDto, UpdateItemDto } from './dto/gold-prices.dto';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';

// An ES module, which Jest cannot load; the MetaTrader service imports it.
jest.mock('uuid', () => ({ v4: () => 'uuid' }));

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
      where.priceMode !== undefined
        ? this.items
            .filter((i) => i.priceMode === where.priceMode)
            .map((i) => ({
              ...i,
              group: this.groups.find((g) => g.id === i.groupId),
            }))
        : this.items.filter((i) =>
            where.groupId !== undefined
              ? i.groupId === where.groupId
              : where.imageUrl.in.includes(i.imageUrl),
          ),
    aggregate: async () => ({ _max: { order: null } }),
    create: async ({ data }: Row) => {
      const at = new Date('2026-12-07T10:00:00Z');
      const base = {
        pair: null,
        formula: null,
        currency: null,
        noteEn: null,
        noteAr: null,
        noteCkb: null,
        imageUrl: null,
      };
      this.items.push({
        ...base,
        id: `new${this.items.length}`,
        isActive: true,
        createdAt: at,
        updatedAt: at,
        ...JSON.parse(JSON.stringify(data)),
      });
    },
    updateMany: async ({ where, data }: Row) => {
      const rows = this.items.filter((i) =>
        Object.entries(where).every(([k, v]) => i[k] === v),
      );
      rows.forEach((i) => Object.assign(i, data));
      return { count: rows.length };
    },
    update: async ({ where, data }: Row) =>
      Object.assign(this.items.find((i) => i.id === where.id)!, data),
    delete: async ({ where }: Row) => {
      this.items = this.items.filter((i) => i.id !== where.id);
    },
  };

  $transaction = (ops: Promise<unknown>[]) => Promise.all(ops);
}

/** MetaTrader's gold and silver quotes, set by the test. */
class FakeMetals {
  quotes: Row = {};
  listeners = new Set<() => void>();
  metalQuote = (pair: string) => this.quotes[pair] ?? null;
  onMetalQuotes = (l: () => void) => {
    this.listeners.add(l);
    return () => this.listeners.delete(l);
  };
  tick(pair: string, bid: number, ask: number) {
    this.quotes[pair] = { symbol: pair, bid, ask, at: Date.now() };
    this.listeners.forEach((l) => l());
  }
}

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
const item = (id: string, groupId: string, imageUrl: string | null = null) => ({
  id,
  groupId,
  nameEn: id,
  nameAr: null,
  nameCkb: null,
  price: 100,
  priceMode: 'FIXED',
  pair: null as string | null,
  formula: null as string | null,
  currency: null as string | null,
  noteEn: null as string | null,
  noteAr: null as string | null,
  noteCkb: null as string | null,
  imageUrl,
  order: 0,
  isActive: true,
  createdAt: now,
  updatedAt: now,
});

describe('GoldPricesService pictures', () => {
  let prisma: FakePrisma;
  let service: GoldPricesService;
  let storage: string;

  const store = (...urls: string[]) =>
    urls.forEach((u) => writeFileSync(file(u), 'x'));

  beforeEach(() => {
    storage = mkdtempSync(join(tmpdir(), 'gold-'));
    process.env.STORAGE_DIR = storage;
    mkdirSync(join(storage, 'public', 'gold'), { recursive: true });
    prisma = new FakePrisma();
    const ws = { broadcastToAll: jest.fn() } as unknown as WsGateway;
    const db = prisma as unknown as PrismaService;
    const mt = new FakeMetals() as unknown as MetatraderService;
    const rates = new ExchangeRateService(db);
    service = new GoldPricesService(
      db,
      ws,
      new GoldLiveService(db, ws, mt, rates),
      rates,
    );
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

describe('Gold prices that follow the market', () => {
  let prisma: FakePrisma;
  let mt: FakeMetals;
  let send: jest.Mock;
  let rates: ExchangeRateService;
  let live: GoldLiveService;
  let service: GoldPricesService;

  const ring = () => prisma.items.find((i) => i.id === 'ring')!;
  const follow = (id: string, formula: string, more: Row = {}) => ({
    ...item(id, 'rings'),
    priceMode: 'FORMULA',
    pair: 'XAUUSD',
    formula,
    ...more,
  });
  const sent = (event: string) =>
    send.mock.calls.filter((c) => c[0] === event).map((c) => c[1]);
  const shown = async () =>
    (await service.publicView()).groups.flatMap((g) => g.items);

  beforeEach(async () => {
    jest.useFakeTimers({ now });
    prisma = new FakePrisma();
    prisma.groups = [group('rings')];
    prisma.items = [item('ring', 'rings')];
    mt = new FakeMetals();
    send = jest.fn();
    const ws = { broadcastToAll: send } as unknown as WsGateway;
    const db = prisma as unknown as PrismaService;
    rates = new ExchangeRateService(db);
    live = new GoldLiveService(
      db,
      ws,
      mt as unknown as MetatraderService,
      rates,
    );
    service = new GoldPricesService(db, ws, live, rates);
    await live.onModuleInit();
  });

  afterEach(() => {
    live.onModuleDestroy();
    jest.useRealTimers();
  });

  it('works out a new item at the current quote, and again on every tick', async () => {
    mt.tick('XAUUSD', 3999, 4000);
    await service.createItem('rings', {
      nameEn: 'Bracelet',
      priceMode: 'FORMULA',
      pair: 'XAUUSD',
      formula: 'ask/2 + 10',
    });
    expect(prisma.items[1]).toMatchObject({
      priceMode: 'FORMULA',
      pair: 'XAUUSD',
      formula: 'ask/2 + 10',
      price: 2010,
    });
    expect((await shown())[1]).toMatchObject({ price: 2010, isLive: true });

    mt.tick('XAUUSD', 4001, 4002);
    expect((await shown())[1]).toMatchObject({ price: 2011, isLive: true });
    expect((await shown())[0]).toMatchObject({ price: 100, isLive: false });
    expect(prisma.items[1].price).toBe(2010); // not written on every tick
  });

  it('streams only shown live items, at most once a second', async () => {
    prisma.items.push(
      follow('live', 'ask'),
      follow('hidden', 'ask', { isActive: false }),
      follow('silver', 'ask', { pair: 'XAGUSD' }), // no silver quote yet
    );
    await live.reload();
    mt.tick('XAUUSD', 3999, 4000);
    mt.tick('XAUUSD', 4000, 4001);
    mt.tick('XAUUSD', 4001, 4002.555);
    expect(sent('gold:prices')).toEqual([]);
    await jest.advanceTimersByTimeAsync(1000);
    expect(sent('gold:prices').map((e) => e.prices)).toEqual([
      [{ id: 'live', price: 4002.56, priceUsd: 2.48, priceIqd: 4002.56 }],
    ]);
    await jest.advanceTimersByTimeAsync(3000); // nothing moved
    expect(sent('gold:prices')).toHaveLength(1);
    expect(sent('gold:updated')).toEqual([]); // a tick must not make every app reload
  });

  it('gives every price in dollars and in dinars, whichever it was set in', async () => {
    prisma.settings = [{ key: 'gold_page_currency', value: 'IQD' }];
    ring().currency = null; // that of the page
    prisma.items.push(
      follow('usd', 'ask', { currency: 'USD' }),
      follow('iqd', 'ask*1615', { currency: 'IQD' }),
      item('own', 'rings'),
    );
    ring().price = 161500;
    prisma.items[3].currency = 'coins'; // the page's currency can be any text
    await live.reload();
    mt.tick('XAUUSD', 3999, 4000);
    await jest.advanceTimersByTimeAsync(1000);
    const both = { priceUsd: 4000, priceIqd: 6460000 };
    expect(sent('gold:prices')[0].prices).toEqual([
      { id: 'usd', price: 4000, ...both },
      { id: 'iqd', price: 6460000, ...both },
    ]);
    expect(await shown()).toMatchObject([
      { id: 'ring', priceUsd: 100, priceIqd: 161500 },
      { id: 'usd', ...both },
      { id: 'iqd', ...both },
      { id: 'own', priceUsd: null, priceIqd: null },
    ]);
    expect((await service.publicView()).usdToIqd).toBe(1615);
  });

  it('tells the apps at once when the dollar has a new price', async () => {
    prisma.items.push(follow('usd', 'ask', { currency: 'USD' }));
    await live.reload();
    mt.tick('XAUUSD', 3999, 4000);
    await jest.advanceTimersByTimeAsync(1000);
    send.mockClear();
    await rates.update(1600);
    expect(sent('gold:updated')).toHaveLength(1); // the fixed prices are loaded again
    await jest.advanceTimersByTimeAsync(1000);
    expect(sent('gold:prices')[0].prices[0].priceIqd).toBe(6400000);
  });

  it('repeats unchanged prices so apps know they are live, and stops when MetaTrader does', async () => {
    prisma.items.push(follow('live', 'ask'));
    await live.reload();
    for (let s = 0; s < 21; s++) {
      mt.tick('XAUUSD', 3999, 4000);
      await jest.advanceTimersByTimeAsync(1000);
    }
    const count = sent('gold:prices').length;
    expect(count).toBeGreaterThanOrEqual(2);
    expect(count).toBeLessThanOrEqual(4);

    await jest.advanceTimersByTimeAsync(31_000);
    const stopped = sent('gold:prices').length;
    await jest.advanceTimersByTimeAsync(60_000);
    expect(sent('gold:prices')).toHaveLength(stopped);
    // The last price stays, no longer marked live.
    expect((await shown())[1]).toMatchObject({ price: 4000, isLive: false });
  });

  it('keeps the last good price when the formula stops giving one', async () => {
    prisma.items.push(follow('odd', '1000/(ask-4000)'));
    await live.reload();
    mt.tick('XAUUSD', 4000, 4010);
    mt.tick('XAUUSD', 4000, 4000); // division by zero
    mt.tick('XAUUSD', 3990, 3999); // below zero
    expect((await shown())[1].price).toBe(100);
  });

  it('does not show a formula item before its first price', async () => {
    await service.createItem('rings', {
      nameEn: 'Coin',
      priceMode: 'FORMULA',
      pair: 'XAGUSD',
      formula: 'bid',
    });
    expect(prisma.items[1].price).toBe(0);
    expect((await shown()).map((i) => i.nameEn)).toEqual(['ring']);
    send.mockClear();
    mt.tick('XAGUSD', 58.1, 58.2);
    expect(sent('gold:updated')).toHaveLength(1); // the apps load the new item
    expect((await shown())[1]).toMatchObject({ nameEn: 'Coin', price: 58.1 });
  });

  it('stores the last price now and then, for after a restart', async () => {
    prisma.items.push(follow('live', 'ask'));
    await live.reload();
    mt.tick('XAUUSD', 3999, 4000);
    await jest.advanceTimersByTimeAsync(301_000);
    expect(prisma.items[1].price).toBe(4000);
  });

  it('never tells customers the formula', async () => {
    mt.tick('XAUUSD', 3999, 4000);
    prisma.items.push(follow('live', 'ask*1.07'));
    await live.reload();
    const text = JSON.stringify(await service.publicView());
    expect(text).not.toContain('1.07');
    expect(text).not.toContain('formula');
    const admin = (await service.adminView()).groups[0].items[1];
    expect(admin).toMatchObject({ formula: 'ask*1.07', price: 4280 });
  });

  it('switches between fixed and formula, and remembers the formula', async () => {
    mt.tick('XAUUSD', 3999, 4000);
    await service.updateItem('ring', {
      priceMode: 'FORMULA',
      pair: 'XAUUSD',
      formula: 'ask*2',
    });
    mt.tick('XAUUSD', 4000, 4001);

    // Fixed without a typed price: it stops where it is.
    await service.updateItem('ring', { priceMode: 'FIXED' });
    expect(ring()).toMatchObject({ priceMode: 'FIXED', price: 8002 });
    mt.tick('XAUUSD', 4999, 5000);
    expect((await shown())[0]).toMatchObject({ price: 8002, isLive: false });

    await service.updateItem('ring', { priceMode: 'FORMULA' });
    expect(ring()).toMatchObject({ formula: 'ask*2', price: 10000 });
    await service.updateItem('ring', { priceMode: 'FIXED', price: 2000 });
    expect(ring()).toMatchObject({ priceMode: 'FIXED', price: 2000 });
  });

  it('a change of name, picture or group leaves the pricing alone', async () => {
    prisma.groups.push(group('bars'));
    prisma.items = [follow('ring', 'ask')];
    await service.updateItem('ring', { nameEn: 'New', isActive: false });
    await service.updateItem('ring', { groupId: 'bars' });
    expect(ring()).toMatchObject({
      nameEn: 'New',
      groupId: 'bars',
      priceMode: 'FORMULA',
      formula: 'ask',
    });
  });

  it('shows each product in its own currency, and older ones in the page currency', async () => {
    mt.tick('XAUUSD', 3999, 4000);
    await service.createItem('rings', {
      nameEn: 'Bracelet',
      priceMode: 'FORMULA',
      pair: 'XAUUSD',
      formula: 'ask*1500',
      currency: 'IQD',
    });
    await service.createItem('rings', { nameEn: 'Chain', price: 2000, currency: 'USD' });
    const currencies = async () => (await shown()).map((i) => i.currency);

    // The first one was saved before products had a currency.
    expect(await currencies()).toEqual(['IQD', 'IQD', 'USD']);
    const admin = await service.updatePage({ currency: '$' });
    expect(admin.currency).toBe('$');
    expect(admin.groups[0].items.map((i) => i.currency)).toEqual(['$', 'IQD', 'USD']);
    expect(await currencies()).toEqual(['$', 'IQD', 'USD']);
  });

  it('a change of currency alone keeps the price or formula and tells the apps', async () => {
    mt.tick('XAUUSD', 3999, 4000);
    prisma.items.push(follow('live', 'ask*2'));
    await live.reload();
    send.mockClear();

    await service.updateItem('ring', { currency: 'USD' });
    await service.updateItem('live', { currency: 'USD' });
    expect(sent('gold:updated')).toHaveLength(2);
    expect(await shown()).toMatchObject([
      { id: 'ring', price: 100, currency: 'USD', isLive: false },
      { id: 'live', price: 8000, currency: 'USD', isLive: true },
    ]);
    expect(prisma.items[1]).toMatchObject({ priceMode: 'FORMULA', formula: 'ask*2' });

    // Another change leaves the currency alone; null gives the page's back.
    await service.updateItem('live', { nameEn: 'New' });
    expect(prisma.items[1].currency).toBe('USD');
    await service.updateItem('live', { currency: null });
    expect((await shown())[1].currency).toBe('IQD');
  });

  it('shows the text written under a product, until it is removed', async () => {
    const note = {
      noteEn: 'Jewellery price based on the current gold price',
      noteAr: 'سعر المجوهرات حسب سعر الذهب الحالي',
      noteCkb: 'نرخی خشڵ بەپێی نرخی ئێستای زێڕە',
    };
    const none = { noteEn: null, noteAr: null, noteCkb: null };
    await service.createItem('rings', { nameEn: 'Necklace', price: 900, ...note });
    // The ring was saved before products had a note.
    expect(await shown()).toMatchObject([none, note]);
    expect((await service.adminView()).groups[0].items).toMatchObject([none, note]);

    send.mockClear();
    await service.updateItem('ring', { noteEn: 'Handmade' });
    expect(sent('gold:updated')).toHaveLength(1);
    await service.updateItem('ring', { price: 120 });
    expect((await shown())[0]).toMatchObject({ price: 120, noteEn: 'Handmade', noteAr: null });
    await service.updateItem('ring', { noteEn: null });
    expect((await shown())[0]).toMatchObject(none);
  });

  it('checks the note of a request', async () => {
    const check = async (body: Row) => {
      const dto = plainToInstance(UpdateItemDto, body);
      return { dto, bad: (await validate(dto)).map((e) => e.property) };
    };
    expect((await check({ noteEn: '  Handmade ' })).dto.noteEn).toBe('Handmade');
    expect((await check({ noteCkb: '  ' })).dto.noteCkb).toBeNull();
    expect((await check({ noteAr: 'a'.repeat(300) })).bad).toEqual([]);
    expect((await check({ noteAr: 'a'.repeat(301) })).bad).toEqual(['noteAr']);
    expect((await check({ noteEn: 5 })).bad).toEqual(['noteEn']);
  });

  it('refuses half a pricing, whatever the item already has', async () => {
    mt.tick('XAUUSD', 3999, 4000);
    const create = (dto: Row) =>
      service.createItem('rings', { nameEn: 'x', ...dto } as CreateItemDto);
    const update = (dto: Row) => service.updateItem('ring', dto as UpdateItemDto);

    await expect(create({})).rejects.toThrow('Enter a price');
    await expect(create({ price: null })).rejects.toThrow('Enter a price');
    await expect(create({ priceMode: 'FORMULA', price: 5 })).rejects.toThrow('gold or silver');
    await expect(
      create({ priceMode: 'FORMULA', pair: 'XAUUSD' }),
    ).rejects.toThrow('Write a formula');
    await expect(update({ priceMode: 'FORMULA' })).rejects.toThrow('gold or silver');
    await expect(
      update({ priceMode: 'FORMULA', pair: 'XAUUSD', formula: 'ask1000*2' }),
    ).rejects.toThrow('ask*1000 and not ask1000');
    await expect(
      update({ priceMode: 'FORMULA', pair: 'XAUUSD', formula: '2000' }),
    ).rejects.toThrow('Use ask or bid');
    await expect(
      update({ priceMode: 'FORMULA', pair: 'XAUUSD', formula: 'bid-ask' }),
    ).rejects.toThrow('above 0');
    expect(ring()).toMatchObject({ priceMode: 'FIXED', price: 100 });

    prisma.items = [follow('ring', 'ask')];
    await live.reload();
    await expect(update({ price: 5 })).rejects.toThrow('follows a formula');
    await expect(update({ formula: null })).rejects.toThrow('Write a formula');
    await expect(update({ pair: null })).rejects.toThrow('gold or silver');
    expect(ring()).toMatchObject({ priceMode: 'FORMULA', formula: 'ask' });
  });

  it('saving many typed prices skips formula items', async () => {
    prisma.items.push(follow('live', 'ask'));
    await service.updatePrices({
      prices: [
        { id: 'ring', price: 200 },
        { id: 'live', price: 200 },
      ],
    });
    expect(prisma.items.map((i) => i.price)).toEqual([200, 100]);
  });

  it('checks the pricing fields of a request', async () => {
    const bad = async (body: Row) =>
      (await validate(plainToInstance(UpdateItemDto, body))).map((e) => e.property);
    expect(await bad({ priceMode: 'FORMULA', pair: 'XAUUSD', formula: ' ask ' })).toEqual([]);
    expect(await bad({ priceMode: 'LIVE' })).toEqual(['priceMode']);
    expect(await bad({ pair: 'EURUSD' })).toEqual(['pair']);
    expect(await bad({ formula: 5 })).toEqual(['formula']);
    expect(await bad({ formula: 'a'.repeat(501) })).toEqual(['formula']);
    expect(await bad({ price: -1 })).toEqual(['price']);
    expect(await bad({ currency: 'USD' })).toEqual([]);
    expect(await bad({ currency: null })).toEqual([]);
    expect(await bad({ currency: 'EUR' })).toEqual(['currency']);
    expect(await bad({ currency: '' })).toEqual(['currency']);
  });
});
