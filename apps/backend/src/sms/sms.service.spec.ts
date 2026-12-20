import { ConfigService } from '@nestjs/config';
import { SmsService } from './sms.service';

const PHONE = '+9647501234567';

function service(env: Record<string, string>) {
  return new SmsService({ get: (key: string) => env[key] } as unknown as ConfigService);
}

describe('SmsService without an API key', () => {
  let send: jest.SpyInstance;
  beforeEach(() => {
    send = jest.spyOn(global, 'fetch').mockRejectedValue(new Error('no network in tests'));
  });
  afterEach(() => jest.restoreAllMocks());

  it('counts as sent on a local machine', async () => {
    await expect(service({ APP_ENV: 'local' }).sendOtp(PHONE, '123456')).resolves.toBe(true);
    expect(send).not.toHaveBeenCalled();
  });

  it.each([{}, { APP_ENV: 'production' }, { NODE_ENV: 'development' }])(
    'is a failure anywhere else (%j)',
    async (env) => {
      await expect(service(env as Record<string, string>).sendOtp(PHONE, '123456')).resolves.toBe(false);
      expect(send).not.toHaveBeenCalled();
    },
  );
});
