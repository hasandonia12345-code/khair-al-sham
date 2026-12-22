import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from '../src/storage/db.js';
import { createProductRecord } from '../src/domain/products.js';
import { openShift } from '../src/domain/shifts.js';
import { addItemToCart, createSaleRecord } from '../src/domain/sales.js';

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

test('createMemoryStore returns default SYP and exchangeRate settings without priceRounding', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.getSettings(), {
    currency: 'ل.س',
    exchangeRate: 15000,
  });

  await store.saveSettings({ exchangeRate: 13500 });
  assert.deepEqual(await store.getSettings(), {
    currency: 'ل.س',
    exchangeRate: 13500,
  });
});

test('createMemoryStore persists shifts and sales records', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.listShifts(), []);
  assert.deepEqual(await store.listSales(), []);

  const shift = openShift('أحمد', []);
  await store.saveShift(shift);
  assert.equal((await store.listShifts()).length, 1);

  const p = createProductRecord({ name: 'سكر', barcode: '9001', price: 1, priceInputCurrency: 'usd' }, [], 15000);
  const sale = createSaleRecord({ cart: addItemToCart([], p, 15000), shift, paidSyp: '20000', exchangeRate: 15000 });
  await store.saveSale(sale);
  const savedSales = await store.listSales();
  assert.equal(savedSales.length, 1);
  assert.equal(savedSales[0].totalSyp, 15000);
});

test('createMemoryStore persists manual shortages CRUD', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.listShortages(), []);

  const item = { id: 'sh_1', name: 'محارم', note: 'كرتونة', status: 'pending', createdAt: new Date().toISOString() };
  await store.saveShortage(item);
  let list = await store.listShortages();
  assert.equal(list.length, 1);
  assert.equal(list[0].name, 'محارم');

  await store.saveShortage({ ...item, status: 'ordered' });
  list = await store.listShortages();
  assert.equal(list[0].status, 'ordered');

  await store.deleteShortage(item.id);
  assert.deepEqual(await store.listShortages(), []);
});

test('createMemoryStore persists customers and debtEntries CRUD', async () => {
  const store = createMemoryStore();
  assert.deepEqual(await store.listCustomers(), []);
  assert.deepEqual(await store.listDebtEntries(), []);

  const cust = { id: 'c_1', name: 'أبو علي', phone: '0933123456' };
  await store.saveCustomer(cust);
  assert.equal((await store.listCustomers()).length, 1);

  const entry = { id: 'de_1', customerId: 'c_1', type: 'debt', amountSyp: 25000 };
  await store.saveDebtEntry(entry);
  assert.equal((await store.listDebtEntries()).length, 1);

  await store.deleteDebtEntry('de_1');
  assert.deepEqual(await store.listDebtEntries(), []);

  await store.deleteCustomer('c_1');
  assert.deepEqual(await store.listCustomers(), []);
});
