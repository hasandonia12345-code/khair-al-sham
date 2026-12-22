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

    async getSettings() {
      return clone(settings);
    },

    async saveSettings(nextSettings) {
      settings = sanitizeSettings({ ...settings, ...nextSettings });
      return clone(settings);
    },
  };
}

function openDatabase(dbName) {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(dbName, 1);

    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains('products')) {
        db.createObjectStore('products', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('settings')) {
        db.createObjectStore('settings', { keyPath: 'key' });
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

export async function createIndexedDbStore(dbName = 'khair-al-sham-db') {
  if (typeof indexedDB === 'undefined') {
    return createMemoryStore();
  }

  const db = await openDatabase(dbName);

  return {
    async listProducts() {
      return new Promise((resolve, reject) => {
        const tx = db.transaction('products', 'readonly');
        const req = tx.objectStore('products').getAll();
        req.onsuccess = () => resolve(req.result || []);
        req.onerror = () => reject(req.error);
      });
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
  };
}
