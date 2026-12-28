import { Module } from '@nestjs/common';
import { MetatraderController } from './metatrader.controller';
import { MetatraderService } from './metatrader.service';
import { ExchangeRateModule } from '../exchange-rate/exchange-rate.module';
import { WebsocketModule } from '../websocket/websocket.module';

@Module({
  imports: [WebsocketModule, ExchangeRateModule],
  controllers: [MetatraderController],
  providers: [MetatraderService],
  exports: [MetatraderService],
})
export class MetatraderModule {}
