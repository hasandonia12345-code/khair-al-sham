import { getAutoLowStockProducts } from '../domain/shortages.js';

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
