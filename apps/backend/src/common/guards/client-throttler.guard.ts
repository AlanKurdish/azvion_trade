import { Injectable } from '@nestjs/common';
import { ThrottlerGuard } from '@nestjs/throttler';

/**
 * Rate limits per client IP. The API sits behind Cloudflare and a reverse
 * proxy, so req.ip is the proxy's address for every user; take the client IP
 * from Cloudflare's header (or X-Forwarded-For) instead, otherwise all users
 * would share one bucket.
 */
@Injectable()
export class ClientThrottlerGuard extends ThrottlerGuard {
  protected async getTracker(req: Record<string, any>): Promise<string> {
    const headers = (req.headers ?? {}) as Record<string, string | string[] | undefined>;
    const first = (v: string | string[] | undefined) =>
      (Array.isArray(v) ? v[0] : v)?.split(',')[0]?.trim() || undefined;

    return first(headers['cf-connecting-ip']) ?? first(headers['x-forwarded-for']) ?? req.ip ?? 'unknown';
  }
}
