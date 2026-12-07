import { Module } from '@nestjs/common';
import { PrismaModule } from '../prisma/prisma.module';
import { WebsocketModule } from '../websocket/websocket.module';
import { GoldPricesController } from './gold-prices.controller';
import { GoldPricesService } from './gold-prices.service';

@Module({
  imports: [PrismaModule, WebsocketModule],
  controllers: [GoldPricesController],
  providers: [GoldPricesService],
})
export class GoldPricesModule {}
