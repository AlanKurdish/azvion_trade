import { Injectable, NotFoundException, BadRequestException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { MetatraderService } from '../metatrader/metatrader.service';
import { CreateSymbolDto } from './dto/create-symbol.dto';
import { UpdateSymbolDto } from './dto/update-symbol.dto';
import { isMetalPair, parseFormula, tidyFormula } from '../common/price-formula';

@Injectable()
export class SymbolsService {
  constructor(
    private prisma: PrismaService,
    private mtService: MetatraderService,
  ) {}

  /**
   * The formula to store, after saying what is wrong with it before it can price anything. Only
   * for a new or changed one: symbols saved before this check keep working, and can still be edited.
   */
  private checkedFormula(formula: string | null | undefined) {
    if (!formula) return formula;
    try {
      parseFormula(formula);
    } catch (err) {
      throw new BadRequestException((err as Error).message);
    }
    return tidyFormula(formula);
  }

  /** Refuses to compare a pair with itself or with one that does not exist. */
  private async checkCompareWith(compareWith: string | null | undefined, id?: string) {
    if (!compareWith || isMetalPair(compareWith)) return;
    if (compareWith === id) throw new BadRequestException('Choose another pair to compare with, not the pair itself.');
    const other = await this.prisma.symbol.findUnique({ where: { id: compareWith } });
    if (!other || other.isDeleted) throw new BadRequestException('The pair to compare with does not exist any more.');
  }

  async create(dto: CreateSymbolDto) {
    const formula = this.checkedFormula(dto.formula);
    await this.checkCompareWith(dto.compareWith);
    const symbol = await this.prisma.symbol.create({ data: { ...dto, formula } });
    // Re-subscribe so new symbol gets price streaming + refresh formula cache
    await this.mtService.subscribeToTradableSymbols();
    await this.mtService.refreshFormulaCache();
    return symbol;
  }

  /** With `compare`: what the price shown under the pair is of. The price itself is streamed. */
  async findAllTradable() {
    const symbols = await this.prisma.symbol.findMany({
      where: { isTradable: true, isDeleted: false },
      orderBy: { name: 'asc' },
      include: { category: true },
    });
    const ids = symbols.map((s) => s.compareWith).filter((c): c is string => !!c && !isMetalPair(c));
    const others = ids.length
      ? await this.prisma.symbol.findMany({ where: { id: { in: ids }, isDeleted: false } })
      : [];
    return symbols.map((s) => {
      if (isMetalPair(s.compareWith))
        return { ...s, compare: { metal: s.compareWith, displayName: null, amountLabel: null } };
      const other = others.find((o) => o.id === s.compareWith);
      return {
        ...s,
        compare: other ? { metal: null, displayName: other.displayName, amountLabel: other.amountLabel ?? null } : null,
      };
    });
  }

  async findAll() {
    return this.prisma.symbol.findMany({
      where: { isDeleted: false },
      orderBy: { name: 'asc' },
      include: { category: true },
    });
  }

  async findOne(id: string) {
    const symbol = await this.prisma.symbol.findUnique({ where: { id } });
    if (!symbol) throw new NotFoundException('Symbol not found');
    return symbol;
  }

  async update(id: string, dto: UpdateSymbolDto) {
    const before = await this.findOne(id);
    const data = { ...dto };
    if (dto.formula?.trim() !== before.formula?.trim())
      data.formula = this.checkedFormula(dto.formula);
    await this.checkCompareWith(dto.compareWith, id);
    const symbol = await this.prisma.symbol.update({ where: { id }, data });
    // Re-subscribe in case isTradable changed + refresh formula cache
    await this.mtService.subscribeToTradableSymbols();
    await this.mtService.refreshFormulaCache();
    return symbol;
  }

  async remove(id: string) {
    await this.findOne(id);

    // Block if there are OPEN trades linked
    const openTradeCount = await this.prisma.trade.count({
      where: { symbolId: id, status: 'OPEN' },
    });
    if (openTradeCount > 0) {
      throw new BadRequestException(
        `Cannot delete symbol: ${openTradeCount} open trade(s) are linked to it. Close them first.`,
      );
    }

    // Soft delete — hide from trading but keep for trade history
    await this.prisma.$transaction([
      this.prisma.symbol.update({
        where: { id },
        data: { isTradable: false, isDeleted: true },
      }),
      // Nor is it shown under other pairs any more.
      this.prisma.symbol.updateMany({
        where: { compareWith: id },
        data: { compareWith: null },
      }),
    ]);
    await this.mtService.refreshFormulaCache();
    return { message: 'Symbol deleted' };
  }
}
