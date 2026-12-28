import { Module } from '@nestjs/common';
import { SettingsController } from './settings.controller';
import { AppConfigService } from './app-config.service';
import { ExchangeRateModule } from '../exchange-rate/exchange-rate.module';

@Module({
  imports: [ExchangeRateModule],
  controllers: [SettingsController],
  providers: [AppConfigService],
})
export class SettingsModule {}
