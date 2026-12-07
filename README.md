# azvion_trade

## Local development

- **Local admin login:** `admin@admin.com` / `admin`. The seed creates it only when
  `APP_ENV=local` and `DATABASE_URL` points at localhost; to (re)create it on a local
  database run `npx ts-node --transpile-only prisma/local-admin.ts` in `apps/backend`.
  A server must never have `APP_ENV=local`.
- **Phone signup (SMS code):** set `STANDINGTECH_API_KEY` and `STANDINGTECH_SENDER_ID`
  in `apps/backend/.env` to send real SMS (see `.env.example`). With no key, codes are
  not sent; on a local machine with `APP_ENV=local` and `OTP_DEBUG=true` the code is
  returned as `debug_code` so the flow can be tested.
- **Mobile app against a local backend:**
  `flutter run --dart-define=API_HOST=http://10.0.2.2:3000` (Android emulator) or
  `--dart-define=API_HOST=http://localhost:3000` (web).
