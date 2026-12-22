import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from '../src/storage/db.js';
import { createProductRecord } from '../src/domain/products.js';

test('createMemoryStore handles product CRUD and batch updates', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.listProducts(), []);

  const p1 = createProductRecord({ name: 'حليب طازج', barcode: '5001', price: 1.2, priceInputCurrency: 'usd' }, [], 15000);
  const p2 = createProductRecord({ name: 'لبن رائب', barcode: '5002', price: 0.9, priceInputCurrency: 'usd' }, [p1], 15000);

  await store.saveProduct(p1);
  await store.saveProduct(p2);

  let items = await store.listProducts();
  assert.equal(items.length, 2);

  await store.saveProducts([
    { ...p1, priceUsd: 1.5 },
    { ...p2, priceUsd: 1.0 },
  ]);

  items = await store.listProducts();
  assert.equal(items.find((i) => i.id === p1.id).priceUsd, 1.5);
  assert.equal(items.find((i) => i.id === p2.id).priceUsd, 1.0);

  await store.deleteProduct(p1.id);
  items = await store.listProducts();
  assert.equal(items.length, 1);
  assert.equal(items[0].id, p2.id);
});

test('createMemoryStore returns default SYP, exchangeRate, and priceRounding settings and persists updates', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.getSettings(), {
    currency: 'ل.س',
    exchangeRate: 15000,
    priceRounding: 0,
  });

  await store.saveSettings({ exchangeRate: 13500, priceRounding: 500 });
  assert.deepEqual(await store.getSettings(), {
    currency: 'ل.س',
    exchangeRate: 13500,
    priceRounding: 500,
  });
});
