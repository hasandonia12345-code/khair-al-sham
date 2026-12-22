import test from 'node:test';
import assert from 'node:assert/strict';
import { createProductRecord } from '../src/domain/products.js';
import {
  getAutoLowStockProducts,
  createManualShortage,
  toggleShortageStatus,
  calculateStocktakeDiff,
  applyStocktakeAdjustment,
} from '../src/domain/shortages.js';

const RATE = 15000;

test('getAutoLowStockProducts returns only products with minStock > 0 and quantity <= minStock', () => {
  const p1 = createProductRecord({ name: 'زيت', barcode: '1', price: 2, quantity: 2, minStock: 5 }, [], RATE);
  const p2 = createProductRecord({ name: 'سكر', barcode: '2', price: 1, quantity: 5, minStock: 5 }, [], RATE);
  const p3 = createProductRecord({ name: 'رز', barcode: '3', price: 1.5, quantity: 10, minStock: 4 }, [], RATE);
  const p4 = createProductRecord({ name: 'ملح', barcode: '4', price: 0.5, quantity: 0, minStock: 0 }, [], RATE);

  const low = getAutoLowStockProducts([p1, p2, p3, p4]);
  assert.deepEqual(low.map((p) => p.name), ['زيت', 'سكر']);
});

test('createManualShortage validates name and toggleShortageStatus updates status', () => {
  assert.throws(() => createManualShortage({ name: '   ' }), /اسم المادة/);

  const item = createManualShortage({ name: 'أكياس نايلون', note: 'حجم وسط' });
  assert.equal(item.name, 'أكياس نايلون');
  assert.equal(item.note, 'حجم وسط');
  assert.equal(item.status, 'pending');

  const ordered = toggleShortageStatus(item, 'ordered');
  assert.equal(ordered.status, 'ordered');

  const pending = toggleShortageStatus(ordered, 'pending');
  assert.equal(pending.status, 'pending');
});

test('calculateStocktakeDiff supports Arabic decimals and applyStocktakeAdjustment updates product quantity', () => {
  const cheese = createProductRecord({ name: 'جبنة', barcode: '7001', price: 3, unit: 'kg', quantity: 5 }, [], RATE);

  const shortage = calculateStocktakeDiff(cheese, '٣٫٥');
  assert.equal(shortage.systemQty, 5);
  assert.equal(shortage.actualQty, 3.5);
  assert.equal(shortage.diff, -1.5);
  assert.equal(shortage.status, 'shortage');

  const surplus = calculateStocktakeDiff(cheese, '7');
  assert.equal(surplus.diff, 2);
  assert.equal(surplus.status, 'surplus');

  const match = calculateStocktakeDiff(cheese, '5');
  assert.equal(match.diff, 0);
  assert.equal(match.status, 'match');

  assert.throws(() => calculateStocktakeDiff(cheese, '-1'), /غير سالب/);

  const adjusted = applyStocktakeAdjustment(cheese, '3.5');
  assert.equal(adjusted.quantity, 3.5);
  assert.equal(adjusted.id, cheese.id);
});
