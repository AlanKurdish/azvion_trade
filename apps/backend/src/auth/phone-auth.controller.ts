import { Body, Controller, HttpCode, Post, UseGuards } from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { ClientThrottlerGuard } from '../common/guards/client-throttler.guard';
import { PhoneRegisterDto, RequestOtpDto, VerifyOtpDto } from './dto/phone-auth.dto';
import { PhoneAuthService } from './phone-auth.service';

/**
 * Phone signup with an SMS code, the ZanistClass flow:
 *   POST /api/auth/phone/request-otp  { phone, language? }
 *   POST /api/auth/phone/verify-otp   { phone, code }
 *   POST /api/auth/phone/register     { phone, name, gender, age, password, passwordConfirmation, language? }
 *
 * Errors carry a `code` (invalid_phone, phone_taken, resend_too_soon,
 * too_many_requests, sms_failed, otp_expired, too_many_attempts, otp_invalid,
 * phone_not_verified) and, where it applies, retry_after / attempts_left.
 */
@Controller('auth/phone')
@UseGuards(ClientThrottlerGuard)
export class PhoneAuthController {
  constructor(private readonly phoneAuth: PhoneAuthService) {}

  @Post('request-otp')
  @HttpCode(200)
  @Throttle({ short: { limit: 5, ttl: 60_000 }, long: { limit: 20, ttl: 600_000 } })
  requestOtp(@Body() dto: RequestOtpDto) {
    return this.phoneAuth.requestOtp(dto);
  }

  @Post('verify-otp')
  @HttpCode(200)
  @Throttle({ short: { limit: 10, ttl: 60_000 }, long: { limit: 40, ttl: 600_000 } })
  verifyOtp(@Body() dto: VerifyOtpDto) {
    return this.phoneAuth.verifyOtp(dto);
  }

  @Post('register')
  @HttpCode(201)
  @Throttle({ short: { limit: 10, ttl: 60_000 }, long: { limit: 40, ttl: 600_000 } })
  register(@Body() dto: PhoneRegisterDto) {
    return this.phoneAuth.register(dto);
  }
}
