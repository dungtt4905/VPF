import { test } from 'node:test';
import assert from 'node:assert/strict';
import { SYSTEM_CATEGORIES, seedSystemCategories } from './system-categories';

test('seed: 12 danh mục, id duy nhất, cha đứng trước con', async () => {
  assert.equal(SYSTEM_CATEGORIES.length, 12);
  const seen = new Set<string>();
  for (const c of SYSTEM_CATEGORIES) {
    assert.ok(!c.parentId || seen.has(c.parentId), `${c.name}: cha phải đứng trước`);
    assert.ok(!seen.has(c.id));
    seen.add(c.id);
  }
});

test('seed: tạo userId null, isPredefined true, bỏ qua bản đã có', async () => {
  let args: any;
  await seedSystemCategories({ category: { createMany: async (a) => void (args = a) } });
  assert.equal(args.skipDuplicates, true);
  assert.ok(args.data.every((d: any) => d.userId === null && d.isPredefined === true));
});
