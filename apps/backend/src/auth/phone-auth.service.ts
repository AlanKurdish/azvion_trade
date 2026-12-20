import { HttpException, HttpStatus, Injectable, Logger, OnModuleInit } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Gender, Prisma } from '@prisma/client';
import * as bcrypt from 'bcrypt';
import { createHmac, randomInt, timingSafeEqual } from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import { SmsService } from '../sms/sms.service';
import { AuthService } from './auth.service';
import { PhoneRegisterDto, RequestOtpDto, VerifyOtpDto } from './dto/phone-auth.dto';
import { maskPhone, normalizeIraqiPhone, phoneVariants } from './phone.util';

/** Same rules as the ZanistClass phone signup. */
export const OTP_TTL_SECONDS = 5 * 60;
export const RESEND_COOLDOWN_SECONDS = 60;
export const MAX_ATTEMPTS = 5;
export const REGISTER_WINDOW_SECONDS = 30 * 60;
/** At most this many codes per number per hour. */
export const MAX_SENDS_PER_HOUR = 5;
/** Length of a real code; the test code (OTP_TEST_CODE) may be shorter. */
export const OTP_LENGTH = 6;

export type PhoneAuthErrorCode =
  | 'invalid_phone'
  | 'phone_taken'
  | 'resend_too_soon'
  | 'too_many_requests'
  | 'sms_failed'
  | 'otp_expired'
  | 'too_many_attempts'
  | 'otp_invalid'
  | 'phone_not_verified';

export class PhoneAuthError extends HttpException {
  constructor(
    code: PhoneAuthErrorCode,
    message: string,
    status: HttpStatus,
    extra: Record<string, unknown> = {},
  ) {
    super({ statusCode: status, code, message, ...extra }, status);
  }
}

const err = {
  invalidPhone: () =>
    new PhoneAuthError('invalid_phone', 'Enter a valid Iraqi mobile number.', HttpStatus.UNPROCESSABLE_ENTITY),
  phoneTaken: () =>
    new PhoneAuthError('phone_taken', 'This phone number already has an account. Log in instead.', HttpStatus.CONFLICT),
  notVerified: () =>
    new PhoneAuthError(
      'phone_not_verified',
      'Verify your phone number first.',
      HttpStatus.UNPROCESSABLE_ENTITY,
    ),
};

@Injectable()
export class PhoneAuthService implements OnModuleInit {
  private readonly logger = new Logger('PhoneAuth');

  constructor(
    private readonly prisma: PrismaService,
    private readonly sms: SmsService,
    private readonly auth: AuthService,
    private readonly config: ConfigService,
  ) {}

  onModuleInit() {
    const raw = (this.config.get<string>('OTP_TEST_CODE') ?? '').trim();
    if (!raw) return;
    if (this.testCode()) {
      this.logger.warn(
        `Test sign-up is ON (OTP_TEST_CODE): no SMS is sent and every code is ${raw}. ` +
          'Anyone can sign up with any free Iraqi number. Remove it before real users sign up.',
      );
    } else {
      this.logger.error('OTP_TEST_CODE must be 4 to 6 digits; it is ignored and real codes are sent.');
    }
  }

  /**
   * Step 1: send a code to a number that has no account yet. The code is 6
   * random digits, or the test code when OTP_TEST_CODE is set (no SMS then).
   */
  async requestOtp(dto: RequestOtpDto) {
    const phone = normalizeIraqiPhone(dto.phone);
    if (!phone) throw err.invalidPhone();
    if (await this.isTaken(phone)) throw err.phoneTaken();

    const now = new Date();
    const testCode = this.testCode();
    const code = testCode ?? randomInt(0, 10 ** OTP_LENGTH).toString().padStart(OTP_LENGTH, '0');
    const fresh = {
      codeHash: this.hash(phone, code),
      expiresAt: new Date(now.getTime() + OTP_TTL_SECONDS * 1000),
      attempts: 0,
      verifiedAt: null,
      consumedAt: null,
      lastSentAt: now,
    };

    const existing = await this.prisma.phoneOtp.findUnique({ where: { phone } });
    if (existing) {
      const wait = this.cooldownLeft(existing.lastSentAt, now);
      if (wait > 0) throw this.resendTooSoon(wait);

      const windowOpen = now.getTime() - existing.windowStart.getTime() < 3600_000;
      if (windowOpen && existing.sendCount >= MAX_SENDS_PER_HOUR) {
        const retry = Math.ceil((existing.windowStart.getTime() + 3600_000 - now.getTime()) / 1000);
        throw new PhoneAuthError(
          'too_many_requests',
          'Too many codes requested for this number. Try again later.',
          HttpStatus.TOO_MANY_REQUESTS,
          { retry_after: retry },
        );
      }

      // Conditional update: two requests racing past the cooldown check
      // cannot both send a code.
      const cutoff = new Date(now.getTime() - RESEND_COOLDOWN_SECONDS * 1000);
      const { count } = await this.prisma.phoneOtp.updateMany({
        where: { phone, OR: [{ lastSentAt: null }, { lastSentAt: { lte: cutoff } }] },
        data: windowOpen
          ? { ...fresh, sendCount: { increment: 1 } }
          : { ...fresh, sendCount: 1, windowStart: now },
      });
      if (count === 0) throw this.resendTooSoon(RESEND_COOLDOWN_SECONDS);
    } else {
      try {
        await this.prisma.phoneOtp.create({ data: { phone, ...fresh, sendCount: 1, windowStart: now } });
      } catch (e) {
        if (this.isUniqueViolation(e)) throw this.resendTooSoon(RESEND_COOLDOWN_SECONDS);
        throw e;
      }
    }

    if (testCode) this.logger.log(`Test code for ${maskPhone(phone)}: no SMS sent (OTP_TEST_CODE)`);
    const sent = testCode !== null || (await this.sms.sendOtp(phone, code, dto.language ?? 'en'));
    if (!sent) {
      // Let the user try again straight away; the code was never delivered.
      await this.prisma.phoneOtp.update({
        where: { phone },
        data: { lastSentAt: null, expiresAt: now, sendCount: { decrement: 1 } },
      });
      throw new PhoneAuthError(
        'sms_failed',
        'We could not send the code. Please try again.',
        HttpStatus.SERVICE_UNAVAILABLE,
      );
    }

    const response: Record<string, unknown> = {
      status: 'sent',
      phone,
      expires_in: OTP_TTL_SECONDS,
      resend_in: RESEND_COOLDOWN_SECONDS,
      // How many boxes the app shows; it checks the code once they are full.
      code_length: code.length,
    };
    // On the owner's own machine, with no SMS gateway configured, hand the
    // code back so the flow can be tested. Never on a server.
    if (this.isLocalDebug()) {
      this.logger.warn(`[local] OTP for ${maskPhone(phone)}: ${code}`);
      response.debug_code = code;
    }
    return response;
  }

  /** Step 2: check the code. A verified number may register for 30 minutes. */
  async verifyOtp(dto: VerifyOtpDto) {
    const phone = normalizeIraqiPhone(dto.phone);
    if (!phone) throw err.invalidPhone();

    const now = new Date();
    const otp = await this.prisma.phoneOtp.findUnique({ where: { phone } });
    if (!otp || otp.consumedAt || otp.expiresAt <= now) {
      throw new PhoneAuthError('otp_expired', 'The code has expired. Request a new one.', HttpStatus.UNPROCESSABLE_ENTITY);
    }
    if (otp.verifiedAt && this.sameCode(otp.codeHash, phone, dto.code)) {
      return this.verifiedResponse(phone, otp.verifiedAt, now);
    }

    // Count the attempt before comparing, atomically, so parallel guesses
    // cannot get past the limit.
    const { count } = await this.prisma.phoneOtp.updateMany({
      where: { phone, attempts: { lt: MAX_ATTEMPTS } },
      data: { attempts: { increment: 1 } },
    });
    if (count === 0) throw this.tooManyAttempts();

    if (!this.sameCode(otp.codeHash, phone, dto.code)) {
      const left = MAX_ATTEMPTS - (otp.attempts + 1);
      if (left <= 0) throw this.tooManyAttempts();
      throw new PhoneAuthError('otp_invalid', 'The code is incorrect.', HttpStatus.UNPROCESSABLE_ENTITY, {
        attempts_left: left,
      });
    }

    await this.prisma.phoneOtp.update({ where: { phone }, data: { verifiedAt: now } });
    return this.verifiedResponse(phone, now, now);
  }

  /** Step 3: create the account and log the user in. */
  async register(dto: PhoneRegisterDto) {
    const phone = normalizeIraqiPhone(dto.phone);
    if (!phone) throw err.invalidPhone();
    if (await this.isTaken(phone)) throw err.phoneTaken();

    const now = new Date();
    const verifiedSince = new Date(now.getTime() - REGISTER_WINDOW_SECONDS * 1000);
    // App 1.0.2 sends one full name; newer apps send first and last name.
    const [first, ...rest] = (dto.name ?? '').split(/\s+/).filter(Boolean);
    const firstName = dto.firstName ?? first;
    const lastName = dto.firstName !== undefined ? dto.lastName : rest.join(' ');
    const password = await bcrypt.hash(dto.password, 12);

    let user;
    try {
      user = await this.prisma.$transaction(async (tx) => {
        // Use the verification up; a second register with the same code fails.
        const { count } = await tx.phoneOtp.updateMany({
          where: { phone, consumedAt: null, verifiedAt: { gte: verifiedSince } },
          data: { consumedAt: now },
        });
        if (count === 0) throw err.notVerified();

        return tx.user.create({
          data: {
            phone,
            password,
            firstName: firstName.slice(0, 100),
            lastName: lastName ? lastName.slice(0, 100) : null,
            gender: dto.gender === 'female' ? Gender.FEMALE : Gender.MALE,
            age: dto.age,
            language: dto.language ?? 'en',
            balance: { create: { amount: 0 } },
          },
        });
      });
    } catch (e) {
      if (this.isUniqueViolation(e)) throw err.phoneTaken();
      throw e;
    }

    this.logger.log(`New account ${maskPhone(phone)} via phone signup`);
    return this.auth.issueSession(user);
  }

  // ── helpers ────────────────────────────────────────────────────────────

  private async isTaken(phone: string): Promise<boolean> {
    const user = await this.prisma.user.findFirst({
      where: { phone: { in: phoneVariants(phone) } },
      select: { id: true },
    });
    return !!user;
  }

  private hash(phone: string, code: string): string {
    const secret = this.config.get<string>('JWT_SECRET') ?? 'azne-otp';
    return createHmac('sha256', secret).update(`${phone}:${code}`).digest('hex');
  }

  private sameCode(stored: string, phone: string, code: string): boolean {
    const a = Buffer.from(stored, 'hex');
    const b = Buffer.from(this.hash(phone, code), 'hex');
    return a.length === b.length && timingSafeEqual(a, b);
  }

  private cooldownLeft(lastSentAt: Date | null, now: Date): number {
    if (!lastSentAt) return 0;
    const elapsed = Math.floor((now.getTime() - lastSentAt.getTime()) / 1000);
    return Math.max(0, RESEND_COOLDOWN_SECONDS - elapsed);
  }

  private resendTooSoon(retryAfter: number) {
    return new PhoneAuthError(
      'resend_too_soon',
      `Please wait ${retryAfter} seconds before requesting a new code.`,
      HttpStatus.TOO_MANY_REQUESTS,
      { retry_after: retryAfter, code_length: this.testCode()?.length ?? OTP_LENGTH },
    );
  }

  private tooManyAttempts() {
    return new PhoneAuthError(
      'too_many_attempts',
      'Too many attempts. Request a new code.',
      HttpStatus.TOO_MANY_REQUESTS,
    );
  }

  private verifiedResponse(phone: string, verifiedAt: Date, now: Date) {
    const left = REGISTER_WINDOW_SECONDS - Math.floor((now.getTime() - verifiedAt.getTime()) / 1000);
    return { status: 'verified', phone, register_expires_in: Math.max(0, left) };
  }

  private isUniqueViolation(e: unknown): boolean {
    return e instanceof Prisma.PrismaClientKnownRequestError && e.code === 'P2002';
  }

  /** OTP_TEST_CODE when it is 4 to 6 digits (e.g. 0000), else null. */
  private testCode(): string | null {
    const value = (this.config.get<string>('OTP_TEST_CODE') ?? '').trim();
    return /^\d{4,6}$/.test(value) ? value : null;
  }

  /**
   * True only on a developer machine: APP_ENV=local, OTP_DEBUG=true and no
   * SMS gateway key. A server never has APP_ENV=local.
   */
  private isLocalDebug(): boolean {
    return (
      this.config.get<string>('APP_ENV') === 'local' &&
      this.config.get<string>('OTP_DEBUG') === 'true' &&
      !this.sms.isLive
    );
  }
}
