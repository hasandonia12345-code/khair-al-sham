const CACHE_NAME = 'khair-al-sham-v21';
const STATIC_ASSETS = [
  './',
  './index.html',
  './manifest.json',
  './icons/icon-192.png',
  './icons/icon-512.png',
  './styles/app.css?v=21',
  './src/app.js?v=21',
  './src/utils/format.js',
  './src/utils/xlsxReader.js',
  './src/utils/voiceInput.js',
  './src/utils/uiHelpers.js',
  './src/utils/posFeedback.js',
  './src/domain/products.js',
  './src/domain/shifts.js',
  './src/domain/sales.js',
  './src/domain/reports.js',
  './src/domain/shortages.js',
  './src/domain/debts.js',
  './src/domain/backup.js',
  './src/domain/importProducts.js',
  './src/storage/db.js',
  './src/ui/productsView.js',
  './src/ui/salesView.js',
  './src/ui/shortagesView.js',
  './src/ui/debtsView.js',
  './src/ui/dataView.js',
  './src/ui/cameraScanner.js',
  './src/ui/confirmModal.js',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(STATIC_ASSETS))
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((key) => key !== CACHE_NAME).map((key) => caches.delete(key)))
    )
  );
  self.clients.claim();
});

// Network-first with offline cache fallback so updates show immediately on GitHub Pages
self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') {
    return;
  }

  event.respondWith(
    fetch(event.request, { cache: 'no-cache' })
      .then((response) => {
        if (response && response.status === 200 && response.type === 'basic') {
          const clone = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(event.request, clone));
        }
        return response;
      })
      .catch(() => caches.match(event.request, { ignoreSearch: true }))
  );
});
