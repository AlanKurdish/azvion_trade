import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { maskPhone } from '../auth/phone.util';

export type OtpLanguage = 'en' | 'ar' | 'ckb';

/**
 * OTP delivery through the StandingTech v5 gateway, the same gateway and
 * request as the ZanistClass app:
 *
 *   POST {STANDINGTECH_BASE}/otp/send   (Bearer STANDINGTECH_API_KEY)
 *   { recipient, sender_id, channel, message, fallback, lang }
 *
 * The gateway rejects a request without `fallback` (400, "use only sms,
 * telegram, none"), so it is always sent: 'none' unless a fallback is wanted.
 *
 * OTP_CHANNEL picks the channel: 'sms' (default), 'whatsapp', or
 * 'whatsapp_then_sms' (WhatsApp first, the gateway falls back to SMS).
 *
 * With no STANDINGTECH_API_KEY nothing is sent and the call is logged (phone
 * masked, never the code). On a local machine (APP_ENV=local) it counts as
 * delivered, so local work never sends a real SMS. Anywhere else it is a
 * failure: the user must not wait for a code that never comes.
 */
@Injectable()
export class SmsService {
  private readonly logger = new Logger('SMS');

  constructor(private readonly config: ConfigService) {}

  get isLive(): boolean {
    return !!this.config.get<string>('STANDINGTECH_API_KEY');
  }

  async sendOtp(phone: string, code: string, language: OtpLanguage = 'en'): Promise<boolean> {
    const channel = this.config.get<string>('OTP_CHANNEL') || 'sms';
    const message = this.otpMessage(code, language);

    if (!this.isLive) {
      const local = this.config.get<string>('APP_ENV') === 'local';
      const text = `STANDINGTECH_API_KEY is not set; OTP not sent to ${maskPhone(phone)}`;
      if (local) this.logger.warn(`${text} (stub)`);
      else this.logger.error(`${text}. Phone signup does not work until it is set.`);
      return local;
    }

    const [primary, fallback] =
      channel === 'whatsapp'
        ? ['whatsapp', 'none']
        : channel === 'whatsapp_then_sms'
          ? ['whatsapp', 'sms']
          : ['sms', 'none'];

    const base = (this.config.get<string>('STANDINGTECH_BASE') || 'https://gateway.standingtech.com/api/v5').replace(/\/+$/, '');
    const payload: Record<string, string> = {
      recipient: phone.replace(/^\+/, ''),
      sender_id: this.config.get<string>('STANDINGTECH_SENDER_ID') || 'AZNE',
      channel: primary,
      message,
      fallback,
      lang: this.config.get<string>('OTP_LANG') || 'en',
    };

    try {
      const res = await fetch(`${base}/otp/send`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${this.config.get<string>('STANDINGTECH_API_KEY')}`,
          Accept: 'application/json',
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(payload),
        signal: AbortSignal.timeout(15000),
      });
      if (res.ok) return true;

      // The gateway may echo the message back; strip long digit runs so the
      // code never reaches the logs.
      const body = (await res.text().catch(() => '')).replace(/\d{4,}/g, '#').slice(0, 300);
      this.logger.error(`/otp/send ${res.status} for ${maskPhone(phone)} via ${primary}: ${body}`);
      return false;
    } catch (e) {
      this.logger.error(`/otp/send failed for ${maskPhone(phone)} via ${primary}: ${(e as Error).message}`);
      return false;
    }
  }

  private otpMessage(code: string, language: OtpLanguage): string {
    switch (language) {
      case 'ar':
        return `AZNE: رمز التحقق الخاص بك هو ${code}. ينتهي خلال 5 دقائق.`;
      case 'ckb':
        return `AZNE: کۆدی پشتڕاستکردنەوەکەت ${code}ە. دوای ٥ خولەک بەسەردەچێت.`;
      default:
        return `AZNE: your verification code is ${code}. It expires in 5 minutes.`;
    }
  }
}
