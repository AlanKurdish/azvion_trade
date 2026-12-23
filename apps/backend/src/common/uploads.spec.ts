import { Test } from '@nestjs/testing';
import { NestExpressApplication } from '@nestjs/platform-express';
import { existsSync, mkdtempSync, readdirSync, rmSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';
import request from 'supertest';
import { BlogController } from '../blog/blog.controller';
import { BlogService } from '../blog/blog.service';
import { PrismaService } from '../prisma/prisma.service';
import { SlideshowController } from '../slideshow/slideshow.controller';
import { SlideshowService } from '../slideshow/slideshow.service';
import { JwtAuthGuard } from './guards/jwt-auth.guard';
import { RolesGuard } from './guards/roles.guard';
import { serveUploads } from './uploads';

const PNG = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');

describe('pictures people upload', () => {
  let app: NestExpressApplication;
  let dir: string;
  let slide: { id: string; imageUrl: string; isDeleted: boolean };
  const before = process.env.STORAGE_DIR;

  beforeAll(async () => {
    dir = mkdtempSync(join(tmpdir(), 'azne-uploads-'));
    process.env.STORAGE_DIR = dir;
    const prisma = {
      slideshow: {
        findUnique: () => Promise.resolve(slide),
        update: ({ data }: { data: object }) => Promise.resolve({ ...slide, ...data }),
      },
    };
    const module = await Test.createTestingModule({
      controllers: [SlideshowController, BlogController],
      providers: [SlideshowService, { provide: BlogService, useValue: {} }, { provide: PrismaService, useValue: prisma }],
    })
      .overrideGuard(JwtAuthGuard)
      .useValue({ canActivate: () => true })
      .overrideGuard(RolesGuard)
      .useValue({ canActivate: () => true })
      .compile();
    app = module.createNestApplication<NestExpressApplication>();
    serveUploads(app);
    await app.init();
  });

  afterAll(async () => {
    await app?.close();
    if (before === undefined) delete process.env.STORAGE_DIR;
    else process.env.STORAGE_DIR = before;
    rmSync(dir, { recursive: true, force: true });
  });

  const upload = async (folder: string, name = 'a.png', type = 'image/png') =>
    request(app.getHttpServer()).post(`/${folder}/upload`).attach('image', PNG, { filename: name, contentType: type });

  it.each(['slideshow', 'blog'])('keeps %s pictures in the storage folder, which a rebuild leaves alone', async (folder) => {
    const res = await upload(folder);

    expect(res.status).toBe(201);
    const url = (res.body as { imageUrl: string }).imageUrl;
    expect(url).toMatch(new RegExp(`^/uploads/${folder}/[0-9a-f-]{36}\\.png$`));
    expect(existsSync(join(dir, 'public', folder, url.split('/').pop()!))).toBe(true);
    const shown = await request(app.getHttpServer()).get(url);
    expect(shown.status).toBe(200);
    expect(shown.headers['content-type']).toBe('image/png');
    expect(shown.headers['access-control-allow-origin']).toBe('*');
  });

  it('names the file by what it is, not by what it was called', async () => {
    const res = await upload('slideshow', 'page.html');

    expect((res.body as { imageUrl: string }).imageUrl).toMatch(/\.png$/);
  });

  it('refuses a file that is not a picture', async () => {
    expect((await upload('slideshow', 'a.pdf', 'application/pdf')).status).toBe(400);
  });

  it('takes the picture away with its slide', async () => {
    const url = ((await upload('slideshow')).body as { imageUrl: string }).imageUrl;
    const count = readdirSync(join(dir, 'public', 'slideshow')).length;
    slide = { id: 's1', imageUrl: url, isDeleted: false };

    await request(app.getHttpServer()).delete('/slideshow/s1').expect(200);

    expect(readdirSync(join(dir, 'public', 'slideshow')).length).toBe(count - 1);
  });

  it('never deletes a file outside the picture folders', async () => {
    const url = ((await upload('blog')).body as { imageUrl: string }).imageUrl;
    slide = { id: 's1', imageUrl: `/uploads/slideshow/../blog/${url.split('/').pop()}`, isDeleted: false };

    await request(app.getHttpServer()).delete('/slideshow/s1').expect(200);

    expect(existsSync(join(dir, 'public', 'blog', url.split('/').pop()!))).toBe(true);
  });
});
