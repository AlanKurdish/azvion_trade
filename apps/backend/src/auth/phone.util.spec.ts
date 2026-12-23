import { maskPhone, normalizeIraqiPhone, phoneSearchTerm, phoneVariants, searchWords } from './phone.util';

describe('normalizeIraqiPhone', () => {
  it.each([
    ['07501234567', '+9647501234567'],
    ['7501234567', '+9647501234567'],
    ['9647501234567', '+9647501234567'],
    ['+9647501234567', '+9647501234567'],
    ['009647501234567', '+9647501234567'],
    ['+964 0750 123 4567', '+9647501234567'],
    ['0750-123-4567', '+9647501234567'],
    ['٠٧٥٠١٢٣٤٥٦٧', '+9647501234567'],
    ['۰۷۷۰۱۲۳۴۵۶۷', '+9647701234567'],
  ])('%s -> %s', (input, expected) => {
    expect(normalizeIraqiPhone(input)).toBe(expected);
  });

  it.each(['', 'admin@admin.com', '+1234567890', '0750123456', '075012345678', '06501234567', '+44 7501 234567', '+964 1 712 3456', '+964 66 123 4567', '+966 50 123 4567', '+971 50 123 4567'])(
    'rejects %s',
    (input) => {
      expect(normalizeIraqiPhone(input)).toBeNull();
    },
  );
});

describe('phoneVariants', () => {
  it('lists every stored spelling of the number', () => {
    expect(phoneVariants('+9647501234567')).toEqual([
      '+9647501234567',
      '9647501234567',
      '009647501234567',
      '07501234567',
      '7501234567',
    ]);
  });
});

describe('maskPhone', () => {
  it('keeps only the last three digits', () => {
    expect(maskPhone('+9647501234567')).toBe('***567');
  });
});

describe('phoneSearchTerm', () => {
  it.each(['9647501234567', '+9647501234567', '009647501234567', '07501234567', '7501234567', '٠٧٥٠١٢٣٤٥٦٧'])(
    '%s is found however the number is stored',
    (typed) => {
      for (const stored of phoneVariants('+9647501234567')) expect(stored).toContain(phoneSearchTerm(typed));
    },
  );

  it('works while the number is still being typed', () => {
    expect('+9647501234567').toContain(phoneSearchTerm('0750'));
    expect('07501234567').toContain(phoneSearchTerm('+964750'));
  });

  it('leaves short numbers and other logins as typed', () => {
    expect(phoneSearchTerm('0012')).toBe('0012');
    expect(phoneSearchTerm('964')).toBe('964');
    expect(phoneSearchTerm('07')).toBe('07');
    expect(phoneSearchTerm('admin@admin.com')).toBe('admin@admin.com');
  });
});

describe('searchWords', () => {
  it('splits a name but keeps a spaced phone number together', () => {
    expect(searchWords('  Sara  Ali ')).toEqual(['Sara', 'Ali']);
    expect(searchWords('+964 750 123 4567')).toEqual(['+9647501234567']);
    expect(searchWords('\u200e0750 123 4567\u200f')).toEqual(['07501234567']);
    expect(searchWords('0750 Sara')).toEqual(['0750', 'Sara']);
    // Payment numbers are searched with the same words and keep their dashes
    expect(searchWords('123-456')).toEqual(['123-456']);
    expect(searchWords('   ')).toEqual([]);
    expect(searchWords(undefined)).toEqual([]);
  });
});
