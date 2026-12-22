import test from 'node:test';
import assert from 'node:assert/strict';
import {
  createProductRecord,
  updateProductRecord,
  findProductByBarcode,
  searchProducts,
  applyBulkPriceChange,
} from '../src/domain/products.js';

test('createProductRecord normalizes Arabic digits, allows decimal weight, and keeps optional fields nullable', () => {
  const product = createProductRecord(
    {
      name: '  جبنة بيضاء  ',
      barcode: ' ٦٢١٠٠٠١ ',
      price: '٢٥٠٠٠',
      quantity: '٠٫٥',
      minStock: '١',
      unit: 'kg',
      category: 'ألبان وأجبان',
    },
    []
  );

  assert.ok(product.id);
  assert.equal(product.name, 'جبنة بيضاء');
  assert.equal(product.barcode, '6210001');
  assert.equal(product.price, 25000);
  assert.equal(product.quantity, 0.5);
  assert.equal(product.minStock, 1);
  assert.equal(product.unit, 'kg');
  assert.equal(product.category, 'ألبان وأجبان');
  assert.equal(product.costPrice, null);
  assert.equal(product.expiryDate, '');
  assert.ok(product.createdAt);
  assert.ok(product.updatedAt);
});

test('createProductRecord rejects duplicate non-empty barcode but allows multiple empty barcodes', () => {
  const first = createProductRecord(
    { name: 'زيت دوار الشمس', barcode: '6210002', price: 22000 },
    []
  );

  assert.throws(
    () =>
      createProductRecord(
        { name: 'زيت آخر', barcode: ' ٦٢١٠٠٠٢ ', price: 24000 },
        [first]
      ),
    /الباركود مسجل مسبقاً/
  );

  const looseA = createProductRecord({ name: 'بندورة', barcode: '', price: 4000, unit: 'kg' }, [first]);
  const looseB = createProductRecord({ name: 'خيار', barcode: '', price: 3500, unit: 'kg' }, [first, looseA]);
  assert.equal(looseA.barcode, '');
  assert.equal(looseB.barcode, '');
});

test('findProductByBarcode matches normalized Arabic digits and searchProducts filters by name, category, or barcode', () => {
  const p1 = createProductRecord({ name: 'رز بسمتي', barcode: '6210003', price: 18000, category: 'بقوليات' }, []);
  const p2 = createProductRecord({ name: 'سكر أبيض', barcode: '6210004', price: 14000, category: 'مواد أساسية' }, [p1]);

  assert.equal(findProductByBarcode([p1, p2], ' ٦٢١٠٠٠٣ ')?.id, p1.id);
  assert.equal(findProductByBarcode([p1, p2], ''), undefined);
  assert.equal(searchProducts([p1, p2], 'رز').length, 1);
  assert.equal(searchProducts([p1, p2], 'بقوليات').length, 1);
  assert.equal(searchProducts([p1, p2], '٦٢١٠٠٠٤')[0].id, p2.id);
});

test('updateProductRecord updates only price while preserving all other fields', () => {
  const original = createProductRecord(
    {
      name: 'شاي سيلاني',
      barcode: '6210005',
      price: 30000,
      quantity: 12,
      minStock: 3,
      category: 'مشروبات',
      costPrice: 26000,
      expiryDate: '2027-06-01',
    },
    []
  );

  const updated = updateProductRecord(original, { price: '٣٤٠٠٠' }, [original]);
  assert.equal(updated.price, 34000);
  assert.equal(updated.quantity, 12);
  assert.equal(updated.minStock, 3);
  assert.equal(updated.category, 'مشروبات');
  assert.equal(updated.costPrice, 26000);
  assert.equal(updated.expiryDate, '2027-06-01');
  assert.equal(updated.barcode, '6210005');
});

test('applyBulkPriceChange supports percentage rise with rounding and clamps large drops to 0', () => {
  const p1 = createProductRecord({ name: 'حليب', barcode: '101', price: 10000, category: 'ألبان' }, []);
  const p2 = createProductRecord({ name: 'معكرونة', barcode: '102', price: 7000, category: 'بقوليات' }, [p1]);

  const riseChanges = applyBulkPriceChange([p1, p2], {
    scope: 'category',
    category: 'ألبان',
    mode: 'percent',
    value: '12',
    roundTo: 500,
  });

  assert.equal(riseChanges.length, 1);
  assert.equal(riseChanges[0].oldPrice, 10000);
  // 10000 * 1.12 = 11200 -> rounded to nearest 500 = 11000
  assert.equal(riseChanges[0].newPrice, 11000);
  assert.equal(riseChanges[0].product.price, 11000);

  const dropChanges = applyBulkPriceChange([p1, p2], {
    scope: 'all',
    mode: 'fixed',
    value: '-50000',
    roundTo: 0,
  });

  assert.equal(dropChanges.length, 2);
  assert.equal(dropChanges[0].newPrice, 0);
  assert.equal(dropChanges[1].newPrice, 0);
});
