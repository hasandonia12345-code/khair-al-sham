import { parseNumber } from '../utils/format.js';

function generateShortageId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `sh_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
}

function roundQty(qty) {
  return Math.round(qty * 1000) / 1000;
}

export function getAutoLowStockProducts(products = []) {
  return products
    .filter((p) => (p.minStock || 0) > 0 && (p.quantity || 0) <= p.minStock)
    .sort((a, b) => (a.quantity - a.minStock) - (b.quantity - b.minStock));
}

export function createManualShortage(input = {}) {
  const name = String(input.name ?? '').trim();
  if (!name) {
    throw new Error('اسم المادة أو النقص مطلوب');
  }

  const now = new Date().toISOString();
  return {
    id: generateShortageId(),
    name,
    note: String(input.note ?? '').trim(),
    status: 'pending',
    createdAt: now,
    updatedAt: now,
  };
}

export function toggleShortageStatus(item, nextStatus = 'ordered') {
  if (!item || !item.id) {
    throw new Error('العنصر غير موجود');
  }
  const safeStatus = nextStatus === 'ordered' ? 'ordered' : 'pending';
  return {
    ...item,
    status: safeStatus,
    updatedAt: new Date().toISOString(),
  };
}

export function calculateStocktakeDiff(product, rawActualQty) {
  if (!product || !product.id) {
    throw new Error('اختر مادة للجرد أولاً');
  }

  const actualQty = parseNumber(rawActualQty);
  if (actualQty === null || actualQty < 0) {
    throw new Error('الكمية الفعلية يجب أن تكون رقماً غير سالب');
  }

  const systemQty = roundQty(product.quantity || 0);
  const safeActual = roundQty(actualQty);
  const diff = roundQty(safeActual - systemQty);

  let status = 'match';
  if (diff < 0) status = 'shortage';
  if (diff > 0) status = 'surplus';

  return {
    productId: product.id,
    name: product.name,
    unit: product.unit || 'piece',
    systemQty,
    actualQty: safeActual,
    diff,
    status,
  };
}

export function applyStocktakeAdjustment(product, rawActualQty) {
  const result = calculateStocktakeDiff(product, rawActualQty);
  return {
    ...product,
    quantity: result.actualQty,
    updatedAt: new Date().toISOString(),
  };
}
