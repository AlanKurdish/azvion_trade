import { isAxiosError } from 'axios';

/** Error body the backend sends: { statusCode, code?, message, ...extra }. */
export interface ApiErrorBody {
  statusCode?: number;
  code?: string;
  message?: string | string[];
  [key: string]: unknown;
}

export function apiErrorBody(err: unknown): ApiErrorBody | null {
  if (!isAxiosError(err)) return null;
  const data: unknown = err.response?.data;
  return data && typeof data === 'object' && !(data instanceof Blob) ? (data as ApiErrorBody) : null;
}

/** The server's message (validation errors come as a list), or `fallback`. */
export function apiErrorMessage(err: unknown, fallback: string): string {
  const msg = apiErrorBody(err)?.message;
  if (typeof msg === 'string' && msg) return msg;
  if (Array.isArray(msg) && msg.length) return msg.join(', ');
  return fallback;
}
