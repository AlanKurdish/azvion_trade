import {
  Injectable,
  ConflictException,
  NotFoundException,
} from '@nestjs/common';
import * as bcrypt from 'bcrypt';
import { PrismaService } from '../prisma/prisma.service';
import { CreateUserDto } from './dto/create-user.dto';
import { AdminUpdateUserDto } from './dto/update-user.dto';
import { normalizeIraqiPhone, phoneSearchTerm, phoneVariants, searchWords } from '../auth/phone.util';

/** One user as the app's profile and the admin's user page show it. */
const profileSelect = {
  id: true,
  phone: true,
  firstName: true,
  lastName: true,
  role: true,
  isActive: true,
  language: true,
  gender: true,
  age: true,
  createdAt: true,
  balance: { select: { amount: true } },
} as const;

@Injectable()
export class UsersService {
  constructor(private prisma: PrismaService) {}

  async create(dto: CreateUserDto) {
    const phone = await this.freePhone(dto.phone);

    const hashedPassword = await bcrypt.hash(dto.password, 12);

    const user = await this.prisma.user.create({
      data: {
        phone,
        password: hashedPassword,
        firstName: dto.firstName,
        lastName: dto.lastName,
        balance: {
          create: { amount: 0 },
        },
      },
      select: {
        id: true,
        phone: true,
        firstName: true,
        lastName: true,
        role: true,
        isActive: true,
        createdAt: true,
      },
    });

    return user;
  }

  /** [search] looks through every account, not only this page: a phone number in any spelling, or a name. */
  async findAll(page = 1, limit = 20, search?: string) {
    const skip = (page - 1) * limit;
    // List USER and SHOP accounts (exclude ADMIN from this listing)
    const where = {
      role: { in: ['USER', 'SHOP'] as Array<'USER' | 'SHOP'> },
      AND: searchWords(search).map((w) => ({
        OR: [{ phone: { contains: phoneSearchTerm(w) } }, { firstName: { contains: w } }, { lastName: { contains: w } }],
      })),
    };
    const [users, total] = await Promise.all([
      this.prisma.user.findMany({
        where,
        skip,
        take: limit,
        orderBy: { createdAt: 'desc' },
        select: {
          id: true,
          phone: true,
          firstName: true,
          lastName: true,
          role: true,
          isActive: true,
          gender: true,
          age: true,
          createdAt: true,
          balance: { select: { amount: true } },
        },
      }),
      this.prisma.user.count({ where }),
    ]);

    return { users, total, page, limit };
  }

  async findOne(id: string) {
    const user = await this.prisma.user.findUnique({
      where: { id },
      select: profileSelect,
    });

    if (!user) {
      throw new NotFoundException('User not found');
    }

    return user;
  }

  async update(id: string, dto: AdminUpdateUserDto) {
    const current = await this.findOne(id);
    const data = { ...dto };
    // The admin form always sends the number. Left as it was, it is not checked
    // again, so an old account can still be edited.
    if (data.phone == null || data.phone.trim() === current.phone) delete data.phone;
    else data.phone = await this.freePhone(data.phone, id);

    return this.prisma.user.update({
      where: { id },
      data,
      select: profileSelect,
    });
  }

  /**
   * The spelling to store a number under (+964... for an Iraqi mobile, as phone
   * signup does), after checking that no other account has it in any spelling.
   * Login prefers an exact match, so a second spelling would lock its owner out.
   */
  private async freePhone(input: string, exceptId?: string): Promise<string> {
    const raw = input.trim();
    const normalized = normalizeIraqiPhone(raw);
    const taken = await this.prisma.user.findFirst({
      where: {
        phone: { in: normalized ? [raw, ...phoneVariants(normalized)] : [raw] },
        ...(exceptId ? { id: { not: exceptId } } : {}),
      },
      select: { id: true },
    });
    if (taken) throw new ConflictException('Phone number already registered');
    return normalized ?? raw;
  }

  async resetPassword(id: string, newPassword: string) {
    if (!newPassword || newPassword.length < 6) {
      throw new ConflictException('Password must be at least 6 characters');
    }
    await this.findOne(id);
    const hashed = await bcrypt.hash(newPassword, 12);
    await this.prisma.user.update({
      where: { id },
      data: { password: hashed },
    });
    return { message: 'Password updated successfully' };
  }

  async remove(id: string) {
    await this.findOne(id);
    await this.prisma.user.update({
      where: { id },
      data: { isActive: false },
    });
    return { message: 'User deactivated' };
  }
}
