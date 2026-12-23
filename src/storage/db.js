const DEFAULT_SETTINGS = {
  currency: 'ل.س',
  exchangeRate: 15000,
};

function clone(value) {
  return JSON.parse(JSON.stringify(value));
}

function sanitizeSettings(raw = {}) {
  return {
    currency: raw.currency || DEFAULT_SETTINGS.currency,
    exchangeRate:
      typeof raw.exchangeRate === 'number' && raw.exchangeRate > 0
        ? raw.exchangeRate
        : DEFAULT_SETTINGS.exchangeRate,
  };
}

export function createMemoryStore() {
  const products = new Map();
  const shifts = new Map();
  const sales = new Map();
  const shortages = new Map();
  const customers = new Map();
  const debtEntries = new Map();
  let settings = { ...DEFAULT_SETTINGS };

  return {
    async listProducts() {
      return Array.from(products.values()).map(clone);
    },

    async saveProduct(product) {
      products.set(product.id, clone(product));
      return clone(product);
    },

    async saveProducts(list) {
      for (const product of list) {
        products.set(product.id, clone(product));
      }
    },

    async deleteProduct(id) {
      products.delete(id);
    },

    async listShifts() {
      return Array.from(shifts.values()).map(clone);
    },

    async saveShift(shift) {
      shifts.set(shift.id, clone(shift));
      return clone(shift);
    },

    async listSales() {
      return Array.from(sales.values()).map(clone);
    },

    async saveSale(sale) {
      sales.set(sale.id, clone(sale));
      return clone(sale);
    },

    async listShortages() {
      return Array.from(shortages.values()).map(clone);
    },

    async saveShortage(item) {
      shortages.set(item.id, clone(item));
      return clone(item);
    },

    async deleteShortage(id) {
      shortages.delete(id);
    },

    async listCustomers() {
      return Array.from(customers.values()).map(clone);
    },

    async saveCustomer(customer) {
      customers.set(customer.id, clone(customer));
      return clone(customer);
    },

    async deleteCustomer(id) {
      customers.delete(id);
    },

    async listDebtEntries() {
      return Array.from(debtEntries.values()).map(clone);
    },

    async saveDebtEntry(entry) {
      debtEntries.set(entry.id, clone(entry));
      return clone(entry);
    },

    async deleteDebtEntry(id) {
      debtEntries.delete(id);
    },

    async getSettings() {
      return clone(settings);
    },

    async saveSettings(nextSettings) {
      settings = sanitizeSettings({ ...settings, ...nextSettings });
      return clone(settings);
    },

    async clearAllData() {
      products.clear();
      shifts.clear();
      sales.clear();
      shortages.clear();
      customers.clear();
      debtEntries.clear();
    },
  };
}

function openDatabase(dbName) {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(dbName, 4);

    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains('products')) {
        db.createObjectStore('products', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('settings')) {
        db.createObjectStore('settings', { keyPath: 'key' });
      }
      if (!db.objectStoreNames.contains('shifts')) {
        db.createObjectStore('shifts', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('sales')) {
        db.createObjectStore('sales', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('shortages')) {
        db.createObjectStore('shortages', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('customers')) {
        db.createObjectStore('customers', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('debtEntries')) {
        db.createObjectStore('debtEntries', { keyPath: 'id' });
      }
    };

    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

function runTx(db, storeName, mode, executor) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(storeName, mode);
    const store = tx.objectStore(storeName);
    let result;

    try {
      result = executor(store);
    } catch (err) {
      reject(err);
      return;
    }

    tx.oncomplete = () => resolve(result?.result ?? result);
    tx.onerror = () => reject(tx.error);
    tx.onabort = () => reject(tx.error);
  });
}

function getAll(db, storeName) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(storeName, 'readonly');
    const req = tx.objectStore(storeName).getAll();
    req.onsuccess = () => resolve(req.result || []);
    req.onerror = () => reject(req.error);
  });
}

export async function createIndexedDbStore(dbName = 'khair-al-sham-db') {
  if (typeof indexedDB === 'undefined') {
    return createMemoryStore();
  }

  const db = await openDatabase(dbName);

  return {
    async listProducts() {
      return getAll(db, 'products');
    },

    async saveProduct(product) {
      await runTx(db, 'products', 'readwrite', (store) => store.put(product));
      return clone(product);
    },

    async saveProducts(list) {
      await runTx(db, 'products', 'readwrite', (store) => {
        for (const product of list) {
          store.put(product);
        }
      });
    },

    async deleteProduct(id) {
      await runTx(db, 'products', 'readwrite', (store) => store.delete(id));
    },

    async listShifts() {
      return getAll(db, 'shifts');
    },

    async saveShift(shift) {
      await runTx(db, 'shifts', 'readwrite', (store) => store.put(shift));
      return clone(shift);
    },

    async listSales() {
      return getAll(db, 'sales');
    },

    async saveSale(sale) {
      await runTx(db, 'sales', 'readwrite', (store) => store.put(sale));
      return clone(sale);
    },

    async listShortages() {
      return getAll(db, 'shortages');
    },

    async saveShortage(item) {
      await runTx(db, 'shortages', 'readwrite', (store) => store.put(item));
      return clone(item);
    },

    async deleteShortage(id) {
      await runTx(db, 'shortages', 'readwrite', (store) => store.delete(id));
    },

    async listCustomers() {
      return getAll(db, 'customers');
    },

    async saveCustomer(customer) {
      await runTx(db, 'customers', 'readwrite', (store) => store.put(customer));
      return clone(customer);
    },

    async deleteCustomer(id) {
      await runTx(db, 'customers', 'readwrite', (store) => store.delete(id));
    },

    async listDebtEntries() {
      return getAll(db, 'debtEntries');
    },

    async saveDebtEntry(entry) {
      await runTx(db, 'debtEntries', 'readwrite', (store) => store.put(entry));
      return clone(entry);
    },

    async deleteDebtEntry(id) {
      await runTx(db, 'debtEntries', 'readwrite', (store) => store.delete(id));
    },

    async getSettings() {
      return new Promise((resolve, reject) => {
        const tx = db.transaction('settings', 'readonly');
        const req = tx.objectStore('settings').get('app');
        req.onsuccess = () => {
          resolve(sanitizeSettings(req.result?.value || {}));
        };
        req.onerror = () => reject(req.error);
      });
    },

    async saveSettings(nextSettings) {
      const current = await this.getSettings();
      const merged = sanitizeSettings({ ...current, ...nextSettings });
      await runTx(db, 'settings', 'readwrite', (store) =>
        store.put({ key: 'app', value: merged })
      );
      return clone(merged);
    },

    async clearAllData() {
      const storeNames = ['products', 'shifts', 'sales', 'shortages', 'customers', 'debtEntries'];
      for (const name of storeNames) {
        await runTx(db, name, 'readwrite', (store) => store.clear());
      }
    },
  };
}
