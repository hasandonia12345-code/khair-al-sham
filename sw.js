const CACHE_NAME = 'khair-al-sham-v7';
const STATIC_ASSETS = [
  './',
  './index.html',
  './manifest.json',
  './styles/app.css',
  './src/app.js',
  './src/utils/format.js',
  './src/domain/products.js',
  './src/domain/shifts.js',
  './src/domain/sales.js',
  './src/storage/db.js',
  './src/ui/productsView.js',
  './src/ui/salesView.js',
  './src/ui/cameraScanner.js',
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

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') {
    return;
  }

  event.respondWith(
    caches.match(event.request).then((cached) => {
      if (cached) {
        return cached;
      }
      return fetch(event.request).then((response) => {
        if (response && response.status === 200 && response.type === 'basic') {
          const clone = response.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(event.request, clone));
        }
        return response;
      });
    })
  );
});
