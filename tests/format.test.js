import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeDigits, parseNumber, formatCurrency } from '../src/utils/format.js';

test('normalizeDigits converts Arabic-Indic and Eastern Arabic digits and trims', () => {
  assert.equal(normalizeDigits(' ٠١٢٣٤٥٦٧٨٩ '), '0123456789');
  assert.equal(normalizeDigits('١٢٥٠٠'), '12500');
  assert.equal(normalizeDigits('۰٫۵'), '0.5');
});

test('parseNumber parses Arabic/Latin numbers and returns null for invalid input', () => {
  assert.equal(parseNumber('١٥٠٠٠'), 15000);
  assert.equal(parseNumber('0.5'), 0.5);
  assert.equal(parseNumber(''), null);
  assert.equal(parseNumber('abc'), null);
});

test('formatCurrency formats integer amounts with default SYP currency', () => {
  assert.equal(formatCurrency(15000), '15,000 ل.س');
  assert.equal(formatCurrency(0, 'ل.س'), '0 ل.س');
});
