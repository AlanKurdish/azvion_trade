import { Transform, Type } from 'class-transformer';
import {
  IsBoolean,
  IsIn,
  IsInt,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
} from 'class-validator';
import { WalletRequestStatus, WalletRequestType } from '@prisma/client';
import { ADMIN_STATUSES, MAX_AMOUNT, MIN_AMOUNT } from '../wallet.rules';

const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);
/** Empty strings from forms count as "not given". */
const emptyToUndefined = ({ value }: { value: unknown }) => {
  if (typeof value !== 'string') return value;
  const v = value.trim();
  return v === '' ? undefined : v;
};

/** Multipart form fields: `amount` arrives as a string. */
export class CreateDepositDto {
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(MIN_AMOUNT)
  @Max(MAX_AMOUNT)
  amount: number;

  @Transform(emptyToUndefined)
  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}

export class CreateWithdrawalDto {
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(MIN_AMOUNT)
  @Max(MAX_AMOUNT)
  amount: number;

  /** The FIB number or account the money should go to. */
  @Transform(trim)
  @IsString()
  @IsNotEmpty()
  @MaxLength(50)
  payoutAccount: string;

  @Transform(emptyToUndefined)
  @IsOptional()
  @IsString()
  @MaxLength(100)
  payoutName?: string;

  @Transform(emptyToUndefined)
  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}

export class AdminSetStatusDto {
  @IsIn(ADMIN_STATUSES)
  status: WalletRequestStatus;

  /** The settled amount; leave out to keep the current one. */
  @IsOptional()
  @Type(() => Number)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  @Max(MAX_AMOUNT)
  amount?: number;

  /** Shown to the user. An empty string clears it. */
  @IsOptional()
  @Transform(trim)
  @IsString()
  @MaxLength(500)
  adminNote?: string;

  /** Go ahead even if the user's balance ends up below zero. */
  @IsOptional()
  @IsBoolean()
  allowNegative?: boolean;

  /** The version the admin was looking at; a newer one is refused. */
  @IsOptional()
  @IsInt()
  version?: number;
}

export class AdminListQueryDto {
  @IsOptional()
  @IsIn(['DEPOSIT', 'WITHDRAWAL'])
  type?: WalletRequestType;

  @IsOptional()
  @IsIn(['PENDING', 'APPROVED', 'DECLINED', 'CANCELLED'])
  status?: WalletRequestStatus;

  @Transform(emptyToUndefined)
  @IsOptional()
  @IsString()
  @MaxLength(50)
  search?: string;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  page?: number;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(100)
  limit?: number;
}

export class PageQueryDto {
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  page?: number;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(100)
  limit?: number;
}

export class FibSettingsDto {
  @Transform(trim)
  @IsString()
  @MaxLength(50)
  account: string;

  @Transform(trim)
  @IsString()
  @MaxLength(100)
  name: string;

  @Transform(trim)
  @IsString()
  @MaxLength(500)
  note: string;

  @IsBoolean()
  depositsOpen: boolean;

  @IsBoolean()
  withdrawalsOpen: boolean;
}
