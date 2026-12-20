import 'reflect-metadata';
import { ConfigService } from '@nestjs/config';
import { Gender, Prisma } from '@prisma/client';
import * as bcrypt from 'bcrypt';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { AuthService } from './auth.service';
import { PhoneRegisterDto, VerifyOtpDto } from './dto/phone-auth.dto';
import { PhoneAuthError, PhoneAuthService } from './phone-auth.service';
import { SmsService } from '../sms/sms.service';
import { PrismaService } from '../prisma/prisma.service';

type Row = Record<string, any>;

/** Just enough of Prisma for the phone signup queries, kept in memory. */
class FakePrisma {
  otps: Row[] = [];
  users: Row[] = [];

  private matches(row: Row, where: Row): boolean {
    return Object.entries(where).every(([key, cond]) => {
      if (key === 'OR') return (cond as Row[]).some((w) => this.matches(row, w));
      const value = row[key];
      if (cond === null) return value === null || value === undefined;
      if (cond instanceof Date || typeof cond !== 'object') return value === cond;
      if ('in' in cond) return cond.in.includes(value);
      if ('lt' in cond) return value < cond.lt;
      if ('lte' in cond) return value != null && value <= cond.lte;
      if ('gte' in cond) return value != null && value >= cond.gte;
      throw new Error(`unsupported condition on ${key}`);
    });
  }

  private apply(row: Row, data: Row) {
    for (const [key, value] of Object.entries(data)) {
      if (value && typeof value === 'object' && 'increment' in value) row[key] += value.increment;
      else if (value && typeof value === 'object' && 'decrement' in value) row[key] -= value.decrement;
      else row[key] = value;
    }
    row.updatedAt = new Date();
  }

  private unique(target: string) {
    return new Prisma.PrismaClientKnownRequestError('Unique constraint failed', {
      code: 'P2002',
      clientVersion: 'test',
      meta: { target },
    });
  }

  phoneOtp = {
    // Prisma hands back a copy, not the stored row.
    findUnique: async ({ where }: Row) => {
      const row = this.otps.find((r) => r.phone === where.phone);
      return row ? { ...row } : null;
    },
    create: async ({ data }: Row) => {
      if (this.otps.some((r) => r.phone === data.phone)) throw this.unique('phone');
      const row = { id: `otp-${this.otps.length}`, attempts: 0, sendCount: 0, ...data };
      this.otps.push(row);
      return row;
    },
    update: async ({ where, data }: Row) => {
      const row = this.otps.find((r) => r.phone === where.phone);
      if (!row) throw new Error('not found');
      this.apply(row, data);
      return row;
    },
    updateMany: async ({ where, data }: Row) => {
      const rows = this.otps.filter((r) => this.matches(r, where));
      rows.forEach((r) => this.apply(r, data));
      return { count: rows.length };
    },
  };

  user = {
    findFirst: async ({ where }: Row) => this.users.find((r) => this.matches(r, where)) ?? null,
    create: async ({ data }: Row) => {
      if (this.users.some((r) => r.phone === data.phone)) throw this.unique('phone');
      const { balance, ...rest } = data;
      const row = { id: `user-${this.users.length}`, role: 'USER', isActive: true, ...rest, balance: balance.create };
      this.users.push(row);
      return row;
    },
  };

  async $transaction<T>(fn: (tx: this) => Promise<T>): Promise<T> {
    const snapshot = JSON.stringify({ otps: this.otps, users: this.users });
    try {
      return await fn(this);
    } catch (e) {
      const restored = JSON.parse(snapshot, (_k, v) =>
        typeof v === 'string' && /^\d{4}-\d\d-\d\dT/.test(v) ? new Date(v) : v,
      );
      this.otps = restored.otps;
      this.users = restored.users;
      throw e;
    }
  }
}

const PHONE = '+9647501234567';

describe('PhoneAuthService', () => {
  let prisma: FakePrisma;
  let sms: { sendOtp: jest.Mock; isLive: boolean };
  let auth: { issueSession: jest.Mock };
  let env: Record<string, string>;
  let service: PhoneAuthService;

  const lastCode = (): string => sms.sendOtp.mock.calls.at(-1)[1];
  const advance = (seconds: number) => jest.setSystemTime(Date.now() + seconds * 1000);
  const errorOf = async (p: Promise<unknown>) => {
    try {
      await p;
    } catch (e) {
      expect(e).toBeInstanceOf(PhoneAuthError);
      const err = e as PhoneAuthError;
      return { status: err.getStatus(), ...(err.getResponse() as Row) };
    }
    throw new Error('expected the call to fail');
  };
  const registerDto = (over: Partial<PhoneRegisterDto> = {}) =>
    ({
      phone: '0750 123 4567',
      name: 'Shilan Omar Aziz',
      gender: 'female',
      age: 27,
      password: 'secret123',
      passwordConfirmation: 'secret123',
      ...over,
    }) as PhoneRegisterDto;

  beforeEach(() => {
    jest.useFakeTimers({ now: new Date('2026-11-24T10:00:00Z'), doNotFake: ['nextTick', 'setImmediate'] });
    prisma = new FakePrisma();
    sms = { sendOtp: jest.fn().mockResolvedValue(true), isLive: false };
    auth = { issueSession: jest.fn(async (user: Row) => ({ accessToken: 'access', refreshToken: 'refresh', user })) };
    env = { JWT_SECRET: 'test-secret' };
    const config = { get: (key: string) => env[key] } as unknown as ConfigService;
    service = new PhoneAuthService(
      prisma as unknown as PrismaService,
      sms as unknown as SmsService,
      auth as unknown as AuthService,
      config,
    );
  });

  afterEach(() => jest.useRealTimers());

  it('signs a new user up: request, verify, register', async () => {
    const sent = await service.requestOtp({ phone: '07501234567', language: 'ckb' });
    expect(sent).toEqual({ status: 'sent', phone: PHONE, expires_in: 300, resend_in: 60, code_length: 6 });
    expect(sms.sendOtp).toHaveBeenCalledWith(PHONE, expect.stringMatching(/^\d{6}$/), 'ckb');
    expect(prisma.otps[0].codeHash).not.toContain(lastCode());

    const verified = await service.verifyOtp({ phone: '+964 750 123 4567', code: lastCode() });
    expect(verified).toEqual({ status: 'verified', phone: PHONE, register_expires_in: 1800 });

    advance(10 * 60);
    const session = await service.register(registerDto());
    expect(session.accessToken).toBe('access');

    const user = prisma.users[0];
    expect(user).toMatchObject({
      phone: PHONE,
      firstName: 'Shilan',
      lastName: 'Omar Aziz',
      gender: Gender.FEMALE,
      age: 27,
      balance: { amount: 0 },
    });
    expect(await bcrypt.compare('secret123', user.password)).toBe(true);
    expect(prisma.otps[0].consumedAt).toBeInstanceOf(Date);
  });

  it('rejects numbers that are not Iraqi mobiles', async () => {
    expect(await errorOf(service.requestOtp({ phone: '+1234567890' }))).toMatchObject({
      status: 422,
      code: 'invalid_phone',
    });
    expect(sms.sendOtp).not.toHaveBeenCalled();
  });

  it('refuses a number that already has an account under any spelling', async () => {
    prisma.users.push({ id: 'old', phone: '7501234567' });
    expect(await errorOf(service.requestOtp({ phone: '07501234567' }))).toMatchObject({
      status: 409,
      code: 'phone_taken',
    });
    expect(sms.sendOtp).not.toHaveBeenCalled();
  });

  it('makes the user wait 60 seconds between codes', async () => {
    await service.requestOtp({ phone: PHONE });
    advance(20);
    expect(await errorOf(service.requestOtp({ phone: PHONE }))).toMatchObject({
      status: 429,
      code: 'resend_too_soon',
      retry_after: 40,
    });
    advance(41);
    await expect(service.requestOtp({ phone: PHONE })).resolves.toMatchObject({ status: 'sent' });
    expect(sms.sendOtp).toHaveBeenCalledTimes(2);
  });

  it('sends at most 5 codes per number per hour', async () => {
    for (let i = 0; i < 5; i++) {
      await service.requestOtp({ phone: PHONE });
      advance(61);
    }
    expect(await errorOf(service.requestOtp({ phone: PHONE }))).toMatchObject({
      status: 429,
      code: 'too_many_requests',
    });
    advance(3600);
    await expect(service.requestOtp({ phone: PHONE })).resolves.toMatchObject({ status: 'sent' });
  });

  it('only the latest code works after a resend', async () => {
    await service.requestOtp({ phone: PHONE });
    const first = lastCode();
    advance(61);
    await service.requestOtp({ phone: PHONE });
    const second = lastCode();
    if (first !== second) {
      expect(await errorOf(service.verifyOtp({ phone: PHONE, code: first }))).toMatchObject({ code: 'otp_invalid' });
    }
    await expect(service.verifyOtp({ phone: PHONE, code: second })).resolves.toMatchObject({ status: 'verified' });
  });

  it('allows 5 tries, then the code is dead', async () => {
    await service.requestOtp({ phone: PHONE });
    const good = lastCode();
    const bad = good === '000000' ? '111111' : '000000';

    for (let left = 4; left >= 1; left--) {
      expect(await errorOf(service.verifyOtp({ phone: PHONE, code: bad }))).toMatchObject({
        status: 422,
        code: 'otp_invalid',
        attempts_left: left,
      });
    }
    expect(await errorOf(service.verifyOtp({ phone: PHONE, code: bad }))).toMatchObject({
      status: 429,
      code: 'too_many_attempts',
    });
    expect(await errorOf(service.verifyOtp({ phone: PHONE, code: good }))).toMatchObject({
      code: 'too_many_attempts',
    });
  });

  it('expires codes after 5 minutes', async () => {
    await service.requestOtp({ phone: PHONE });
    advance(301);
    expect(await errorOf(service.verifyOtp({ phone: PHONE, code: lastCode() }))).toMatchObject({
      status: 422,
      code: 'otp_expired',
    });
  });

  it('does not register a number that was never verified', async () => {
    expect(await errorOf(service.register(registerDto()))).toMatchObject({ code: 'phone_not_verified' });
    await service.requestOtp({ phone: PHONE });
    expect(await errorOf(service.register(registerDto()))).toMatchObject({ code: 'phone_not_verified' });
    expect(prisma.users).toHaveLength(0);
  });

  it('gives 30 minutes to finish registering after verifying', async () => {
    await service.requestOtp({ phone: PHONE });
    await service.verifyOtp({ phone: PHONE, code: lastCode() });
    advance(31 * 60);
    expect(await errorOf(service.register(registerDto()))).toMatchObject({ code: 'phone_not_verified' });
    expect(prisma.users).toHaveLength(0);
  });

  it('uses a verification once', async () => {
    await service.requestOtp({ phone: PHONE });
    await service.verifyOtp({ phone: PHONE, code: lastCode() });
    await service.register(registerDto());
    expect(await errorOf(service.register(registerDto({ phone: PHONE })))).toMatchObject({
      status: 409,
      code: 'phone_taken',
    });
    expect(prisma.users).toHaveLength(1);
  });

  it('lets the user retry at once when the SMS could not be sent', async () => {
    sms.sendOtp.mockResolvedValueOnce(false);
    expect(await errorOf(service.requestOtp({ phone: PHONE }))).toMatchObject({ status: 503, code: 'sms_failed' });
    await expect(service.requestOtp({ phone: PHONE })).resolves.toMatchObject({ status: 'sent' });
  });

  it('stores first and last name when the app sends them apart', async () => {
    await service.requestOtp({ phone: PHONE });
    await service.verifyOtp({ phone: PHONE, code: lastCode() });
    await service.register(registerDto({ name: undefined, firstName: 'Aram', lastName: 'Hassan Ali' }));
    expect(prisma.users[0]).toMatchObject({ firstName: 'Aram', lastName: 'Hassan Ali' });
  });

  describe('OTP_TEST_CODE', () => {
    it('sends no SMS and the test code signs the user up', async () => {
      env.OTP_TEST_CODE = '0000';
      await expect(service.requestOtp({ phone: PHONE })).resolves.toMatchObject({ status: 'sent', code_length: 4 });
      expect(sms.sendOtp).not.toHaveBeenCalled();
      expect(await errorOf(service.verifyOtp({ phone: PHONE, code: '1234' }))).toMatchObject({ code: 'otp_invalid' });
      await expect(service.verifyOtp({ phone: PHONE, code: '0000' })).resolves.toMatchObject({ status: 'verified' });
      await expect(service.register(registerDto())).resolves.toMatchObject({ accessToken: 'access' });
    });

    it('works on a server with no SMS key too', async () => {
      Object.assign(env, { OTP_TEST_CODE: '0000', APP_ENV: 'production' });
      sms.isLive = false;
      await expect(service.requestOtp({ phone: PHONE })).resolves.toMatchObject({ status: 'sent' });
      await expect(service.verifyOtp({ phone: PHONE, code: '0000' })).resolves.toMatchObject({ status: 'verified' });
    });

    it('still limits tries: 5 wrong codes and 0000 stops working', async () => {
      env.OTP_TEST_CODE = '0000';
      await service.requestOtp({ phone: PHONE });
      for (let i = 0; i < 5; i++) await errorOf(service.verifyOtp({ phone: PHONE, code: '9999' }));
      expect(await errorOf(service.verifyOtp({ phone: PHONE, code: '0000' }))).toMatchObject({ code: 'too_many_attempts' });
    });

    it('tells the app the code length when a code was sent a moment ago', async () => {
      env.OTP_TEST_CODE = '0000';
      await service.requestOtp({ phone: PHONE });
      expect(await errorOf(service.requestOtp({ phone: PHONE }))).toMatchObject({ code: 'resend_too_soon', code_length: 4 });
    });

    it('is off when unset: a real 6-digit code is sent and 0000 is wrong', async () => {
      await expect(service.requestOtp({ phone: PHONE })).resolves.toMatchObject({ code_length: 6 });
      expect(sms.sendOtp).toHaveBeenCalledWith(PHONE, expect.stringMatching(/^\d{6}$/), 'en');
      expect(await errorOf(service.verifyOtp({ phone: PHONE, code: '0000' }))).toMatchObject({ code: 'otp_invalid' });
      await expect(service.verifyOtp({ phone: PHONE, code: lastCode() })).resolves.toMatchObject({ status: 'verified' });
    });

    it.each(['abc', '00', '0000000'])('ignores %s and sends a real code', async (value) => {
      env.OTP_TEST_CODE = value;
      await service.requestOtp({ phone: PHONE });
      expect(sms.sendOtp).toHaveBeenCalledWith(PHONE, expect.stringMatching(/^\d{6}$/), 'en');
    });
  });

  describe('debug_code', () => {
    it('is returned on a local machine with OTP_DEBUG and no SMS key', async () => {
      Object.assign(env, { APP_ENV: 'local', OTP_DEBUG: 'true' });
      const res = await service.requestOtp({ phone: PHONE });
      expect(res.debug_code).toBe(lastCode());
    });

    it.each([
      ['OTP_DEBUG alone', { OTP_DEBUG: 'true', NODE_ENV: 'development' }, false],
      ['a live SMS key', { APP_ENV: 'local', OTP_DEBUG: 'true' }, true],
      ['production', { APP_ENV: 'production', OTP_DEBUG: 'true' }, false],
    ])('is never returned with %s', async (_label, vars, live) => {
      Object.assign(env, vars);
      sms.isLive = live as boolean;
      const res = await service.requestOtp({ phone: PHONE });
      expect(res).not.toHaveProperty('debug_code');
    });
  });
});

describe('VerifyOtpDto', () => {
  it.each([
    ['0000', true],
    ['123456', true],
    ['123', false],
    ['1234567', false],
    ['12a4', false],
  ])('%s valid: %s', async (code, ok) => {
    const errors = await validate(plainToInstance(VerifyOtpDto, { phone: PHONE, code }));
    expect(errors.length === 0).toBe(ok);
  });
});

describe('PhoneRegisterDto', () => {
  const check = async (over: Record<string, unknown>) => {
    const dto = plainToInstance(PhoneRegisterDto, {
      phone: '07501234567',
      name: '  Aram Hassan ',
      gender: 'Male',
      age: '30',
      password: 'secret123',
      passwordConfirmation: 'secret123',
      ...over,
    });
    const errors = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
    return { dto, fields: errors.map((e) => e.property) };
  };

  it('accepts a complete form and cleans it up', async () => {
    const { dto, fields } = await check({});
    expect(fields).toEqual([]);
    expect(dto).toMatchObject({ name: 'Aram Hassan', gender: 'male', age: 30 });
  });

  it('accepts first and last name apart, as newer apps send them', async () => {
    const { dto, fields } = await check({ name: undefined, firstName: ' Aram ', lastName: 'Hassan ' });
    expect(fields).toEqual([]);
    expect(dto).toMatchObject({ firstName: 'Aram', lastName: 'Hassan' });
  });

  it.each([
    [{ name: undefined, firstName: 'Aram' }, 'lastName'],
    [{ name: undefined, firstName: 'Aram', lastName: ' ' }, 'lastName'],
    [{ name: undefined }, 'firstName'],
    [{ firstName: 5 }, 'firstName'],
    [{ name: 5, lastName: 'Hassan' }, 'name'],
    [{ name: 'Aram Hassan', firstName: '' }, 'firstName'],
    [{ name: 'Aram Hassan', firstName: 'Aram' }, 'lastName'],
    [{ passwordConfirmation: 'secret124' }, 'passwordConfirmation'],
    [{ password: 'short', passwordConfirmation: 'short' }, 'password'],
    [{ age: 17 }, 'age'],
    [{ age: 'abc' }, 'age'],
    [{ gender: 'other' }, 'gender'],
    [{ name: ' ' }, 'name'],
  ])('rejects %j', async (over, field) => {
    expect((await check(over)).fields).toContain(field);
  });
});
