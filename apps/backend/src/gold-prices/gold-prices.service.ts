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
import { MetalPair, parseFormula, PriceFormula } from '../common/price-formula';
import { ExchangeRateService } from '../exchange-rate/exchange-rate.service';
import { GoldLiveService, PAGE_CURRENCY } from './gold-live.service';
import {
  CreateGroupDto,
  CreateItemDto,
  GoldPageDto,
  PricesDto,
  UpdateGroupDto,
  PriceMode,
  UpdateItemDto,
} from './dto/gold-prices.dto';

const KEYS = {
  image: 'gold_page_image',
  currency: PAGE_CURRENCY.key,
} as const;
const DEFAULT_CURRENCY = PAGE_CURRENCY.default;

type GroupWithItems = GoldPriceGroup & { items: GoldPriceItem[] };
type Pricing = Pick<UpdateItemDto, 'priceMode' | 'price' | 'pair' | 'formula'>;

const isFormula = (item: GoldPriceItem) => item.priceMode === 'FORMULA';

/** Gold prices, typed in or following the market by a formula, in groups under one picture. */
@Injectable()
export class GoldPricesService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly ws: WsGateway,
    private readonly live: GoldLiveService,
    private readonly rates: ExchangeRateService,
  ) {}

  /**
   * What the app shows: active groups with their active items. Never the formulas: they
   * would tell customers the shop's margin.
   */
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
    const shown = groups
      // A formula that has not given a price yet has nothing to show.
      .map((g) => ({
        ...g,
        items: g.items.filter((i) => !isFormula(i) || this.priceOf(i) > 0),
      }))
      .filter((g) => g.items.length > 0);
    const changedAt = this.lastChange(shown);
    const liveAt = this.live.liveAt();
    return {
      ...page,
      usdToIqd: this.rates.usdToIqd,
      updatedAt:
        liveAt && (!changedAt || liveAt > changedAt) ? liveAt : changedAt,
      groups: shown.map((g) =>
        this.groupView(g, (i) => this.publicItem(i, page.currency)),
      ),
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
      groups: groups.map((g) =>
        this.groupView(g, (i) => ({
          ...this.publicItem(i, page.currency),
          priceMode: i.priceMode as PriceMode,
          pair: i.pair as MetalPair | null,
          formula: i.formula,
        })),
      ),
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
    await this.changed();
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
    await this.changed();
    return this.adminView();
  }

  async updateGroup(id: string, dto: UpdateGroupDto) {
    await this.mustFindGroup(id);
    await this.prisma.goldPriceGroup.update({ where: { id }, data: dto });
    await this.changed();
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
    await this.changed();
    return this.adminView();
  }

  async createItem(groupId: string, dto: CreateItemDto) {
    await this.mustFindGroup(groupId);
    const pricing = this.newPricing(dto);
    const last = await this.prisma.goldPriceItem.aggregate({
      where: { groupId },
      _max: { order: true },
    });
    await this.prisma.goldPriceItem.create({
      data: {
        nameEn: dto.nameEn,
        nameAr: dto.nameAr,
        nameCkb: dto.nameCkb,
        currency: dto.currency,
        noteEn: dto.noteEn,
        noteAr: dto.noteAr,
        noteCkb: dto.noteCkb,
        imageUrl: dto.imageUrl,
        isActive: dto.isActive ?? undefined,
        ...pricing,
        groupId,
        order: (last._max.order ?? -1) + 1,
      },
    });
    await this.changed();
    return this.adminView();
  }

  async updateItem(id: string, dto: UpdateItemDto) {
    const item = await this.prisma.goldPriceItem.findUnique({ where: { id } });
    if (!item) throw new NotFoundException('Price not found');
    const { priceMode, price, pair, formula, ...rest } = dto;
    const data: Prisma.GoldPriceItemUncheckedUpdateInput = {
      ...rest,
      ...this.changedPricing(item, { priceMode, price, pair, formula }),
    };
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
    await this.changed();
    return this.adminView();
  }

  async deleteItem(id: string) {
    const item = await this.prisma.goldPriceItem.findUnique({ where: { id } });
    if (!item) throw new NotFoundException('Price not found');
    await this.prisma.goldPriceItem.delete({ where: { id } });
    await this.removeImagesIfUnused([item.imageUrl]);
    await this.changed();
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
    await this.changed();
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
    await this.changed();
    return this.adminView();
  }

  /** Many fixed prices at once, from the admin's "save prices" button. Formula prices are left as they are. */
  async updatePrices(dto: PricesDto) {
    await this.prisma.$transaction(
      dto.prices.map((p) =>
        this.prisma.goldPriceItem.updateMany({
          where: { id: p.id, priceMode: 'FIXED' },
          data: { price: p.price },
        }),
      ),
    );
    await this.changed();
    return this.adminView();
  }

  // ── helpers ──

  /** The pricing of a new item. */
  private newPricing(dto: Pricing) {
    if (dto.priceMode === 'FORMULA') {
      const { pair, formula, price } = this.formulaPricing(dto.pair, dto.formula);
      // 0 means "no price yet": the app does not show the item until there is one.
      return { priceMode: 'FORMULA', pair, formula, price: price ?? 0 };
    }
    if (dto.price == null)
      throw new UnprocessableEntityException('Enter a price.');
    return { priceMode: 'FIXED', price: dto.price };
  }

  /** The pricing columns a change writes, checked together with what the item already has. */
  private changedPricing(
    item: GoldPriceItem,
    dto: Pricing,
  ): Prisma.GoldPriceItemUncheckedUpdateInput {
    if (Object.values(dto).every((v) => v === undefined)) return {};
    const mode = dto.priceMode ?? (item.priceMode as PriceMode);

    if (mode === 'FIXED') {
      if (dto.price == null && isFormula(item) && !(this.priceOf(item) > 0))
        throw new UnprocessableEntityException('Enter a price.');
      // Without a typed price, one that followed the market stops where it is. The formula
      // stays on the item, so the admin can switch back to it.
      return { priceMode: 'FIXED', price: dto.price ?? this.priceOf(item) };
    }

    if (dto.price != null && dto.priceMode == null)
      throw new UnprocessableEntityException(
        'This price follows a formula. Make it a fixed price to type one.',
      );
    const next = this.formulaPricing(
      dto.pair === undefined ? item.pair : dto.pair,
      dto.formula === undefined ? item.formula : dto.formula,
    );
    return {
      priceMode: 'FORMULA',
      pair: next.pair,
      formula: next.formula,
      // Without a live quote the old price stays until the formula gives one.
      price: next.price ?? this.priceOf(item),
    };
  }

  /** Checks a pair and formula, and works out the price at the last quote (null without one). */
  private formulaPricing(
    pair: string | null | undefined,
    formula: string | null | undefined,
  ) {
    if (!pair)
      throw new UnprocessableEntityException('Choose gold or silver.');
    let parsed: PriceFormula;
    try {
      parsed = parseFormula(formula ?? '');
    } catch (err) {
      throw new UnprocessableEntityException((err as Error).message);
    }
    if (!parsed.usesPrice)
      throw new UnprocessableEntityException(
        'Use ask or bid in the formula, or make it a fixed price.',
      );
    const price = this.live.priceNow(pair as MetalPair, parsed);
    if (price === null)
      throw new UnprocessableEntityException(
        'The formula does not give a price above 0 at the current market price.',
      );
    return { pair, formula: formula!, price: price ?? null };
  }

  /** The typed price, or the live one of a formula item (the stored one until there is a quote). */
  private priceOf(item: GoldPriceItem): number {
    const live = isFormula(item) ? this.live.priceOf(item.id) : undefined;
    return live ?? Number(item.price);
  }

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

  private groupView<T>(g: GroupWithItems, itemView: (i: GoldPriceItem) => T) {
    return {
      id: g.id,
      nameEn: g.nameEn,
      nameAr: g.nameAr,
      nameCkb: g.nameCkb,
      unit: g.unit,
      isActive: g.isActive,
      order: g.order,
      items: g.items.map(itemView),
    };
  }

  private publicItem(i: GoldPriceItem, pageCurrency: string) {
    const price = this.priceOf(i);
    const currency = i.currency ?? pageCurrency;
    return {
      id: i.id,
      nameEn: i.nameEn,
      nameAr: i.nameAr,
      nameCkb: i.nameCkb,
      price,
      currency,
      ...this.rates.both(price, currency),
      noteEn: i.noteEn,
      noteAr: i.noteAr,
      noteCkb: i.noteCkb,
      /** Following the market right now; `gold:prices` then streams it. */
      isLive: isFormula(i) && this.live.isLive(i.id),
      imageUrl: i.imageUrl,
      isActive: i.isActive,
      order: i.order,
      updatedAt: i.updatedAt,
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

  /** The formulas are read again, then open apps reload the page. */
  private async changed() {
    await this.live.reload();
    this.ws.broadcastToAll('gold:updated', { at: new Date().toISOString() });
  }
}
