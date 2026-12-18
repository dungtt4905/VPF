// DB giả trong bộ nhớ cho test: chỉ hỗ trợ những truy vấn mà SyncService đang dùng.
type Row = Record<string, any>;

function matches(row: Row, where: Row = {}): boolean {
  return Object.entries(where).every(([k, v]) => {
    if (k === 'OR') return (v as Row[]).some((w) => matches(row, w));
    if (v && typeof v === 'object' && !(v instanceof Date)) {
      if ('in' in v) return (v.in as unknown[]).includes(row[k]);
      if ('gt' in v) return row[k] > v.gt;
      if ('not' in v) return row[k] !== v.not;
    }
    return (row[k] ?? null) === v;
  });
}

export function makeFakeDb(seed: Record<string, Row[]> = {}) {
  const tables: Record<string, Row[]> = {};
  const txOptions: Row[] = []; // tùy chọn của mỗi lần gọi $transaction
  const table = (name: string) => (tables[name] ??= []);
  for (const [name, rows] of Object.entries(seed)) table(name).push(...rows.map((r) => ({ ...r })));

  const model = (name: string) => ({
    findMany: async ({ where }: { where?: Row } = {}) => table(name).filter((r) => matches(r, where)).map((r) => ({ ...r })),
    create: async ({ data }: { data: Row }) => {
      if (table(name).some((r) => r.id === data.id)) throw new Error(`duplicate id ${data.id}`);
      table(name).push({ ...data });
    },
    update: async ({ where, data }: { where: Row; data: Row }) => {
      Object.assign(table(name).find((r) => r.id === where.id)!, data);
    },
  });

  const db: Row = new Proxy({} as Row, { get: (t, name: string) => (name in t ? t[name] : model(name)) });
  db.$transaction = async (fn: (tx: Row) => Promise<unknown>, options: Row = {}) => (txOptions.push(options), fn(db));
  return { db, tables, txOptions };
}
