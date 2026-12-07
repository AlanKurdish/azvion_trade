import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { UnauthorizedException } from '@nestjs/common';
import * as bcrypt from 'bcrypt';
import { AuthService } from './auth.service';
import { PrismaService } from '../prisma/prisma.service';

describe('AuthService.login', () => {
  const env: Record<string, string> = { JWT_SECRET: 'a', JWT_REFRESH_SECRET: 'b' };
  let users: Array<Record<string, any>>;
  let service: AuthService;

  beforeAll(async () => {
    const password = await bcrypt.hash('secret123', 4);
    const admin = await bcrypt.hash('admin', 4);
    users = [
      { id: 'u1', phone: '7501234567', password, role: 'USER', isActive: true, createdAt: new Date(1) },
      { id: 'a1', phone: 'admin@admin.com', password: admin, role: 'ADMIN', isActive: true, createdAt: new Date(2) },
    ];
    const prisma = {
      user: {
        findUnique: jest.fn(async ({ where }) => users.find((u) => u.phone === where.phone) ?? null),
        findFirst: jest.fn(async ({ where }) => users.find((u) => where.phone.in.includes(u.phone)) ?? null),
        update: jest.fn(async () => ({})),
      },
    };
    service = new AuthService(
      prisma as unknown as PrismaService,
      new JwtService({}),
      { get: (k: string, d?: string) => env[k] ?? d } as unknown as ConfigService,
    );
  });

  it.each(['07501234567', '+9647501234567', '964 750 123 4567', '7501234567'])(
    'finds a user stored as 7501234567 when they type %s',
    async (typed) => {
      const res = await service.login(typed, 'secret123');
      expect(res.user.id).toBe('u1');
      expect(res.accessToken).toEqual(expect.any(String));
    },
  );

  it('logs the local admin in with a non-phone identifier and a short password', async () => {
    const res = await service.login('admin@admin.com', 'admin');
    expect(res.user).toMatchObject({ id: 'a1', role: 'ADMIN' });
  });

  it('rejects a wrong password', async () => {
    await expect(service.login('07501234567', 'nope')).rejects.toBeInstanceOf(UnauthorizedException);
  });
});
