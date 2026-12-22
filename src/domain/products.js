import { normalizeDigits, parseNumber } from '../utils/format.js';

function generateId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `prod_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
}

function roundToStep(value, step) {
  if (!step || step <= 0) {
    return Math.round(value);
  }
  return Math.round(value / step) * step;
}

function normalizeBarcode(raw) {
  return normalizeDigits(raw).replace(/\s+/g, '');
}

function assertUniqueBarcode(barcode, existingProducts, ignoreId = null) {
  if (!barcode) {
    return;
  }
  const duplicate = existingProducts.find(
    (item) => item.barcode === barcode && item.id !== ignoreId
  );
  if (duplicate) {
    throw new Error(`الباركود مسجل مسبقاً للمادة: ${duplicate.name}`);
  }
}

export function createProductRecord(input, existingProducts = []) {
  const name = String(input?.name ?? '').trim();
  if (!name) {
    throw new Error('اسم المادة مطلوب');
  }

  const price = parseNumber(input?.price);
  if (price === null || price < 0) {
    throw new Error('سعر البيع يجب أن يكون رقماً صحيحاً غير سالب');
  }

  const quantity = input?.quantity === undefined || input?.quantity === ''
    ? 0
    : parseNumber(input.quantity);
  if (quantity === null || quantity < 0) {
    throw new Error('الكمية يجب أن تكون رقماً غير سالب');
  }

  const minStock = input?.minStock === undefined || input?.minStock === ''
    ? 0
    : parseNumber(input.minStock);
  if (minStock === null || minStock < 0) {
    throw new Error('حد النقص يجب أن يكون رقماً غير سالب');
  }

  const costPrice = input?.costPrice === undefined || input?.costPrice === '' || input?.costPrice === null
    ? null
    : parseNumber(input.costPrice);
  if (costPrice !== null && costPrice < 0) {
    throw new Error('سعر الشراء يجب أن يكون رقماً غير سالب');
  }

  const barcode = normalizeBarcode(input?.barcode ?? '');
  assertUniqueBarcode(barcode, existingProducts);

  const unit = input?.unit === 'kg' ? 'kg' : 'piece';
  const category = String(input?.category ?? 'عام').trim() || 'عام';
  const expiryDate = String(input?.expiryDate ?? '').trim();
  const now = new Date().toISOString();

  return {
    id: generateId(),
    name,
    barcode,
    price: Math.round(price),
    quantity,
    minStock,
    unit,
    category,
    costPrice: costPrice === null ? null : Math.round(costPrice),
    expiryDate,
    createdAt: now,
    updatedAt: now,
  };
}

export function updateProductRecord(existing, patch, existingProducts = []) {
  if (!existing || !existing.id) {
    throw new Error('المادة المطلوبة غير موجودة');
  }

  const merged = {
    name: patch.name !== undefined ? patch.name : existing.name,
    barcode: patch.barcode !== undefined ? patch.barcode : existing.barcode,
    price: patch.price !== undefined ? patch.price : existing.price,
    quantity: patch.quantity !== undefined ? patch.quantity : existing.quantity,
    minStock: patch.minStock !== undefined ? patch.minStock : existing.minStock,
    unit: patch.unit !== undefined ? patch.unit : existing.unit,
    category: patch.category !== undefined ? patch.category : existing.category,
    costPrice: patch.costPrice !== undefined ? patch.costPrice : existing.costPrice,
    expiryDate: patch.expiryDate !== undefined ? patch.expiryDate : existing.expiryDate,
  };

  const barcode = normalizeBarcode(merged.barcode);
  assertUniqueBarcode(barcode, existingProducts, existing.id);

  const validated = createProductRecord(
    { ...merged, barcode },
    existingProducts.filter((item) => item.id !== existing.id)
  );

  return {
    ...validated,
    id: existing.id,
    createdAt: existing.createdAt,
    updatedAt: new Date().toISOString(),
  };
}

export function findProductByBarcode(products, rawBarcode) {
  const barcode = normalizeBarcode(rawBarcode);
  if (!barcode) {
    return undefined;
  }
  return products.find((item) => item.barcode === barcode);
}

export function searchProducts(products, query) {
  const normalizedQuery = normalizeDigits(query).toLowerCase();
  if (!normalizedQuery) {
    return [...products];
  }

  return products.filter((item) => {
    const name = item.name.toLowerCase();
    const category = (item.category || '').toLowerCase();
    const barcode = (item.barcode || '').toLowerCase();
    return (
      name.includes(normalizedQuery) ||
      category.includes(normalizedQuery) ||
      barcode.includes(normalizedQuery)
    );
  });
}

export function applyBulkPriceChange(products, options) {
  const scope = options?.scope === 'category' ? 'category' : 'all';
  const category = String(options?.category ?? '').trim();
  const mode = options?.mode === 'fixed' ? 'fixed' : 'percent';
  const value = parseNumber(options?.value);
  const roundTo = parseNumber(options?.roundTo ?? 0) ?? 0;

  if (value === null) {
    throw new Error('قيمة التعديل يجب أن تكون رقماً صالحاً');
  }

  const targets = products.filter((item) => {
    if (scope === 'category') {
      return item.category === category;
    }
    return true;
  });

  const now = new Date().toISOString();

  return targets.map((item) => {
    const oldPrice = item.price;
    const rawNewPrice =
      mode === 'percent'
        ? oldPrice * (1 + value / 100)
        : oldPrice + value;

    const clamped = Math.max(0, roundToStep(rawNewPrice, roundTo));
    return {
      oldPrice,
      newPrice: clamped,
      product: {
        ...item,
        price: clamped,
        updatedAt: now,
      },
    };
  });
}
