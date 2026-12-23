import { getAutoLowStockProducts } from '../domain/shortages.js';
import { parseNumber } from './format.js';

export const THEME_STORAGE_KEY = 'khair-al-sham-theme';

export function resolveTheme(savedTheme, prefersDark = false) {
  if (savedTheme === 'dark' || savedTheme === 'light') {
    return savedTheme;
  }
  return prefersDark ? 'dark' : 'light';
}

export function toggleThemeValue(currentTheme) {
  return currentTheme === 'dark' ? 'light' : 'dark';
}

export function countActiveShortages(products = [], shortages = []) {
  const autoCount = getAutoLowStockProducts(products).length;
  const manualPendingCount = (shortages || []).filter((s) => s && s.status !== 'ordered').length;
  return autoCount + manualPendingCount;
}

export function formatBadgeCount(count) {
  const n = Number(count) || 0;
  if (n <= 0) return '';
  return n > 99 ? '99+' : String(Math.floor(n));
}

export function getTopSellingProducts(products = [], sales = [], limit = 8) {
  if (!products.length || limit <= 0) return [];

  const counts = new Map();
  for (const sale of sales || []) {
    if (!sale || sale.voided) continue;
    for (const item of sale.items || []) {
      if (!item || !item.productId) continue;
      counts.set(item.productId, (counts.get(item.productId) || 0) + (Number(item.qty) || 1));
    }
  }

  return products
    .map((product, index) => ({
      product,
      soldQty: counts.get(product.id) || 0,
      index,
    }))
    .sort((a, b) => b.soldQty - a.soldQty || a.index - b.index)
    .slice(0, limit)
    .map((entry) => entry.product);
}

export function applyQuickCashChip(currentPaid, chipValue, totalSyp = 0) {
  if (chipValue === 'clear') return '';
  if (chipValue === 'exact') {
    const safeTotal = Math.max(0, Math.round(Number(totalSyp) || 0));
    return safeTotal > 0 ? String(safeTotal) : '';
  }

  const delta = Number(chipValue) || 0;
  if (delta <= 0) return String(currentPaid ?? '');
  const current = parseNumber(currentPaid);
  const base = current !== null && current > 0 ? Math.round(current) : 0;
  return String(base + delta);
}
