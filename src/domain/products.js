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

function roundUsd(value) {
  return Math.round(value * 1_000_000) / 1_000_000;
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

function getSafeExchangeRate(exchangeRate) {
  const parsed = parseNumber(exchangeRate);
  if (parsed === null || parsed <= 0) {
    throw new Error('سعر صرف الدولار يجب أن يكون رقماً أكبر من صفر');
  }
  return parsed;
}

export function getProductUsdPrice(product, exchangeRate = 15000) {
  if (typeof product?.priceUsd === 'number' && Number.isFinite(product.priceUsd)) {
    return product.priceUsd;
  }
  // Backward compatibility for legacy records stored with SYP `price` only
  const legacySyp = parseNumber(product?.price) ?? 0;
  const safeRate = exchangeRate > 0 ? exchangeRate : 15000;
  return roundUsd(legacySyp / safeRate);
}

export function getProductSypPrice(product, settings = {}) {
  const exchangeRate = parseNumber(settings.exchangeRate ?? 15000) ?? 15000;
  const priceRounding = parseNumber(settings.priceRounding ?? 0) ?? 0;
  const usd = getProductUsdPrice(product, exchangeRate);
  const rawSyp = usd * exchangeRate;
  return Math.max(0, roundToStep(rawSyp, priceRounding));
}

export function createProductRecord(input, existingProducts = [], exchangeRate = 15000) {
  const name = String(input?.name ?? '').trim();
  if (!name) {
    throw new Error('اسم المادة مطلوب');
  }

  const safeRate = getSafeExchangeRate(exchangeRate);
  const inputCurrency = input?.priceInputCurrency === 'syp' ? 'syp' : 'usd';
  const rawPrice = parseNumber(
    input?.price !== undefined ? input.price : input?.priceUsd
  );
  if (rawPrice === null || rawPrice < 0) {
    throw new Error('سعر البيع يجب أن يكون رقماً صحيحاً غير سالب');
  }

  const priceUsd =
    inputCurrency === 'syp' ? roundUsd(rawPrice / safeRate) : roundUsd(rawPrice);

  const quantity =
    input?.quantity === undefined || input?.quantity === ''
      ? 0
      : parseNumber(input.quantity);
  if (quantity === null || quantity < 0) {
    throw new Error('الكمية يجب أن تكون رقماً غير سالب');
  }

  const minStock =
    input?.minStock === undefined || input?.minStock === ''
      ? 0
      : parseNumber(input.minStock);
  if (minStock === null || minStock < 0) {
    throw new Error('حد النقص يجب أن يكون رقماً غير سالب');
  }

  const costPrice =
    input?.costPrice === undefined || input?.costPrice === '' || input?.costPrice === null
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
    priceUsd,
    price: Math.round(priceUsd * safeRate),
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

export function updateProductRecord(existing, patch, existingProducts = [], exchangeRate = 15000) {
  if (!existing || !existing.id) {
    throw new Error('المادة المطلوبة غير موجودة');
  }

  const safeRate = getSafeExchangeRate(exchangeRate);
  const hasPricePatch = patch.price !== undefined || patch.priceUsd !== undefined;
  const priceInputCurrency = hasPricePatch
    ? patch.priceInputCurrency === 'syp'
      ? 'syp'
      : 'usd'
    : 'usd';

  const merged = {
    name: patch.name !== undefined ? patch.name : existing.name,
    barcode: patch.barcode !== undefined ? patch.barcode : existing.barcode,
    price: hasPricePatch
      ? patch.price !== undefined
        ? patch.price
        : patch.priceUsd
      : getProductUsdPrice(existing, safeRate),
    priceInputCurrency,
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
    existingProducts.filter((item) => item.id !== existing.id),
    safeRate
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
  const exchangeRate = getSafeExchangeRate(options?.exchangeRate ?? 15000);
  const priceRounding = parseNumber(options?.priceRounding ?? 0) ?? 0;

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
    const oldPrice = getProductSypPrice(item, { exchangeRate, priceRounding });
    const rawNewSyp =
      mode === 'percent'
        ? oldPrice * (1 + value / 100)
        : oldPrice + value;

    const newPrice = Math.max(0, roundToStep(rawNewSyp, roundTo));
    const newPriceUsd = roundUsd(newPrice / exchangeRate);

    return {
      oldPrice,
      newPrice,
      product: {
        ...item,
        priceUsd: newPriceUsd,
        price: newPrice,
        updatedAt: now,
      },
    };
  });
}
