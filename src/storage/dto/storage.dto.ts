import { IsIn, IsNotEmpty, IsString } from 'class-validator';

// Chỉ nhận ảnh; giá trị là đuôi file dùng cho key trên kho (không lấy đuôi từ tên file do client gửi).
export const IMAGE_EXTENSIONS: Record<string, string> = {
  'image/jpeg': '.jpg',
  'image/png': '.png',
  'image/webp': '.webp',
  'image/heic': '.heic',
};

export class PresignedUrlDto {
  @IsString()
  @IsNotEmpty()
  fileName!: string;

  @IsIn(Object.keys(IMAGE_EXTENSIONS))
  contentType!: string;
}
