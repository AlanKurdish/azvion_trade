import { Injectable } from '@nestjs/common';
import { Transform } from 'class-transformer';
import {
  IsBoolean,
  IsOptional,
  IsString,
  IsUrl,
  Matches,
  MaxLength,
  ValidateIf,
} from 'class-validator';
import { PrismaService } from '../prisma/prisma.service';

/**
 * What the mobile app needs to decide how to run: the released version per
 * store, force update, maintenance, and where to send people to update.
 *
 * The app compares its own version with the one set here: the same version runs
 * with full trading, any other (older, or newer and still in store review) shows
 * prices only. Builds 1.0.2 and older never read this; they only follow the old
 * `demo_mode` switch, returned here as `legacyDemoMode`.
 */
export interface AppConfigView {
  androidVersion: string | null;
  iosVersion: string | null;
  forceUpdate: boolean;
  maintenance: boolean;
  maintenanceMessageEn: string;
  maintenanceMessageAr: string;
  maintenanceMessageCkb: string;
  androidStoreUrl: string;
  iosStoreUrl: string | null;
  legacyDemoMode: boolean;
}

export const DEFAULT_ANDROID_STORE_URL =
  'https://play.google.com/store/apps/details?id=com.eaaktech.azin';

const KEYS = {
  androidVersion: 'app_version_android',
  iosVersion: 'app_version_ios',
  forceUpdate: 'app_force_update',
  maintenance: 'app_maintenance',
  maintenanceMessageEn: 'app_maintenance_message_en',
  maintenanceMessageAr: 'app_maintenance_message_ar',
  maintenanceMessageCkb: 'app_maintenance_message_ckb',
  androidStoreUrl: 'app_store_url_android',
  iosStoreUrl: 'app_store_url_ios',
  legacyDemoMode: 'demo_mode',
} as const;

/** 1.0.3, 2.10, 1.0.3.1 — no build number; that is not compared. */
export const APP_VERSION = /^\d{1,4}(\.\d{1,4}){0,3}$/;

const trim = ({ value }: { value: unknown }) =>
  typeof value === 'string' ? value.trim() : value;

/** Every field is optional: only the ones sent change. An empty string clears. */
export class UpdateAppConfigDto {
  @Transform(trim)
  @IsOptional()
  @IsString()
  @ValidateIf((_, v) => v !== '')
  @Matches(APP_VERSION, { message: 'androidVersion must look like 1.0.3' })
  androidVersion?: string;

  @Transform(trim)
  @IsOptional()
  @IsString()
  @ValidateIf((_, v) => v !== '')
  @Matches(APP_VERSION, { message: 'iosVersion must look like 1.0.3' })
  iosVersion?: string;

  @IsOptional()
  @IsBoolean()
  forceUpdate?: boolean;

  @IsOptional()
  @IsBoolean()
  maintenance?: boolean;

  @Transform(trim)
  @IsOptional()
  @IsString()
  @MaxLength(500)
  maintenanceMessageEn?: string;

  @Transform(trim)
  @IsOptional()
  @IsString()
  @MaxLength(500)
  maintenanceMessageAr?: string;

  @Transform(trim)
  @IsOptional()
  @IsString()
  @MaxLength(500)
  maintenanceMessageCkb?: string;

  @Transform(trim)
  @IsOptional()
  @IsString()
  @ValidateIf((_, v) => v !== '')
  @IsUrl({ protocols: ['https'], require_protocol: true })
  @MaxLength(500)
  androidStoreUrl?: string;

  @Transform(trim)
  @IsOptional()
  @IsString()
  @ValidateIf((_, v) => v !== '')
  @IsUrl({ protocols: ['https'], require_protocol: true })
  @MaxLength(500)
  iosStoreUrl?: string;
}

@Injectable()
export class AppConfigService {
  constructor(private prisma: PrismaService) {}

  async get(): Promise<AppConfigView> {
    const rows = await this.prisma.appSetting.findMany({
      where: { key: { in: Object.values(KEYS) } },
    });
    const v = (key: string) => rows.find((r) => r.key === key)?.value ?? '';
    return {
      androidVersion: v(KEYS.androidVersion) || null,
      iosVersion: v(KEYS.iosVersion) || null,
      forceUpdate: v(KEYS.forceUpdate) === 'true',
      maintenance: v(KEYS.maintenance) === 'true',
      maintenanceMessageEn: v(KEYS.maintenanceMessageEn),
      maintenanceMessageAr: v(KEYS.maintenanceMessageAr),
      maintenanceMessageCkb: v(KEYS.maintenanceMessageCkb),
      androidStoreUrl: v(KEYS.androidStoreUrl) || DEFAULT_ANDROID_STORE_URL,
      iosStoreUrl: v(KEYS.iosStoreUrl) || null,
      legacyDemoMode: v(KEYS.legacyDemoMode) === 'true',
    };
  }

  async update(dto: UpdateAppConfigDto): Promise<AppConfigView> {
    const writes: [string, string][] = [];
    for (const field of [
      'androidVersion',
      'iosVersion',
      'maintenanceMessageEn',
      'maintenanceMessageAr',
      'maintenanceMessageCkb',
      'androidStoreUrl',
      'iosStoreUrl',
    ] as const) {
      const value = dto[field];
      if (value !== undefined) writes.push([KEYS[field], value]);
    }
    for (const field of ['forceUpdate', 'maintenance'] as const) {
      const value = dto[field];
      if (value !== undefined) writes.push([KEYS[field], String(value)]);
    }
    await this.prisma.$transaction(
      writes.map(([key, value]) =>
        this.prisma.appSetting.upsert({
          where: { key },
          update: { value },
          create: { key, value },
        }),
      ),
    );
    return this.get();
  }
}
