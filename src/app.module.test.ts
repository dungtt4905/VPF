import 'reflect-metadata';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { APP_GUARD } from '@nestjs/core';
import { ThrottlerGuard } from '@nestjs/throttler';
import { AppModule } from './app.module';

test('D1-1: ThrottlerGuard được đăng ký toàn cục cho mọi route', () => {
  const providers: any[] = Reflect.getMetadata('providers', AppModule);
  assert.ok(providers.some((p) => p?.provide === APP_GUARD && p.useClass === ThrottlerGuard));
});
