import { PrismaService } from '../prisma/prisma.service';
import { MetatraderService } from '../metatrader/metatrader.service';
import { TradesService } from '../trades/trades.service';
import { parseFormula } from '../common/price-formula';
import { SymbolsService } from './symbols.service';

// An ES module, which Jest cannot load; the MetaTrader service imports it.
jest.mock('uuid', () => ({ v4: () => 'uuid' }));

describe('SymbolsService formulas', () => {
  const update = jest.fn(async ({ data }: any) => data);
  const make = (formula: string | null) =>
    new SymbolsService(
      {
        symbol: {
          findUnique: async () => ({ id: 's', formula }),
          update,
          create: async ({ data }: any) => data,
        },
      } as unknown as PrismaService,
      {
        subscribeToTradableSymbols: jest.fn(),
        refreshFormulaCache: jest.fn(),
      } as unknown as MetatraderService,
    );
  beforeEach(() => update.mockClear());

  it('refuses a new or changed formula that cannot be read', async () => {
    await expect(make(null).create({ formula: 'ask1000*2' } as any)).rejects.toThrow('ask*1000');
    await expect(make('ask').update('s', { formula: 'ask*' })).rejects.toThrow('not complete');
    expect(update).not.toHaveBeenCalled();
  });

  it('still lets a symbol with an older formula be edited', async () => {
    const old = make('ask1000*32.154 ');
    await old.update('s', { displayName: 'Silver', formula: 'ask1000*32.154' });
    await old.update('s', { isTradable: false });
    await old.update('s', { formula: 'ask*32.154' });
    expect(update).toHaveBeenCalledTimes(3);
  });

  // Prices and trades still use the older evaluator: whatever is accepted must mean the same there.
  it.each([
    'ask',
    'ASK*2',
    ' ask × 2 ÷ 4 ',
    'ask−bid+10',
    'ask*32.154/24*21/200',
    '010*ask+08.50-0.05+1.005+100',
    '(ask+bid)/2-(-5)',
    '-ask*-1',
    '.5*bid+5.*ask',
    '2000',
  ])('stores "%s" so that trades price it the same', async (text) => {
    const { formula } = (await make(null).create({ formula: text } as any)) as any;
    const expected = parseFormula(text).evaluate({ bid: 4000.25, ask: 4002.5 })!;
    for (const service of [MetatraderService, TradesService]) {
      const price = (service.prototype as any).evaluateFormula(formula, 4000.25, 4002.5);
      expect(price).toBeCloseTo(expected, 8);
    }
  });

  it('can take a formula away', async () => {
    await make('ask*2').update('s', { formula: null });
    expect(update).toHaveBeenCalledWith({ where: { id: 's' }, data: { formula: null } });
  });
});
