export const BACKUP_APP_ID = 'khair-al-sham';
export const BACKUP_SCHEMA_VERSION = 4;

function ensureArray(val) {
  return Array.isArray(val) ? val : [];
}

export function buildBackupPayload(state = {}) {
  const data = {
    settings: {
      currency: state.settings?.currency || 'ل.س',
      exchangeRate:
        typeof state.settings?.exchangeRate === 'number' && state.settings.exchangeRate > 0
          ? state.settings.exchangeRate
          : 15000,
    },
    products: ensureArray(state.products),
    shifts: ensureArray(state.shifts),
    sales: ensureArray(state.sales),
    shortages: ensureArray(state.shortages),
    customers: ensureArray(state.customers),
    debtEntries: ensureArray(state.debtEntries),
  };

  return {
    app: BACKUP_APP_ID,
    schemaVersion: BACKUP_SCHEMA_VERSION,
    exportedAt: new Date().toISOString(),
    data,
  };
}

export function parseBackupPayload(jsonText) {
  let raw;
  try {
    raw = JSON.parse(String(jsonText ?? ''));
  } catch {
    throw new Error('ملف النسخة الاحتياطية غير صالح (تنسيق JSON تالف)');
  }

  if (!raw || typeof raw !== 'object' || raw.app !== BACKUP_APP_ID) {
    throw new Error('هذا الملف لا يخص تطبيق «خير الشام»');
  }

  if (!raw.data || typeof raw.data !== 'object') {
    throw new Error('ملف النسخة الاحتياطية لا يحتوي على بيانات صالحة');
  }

  const data = {
    settings: {
      currency: raw.data.settings?.currency || 'ل.س',
      exchangeRate:
        typeof raw.data.settings?.exchangeRate === 'number' && raw.data.settings.exchangeRate > 0
          ? raw.data.settings.exchangeRate
          : 15000,
    },
    products: ensureArray(raw.data.products),
    shifts: ensureArray(raw.data.shifts),
    sales: ensureArray(raw.data.sales),
    shortages: ensureArray(raw.data.shortages),
    customers: ensureArray(raw.data.customers),
    debtEntries: ensureArray(raw.data.debtEntries),
  };

  return {
    app: raw.app,
    schemaVersion: raw.schemaVersion || 1,
    exportedAt: raw.exportedAt || null,
    data,
    counts: {
      products: data.products.length,
      shifts: data.shifts.length,
      sales: data.sales.length,
      shortages: data.shortages.length,
      customers: data.customers.length,
      debtEntries: data.debtEntries.length,
    },
  };
}

export async function restoreBackupToStore(store, parsedBackup) {
  const { data } = parsedBackup;
  if (typeof store.clearAllData === 'function') {
    await store.clearAllData();
  }

  await store.saveSettings(data.settings);
  if (data.products.length) {
    await store.saveProducts(data.products);
  }
  for (const shift of data.shifts) {
    await store.saveShift(shift);
  }
  for (const sale of data.sales) {
    await store.saveSale(sale);
  }
  for (const sh of data.shortages) {
    await store.saveShortage(sh);
  }
  for (const cust of data.customers) {
    await store.saveCustomer(cust);
  }
  for (const entry of data.debtEntries) {
    await store.saveDebtEntry(entry);
  }
}
