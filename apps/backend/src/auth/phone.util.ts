/**
 * Iraqi mobile numbers, the same rules as the ZanistClass signup:
 * 07XXXXXXXXX, 7XXXXXXXXX, 9647XXXXXXXXX, +9647XXXXXXXXX and 009647XXXXXXXXX
 * all become +9647XXXXXXXXX. Arabic-Indic and Persian digits are accepted.
 */
export function normalizeIraqiPhone(input: string | null | undefined): string | null {
  if (typeof input !== 'string') return null;

  let digits = latinDigits(input).replace(/[\s\-().‎‏]/g, '');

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

function latinDigits(text: string): string {
  return text
    .replace(/[٠-٩]/g, (c) => String(c.charCodeAt(0) - 0x0660))
    .replace(/[۰-۹]/g, (c) => String(c.charCodeAt(0) - 0x06f0));
}

/**
 * What to look for in `users.phone` when an admin types [word] in a search box.
 * The country code and leading zero are dropped, so a number is found whichever
 * way it was typed and stored. Short numbers and other logins stay as typed.
 */
export function phoneSearchTerm(word: string): string {
  const digits = latinDigits(word).replace(/[\-().]/g, '');
  if (!/^\+?\d+$/.test(digits)) return word;
  const local = digits.replace(/^(\+|00)/, '').replace(/^964/, '').replace(/^0/, '');
  return local.length >= 3 ? local : digits;
}

/** Up to five words of a search box, all of which must match. A spaced phone number is one word. */
export function searchWords(search?: string): string[] {
  const text = latinDigits(search ?? '').replace(/[\u200e\u200f]/g, '').trim();
  if (/^\+?[\d\s\-().]+$/.test(text)) return [text.replace(/\s/g, '')];
  return text.split(/\s+/).filter(Boolean).slice(0, 5);
}

/** Keep only the last 3 digits in logs (same as ZanistClass): '***567'. */
export function maskPhone(phone: string): string {
  const digits = phone.replace(/\D+/g, '');
  return '***' + digits.slice(-3);
}
