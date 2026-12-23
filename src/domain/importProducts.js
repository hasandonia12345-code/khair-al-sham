import {
  createProductRecord,
  updateProductRecord,
  findProductByBarcode,
} from './products.js';

function detectDelimiter(text) {
  const firstLines = text.split(/\r?\n/).slice(0, 10).join('\n');
  const commas = (firstLines.match(/,/g) || []).length;
  const semis = (firstLines.match(/;/g) || []).length;
  return semis > commas ? ';' : ',';
}

export function parseCsvRows(rawText) {
  const text = String(rawText ?? '').replace(/^\uFEFF/, '');
  if (!text.trim()) return [];

  const delimiter = detectDelimiter(text);
  const rows = [];
  let row = [];
  let field = '';
  let inQuotes = false;

  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    const next = text[i + 1];

    if (inQuotes) {
      if (ch === '"' && next === '"') {
        field += '"';
        i += 1;
      } else if (ch === '"') {
        inQuotes = false;
      } else {
        field += ch;
      }
      continue;
    }

    if (ch === '"') {
      inQuotes = true;
    } else if (ch === delimiter) {
      row.push(field.trim());
      field = '';
    } else if (ch === '\r' && next === '\n') {
      row.push(field.trim());
      rows.push(row);
      row = [];
      field = '';
      i += 1;
    } else if (ch === '\n' || ch === '\r') {
      row.push(field.trim());
      rows.push(row);
      row = [];
      field = '';
    } else {
      field += ch;
    }
  }

  if (field.length > 0 || row.length > 0) {
    row.push(field.trim());
    rows.push(row);
  }

  return rows;
}

function normalizeHeader(cell) {
  return String(cell ?? '')
    .trim()
    .toLowerCase()
    .replace(/\*/g, '')
    .replace(/\s+/g, ' ');
}

function mapHeaderToField(headerText) {
  const h = normalizeHeader(headerText);
  if (!h) return null;
  if (h.includes('تلقائي') || h.includes('auto')) return null;

  if (h.includes('باركود') || h === 'barcode') return 'barcode';
  if (h.includes('اسم المادة') || h === 'name' || h === 'الاسم') return 'name';
  if (h.includes('تصنيف') || h.includes('قسم') || h === 'category') return 'category';
  if (h.includes('وحدة') || h === 'unit') return 'unit';
  if (h.includes('عملة') || h === 'currency' || h === 'priceinputcurrency') return 'priceInputCurrency';
  if (h.includes('سعر الشراء') || h === 'costprice' || h === 'cost') return 'costPrice';
  if (h.includes('سعر البيع') || h === 'السعر' || h === 'price' || h === 'priceusd') return 'price';
  if (h.includes('كمية') || h === 'quantity' || h === 'qty') return 'quantity';
  if (h.includes('حد النقص') || h === 'minstock') return 'minStock';
  if (h.includes('انتهاء') || h === 'expirydate' || h === 'expiry') return 'expiryDate';

  return null;
}

function findHeaderRow(rows) {
  const maxScan = Math.min(rows.length, 15);
  for (let r = 0; r < maxScan; r += 1) {
    const row = rows[r] || [];
    const colMap = {};
    for (let c = 0; c < row.length; c += 1) {
      const field = mapHeaderToField(row[c]);
      if (field && colMap[field] === undefined) {
        colMap[field] = c;
      }
    }
    if (colMap.name !== undefined && colMap.price !== undefined) {
      return { headerRowIndex: r, colMap };
    }
  }
  return null;
}

function parseUnit(raw) {
  const v = String(raw ?? '').trim().toLowerCase();
  if (v === 'kg' || v === 'كغ' || v.includes('كيلو')) return 'kg';
  return 'piece';
}

function parseCurrency(raw) {
  const v = String(raw ?? '').trim().toLowerCase();
  if (v === 'syp' || v.includes('ليرة') || v.includes('ل.س')) return 'syp';
  return 'usd';
}

function isExampleRow(barcode, name) {
  const b = String(barcode ?? '').trim().toUpperCase();
  const n = String(name ?? '').trim();
  return b === 'EX-621001' || n.startsWith('[مثال]') || n.includes('احذفه قبل الاستيراد');
}

export function importProductsFromRows(rows = [], existingProducts = [], exchangeRate = 15000) {
  const detected = findHeaderRow(rows);
  if (!detected) {
    throw new Error('لم يتم العثور على أعمدة «اسم المادة» و«سعر البيع» في الملف. تأكد من استخدام قالب «خير الشام».');
  }

  const { headerRowIndex, colMap } = detected;
  const workingList = [...existingProducts];
  const toSave = [];
  const errors = [];
  let createdCount = 0;
  let updatedCount = 0;
  let skippedCount = 0;

  for (let r = headerRowIndex + 1; r < rows.length; r += 1) {
    const row = rows[r] || [];
    const get = (field) => (colMap[field] !== undefined ? String(row[colMap[field]] ?? '').trim() : '');

    const barcode = get('barcode');
    const name = get('name');
    const rawPrice = get('price');

    if (!barcode && !name && !rawPrice) {
      continue; // blank row
    }

    if (isExampleRow(barcode, name)) {
      skippedCount += 1;
      continue;
    }

    const input = {
      barcode,
      name,
      category: get('category') || 'عام',
      unit: parseUnit(get('unit')),
      priceInputCurrency: parseCurrency(get('priceInputCurrency')),
      price: rawPrice,
      quantity: get('quantity'),
      minStock: get('minStock'),
      costPrice: get('costPrice'),
      expiryDate: get('expiryDate'),
    };

    try {
      const existing = barcode ? findProductByBarcode(workingList, barcode) : undefined;
      if (existing) {
        const updated = updateProductRecord(existing, input, workingList, exchangeRate);
        const idx = workingList.findIndex((p) => p.id === existing.id);
        if (idx >= 0) workingList[idx] = updated;
        toSave.push(updated);
        updatedCount += 1;
      } else {
        const created = createProductRecord(input, workingList, exchangeRate);
        workingList.push(created);
        toSave.push(created);
        createdCount += 1;
      }
    } catch (err) {
      errors.push(`صف ${r + 1} (${name || barcode || 'غير معروف'}): ${err.message}`);
    }
  }

  return {
    toSave,
    createdCount,
    updatedCount,
    skippedCount,
    errors,
  };
}

export function buildSampleCsvTemplate() {
  const headers = [
    'الباركود (اختياري)',
    'اسم المادة *',
    'التصنيف',
    'وحدة البيع',
    'عملة السعر',
    'سعر البيع *',
    'الكمية الحالية',
    'حد النقص',
    'سعر الشراء (اختياري)',
    'تاريخ الانتهاء (اختياري)',
  ];
  const sample = ['EX-621001', '[مثال] زيت دوار الشمس 1 لتر', 'مواد أساسية', 'قطعة', 'دولار', '1.5', '24', '6', '1.25', '2027-06-30'];
  return '\uFEFF' + headers.join(',') + '\n' + sample.join(',') + '\n';
}
