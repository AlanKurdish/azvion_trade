import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { WsGateway } from './websocket.gateway';

describe('WsGateway last prices', () => {
  const client = () => ({ id: 'c', join: jest.fn(), emit: jest.fn() }) as any;
  let gateway: any;

  beforeEach(() => {
    gateway = new WsGateway({} as JwtService, {} as ConfigService);
    gateway.logger = { log: jest.fn() };
  });

  it('go to the app that asks for prices, in the event every version of the app knows', () => {
    const last = [{ symbolId: 'lira', formulaPrice: 1000 }];
    gateway.lastPrices = jest.fn(() => last);
    const c = client();
    gateway.handleSubscribePrices(c, { symbols: ['XAUUSD'] });
    expect(c.join).toHaveBeenCalledWith('price:XAUUSD');
    expect(c.emit).toHaveBeenCalledWith('price:update:all', last);
  });

  it('send nothing while there is nothing to send', () => {
    const c = client();
    gateway.handleSubscribePrices(c, { symbols: ['XAUUSD'] });
    expect(c.emit).not.toHaveBeenCalled();
  });
});
