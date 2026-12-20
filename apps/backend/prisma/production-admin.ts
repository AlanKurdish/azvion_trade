import { PrismaClient, Role } from '@prisma/client';
import * as bcrypt from 'bcrypt';

/**
 * Production admin, the owner's rule for every server deploy: admin@<domain>
 * with the domain as the password. For azne-app.com that is
 * admin@azne-app.com / azne-app.com (stored in users.phone, the login field).
 *
 * Run on the server after `prisma migrate deploy`:
 *   npx ts-node --transpile-only prisma/production-admin.ts
 * ADMIN_DOMAIN overrides the domain. Never runs with APP_ENV=local, where the
 * local admin (admin@admin.com / admin) is used instead.
 */
export const PRODUCTION_DOMAIN = process.env.ADMIN_DOMAIN || 'azne-app.com';

export async function ensureProductionAdmin(prisma: PrismaClient, domain = PRODUCTION_DOMAIN): Promise<string> {
  const login = `admin@${domain}`;
  const data = { password: await bcrypt.hash(domain, 12), role: Role.ADMIN, isActive: true };

  const current = await prisma.user.findUnique({ where: { phone: login } });
  if (current) {
    await prisma.user.update({ where: { id: current.id }, data });
    return login;
  }
  await prisma.user.create({
    data: { ...data, phone: login, firstName: 'Admin', lastName: 'AZNE', balance: { create: { amount: 0 } } },
  });
  return login;
}

if (require.main === module) {
  try {
    process.loadEnvFile('.env');
  } catch {
    // no .env here; use the environment as it is
  }
  if (process.env.APP_ENV === 'local') {
    console.log('Skipped: APP_ENV=local is a developer machine (it uses admin@admin.com).');
    process.exit(0);
  }
  const prisma = new PrismaClient();
  ensureProductionAdmin(prisma)
    .then((login) => console.log(`Production admin ready: ${login}`))
    .catch((e) => {
      console.error(e);
      process.exit(1);
    })
    .finally(() => prisma.$disconnect());
}
