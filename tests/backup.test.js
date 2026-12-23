import test from 'node:test';
import assert from 'node:assert/strict';
import { createMemoryStore } from '../src/storage/db.js';
import {
  buildBackupPayload,
  parseBackupPayload,
  restoreBackupToStore,
} from '../src/domain/backup.js';

test('buildBackupPayload and parseBackupPayload validate schema and reject invalid JSON', () => {
  const payload = buildBackupPayload({
    settings: { currency: 'ل.س', exchangeRate: 14500 },
    products: [{ id: 'p1', name: 'سكر', priceUsd: 1 }],
    shifts: [{ id: 's1', workerName: 'أحمد', status: 'open' }],
    sales: [{ id: 'sl1', totalSyp: 14500 }],
    shortages: [{ id: 'sh1', name: 'أكياس', status: 'pending' }],
    customers: [{ id: 'c1', name: 'أبو علي' }],
    debtEntries: [{ id: 'd1', customerId: 'c1', type: 'debt', amountSyp: 10000 }],
  });

  assert.equal(payload.app, 'khair-al-sham');
  assert.equal(payload.schemaVersion, 4);

  const parsed = parseBackupPayload(JSON.stringify(payload));
  assert.equal(parsed.counts.products, 1);
  assert.equal(parsed.counts.customers, 1);
  assert.equal(parsed.counts.debtEntries, 1);
  assert.equal(parsed.data.settings.exchangeRate, 14500);

  assert.throws(() => parseBackupPayload('not-json'), /غير صالح/);
  assert.throws(() => parseBackupPayload(JSON.stringify({ app: 'other' })), /لا يخص تطبيق/);
});

test('restoreBackupToStore clears old records and restores all collections cleanly', async () => {
  const store = createMemoryStore();
  await store.saveProduct({ id: 'old_p', name: 'مادة قديمة', priceUsd: 5 });
  await store.saveCustomer({ id: 'old_c', name: 'زبون قديم' });

  const backup = parseBackupPayload(
    JSON.stringify(
      buildBackupPayload({
        settings: { currency: 'ل.س', exchangeRate: 13000 },
        products: [{ id: 'new_p', name: 'زيت', priceUsd: 2 }],
        shifts: [],
        sales: [],
        shortages: [{ id: 'sh_new', name: 'شاي', status: 'pending' }],
        customers: [{ id: 'new_c', name: 'خالد' }],
        debtEntries: [{ id: 'de_new', customerId: 'new_c', type: 'debt', amountSyp: 25000 }],
      })
    )
  );

  await restoreBackupToStore(store, backup);

  const products = await store.listProducts();
  assert.equal(products.length, 1);
  assert.equal(products[0].id, 'new_p');

  const customers = await store.listCustomers();
  assert.equal(customers.length, 1);
  assert.equal(customers[0].name, 'خالد');

  assert.equal((await store.listDebtEntries()).length, 1);
  assert.equal((await store.listShortages()).length, 1);
  assert.equal((await store.getSettings()).exchangeRate, 13000);
});
