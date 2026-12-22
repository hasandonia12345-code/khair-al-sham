import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from '../src/storage/db.js';
import { createProductRecord } from '../src/domain/products.js';

test('createMemoryStore handles product CRUD and batch updates', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.listProducts(), []);

  const p1 = createProductRecord({ name: 'حليب طازج', barcode: '5001', price: 12000 }, []);
  const p2 = createProductRecord({ name: 'لبن رائب', barcode: '5002', price: 9000 }, [p1]);

  await store.saveProduct(p1);
  await store.saveProduct(p2);

  let items = await store.listProducts();
  assert.equal(items.length, 2);

  const updatedP1 = { ...p1, price: 13500 };
  await store.saveProducts([updatedP1, { ...p2, price: 9500 }]);

  items = await store.listProducts();
  assert.equal(items.find((i) => i.id === p1.id).price, 13500);
  assert.equal(items.find((i) => i.id === p2.id).price, 9500);

  await store.deleteProduct(p1.id);
  items = await store.listProducts();
  assert.equal(items.length, 1);
  assert.equal(items[0].id, p2.id);
});

test('createMemoryStore returns default SYP settings and persists updates', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.getSettings(), { currency: 'ل.س' });

  await store.saveSettings({ currency: 'USD' });
  assert.deepEqual(await store.getSettings(), { currency: 'USD' });
});
