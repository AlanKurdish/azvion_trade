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

  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(1_000_000_000)
  price: number;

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

  /** Shown after every price, e.g. IQD or $. */
  @IsOptional()
  @Transform(trim)
  @IsString()
  @MaxLength(10)
  currency?: string;
}
