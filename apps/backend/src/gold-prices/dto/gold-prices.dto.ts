import { PartialType } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import {
  ArrayMaxSize,
  IsArray,
  IsBoolean,
  IsIn,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  IsUUID,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateNested,
} from 'class-validator';

import { FORMULA_MAX_LENGTH, METAL_PAIRS } from '../../common/price-formula';
import type { MetalPair } from '../../common/price-formula';

export const PRICE_MODES = ['FIXED', 'FORMULA'] as const;
export type PriceMode = (typeof PRICE_MODES)[number];

/** What a product's price can be in. */
export const ITEM_CURRENCIES = ['USD', 'IQD'] as const;
export type ItemCurrency = (typeof ITEM_CURRENCIES)[number];

/** As long as the columns `note_en`, `note_ar` and `note_ckb`. */
const NOTE_MAX_LENGTH = 300;

export const GOLD_UNITS = ['GRAM', 'MITHQAL', 'OUNCE', 'KG', 'PIECE'] as const;

const trim = ({ value }: { value: unknown }) =>
  typeof value === 'string' ? value.trim() : value;
const emptyToNull = ({ value }: { value: unknown }) => {
  if (typeof value !== 'string') return value;
  const v = value.trim();
  return v === '' ? null : v;
};

export class CreateGroupDto {
  @Transform(trim)
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  nameEn: string;

  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(100)
  nameAr?: string | null;

  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(100)
  nameCkb?: string | null;

  @IsOptional()
  @IsIn(GOLD_UNITS)
  unit?: (typeof GOLD_UNITS)[number];

  @IsOptional()
  @IsBoolean()
  isActive?: boolean;
}

export class UpdateGroupDto extends PartialType(CreateGroupDto) {}

/** A picture stored by POST /gold-prices/image. */
const GOLD_IMAGE = /^\/uploads\/gold\/[0-9a-f-]{36}\.(jpg|png|webp)$/;

export class CreateItemDto {
  @Transform(trim)
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  nameEn: string;

  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(100)
  nameAr?: string | null;

  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(100)
  nameCkb?: string | null;

  /**
   * FIXED (the default): `price` as typed. FORMULA: `formula` applied to the live quote of
   * `pair`. The service checks that the item ends up with what its mode needs.
   */
  @IsOptional()
  @IsIn(PRICE_MODES)
  priceMode?: PriceMode;

  /** The fixed price. A formula item has none of its own. */
  @IsOptional()
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(1_000_000_000)
  price?: number;

  @Transform(emptyToNull)
  @IsOptional()
  @IsIn(METAL_PAIRS)
  pair?: MetalPair | null;

  /** Numbers, ask, bid, + - * / and parentheses, e.g. ask*32.154/24*21/200. */
  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(FORMULA_MAX_LENGTH)
  formula?: string | null;

  /** What the price, typed or from the formula, is in. Null or missing: the page's currency. */
  @IsOptional()
  @IsIn(ITEM_CURRENCIES)
  currency?: ItemCurrency | null;

  /** Text shown under the product; empty or null removes it. */
  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(NOTE_MAX_LENGTH)
  noteEn?: string | null;

  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(NOTE_MAX_LENGTH)
  noteAr?: string | null;

  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @MaxLength(NOTE_MAX_LENGTH)
  noteCkb?: string | null;

  /** Product picture from POST /gold-prices/image; empty or null removes it. */
  @Transform(emptyToNull)
  @IsOptional()
  @IsString()
  @Matches(GOLD_IMAGE)
  imageUrl?: string | null;

  @IsOptional()
  @IsBoolean()
  isActive?: boolean;
}

export class UpdateItemDto extends PartialType(CreateItemDto) {
  /** Move the item to another group. */
  @IsOptional()
  @IsUUID()
  groupId?: string;
}

export class OrderDto {
  @IsArray()
  @ArrayMaxSize(500)
  @IsUUID('all', { each: true })
  ids: string[];
}

export class PriceChangeDto {
  @IsUUID()
  id: string;

  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(1_000_000_000)
  price: number;
}

export class PricesDto {
  @IsArray()
  @ArrayMaxSize(500)
  @ValidateNested({ each: true })
  @Type(() => PriceChangeDto)
  prices: PriceChangeDto[];
}

export class GoldPageDto {
  /** An image uploaded through POST /gold-prices/image, or empty for none. */
  @IsOptional()
  @IsString()
  @Matches(/^(|\/uploads\/gold\/[0-9a-f-]{36}\.(jpg|png|webp))$/)
  imageUrl?: string;

  /** Shown after the prices of items without a currency of their own, e.g. IQD or $. */
  @IsOptional()
  @Transform(trim)
  @IsString()
  @MaxLength(10)
  currency?: string;
}
