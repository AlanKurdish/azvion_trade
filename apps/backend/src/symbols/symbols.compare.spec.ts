import 'reflect-metadata';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { MetatraderService } from '../metatrader/metatrader.service';
import { PrismaService } from '../prisma/prisma.service';
import { CreateSymbolDto } from './dto/create-symbol.dto';
import { UpdateSymbolDto } from './dto/update-symbol.dto';
import { SymbolsService } from './symbols.service';

// An ES module, which Jest cannot load; the MetaTrader service imports it.
jest.mock('uuid', () => ({ v4: () => 'uuid' }));

/** The price shown under a pair, to compare it with. */
describe('SymbolsService comparison', () => {
  let rows: any[];
  let service: SymbolsService;

  beforeEach(() => {
    rows = [
      { id: 'bar', displayName: '1.5 kilo silver', formula: 'ask*50', isTradable: true, isDeleted: false, compareWith: null },
      { id: 'kilo', displayName: '1 kilo silver', amount: '1', amountLabel: '1000 g', formula: 'ask*32', isTradable: false, isDeleted: false, compareWith: null },
      { id: 'old', displayName: 'Old', formula: null, isTradable: false, isDeleted: true, compareWith: null },
    ];
    const matches = (r: any, where: any) =>
      Object.entries(where).every(([k, v]: [string, any]) => (v?.in ? v.in.includes(r[k]) : r[k] === v));
    service = new SymbolsService(
      {
        symbol: {
          findUnique: async ({ where }: any) => rows.find((r) => r.id === where.id) ?? null,
          findMany: async ({ where }: any) => rows.filter((r) => matches(r, where)),
          create: async ({ data }: any) => (rows.push({ id: 'new', isDeleted: false, ...data }), rows.at(-1)),
          update: async ({ where, data }: any) => Object.assign(rows.find((r) => r.id === where.id), data),
          updateMany: async ({ where, data }: any) => rows.filter((r) => matches(r, where)).forEach((r) => Object.assign(r, data)),
        },
        trade: { count: async () => 0 },
        $transaction: (ops: Promise<unknown>[]) => Promise.all(ops),
      } as unknown as PrismaService,
      { subscribeToTradableSymbols: jest.fn(), refreshFormulaCache: jest.fn() } as unknown as MetatraderService,
    );
  });

  it('is another pair, or an ounce of gold or silver, and can be taken away', async () => {
    await service.update('bar', { compareWith: 'kilo' });
    expect(rows[0].compareWith).toBe('kilo');
    await service.update('bar', { compareWith: 'XAUUSD' });
    expect(rows[0].compareWith).toBe('XAUUSD');
    await service.update('bar', { displayName: 'Bar' });
    expect(rows[0].compareWith).toBe('XAUUSD');
    await service.update('bar', { compareWith: null });
    expect(rows[0].compareWith).toBeNull();
    await service.create({ name: 'n', compareWith: 'kilo' } as any);
    expect(rows.at(-1).compareWith).toBe('kilo');
  });

  it('is not the pair itself, nor one that does not exist', async () => {
    for (const compareWith of ['bar', 'old', 'nothing', 'EURUSD']) {
      await expect(service.update('bar', { compareWith })).rejects.toThrow('compare');
    }
    await expect(service.create({ name: 'n', compareWith: 'old' } as any)).rejects.toThrow('compare');
    expect(rows[0].compareWith).toBeNull();
    expect(rows).toHaveLength(3);
  });

  it('tells the app its name, and never its formula', async () => {
    await service.update('bar', { compareWith: 'kilo' });
    const [bar] = await service.findAllTradable();
    expect(bar.compare).toEqual({ metal: null, displayName: '1 kilo silver', amountLabel: '1000 g' });
    await service.update('bar', { compareWith: 'XAGUSD' });
    expect((await service.findAllTradable())[0].compare).toEqual({ metal: 'XAGUSD', displayName: null, amountLabel: null });
    await service.update('bar', { compareWith: null });
    expect((await service.findAllTradable())[0].compare).toBeNull();
  });

  it('goes away with the pair it was', async () => {
    await service.update('bar', { compareWith: 'kilo' });
    await service.remove('kilo');
    expect(rows[0].compareWith).toBeNull();
  });

  it('accepts an empty choice from the form as none', async () => {
    for (const Dto of [CreateSymbolDto, UpdateSymbolDto]) {
      const base = { name: 'n', displayName: 'n', mtSymbol: 'XAUUSD', lotSize: 1, amount: 1 };
      const dto = plainToInstance(Dto as typeof CreateSymbolDto, { ...base, compareWith: '' });
      expect(await validate(dto)).toEqual([]);
      expect(dto.compareWith).toBeNull();
    }
  });
});
