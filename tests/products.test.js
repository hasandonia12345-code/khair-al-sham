import test from 'node:test';
import assert from 'node:assert/strict';
import {
  createProductRecord,
  updateProductRecord,
  findProductByBarcode,
  searchProducts,
  getProductSypPrice,
  applyBulkPriceChange,
} from '../src/domain/products.js';

const RATE = 15000;

test('createProductRecord stores priceUsd from USD or SYP input, normalizes Arabic digits, and allows decimal weight', () => {
  const fromUsd = createProductRecord(
    {
      name: '  جبنة بيضاء  ',
      barcode: ' ٦٢١٠٠٠١ ',
      price: '١٫٥',
      priceInputCurrency: 'usd',
      quantity: '٠٫٥',
      minStock: '١',
      unit: 'kg',
      category: 'ألبان وأجبان',
    },
    [],
    RATE
  );

  assert.ok(fromUsd.id);
  assert.equal(fromUsd.name, 'جبنة بيضاء');
  assert.equal(fromUsd.barcode, '6210001');
  assert.equal(fromUsd.priceUsd, 1.5);
  assert.equal(getProductSypPrice(fromUsd, { exchangeRate: RATE, priceRounding: 0 }), 22500);
  assert.equal(fromUsd.quantity, 0.5);
  assert.equal(fromUsd.unit, 'kg');
  assert.equal(fromUsd.costPrice, null);
  assert.equal(fromUsd.expiryDate, '');

  const fromSyp = createProductRecord(
    {
      name: 'زيت دوار الشمس',
      barcode: '6210002',
      price: '٣٠٠٠٠',
      priceInputCurrency: 'syp',
    },
    [fromUsd],
    RATE
  );

  assert.equal(fromSyp.priceUsd, 2);
  assert.equal(getProductSypPrice(fromSyp, { exchangeRate: RATE, priceRounding: 0 }), 30000);
});

test('getProductSypPrice reflects daily exchange rate changes immediately and applies optional rounding only when enabled', () => {
  const product = createProductRecord(
    { name: 'رز بسمتي', barcode: '6210003', price: '1.15', priceInputCurrency: 'usd' },
    [],
    13500
  );

  // Exact (default priceRounding: 0): 1.15 * 13500 = 15525
  assert.equal(getProductSypPrice(product, { exchangeRate: 13500, priceRounding: 0 }), 15525);
  // Optional rounding to 500: 15525 -> 15500
  assert.equal(getProductSypPrice(product, { exchangeRate: 13500, priceRounding: 500 }), 15500);
  // Exchange rate rises to 14000: 1.15 * 14000 = 16100
  assert.equal(getProductSypPrice(product, { exchangeRate: 14000, priceRounding: 0 }), 16100);
});

test('createProductRecord rejects duplicate non-empty barcode but allows multiple empty barcodes', () => {
  const first = createProductRecord(
    { name: 'زيت دوار الشمس', barcode: '6210002', price: 2, priceInputCurrency: 'usd' },
    [],
    RATE
  );

  assert.throws(
    () =>
      createProductRecord(
        { name: 'زيت آخر', barcode: ' ٦٢١٠٠٠٢ ', price: 2.5, priceInputCurrency: 'usd' },
        [first],
        RATE
      ),
    /الباركود مسجل مسبقاً/
  );

  const looseA = createProductRecord({ name: 'بندورة', barcode: '', price: 0.4, priceInputCurrency: 'usd', unit: 'kg' }, [first], RATE);
  const looseB = createProductRecord({ name: 'خيار', barcode: '', price: 0.3, priceInputCurrency: 'usd', unit: 'kg' }, [first, looseA], RATE);
  assert.equal(looseA.barcode, '');
  assert.equal(looseB.barcode, '');
});

test('findProductByBarcode matches normalized Arabic digits and searchProducts filters by name, category, or barcode', () => {
  const p1 = createProductRecord({ name: 'رز بسمتي', barcode: '6210003', price: 1.2, priceInputCurrency: 'usd', category: 'بقوليات' }, [], RATE);
  const p2 = createProductRecord({ name: 'سكر أبيض', barcode: '6210004', price: 1, priceInputCurrency: 'usd', category: 'مواد أساسية' }, [p1], RATE);

  assert.equal(findProductByBarcode([p1, p2], ' ٦٢١٠٠٠٣ ')?.id, p1.id);
  assert.equal(findProductByBarcode([p1, p2], ''), undefined);
  assert.equal(searchProducts([p1, p2], 'رز').length, 1);
  assert.equal(searchProducts([p1, p2], 'بقوليات').length, 1);
  assert.equal(searchProducts([p1, p2], '٦٢١٠٠٠٤')[0].id, p2.id);
});

test('updateProductRecord updates price in SYP or USD while preserving all other fields', () => {
  const original = createProductRecord(
    {
      name: 'شاي سيلاني',
      barcode: '6210005',
      price: 2,
      priceInputCurrency: 'usd',
      quantity: 12,
      minStock: 3,
      category: 'مشروبات',
      costPrice: 26000,
      expiryDate: '2027-06-01',
    },
    [],
    RATE
  );

  const updated = updateProductRecord(
    original,
    { price: '٣٧٥٠٠', priceInputCurrency: 'syp' },
    [original],
    RATE
  );
  assert.equal(updated.priceUsd, 2.5);
  assert.equal(getProductSypPrice(updated, { exchangeRate: RATE, priceRounding: 0 }), 37500);
  assert.equal(updated.quantity, 12);
  assert.equal(updated.minStock, 3);
  assert.equal(updated.category, 'مشروبات');
  assert.equal(updated.costPrice, 26000);
  assert.equal(updated.expiryDate, '2027-06-01');
  assert.equal(updated.barcode, '6210005');
});

test('applyBulkPriceChange adjusts priceUsd for percentage rise and clamps fixed SYP drops to 0', () => {
  const p1 = createProductRecord({ name: 'حليب', barcode: '101', price: 1, priceInputCurrency: 'usd', category: 'ألبان' }, [], 10000);
  const p2 = createProductRecord({ name: 'معكرونة', barcode: '102', price: 0.7, priceInputCurrency: 'usd', category: 'بقوليات' }, [p1], 10000);

  const riseChanges = applyBulkPriceChange([p1, p2], {
    scope: 'category',
    category: 'ألبان',
    mode: 'percent',
    value: '12',
    roundTo: 500,
    exchangeRate: 10000,
  });

  assert.equal(riseChanges.length, 1);
  assert.equal(riseChanges[0].oldPrice, 10000);
  // 10000 * 1.12 = 11200 -> rounded to nearest 500 = 11000 -> priceUsd = 1.1
  assert.equal(riseChanges[0].newPrice, 11000);
  assert.equal(riseChanges[0].product.priceUsd, 1.1);

  const dropChanges = applyBulkPriceChange([p1, p2], {
    scope: 'all',
    mode: 'fixed',
    value: '-50000',
    roundTo: 0,
    exchangeRate: 10000,
  });

  assert.equal(dropChanges.length, 2);
  assert.equal(dropChanges[0].newPrice, 0);
  assert.equal(dropChanges[0].product.priceUsd, 0);
  assert.equal(dropChanges[1].newPrice, 0);
});
