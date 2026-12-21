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

describe('SmsService with an API key', () => {
  let send: jest.SpyInstance;
  beforeEach(() => {
    send = jest.spyOn(global, 'fetch').mockResolvedValue(new Response('{"status":"success"}', { status: 200 }));
  });
  afterEach(() => jest.restoreAllMocks());

  const body = () => JSON.parse(send.mock.calls[0][1].body as string) as Record<string, string>;

  // The gateway answers 400 when `fallback` is missing, so every request carries one.
  it.each([
    [undefined, 'sms', 'none'],
    ['sms', 'sms', 'none'],
    ['whatsapp', 'whatsapp', 'none'],
    ['whatsapp_then_sms', 'whatsapp', 'sms'],
  ])('OTP_CHANNEL=%s sends channel %s with fallback %s', async (otpChannel, channel, fallback) => {
    const env: Record<string, string> = { STANDINGTECH_API_KEY: 'test-key' };
    if (otpChannel) env.OTP_CHANNEL = otpChannel;
    await expect(service(env).sendOtp(PHONE, '123456')).resolves.toBe(true);
    expect(send).toHaveBeenCalledTimes(1);
    expect(send.mock.calls[0][0]).toBe('https://gateway.standingtech.com/api/v5/otp/send');
    expect(body()).toMatchObject({ recipient: '9647501234567', sender_id: 'AZNE', channel, fallback });
  });

  it('is a failure when the gateway refuses', async () => {
    send.mockResolvedValue(new Response('{"status":"failed"}', { status: 400 }));
    await expect(service({ STANDINGTECH_API_KEY: 'test-key' }).sendOtp(PHONE, '123456')).resolves.toBe(false);
  });
});
