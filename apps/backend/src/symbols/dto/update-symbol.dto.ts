import {
  IsString,
  IsNumber,
  IsBoolean,
  IsOptional,
} from 'class-validator';
import { Transform, Type } from 'class-transformer';

export class UpdateSymbolDto {
  @IsString()
  @IsOptional()
  name?: string;

  @IsString()
  @IsOptional()
  displayName?: string;

  @Type(() => Number)
  @IsNumber()
  @IsOptional()
  lotSize?: number;

  @Type(() => Number)
  @IsNumber()
  @IsOptional()
  amount?: number;

  @IsString()
  @IsOptional()
  amountLabel?: string;

  /** Null or empty: no formula, the market price as it is. */
  @Transform(({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() || null : value))
  @IsString()
  @IsOptional()
  formula?: string | null;

  @Type(() => Number)
  @IsNumber()
  @IsOptional()
  commission?: number;

  @Type(() => Number)
  @IsNumber()
  @IsOptional()
  commissionUser?: number;

  @Type(() => Number)
  @IsNumber()
  @IsOptional()
  commissionShop?: number;

  @IsBoolean()
  @IsOptional()
  isTradable?: boolean;

  @IsBoolean()
  @IsOptional()
  isReadOnly?: boolean;

  @IsString()
  @IsOptional()
  categoryId?: string | null;

  /** The price shown under it: another pair's id, or XAUUSD / XAGUSD. Null or empty: none. */
  @Transform(({ value }: { value: unknown }) => (value === undefined ? value : value || null))
  @IsString()
  @IsOptional()
  compareWith?: string | null;
}
