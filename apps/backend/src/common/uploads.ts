import { BadRequestException } from '@nestjs/common';
import { MulterOptions } from '@nestjs/platform-express/multer/interfaces/multer-options.interface';
import { NestExpressApplication } from '@nestjs/platform-express';
import { randomUUID } from 'crypto';
import { promises as fs } from 'fs';
import { diskStorage } from 'multer';
import { join } from 'path';
import { storageDir } from './storage';

const EXT: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
  'image/gif': 'gif',
};
const MAX_SIZE = 5 * 1024 * 1024; // 5 MB

export type PictureFolder = 'slideshow' | 'blog';

const publicDir = () => join(storageDir(), 'public');

/**
 * Where slide and blog pictures go: storage/public/<folder>, not dist/, which
 * every `nest build` empties. Read on each upload, once .env is loaded.
 */
export const pictureUpload = (folder: PictureFolder): MulterOptions => ({
  storage: diskStorage({
    destination: (_req, _file, cb) => {
      const dir = join(publicDir(), folder);
      fs.mkdir(dir, { recursive: true }).then(
        () => cb(null, dir),
        (e: Error) => cb(e, dir),
      );
    },
    filename: (_req, file, cb) => cb(null, `${randomUUID()}.${EXT[file.mimetype]}`),
  }),
  limits: { fileSize: MAX_SIZE },
  fileFilter: (_req: unknown, file: { mimetype: string }, cb: (error: Error | null, accept: boolean) => void) => {
    if (EXT[file.mimetype]) return cb(null, true);
    cb(new BadRequestException(`Invalid file type. Allowed: ${Object.keys(EXT).join(', ')}`), false);
  },
});

/** Removes a picture by its address; anything that is not one of ours is left alone. */
export async function removePicture(url: string | null | undefined): Promise<boolean> {
  const m = /^\/uploads\/(slideshow|blog)\/([0-9a-f-]{36}\.[a-z]{3,4})$/.exec(url ?? '');
  if (!m) return false;
  return fs.unlink(join(publicDir(), m[1], m[2])).then(
    () => true,
    () => false,
  );
}

/** Pictures anyone may see, at /uploads/<folder>/<file>. */
export function serveUploads(app: NestExpressApplication) {
  app.useStaticAssets(publicDir(), {
    prefix: '/uploads',
    // Lets a web build of the app draw them.
    setHeaders: (res: { setHeader(name: string, value: string): void }) =>
      res.setHeader('Access-Control-Allow-Origin', '*'),
  });
}
