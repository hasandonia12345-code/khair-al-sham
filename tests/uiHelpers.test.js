import test from 'node:test';
import assert from 'node:assert/strict';
import {
  resolveTheme,
  toggleThemeValue,
  countActiveShortages,
  formatBadgeCount,
} from '../src/utils/uiHelpers.js';

test('resolveTheme respects saved preference and falls back to system dark preference', () => {
  assert.equal(resolveTheme('dark', false), 'dark');
  assert.equal(resolveTheme('light', true), 'light');
  assert.equal(resolveTheme(null, true), 'dark');
  assert.equal(resolveTheme('', false), 'light');
  assert.equal(resolveTheme('invalid', true), 'dark');
});

test('toggleThemeValue switches cleanly between light and dark', () => {
  assert.equal(toggleThemeValue('light'), 'dark');
  assert.equal(toggleThemeValue('dark'), 'light');
});

test('countActiveShortages sums auto low-stock products and pending manual shortages', () => {
  const products = [
    { id: '1', name: 'رز', quantity: 2, minStock: 5 },
    { id: '2', name: 'سكر', quantity: 10, minStock: 5 },
    { id: '3', name: 'شاي', quantity: 0, minStock: 0 },
  ];
  const shortages = [
    { id: 's1', name: 'زيت', status: 'pending' },
    { id: 's2', name: 'ملح', status: 'ordered' },
    { id: 's3', name: 'حليب', status: 'pending' },
  ];
  assert.equal(countActiveShortages(products, shortages), 3);
  assert.equal(countActiveShortages([], []), 0);
});

test('formatBadgeCount caps large numbers at 99+ and returns empty string for 0', () => {
  assert.equal(formatBadgeCount(0), '');
  assert.equal(formatBadgeCount(-2), '');
  assert.equal(formatBadgeCount(7), '7');
  assert.equal(formatBadgeCount(99), '99');
  assert.equal(formatBadgeCount(120), '99+');
});
