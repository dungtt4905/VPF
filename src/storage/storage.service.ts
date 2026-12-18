import { Injectable, InternalServerErrorException } from '@nestjs/common';
import { PutObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';
import { v4 as uuidv4 } from 'uuid';
import { IMAGE_EXTENSIONS } from './dto/storage.dto';

const URL_EXPIRES_IN_SECONDS = 5 * 60;

/**
 * Lưu ảnh trên Supabase Storage thông qua S3 API.
 * Giữ nguyên hợp đồng API: { uploadUrl, publicUrl, key }.
 * Client upload bằng PUT tới uploadUrl với header Content-Type trùng contentType đã gửi lên. Lưu ý: URL chỉ ký
 * header host, nên Content-Type KHÔNG nằm trong chữ ký; người cầm URL vẫn PUT được loại khác. Muốn chặn thật phải
 * giới hạn MIME ở bucket Supabase (xem luu_y_chinh_sua.md).
 */
@Injectable()
export class StorageService {
  private readonly bucket = this.requireEnv('S3_BUCKET');
  private readonly publicBaseUrl = this.requireEnv('S3_PUBLIC_BASE_URL').replace(/\/+$/, '');
  private readonly s3 = new S3Client({
    endpoint: this.requireEnv('S3_ENDPOINT'),
    region: this.requireEnv('S3_REGION'),
    forcePathStyle: true, // Supabase yêu cầu path-style
    // AWS SDK >= 3.729 mặc định gắn checksum CRC32 vào presigned URL, tính trên body rỗng
    // (x-amz-checksum-crc32=AAAAAA==). Client PUT ảnh thật -> checksum lệch -> Supabase từ chối.
    // Chỉ tính checksum khi API bắt buộc để URL không còn chứa checksum cố định.
    requestChecksumCalculation: 'WHEN_REQUIRED',
    responseChecksumValidation: 'WHEN_REQUIRED',
    credentials: {
      accessKeyId: this.requireEnv('S3_ACCESS_KEY'),
      secretAccessKey: this.requireEnv('S3_SECRET_KEY'),
    },
  });

  async generatePresignedUrl(contentType: string) {
    // Đuôi lấy từ contentType đã được kiểm (chỉ ảnh), không tin đuôi trong fileName
    const key = `${uuidv4()}${IMAGE_EXTENSIONS[contentType] ?? ''}`;

    const uploadUrl = await getSignedUrl(
      this.s3,
      new PutObjectCommand({ Bucket: this.bucket, Key: key, ContentType: contentType }),
      { expiresIn: URL_EXPIRES_IN_SECONDS },
    );

    return { uploadUrl, publicUrl: `${this.publicBaseUrl}/${key}`, key };
  }

  private requireEnv(name: string): string {
    const value = process.env[name]?.trim();
    if (!value) throw new InternalServerErrorException(`Missing environment variable ${name}`);
    return value;
  }
}
