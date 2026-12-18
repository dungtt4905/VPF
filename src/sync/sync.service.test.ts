import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SyncService, clampUpdatedAt } from './sync.service';
import { makeFakeDb } from './fake-db';

const NOW = new Date().toISOString();
const cat = (o: Record<string, unknown>) => ({ name: 'x', type: 'EXPENSE', createdAt: NOW, updatedAt: NOW, ...o });

test('6-1: client không tạo được danh mục hệ thống bằng isPredefined', async () => {
  const { db, tables } = makeFakeDb();
  const svc = new SyncService(db as any);
  await svc.push('u1', { categories: [cat({ id: 'c1', isPredefined: true, userId: null })] } as any);

  assert.equal(tables['category']![0]!.userId, 'u1');
  assert.notEqual(tables['category']![0]!.isPredefined, true);
});

test('6-1: không ghi đè được danh mục hệ thống đã có', async () => {
  const { db, tables } = makeFakeDb({
    category: [{ id: 'sys', userId: null, isPredefined: true, name: 'Ăn uống', updatedAt: new Date(NOW) }],
  });
  const svc = new SyncService(db as any);
  await svc.push('u1', { categories: [cat({ id: 'sys', name: 'hack', updatedAt: '2999-01-01T00:00:00Z' })] } as any);

  assert.equal(tables['category']![0]!.name, 'Ăn uống');
});

test('6-3: updatedAt ở tương lai bị kẹp, lần sửa hợp lệ sau đó vẫn thắng', async () => {
  const { db, tables } = makeFakeDb();
  const svc = new SyncService(db as any);
  await svc.push('u1', { categories: [cat({ id: 'c1', name: 'a', updatedAt: '2099-01-01T00:00:00Z' })] } as any);
  assert.ok(tables['category']![0]!.updatedAt.getTime() < Date.now() + 10 * 60_000);

  const later = new Date(Date.now() + 60_000).toISOString(); // sửa hợp lệ, mới hơn bản đã lưu
  await svc.push('u1', { categories: [cat({ id: 'c1', name: 'b', updatedAt: later })] } as any);
  assert.equal(tables['category']![0]!.name, 'b');
});

test('6-3: clampUpdatedAt giữ nguyên giờ hợp lệ, kẹp giờ tương lai và giá trị rác', () => {
  const now = Date.parse('2026-12-18T00:00:00Z');
  assert.equal(clampUpdatedAt('2026-12-17T00:00:00Z', now).toISOString(), '2026-12-17T00:00:00.000Z');
  assert.equal(clampUpdatedAt('2026-12-18T00:04:00Z', now).toISOString(), '2026-12-18T00:04:00.000Z'); // trong sai số 5 phút
  assert.equal(clampUpdatedAt('2099-01-01T00:00:00Z', now).getTime(), now);
  assert.equal(clampUpdatedAt('không phải ngày', now).getTime(), now);
  assert.equal(clampUpdatedAt(undefined, now).getTime(), now);
});
