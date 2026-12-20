import { Transform, Type } from 'class-transformer';
import {
  IsIn,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
  registerDecorator,
  ValidateIf,
  ValidationArguments,
  ValidationOptions,
} from 'class-validator';

const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);

/** The field must equal another field of the same object. */
function MatchesField(field: string, options?: ValidationOptions) {
  return (object: object, propertyName: string) =>
    registerDecorator({
      name: 'matchesField',
      target: object.constructor,
      propertyName,
      constraints: [field],
      options,
      validator: {
        validate(value: unknown, args: ValidationArguments) {
          return value === (args.object as Record<string, unknown>)[args.constraints[0]];
        },
        defaultMessage: () => 'Passwords do not match',
      },
    });
}

export class RequestOtpDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(30)
  phone: string;

  /** Language of the SMS text. */
  @IsOptional()
  @IsIn(['en', 'ar', 'ckb'])
  language?: 'en' | 'ar' | 'ckb';
}

export class VerifyOtpDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(30)
  phone: string;

  @Transform(trim)
  @IsString()
  // 6 digits, or 4 to 6 for the test code (OTP_TEST_CODE).
  @Matches(/^\d{4,6}$/, { message: 'code must be 4 to 6 digits' })
  code: string;
}

/**
 * First and last name are checked whenever either is sent, or when no full
 * name is sent; a mixed payload is checked in full, never skipped.
 */
const usesSplitName = (o: PhoneRegisterDto) =>
  o.name === undefined || o.firstName !== undefined || o.lastName !== undefined;

export class PhoneRegisterDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(30)
  phone: string;

  /** First and last name, the two columns of the users table. */
  @ValidateIf(usesSplitName)
  @Transform(trim)
  @IsString()
  @MinLength(2)
  @MaxLength(100)
  firstName?: string;

  @ValidateIf(usesSplitName)
  @Transform(trim)
  @IsString()
  @MinLength(2)
  @MaxLength(100)
  lastName?: string;

  /** App 1.0.2 sends one full name instead; it is split at the first space. */
  @ValidateIf((o: PhoneRegisterDto) => o.name !== undefined || !usesSplitName(o))
  @Transform(trim)
  @IsString()
  @MinLength(2)
  @MaxLength(100)
  name?: string;

  @Transform(({ value }) => (typeof value === 'string' ? value.trim().toLowerCase() : value))
  @IsIn(['male', 'female'])
  gender: 'male' | 'female';

  @Type(() => Number)
  @IsInt()
  @Min(18, { message: 'You must be at least 18 years old' })
  @Max(100)
  age: number;

  @IsString()
  @MinLength(8)
  @MaxLength(72)
  password: string;

  @IsString()
  @MatchesField('password')
  passwordConfirmation: string;

  @IsOptional()
  @IsIn(['en', 'ar', 'ckb'])
  language?: 'en' | 'ar' | 'ckb';
}
