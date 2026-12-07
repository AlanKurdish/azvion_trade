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
  @Matches(/^\d{6}$/, { message: 'code must be 6 digits' })
  code: string;
}

export class PhoneRegisterDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(30)
  phone: string;

  @Transform(trim)
  @IsString()
  @MinLength(2)
  @MaxLength(100)
  name: string;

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
