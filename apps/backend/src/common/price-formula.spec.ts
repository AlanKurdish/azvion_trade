import { readFileSync } from 'fs';
import { join } from 'path';
import * as ts from 'typescript';
import * as server from './price-formula';

/** The admin panel's copy. It is an ES module, which Jest cannot import here, so it is compiled first. */
const admin = (() => {
  const file = join(__dirname, '../../../admin/src/lib/priceFormula.ts');
  const js = ts.transpileModule(readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
    },
  }).outputText;
  const exports = {} as typeof server;
  new Function('exports', js)(exports);
  return exports;
})();

const quote = { bid: 4000, ask: 4002.5 };

// The admin panel previews with its own copy: both must give the same answers.
describe.each([
  ['server', server],
  ['admin panel', admin],
])('price formulas (%s)', (_name, { parseFormula, formulaPrice, listPrice, FormulaError }) => {
  it.each<[string, number]>([
    ['ask', 4002.5],
    ['BID', 4000],
    ['ask*2', 8005],
    ['ask * 32.154 / 24 * 21 / 200', (((4002.5 * 32.154) / 24) * 21) / 200],
    ['(ask+bid)/2', 4001.25],
    ['ask-bid', 2.5],
    ['ask - 2 - 1', 3999.5], // left to right
    ['100/4/5', 5],
    ['2+3*4', 14],
    ['-ask+5000', 997.5],
    ['ask*-1+5000', 997.5],
    ['.5*bid', 2000],
    ['5.*bid', 20000],
    ['ask×2÷4', 2001.25],
    ['((bid))', 4000],
  ])('%s', (text, expected) => {
    expect(parseFormula(text).evaluate(quote)).toBeCloseTo(expected, 8);
  });

  it.each<[string, string, string]>([
    ['', 'empty', ''],
    ['   ', 'empty', ''],
    ['ask1000*32.154', 'missingOperator', '1000'], // was read as 4002.51000
    ['2ask', 'missingOperator', 'ask'],
    ['ask bid', 'missingOperator', 'bid'],
    ['(ask 2)', 'missingOperator', '2'],
    ['ask(2)', 'missingOperator', '('],
    ['ask*', 'incomplete', ''],
    ['(ask*2', 'incomplete', ''],
    ['ask*2)', 'incomplete', ')'],
    ['ask**2', 'incomplete', '*'],
    ['()', 'incomplete', ')'],
    ['5--ask', 'incomplete', '-'],
    ['--ask', 'incomplete', '-'],
    ['ask//2', 'incomplete', '/'],
    ['price*2', 'unknown', 'price'],
    ['askbid', 'unknown', 'askbid'],
    ['ask*1,5', 'unknown', ','],
    ['ask;process.exit()', 'unknown', ';'],
    ['ask*$2', 'unknown', '$'],
    ['1.2.3', 'missingOperator', '.3'],
    ['a'.repeat(501), 'tooLong', ''],
  ])('rejects "%s"', (text, problem, near) => {
    let error: unknown;
    try {
      parseFormula(text);
    } catch (e) {
      error = e;
    }
    expect(error).toBeInstanceOf(FormulaError);
    expect(error).toMatchObject({ problem, near });
  });

  it('knows whether the result moves with the market', () => {
    expect(parseFormula('ask*2').usesPrice).toBe(true);
    expect(parseFormula('2000').usesPrice).toBe(false);
  });

  it('gives a price with 2 decimals, or nothing when it is not a price', () => {
    const price = (text: string) => formulaPrice(parseFormula(text), quote);
    expect(price('ask/31.1035')).toBe(128.68);
    expect(price('1/(ask-ask)')).toBeNull();
    expect(price('0/0*ask')).toBeNull();
    expect(price('bid-ask')).toBeNull();
    expect(price('ask*0')).toBeNull();
    expect(price('ask*1000000')).toBeNull();
  });

  it('shows big gold-page prices without decimals and small ones with them', () => {
    const price = (text: string) => listPrice(parseFormula(text), quote);
    expect(price('ask/31.1035')).toBe(128.68);
    expect(price('9999.99+0*ask')).toBe(9999.99);
    expect(price('1507766.18+0*ask')).toBe(1507766);
    expect(price('1507766.5+0*ask')).toBe(1507767);
    expect(price('ask*0')).toBeNull();
  });
});
