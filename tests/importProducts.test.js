import test from 'node:test';
import assert from 'node:assert/strict';
import { createProductRecord } from '../src/domain/products.js';
import { parseCsvRows, importProductsFromRows } from '../src/domain/importProducts.js';

test('parseCsvRows handles UTF-8 BOM, semicolons, commas, and quoted Arabic text', () => {
  const csvComma = '\uFEFFالباركود,اسم المادة,السعر\r\n"1234","سكر ""أبيض""",1.5\n';
  const rows1 = parseCsvRows(csvComma);
  assert.equal(rows1.length, 2);
  assert.deepEqual(rows1[0], ['الباركود', 'اسم المادة', 'السعر']);
  assert.deepEqual(rows1[1], ['1234', 'سكر "أبيض"', '1.5']);

  const csvSemi = 'الباركود;اسم المادة;سعر البيع\n621001;زيت;2.25';
  const rows2 = parseCsvRows(csvSemi);
  assert.deepEqual(rows2[1], ['621001', 'زيت', '2.25']);
});

test('importProductsFromRows matches template headers, skips example row, creates new and updates existing by barcode', () => {
  const existing = [
    createProductRecord({ barcode: '6210001', name: 'شاي قديم', price: 1, priceInputCurrency: 'usd', quantity: 5 }, [], 15000),
  ];

  // Simulate Khair Al-Sham Excel template structure (title rows + header on row 6 + example row + real rows)
  const rows = [
    ['قالب إدخال مواد سوبرماركت «خير الشام»'],
    ['طريقة الاستخدام'],
    [],
    ['سعر صرف الدولار اليوم:', '', '15000'],
    [],
    [
      'الباركود (اختياري)',
      'اسم المادة *',
      'التصنيف',
      'وحدة البيع',
      'عملة السعر',
      'سعر البيع *',
      'السعر بالدولار [تلقائي]',
      'السعر بالليرة [تلقائي]',
      'الكمية الحالية',
      'حد النقص',
      'سعر الشراء (اختياري)',
      'تاريخ الانتهاء (اختياري)',
    ],
    ['EX-621001', '[مثال] زيت دوار الشمس 1 لتر (احذف الصف)', 'مواد أساسية', 'قطعة', 'دولار', '1.5', '1.5', '22500', '24', '6', '1.25', '2027-06-30'],
    ['6210001', 'شاي أحمر 500غ', 'مشروبات', 'قطعة', 'دولار', '2.5', '', '', '12', '3', '2', ''],
    ['', 'جبنة بلدية', 'ألبان وأجبان', 'كغ', 'ليرة', '45000', '', '', '4.5', '1', '', ''],
    ['', '', '', '', '', '', '', '', '', '', '', ''],
  ];

  const result = importProductsFromRows(rows, existing, 15000);
  assert.equal(result.errors.length, 0);
  assert.equal(result.updatedCount, 1);
  assert.equal(result.createdCount, 1);
  assert.equal(result.toSave.length, 2);

  const updatedTea = result.toSave.find((p) => p.barcode === '6210001');
  assert.equal(updatedTea.id, existing[0].id);
  assert.equal(updatedTea.name, 'شاي أحمر 500غ');
  assert.equal(updatedTea.priceUsd, 2.5);
  assert.equal(updatedTea.quantity, 12);

  const cheese = result.toSave.find((p) => p.name === 'جبنة بلدية');
  assert.equal(cheese.unit, 'kg');
  assert.equal(cheese.priceUsd, 3); // 45000 / 15000
  assert.equal(cheese.quantity, 4.5);
});
