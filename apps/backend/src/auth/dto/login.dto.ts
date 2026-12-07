import { IsString, IsNotEmpty, MaxLength } from 'class-validator';

export class LoginDto {
  /** A phone number in any common spelling, or a non-phone admin login. */
  @IsString()
  @IsNotEmpty()
  @MaxLength(30)
  phone: string;

  // No minimum length here: login only compares against the stored hash.
  // Length rules belong to signup and password changes.
  @IsString()
  @IsNotEmpty()
  @MaxLength(128)
  password: string;
}
