import { PrismaClient, Role } from '@prisma/client';
import * as bcrypt from 'bcrypt';

/**
 * Local development admin: admin@admin.com / admin (stored in users.phone,
 * the login identifier). Only on a developer machine: APP_ENV=local and a
 * database on localhost. A seed on any server skips it.
 */
export const LOCAL_ADMIN_LOGIN = 'admin@admin.com';
const LOCAL_ADMIN_PASSWORD = 'admin';
/** The admin the seed used to create; on a local database it is renamed. */
const LEGACY_ADMIN_PHONE = '+1234567890';

export function isLocalEnvironment(): boolean {
  const dbUrl = process.env.DATABASE_URL ?? '';
  const localDb = /@(localhost|127\.0\.0\.1|\[::1\])(:\d+)?\//.test(dbUrl);
  return process.env.APP_ENV === 'local' && localDb;
}

export async function ensureLocalAdmin(prisma: PrismaClient): Promise<string | null> {
  if (!isLocalEnvironment()) return null;

  const password = await bcrypt.hash(LOCAL_ADMIN_PASSWORD, 12);
  const data = { password, role: Role.ADMIN, isActive: true };

  const current = await prisma.user.findUnique({ where: { phone: LOCAL_ADMIN_LOGIN } });
  if (current) {
    await prisma.user.update({ where: { id: current.id }, data });
    return current.id;
  }

  const legacy = await prisma.user.findUnique({ where: { phone: LEGACY_ADMIN_PHONE } });
  if (legacy && legacy.role === Role.ADMIN) {
    await prisma.user.update({ where: { id: legacy.id }, data: { ...data, phone: LOCAL_ADMIN_LOGIN } });
    return legacy.id;
  }

  const created = await prisma.user.create({
    data: {
      ...data,
      phone: LOCAL_ADMIN_LOGIN,
      firstName: 'Admin',
      lastName: 'User',
      balance: { create: { amount: 0 } },
    },
  });
  return created.id;
}

// `npx ts-node prisma/local-admin.ts` applies it to the local database alone.
if (require.main === module) {
  try {
    process.loadEnvFile('.env');
  } catch {
    // no .env here; use the environment as it is
  }
  const prisma = new PrismaClient();
  ensureLocalAdmin(prisma)
    .then((id) =>
      console.log(id ? `Local admin ready: ${LOCAL_ADMIN_LOGIN}` : 'Skipped: not a local environment (APP_ENV=local + localhost DB)'),
    )
    .catch((e) => {
      console.error(e);
      process.exit(1);
    })
    .finally(() => prisma.$disconnect());
}
