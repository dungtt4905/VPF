import { Transform } from 'class-transformer';
import { IsEmail, IsString, MinLength, IsOptional, IsNotEmpty, ValidateIf } from 'class-validator';

// Email không phân biệt hoa/thường: chuẩn hóa trước khi kiểm tra và lưu
const normalizeEmail = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim().toLowerCase() : value);

export class RegisterDto {
  @Transform(normalizeEmail)
  @IsEmail()
  email!: string;

  @IsString()
  @MinLength(6)
  password!: string;

  @IsOptional()
  @IsString()
  name?: string;

  @IsOptional()
  @IsString()
  phoneNumber?: string;
}

export class LoginDto {
  @Transform(normalizeEmail)
  @IsEmail()
  email!: string;

  @IsString()
  password!: string;
}

export class RefreshDto {
  @IsString()
  @IsNotEmpty()
  refreshToken!: string;
}

export class UpdateAvatarDto {
  /** URL ảnh đại diện; null để xóa ảnh. */
  @ValidateIf((o) => o.avatarUrl !== null)
  @IsString()
  @IsNotEmpty()
  avatarUrl!: string | null;
}
