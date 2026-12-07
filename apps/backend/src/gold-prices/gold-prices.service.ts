import {
  Injectable,
  NotFoundException,
  UnprocessableEntityException,
} from '@nestjs/common';
import { promises as fs } from 'fs';
import { join } from 'path';
import { GoldPriceGroup, GoldPriceItem, Prisma } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { WsGateway } from '../websocket/websocket.gateway';
import {
  detectImage,
  goldImagesDir,
  isStoredName,
  saveImage,
} from '../common/storage';
import {
  CreateGroupDto,
  CreateItemDto,
  GoldPageDto,
  PricesDto,
  UpdateGroupDto,
  UpdateItemDto,
} from './dto/gold-prices.dto';

const KEYS = {
  image: 'gold_page_image',
  currency: 'gold_page_currency',
} as const;
const DEFAULT_CURRENCY = 'IQD';

type GroupWithItems = GoldPriceGroup & { items: GoldPriceItem[] };

/** Gold prices the admin types in, shown in groups under one picture. */
@Injectable()
export class GoldPricesService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly ws: WsGateway,
  ) {}

  /** What the app shows: active groups with their active items. */
  async publicView() {
    const [page, groups] = await Promise.all([
      this.page(),
      this.prisma.goldPriceGroup.findMany({
        where: { isActive: true },
        include: {
          items: {
            where: { isActive: true },
            orderBy: [{ order: 'asc' }, { createdAt: 'asc' }],
          },
        },
        orderBy: [{ order: 'asc' }, { createdAt: 'asc' }],
      }),
    ]);
    const shown = groups.filter((g) => g.items.length > 0);
    return {
      ...page,
      updatedAt: this.lastChange(shown),
      groups: shown.map((g) => this.groupView(g)),
    };
  }

  /** Everything, hidden groups and items included. */
  async adminView() {
    const [page, groups] = await Promise.all([
      this.page(),
      this.prisma.goldPriceGroup.findMany({
        include: {
          items: { orderBy: [{ order: 'asc' }, { createdAt: 'asc' }] },
        },
        orderBy: [{ order: 'asc' }, { createdAt: 'asc' }],
      }),
    ]);
    return {
      ...page,
      updatedAt: this.lastChange(groups),
      groups: groups.map((g) => this.groupView(g)),
    };
  }

  async updatePage(dto: GoldPageDto) {
    const ops: Prisma.PrismaPromise<unknown>[] = [];
    const set = (key: string, value: string) =>
      ops.push(
        this.prisma.appSetting.upsert({
          where: { key },
          update: { value },
          create: { key, value },
        }),
      );
    const before = await this.page();
    if (dto.imageUrl !== undefined) set(KEYS.image, dto.imageUrl);
    if (dto.currency !== undefined)
      set(KEYS.currency, dto.currency || DEFAULT_CURRENCY);
    await this.prisma.$transaction(ops);
    if (dto.imageUrl !== undefined && before.imageUrl !== dto.imageUrl) {
      await this.removeImagesIfUnused([before.imageUrl]);
    }
    this.changed();
    return this.adminView();
  }

  async uploadImage(file?: { buffer: Buffer }) {
    const kind = detectImage(file?.buffer);
    if (!file || !kind)
      throw new UnprocessableEntityException(
        'Upload a JPEG, PNG or WebP picture.',
      );
    const name = await saveImage(goldImagesDir(), file.buffer, kind);
    return { url: `/uploads/gold/${name}` };
  }

  async createGroup(dto: CreateGroupDto) {
    const last = await this.prisma.goldPriceGroup.aggregate({
      _max: { order: true },
    });
    await this.prisma.goldPriceGroup.create({
      data: { ...dto, order: (last._max.order ?? -1) + 1 },
    });
    this.changed();
    return this.adminView();
  }

  async updateGroup(id: string, dto: UpdateGroupDto) {
    await this.mustFindGroup(id);
    await this.prisma.goldPriceGroup.update({ where: { id }, data: dto });
    this.changed();
    return this.adminView();
  }

  /** Deletes the group and its prices, and their pictures. */
  async deleteGroup(id: string) {
    await this.mustFindGroup(id);
    // The database removes the items with the group: note their pictures first.
    const items = await this.prisma.goldPriceItem.findMany({
      where: { groupId: id },
      select: { imageUrl: true },
    });
    await this.prisma.goldPriceGroup.delete({ where: { id } });
    await this.removeImagesIfUnused(items.map((i) => i.imageUrl));
    this.changed();
    return this.adminView();
  }

  async createItem(groupId: string, dto: CreateItemDto) {
    await this.mustFindGroup(groupId);
    const last = await this.prisma.goldPriceItem.aggregate({
      where: { groupId },
      _max: { order: true },
    });
    await this.prisma.goldPriceItem.create({
      data: { ...dto, groupId, order: (last._max.order ?? -1) + 1 },
    });
    this.changed();
    return this.adminView();
  }

  async updateItem(id: string, dto: UpdateItemDto) {
    const item = await this.prisma.goldPriceItem.findUnique({ where: { id } });
    if (!item) throw new NotFoundException('Price not found');
    const data: Prisma.GoldPriceItemUncheckedUpdateInput = { ...dto };
    if (dto.groupId && dto.groupId !== item.groupId) {
      await this.mustFindGroup(dto.groupId);
      const last = await this.prisma.goldPriceItem.aggregate({
        where: { groupId: dto.groupId },
        _max: { order: true },
      });
      data.order = (last._max.order ?? -1) + 1;
    }
    const oldImage = item.imageUrl;
    await this.prisma.goldPriceItem.update({ where: { id }, data });
    if (dto.imageUrl !== undefined && dto.imageUrl !== oldImage) {
      await this.removeImagesIfUnused([oldImage]);
    }
    this.changed();
    return this.adminView();
  }

  async deleteItem(id: string) {
    const item = await this.prisma.goldPriceItem.findUnique({ where: { id } });
    if (!item) throw new NotFoundException('Price not found');
    await this.prisma.goldPriceItem.delete({ where: { id } });
    await this.removeImagesIfUnused([item.imageUrl]);
    this.changed();
    return this.adminView();
  }

  async reorderGroups(ids: string[]) {
    await this.prisma.$transaction(
      ids.map((id, order) =>
        this.prisma.goldPriceGroup.updateMany({
          where: { id },
          data: { order },
        }),
      ),
    );
    this.changed();
    return this.adminView();
  }

  async reorderItems(groupId: string, ids: string[]) {
    await this.prisma.$transaction(
      ids.map((id, order) =>
        this.prisma.goldPriceItem.updateMany({
          where: { id, groupId },
          data: { order },
        }),
      ),
    );
    this.changed();
    return this.adminView();
  }

  /** Many prices at once, from the admin's "save prices" button. */
  async updatePrices(dto: PricesDto) {
    await this.prisma.$transaction(
      dto.prices.map((p) =>
        this.prisma.goldPriceItem.updateMany({
          where: { id: p.id },
          data: { price: p.price },
        }),
      ),
    );
    this.changed();
    return this.adminView();
  }

  // ── helpers ──

  private async page() {
    const rows = await this.prisma.appSetting.findMany({
      where: { key: { in: Object.values(KEYS) } },
    });
    const get = (key: string) => rows.find((r) => r.key === key)?.value ?? '';
    return {
      imageUrl: get(KEYS.image) || null,
      currency: get(KEYS.currency) || DEFAULT_CURRENCY,
    };
  }

  private lastChange(groups: GroupWithItems[]): Date | null {
    let last: Date | null = null;
    for (const g of groups) {
      for (const d of [g.updatedAt, ...g.items.map((i) => i.updatedAt)]) {
        if (!last || d > last) last = d;
      }
    }
    return last;
  }

  private groupView(g: GroupWithItems) {
    return {
      id: g.id,
      nameEn: g.nameEn,
      nameAr: g.nameAr,
      nameCkb: g.nameCkb,
      unit: g.unit,
      isActive: g.isActive,
      order: g.order,
      items: g.items.map((i) => ({
        id: i.id,
        nameEn: i.nameEn,
        nameAr: i.nameAr,
        nameCkb: i.nameCkb,
        price: Number(i.price),
        imageUrl: i.imageUrl,
        isActive: i.isActive,
        order: i.order,
        updatedAt: i.updatedAt,
      })),
    };
  }

  private async mustFindGroup(id: string) {
    const group = await this.prisma.goldPriceGroup.findUnique({
      where: { id },
    });
    if (!group) throw new NotFoundException('Group not found');
    return group;
  }

  /** Deletes picture files that neither the page header nor any price uses any more. */
  private async removeImagesIfUnused(urls: (string | null | undefined)[]) {
    const candidates = [...new Set(urls.filter((u): u is string => !!u))];
    if (candidates.length === 0) return;
    const [header, used] = await Promise.all([
      this.page().then((p) => p.imageUrl),
      this.prisma.goldPriceItem.findMany({
        where: { imageUrl: { in: candidates } },
        select: { imageUrl: true },
      }),
    ]);
    const keep = new Set<string | null>([
      header,
      ...used.map((u) => u.imageUrl),
    ]);
    for (const url of candidates) {
      if (keep.has(url)) continue;
      const name = url.split('/').pop();
      if (!isStoredName(name)) continue;
      await fs.unlink(join(goldImagesDir(), name)).catch(() => undefined);
    }
  }

  /** Open apps reload the page. */
  private changed() {
    this.ws.broadcastToAll('gold:updated', { at: new Date().toISOString() });
  }
}
