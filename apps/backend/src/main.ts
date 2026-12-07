import { NestFactory } from '@nestjs/core';
import { RequestMethod, ValidationPipe } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { NestExpressApplication } from '@nestjs/platform-express';
import { join } from 'path';
import { AppModule } from './app.module';
import { goldImagesDir } from './common/storage';

async function bootstrap() {
  const app = await NestFactory.create<NestExpressApplication>(AppModule);

  // Gold prices page pictures live outside dist/ (wiped by every build).
  // They are public; the CORS header lets a web build of the app draw them.
  app.useStaticAssets(goldImagesDir(), {
    prefix: '/uploads/gold',
    setHeaders: (res) => res.setHeader('Access-Control-Allow-Origin', '*'),
  });
  // Serve uploaded files at /uploads/*
  app.useStaticAssets(join(__dirname, '..', 'uploads'), { prefix: '/uploads' });

  // Public legal pages live at the site root (no /api prefix) so the URLs
  // submitted to Google Play look like https://azne-app.com/privacy
  app.setGlobalPrefix('api', {
    exclude: [
      { path: 'privacy', method: RequestMethod.GET },
    ],
  });

  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      forbidNonWhitelisted: true,
      transform: true,
    }),
  );

  app.enableCors({
    origin: true,
    credentials: true,
  });

  const configService = app.get(ConfigService);
  const port = configService.get<number>('PORT', 3000);

  await app.listen(port);
  console.log(`Server running on http://localhost:${port}`);
}
bootstrap();
