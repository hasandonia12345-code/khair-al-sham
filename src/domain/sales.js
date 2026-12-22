import { parseNumber } from '../utils/format.js';
import { getProductSypPrice, getProductUsdPrice } from './products.js';

function generateSaleId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `sale_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
}

function roundQty(qty) {
  return Math.round(qty * 1000) / 1000;
}

export function addItemToCart(cart = [], product, exchangeRate = 15000, qty = 1) {
  const unitPriceSyp = getProductSypPrice(product, exchangeRate);
  const unitPriceUsd = getProductUsdPrice(product, exchangeRate);
  const existingIndex = cart.findIndex((item) => item.productId === product.id);

  if (existingIndex >= 0) {
    const next = [...cart];
    const current = next[existingIndex];
    const newQty = roundQty(current.qty + qty);
    next[existingIndex] = {
      ...current,
      qty: newQty,
      unitPriceSyp,
      unitPriceUsd,
      lineTotalSyp: Math.round(newQty * unitPriceSyp),
    };
    return next;
  }

  const safeQty = roundQty(qty > 0 ? qty : 1);
  return [
    ...cart,
    {
      productId: product.id,
      name: product.name,
      unit: product.unit || 'piece',
      qty: safeQty,
      unitPriceUsd,
      unitPriceSyp,
      lineTotalSyp: Math.round(safeQty * unitPriceSyp),
    },
  ];
}

export function updateCartItemQty(cart = [], productId, rawQty) {
  const parsed = parseNumber(rawQty);
  if (parsed === null) {
    return [...cart];
  }
  if (parsed <= 0) {
    return cart.filter((item) => item.productId !== productId);
  }
  const safeQty = roundQty(parsed);
  return cart.map((item) => {
    if (item.productId !== productId) {
      return item;
    }
    return {
      ...item,
      qty: safeQty,
      lineTotalSyp: Math.round(safeQty * item.unitPriceSyp),
    };
  });
}

export function calculateCartTotals(cart = [], rawPaidSyp = '') {
  const totalSyp = cart.reduce((sum, item) => sum + (item.lineTotalSyp || 0), 0);
  const parsedPaid = rawPaidSyp === '' || rawPaidSyp === null || rawPaidSyp === undefined
    ? null
    : parseNumber(rawPaidSyp);
  const hasPaidInput = parsedPaid !== null && parsedPaid >= 0;
  const paidSyp = hasPaidInput ? Math.round(parsedPaid) : totalSyp;
  const changeSyp = Math.max(0, paidSyp - totalSyp);
  const shortfallSyp = hasPaidInput ? Math.max(0, totalSyp - paidSyp) : 0;

  return { totalSyp, paidSyp, changeSyp, shortfallSyp };
}

export function createSaleRecord({ cart = [], shift, paidSyp = '', exchangeRate = 15000 }) {
  if (!shift || shift.status !== 'open') {
    throw new Error('يجب فتح وردية باسم الموظف قبل إتمام البيع');
  }
  if (!cart.length) {
    throw new Error('السلة فارغة — أضف مادة واحدة على الأقل');
  }

  const totals = calculateCartTotals(cart, paidSyp);
  if (totals.shortfallSyp > 0) {
    throw new Error(`المبلغ المدفوع أقل من الإجمالي بمقدار ${totals.shortfallSyp.toLocaleString('en-US')} ل.س`);
  }

  const now = new Date().toISOString();

  return {
    id: generateSaleId(),
    shiftId: shift.id,
    workerName: shift.workerName,
    items: cart.map((item) => ({ ...item })),
    totalSyp: totals.totalSyp,
    paidSyp: totals.paidSyp,
    changeSyp: totals.changeSyp,
    paymentMethod: 'cash',
    exchangeRate,
    status: 'completed',
    createdAt: now,
    voidedAt: null,
  };
}

export function applySaleStockDeduction(products = [], sale) {
  const qtyByProduct = new Map();
  for (const item of sale.items || []) {
    qtyByProduct.set(item.productId, (qtyByProduct.get(item.productId) || 0) + item.qty);
  }

  const now = new Date().toISOString();
  return products
    .filter((p) => qtyByProduct.has(p.id))
    .map((p) => {
      const deducted = roundQty(Math.max(0, (p.quantity || 0) - qtyByProduct.get(p.id)));
      return {
        ...p,
        quantity: deducted,
        updatedAt: now,
      };
    });
}

export function voidSaleRecord(sale, products = []) {
  if (!sale || sale.status === 'voided') {
    throw new Error('هذه الفاتورة ملغاة مسبقاً');
  }

  const qtyByProduct = new Map();
  for (const item of sale.items || []) {
    qtyByProduct.set(item.productId, (qtyByProduct.get(item.productId) || 0) + item.qty);
  }

  const now = new Date().toISOString();
  const updatedProducts = products
    .filter((p) => qtyByProduct.has(p.id))
    .map((p) => ({
      ...p,
      quantity: roundQty((p.quantity || 0) + qtyByProduct.get(p.id)),
      updatedAt: now,
    }));

  return {
    sale: {
      ...sale,
      status: 'voided',
      voidedAt: now,
    },
    updatedProducts,
  };
}

export function summarizeSales(sales = [], datePrefix = '') {
  const filtered = sales.filter((s) => {
    if (s.status === 'voided') return false;
    if (datePrefix && !(s.createdAt || '').startsWith(datePrefix)) return false;
    return true;
  });

  const byShift = {};
  let totalSyp = 0;

  for (const sale of filtered) {
    totalSyp += sale.totalSyp || 0;
    if (!byShift[sale.shiftId]) {
      byShift[sale.shiftId] = {
        workerName: sale.workerName || 'غير معروف',
        totalSyp: 0,
        invoiceCount: 0,
      };
    }
    byShift[sale.shiftId].totalSyp += sale.totalSyp || 0;
    byShift[sale.shiftId].invoiceCount += 1;
  }

  return {
    totalSyp,
    invoiceCount: filtered.length,
    byShift,
  };
}
