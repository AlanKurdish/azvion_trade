import { Module } from '@nestjs/common';
import { ExchangeRateModule } from '../exchange-rate/exchange-rate.module';
import { MetatraderModule } from '../metatrader/metatrader.module';
import { PrismaModule } from '../prisma/prisma.module';
import { WebsocketModule } from '../websocket/websocket.module';
import { GoldLiveService } from './gold-live.service';
import { GoldPricesController } from './gold-prices.controller';
import { GoldPricesService } from './gold-prices.service';

@Module({
  imports: [PrismaModule, WebsocketModule, MetatraderModule, ExchangeRateModule],
  controllers: [GoldPricesController],
  providers: [GoldPricesService, GoldLiveService],
})
export class GoldPricesModule {}
