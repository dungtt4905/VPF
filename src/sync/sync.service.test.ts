import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SyncService } from './sync.service';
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
