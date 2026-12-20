import { maskPhone, normalizeIraqiPhone, phoneVariants } from './phone.util';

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
