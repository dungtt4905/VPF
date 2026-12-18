import 'reflect-metadata';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { PresignedUrlDto } from './dto/storage.dto';
import { StorageService } from './storage.service';

const dto = (contentType: string) => plainToInstance(PresignedUrlDto, { fileName: 'a.jpg', contentType });

test('7-1: chỉ nhận contentType là ảnh', async () => {
  for (const ok of ['image/jpeg', 'image/png', 'image/webp', 'image/heic']) assert.equal((await validate(dto(ok))).length, 0, ok);
  for (const bad of ['text/html', 'application/octet-stream', 'image/svg+xml', 'image/*', '']) {
    assert.equal((await validate(dto(bad))).length, 1, bad);
  }
});

test('7-1: đuôi file của key lấy từ contentType, không lấy từ tên file do client gửi', async () => {
  Object.assign(process.env, {
    S3_BUCKET: 'b', S3_PUBLIC_BASE_URL: 'https://x.test/public/b', S3_ENDPOINT: 'https://x.test/s3',
    S3_REGION: 'r', S3_ACCESS_KEY: 'k', S3_SECRET_KEY: 's',
  });
  const { key, publicUrl, uploadUrl } = await new StorageService().generatePresignedUrl('image/png');
  assert.match(key, /^[0-9a-f-]{36}\.png$/);
  assert.equal(publicUrl, `https://x.test/public/b/${key}`);
  assert.ok(uploadUrl.includes(key));
});
