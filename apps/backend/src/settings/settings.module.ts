import { Module } from '@nestjs/common';
import { SettingsController } from './settings.controller';
import { AppConfigService } from './app-config.service';

@Module({
  controllers: [SettingsController],
  providers: [AppConfigService],
})
export class SettingsModule {}
