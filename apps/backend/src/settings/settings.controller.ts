import { Controller, Get, Put, Param, Body, UseGuards } from '@nestjs/common';
import { Role } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { JwtAuthGuard } from '../common/guards/jwt-auth.guard';
import { RolesGuard } from '../common/guards/roles.guard';
import { Roles } from '../common/decorators/roles.decorator';
import { IsString, IsNotEmpty } from 'class-validator';
import { AppConfigService, UpdateAppConfigDto } from './app-config.service';
import {
  ExchangeRateService,
  UpdateExchangeRateDto,
} from '../exchange-rate/exchange-rate.service';

class UpdateSettingDto {
  @IsString()
  @IsNotEmpty()
  value: string;
}

@Controller('settings')
export class SettingsController {
  constructor(
    private prisma: PrismaService,
    private appConfig: AppConfigService,
    private exchangeRate: ExchangeRateService,
  ) {}

  /**
   * Public: released version per store, force update and maintenance. The app
   * decides from this whether it runs with full trading or shows prices only.
   * Declared before `:key`, which would otherwise take this path.
   */
  @Get('app-config')
  getAppConfig() {
    return this.appConfig.get();
  }

  @Put('app-config')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  updateAppConfig(@Body() dto: UpdateAppConfigDto) {
    return this.appConfig.update(dto);
  }

  /** The dinars for 1 dollar, which every price in dinars is worked out with. */
  @Get('exchange-rate')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  getExchangeRate() {
    return this.exchangeRate.view();
  }

  @Put('exchange-rate')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  updateExchangeRate(@Body() dto: UpdateExchangeRateDto) {
    return this.exchangeRate.update(dto.usdToIqd);
  }

  @Get('privacy-policy')
  async getPrivacyPolicy() {
    const setting = await this.prisma.appSetting.findUnique({
      where: { key: 'privacy_policy' },
    });
    return { value: setting?.value ?? '' };
  }

  /**
   * Public: whether the mobile app should run in "demo mode" (prices and a
   * minimal profile; no login, no trading). Only app builds 1.0.2 and older
   * read this; newer builds decide from `app-config` and their own version.
   */
  @Get('demo-mode')
  async getDemoMode() {
    const setting = await this.prisma.appSetting.findUnique({
      where: { key: 'demo_mode' },
    });
    const enabled = setting?.value === 'true';
    return { demoMode: enabled };
  }

  /** Generic getter for any setting key (admin-only, used by control panel) */
  @Get(':key')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  async getSetting(@Param('key') key: string) {
    const setting = await this.prisma.appSetting.findUnique({ where: { key } });
    return { value: setting?.value ?? '' };
  }

  @Put(':key')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  async updateSetting(
    @Param('key') key: string,
    @Body() dto: UpdateSettingDto,
  ) {
    return this.prisma.appSetting.upsert({
      where: { key },
      update: { value: dto.value },
      create: { key, value: dto.value },
    });
  }
}
