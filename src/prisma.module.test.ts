import 'reflect-metadata';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { AuthModule } from './auth/auth.module';
import { SyncModule } from './sync/sync.module';
import { AnalyticsModule } from './analytics/analytics.module';
import { AppModule } from './app.module';
import { PrismaModule } from './prisma.module';
import { PrismaService } from './prisma.service';

test('D3-1: chỉ PrismaModule cung cấp PrismaService, các module khác import nó', () => {
  const providers = (m: object): unknown[] => Reflect.getMetadata('providers', m) ?? [];
  const imports = (m: object): unknown[] => Reflect.getMetadata('imports', m) ?? [];

  assert.deepEqual(providers(PrismaModule), [PrismaService]);
  for (const m of [AppModule, AuthModule, SyncModule, AnalyticsModule]) {
    assert.ok(!providers(m).includes(PrismaService), `${m.name} không được tự tạo PrismaService`);
  }
  for (const m of [AuthModule, SyncModule, AnalyticsModule]) {
    assert.ok(imports(m).includes(PrismaModule), `${m.name} phải import PrismaModule`);
  }
});

test('D3-1: tắt app thì đóng kết nối DB', async () => {
  let closed = false;
  await PrismaService.prototype.onModuleDestroy.call({ $disconnect: async () => void (closed = true) } as PrismaService);
  assert.equal(closed, true);
});
