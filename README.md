# azvion_trade

## Local development

- **Local admin login:** `admin@admin.com` / `admin`. The seed creates it only when
  `APP_ENV=local` and `DATABASE_URL` points at localhost; to (re)create it on a local
  database run `npx ts-node --transpile-only prisma/local-admin.ts` in `apps/backend`.
  A server must never have `APP_ENV=local`.
- **Phone signup (SMS code):** set `STANDINGTECH_API_KEY` and `STANDINGTECH_SENDER_ID`
  in `apps/backend/.env` to send real SMS (see `.env.example`). A server needs the key:
  without it signup answers "could not send the code". On a local machine with `APP_ENV=local` and `OTP_DEBUG=true` the code is
  returned as `debug_code` so the flow can be tested.
- **Test signup code:** `OTP_TEST_CODE=0000` in `apps/backend/.env` sends no SMS and makes
  every signup code `0000` (works on a server too, with or without the SMS key). While it is
  set anyone can sign up with any free Iraqi number, so **remove it and restart the backend
  before real users sign up**. Signup accepts Iraqi mobile numbers only (`+9647…`, typed as
  `07XX XXX XXXX`).
- **Mobile app against a local backend:**
  `flutter run --dart-define=API_HOST=http://10.0.2.2:3000` (Android emulator) or
  `--dart-define=API_HOST=http://localhost:3000` (web).

## Deploying the backend (azne-app.com)

- **Server:** Hostinger VPS `srv876437.hstgr.cloud` (31.97.182.195) behind Cloudflare. SSH must be
  allowed from the machine that deploys.
- **Steps, in `apps/backend` on the server:** get the new code, `npm ci`, `npx prisma migrate deploy`,
  `npx prisma generate`, `npm run build`, then restart the backend process.
- **Production admin login:** `admin@azne-app.com` / `azne-app.com` (the owner's rule:
  `admin@<domain>`, the domain as password). Create or reset it after each deploy with
  `npx ts-node --transpile-only prisma/production-admin.ts`. The local login never goes on the server.
- **Server `.env`:** `STANDINGTECH_API_KEY` for real signup SMS, or `OTP_TEST_CODE=0000` while testing
  (remove it before real users sign up). Never `APP_ENV=local`.
- **After the deploy:** in the admin panel, Settings › App version & status, enter the app version
  users have (full trading); newer development builds then show prices only.
