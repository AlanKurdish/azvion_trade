import { ConflictException } from '@nestjs/common';
import { UsersService } from './users.service';
import { PrismaService } from '../prisma/prisma.service';

type Row = Record<string, any>;

class FakePrisma {
  rows: Row[] = [];

  private pick(row: Row, select?: Row) {
    if (!select) return { ...row };
    return Object.fromEntries(Object.keys(select).map((k) => [k, row[k]]));
  }

  user = {
    findFirst: async ({ where, select }: Row) => {
      const row = this.rows.find((r) => where.phone.in.includes(r.phone) && r.id !== where.id?.not);
      return row ? this.pick(row, select) : null;
    },
    findUnique: async ({ where, select }: Row) => {
      const row = this.rows.find((r) => r.id === where.id);
      return row ? this.pick(row, select) : null;
    },
    create: async ({ data, select }: Row) => {
      const row = { id: `u${this.rows.length + 1}`, ...data };
      this.rows.push(row);
      return this.pick(row, select);
    },
    update: async ({ where, data, select }: Row) => {
      const row = this.rows.find((r) => r.id === where.id)!;
      Object.assign(row, data);
      return this.pick(row, select);
    },
  };
}

describe('UsersService', () => {
  let prisma: FakePrisma;
  let service: UsersService;

  beforeEach(() => {
    prisma = new FakePrisma();
    service = new UsersService(prisma as unknown as PrismaService);
    prisma.rows.push(
      {
        id: 'signup',
        phone: '+9647501234567',
        firstName: 'Sara',
        gender: 'FEMALE',
        age: 30,
        balance: { amount: '250.00' },
      },
      { id: 'old', phone: '07709876543', firstName: 'Old' },
    );
  });

  const create = (phone: string) => service.create({ phone, password: 'secret1' });

  it.each(['07501234567', '+9647501234567', '7501234567', '009647501234567', '0750 123 4567'])(
    'refuses a second account for a signed-up number typed as %s',
    async (phone) => {
      await expect(create(phone)).rejects.toBeInstanceOf(ConflictException);
      expect(prisma.rows).toHaveLength(2);
    },
  );

  it('stores a new number the way phone signup does, and other logins as typed', async () => {
    expect((await create('0750 111 2222')).phone).toBe('+9647501112222');
    expect((await create(' admin@admin.com ')).phone).toBe('admin@admin.com');
    await expect(create('admin@admin.com')).rejects.toBeInstanceOf(ConflictException);
  });

  it('checks every spelling when the number is edited', async () => {
    await expect(service.update('old', { phone: '07501234567' })).rejects.toBeInstanceOf(ConflictException);
    expect((await service.update('old', { phone: '0750 333 4444' })).phone).toBe('+9647503334444');
  });

  it('lets an account keep its own number, in its old or the normalized spelling', async () => {
    const kept = await service.update('old', { phone: '07709876543', firstName: 'New' });
    expect(kept).toMatchObject({ phone: '07709876543', firstName: 'New' });
    expect((await service.update('old', { phone: '+9647709876543' })).phone).toBe('+9647709876543');
  });

  it('returns the whole profile after an edit, not only the changed part', async () => {
    const saved = await service.update('signup', { firstName: 'Sarah' });
    expect(saved).toEqual(await service.findOne('signup'));
    expect(saved).toMatchObject({ firstName: 'Sarah', gender: 'FEMALE', age: 30, balance: { amount: '250.00' } });
  });
});
