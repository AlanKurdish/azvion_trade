import { randomUUID } from 'crypto';
import { promises as fs } from 'fs';
import { join } from 'path';

/**
 * Files people upload that must survive a rebuild (dist/ is wiped by
 * `nest build`). STORAGE_DIR overrides the default `<cwd>/storage`.
 *   storage/receipts      deposit receipts, private (served only through the API)
 *   storage/public/gold   gold prices page image, public at /uploads/gold
 *   storage/public/slideshow, /blog   see uploads.ts
 */
export function storageDir(): string {
  return process.env.STORAGE_DIR || join(process.cwd(), 'storage');
}

export const receiptsDir = () => join(storageDir(), 'receipts');
export const goldImagesDir = () => join(storageDir(), 'public', 'gold');

export type ImageKind = { ext: 'jpg' | 'png' | 'webp'; mime: string };

/** The image type from the file's first bytes, or null if it is not one we take. */
export function detectImage(buf: Buffer | undefined): ImageKind | null {
  if (!buf || buf.length < 12) return null;
  if (buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff) return { ext: 'jpg', mime: 'image/jpeg' };
  if (buf.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]))) {
    return { ext: 'png', mime: 'image/png' };
  }
  if (buf.toString('ascii', 0, 4) === 'RIFF' && buf.toString('ascii', 8, 12) === 'WEBP') {
    return { ext: 'webp', mime: 'image/webp' };
  }
  return null;
}

export const MIME_BY_EXT: Record<string, string> = {
  jpg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
};

/** Writes the bytes under a new random name in `dir` and returns that name. */
export async function saveImage(dir: string, buf: Buffer, kind: ImageKind): Promise<string> {
  await fs.mkdir(dir, { recursive: true });
  const name = `${randomUUID()}.${kind.ext}`;
  await fs.writeFile(join(dir, name), buf, { flag: 'wx' });
  return name;
}

/** Only names we generated: uuid.ext. Keeps a stored name from walking out of the folder. */
export function isStoredName(name: string | null | undefined): name is string {
  return !!name && /^[0-9a-f-]{36}\.(jpg|png|webp)$/.test(name);
}
