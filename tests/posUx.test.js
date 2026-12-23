import test from 'node:test';
import assert from 'node:assert/strict';
import { getTopSellingProducts, applyQuickCashChip } from '../src/utils/uiHelpers.js';

test('getTopSellingProducts ranks active products by non-voided sold quantity and skips deleted products', () => {
  const products = [
    { id: 'p1', name: 'خبز', quantity: 20 },
    { id: 'p2', name: 'متة', quantity: 10 },
    { id: 'p3', name: 'سكر', quantity: 15 },
    { id: 'p4', name: 'شاي', quantity: 8 },
  ];
  const sales = [
    { id: 's1', voided: false, items: [{ productId: 'p2', qty: 5 }, { productId: 'p1', qty: 2 }] },
    { id: 's2', voided: false, items: [{ productId: 'p1', qty: 6 }, { productId: 'deleted', qty: 99 }] },
    { id: 's3', voided: true, items: [{ productId: 'p3', qty: 50 }] },
  ];

  const top = getTopSellingProducts(products, sales, 3);
  assert.deepEqual(
    top.map((p) => p.id),
    ['p1', 'p2', 'p3']
  );
});

test('getTopSellingProducts falls back to first products when no sales exist', () => {
  const products = [
    { id: 'p1', name: 'خبز' },
    { id: 'p2', name: 'متة' },
  ];
  const top = getTopSellingProducts(products, [], 8);
  assert.deepEqual(
    top.map((p) => p.id),
    ['p1', 'p2']
  );
});

test('applyQuickCashChip handles exact, clear, and additive SYP denominations including Arabic digits', () => {
  assert.equal(applyQuickCashChip('', 'exact', 37500), '37500');
  assert.equal(applyQuickCashChip('50000', 'clear', 37500), '');
  assert.equal(applyQuickCashChip('', 10000, 37500), '10000');
  assert.equal(applyQuickCashChip('10000', 25000, 37500), '35000');
  assert.equal(applyQuickCashChip('٥٠٠٠', 5000, 37500), '10000');
});
