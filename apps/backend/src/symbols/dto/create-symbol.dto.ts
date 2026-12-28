import {
  IsString,
  IsNotEmpty,
  IsNumber,
  IsBoolean,
  IsOptional,
} from 'class-validator';
import { Transform, Type } from 'class-transformer';

export class CreateSymbolDto {
  @IsString()
  @IsNotEmpty()
  name: string;

  @IsString()
  @IsNotEmpty()
  displayName: string;

  @IsString()
  @IsNotEmpty()
  mtSymbol: string;

  @Type(() => Number)
  @IsNumber()
  lotSize: number;

  @Type(() => Number)
  @IsNumber()
  amount: number;

  @IsString()
  @IsOptional()
  amountLabel?: string;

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
  @Transform(({ value }: { value: unknown }) => value || null)
  @IsString()
  @IsOptional()
  compareWith?: string | null;
}
