/**
 * Iraqi mobile numbers, the same rules as the ZanistClass signup:
 * 07XXXXXXXXX, 7XXXXXXXXX, 9647XXXXXXXXX, +9647XXXXXXXXX and 009647XXXXXXXXX
 * all become +9647XXXXXXXXX. Arabic-Indic and Persian digits are accepted.
 */
export function normalizeIraqiPhone(input: string | null | undefined): string | null {
  if (typeof input !== 'string') return null;

  let digits = input
    .replace(/[٠-٩]/g, (c) => String(c.charCodeAt(0) - 0x0660))
    .replace(/[۰-۹]/g, (c) => String(c.charCodeAt(0) - 0x06f0))
    .replace(/[\s\-().‎‏]/g, '');

  if (digits.startsWith('+')) digits = digits.slice(1);
  else if (digits.startsWith('00')) digits = digits.slice(2);

  if (digits.startsWith('964')) digits = digits.slice(3);
  if (digits.startsWith('0')) digits = digits.slice(1);

  if (!/^7\d{9}$/.test(digits)) return null;
  return `+964${digits}`;
}

/**
 * Every spelling an existing account may have been stored under. Older rows
 * in `users.phone` are not normalized (some lack the +964 prefix), so lookups
 * for "is this number taken" and login check all of them.
 */
export function phoneVariants(e164: string): string[] {
  const local = e164.replace(/^\+964/, '');
  return [e164, `964${local}`, `00964${local}`, `0${local}`, local];
}

/** Keep only the last 3 digits in logs (same as ZanistClass): '***567'. */
export function maskPhone(phone: string): string {
  const digits = phone.replace(/\D+/g, '');
  return '***' + digits.slice(-3);
}
