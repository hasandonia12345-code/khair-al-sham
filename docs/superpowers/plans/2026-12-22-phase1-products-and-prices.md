# Khair Al-Sham — Phase 1: Products & Fast Price Updates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build Phase 1 of the **خير الشام** offline-first supermarket PWA: project foundation, Arabic RTL mobile-first shell, product catalog (with barcode and weighted items), and fast individual + bulk market price updates.

**Architecture:** Zero-dependency Vanilla ES Modules PWA (`index.html`, `styles/app.css`, `src/`) backed by `IndexedDB` in the browser (with an identical in-memory store for Node TDD tests) and a cache-first Service Worker (`sw.js`). Pure business logic (`src/utils/`, `src/domain/`) is strictly separated from DOM rendering (`src/ui/`) so all calculations, barcode rules, and price adjustments are unit-tested via Node's built-in `node --test`.

**Tech Stack:** HTML5, CSS3 (RTL mobile-first), ES Modules JavaScript, IndexedDB, Service Worker + Web App Manifest, Node 18 `node --test` + `node:assert/strict`.

**Spec:** `docs/superpowers/specs/2026-12-22-khair-al-sham-design.md`

## Global Constraints

- App name: `خير الشام`
- Arabic RTL (`dir="rtl" lang="ar"`), mobile-first responsive UI with large touch targets, 4 bottom tabs (`البيع`, `المواد`, `النواقص`, `الديون`).
- Offline-first: zero external runtime dependencies or CDN calls; must run offline and deploy directly to GitHub Pages.
- Default currency: `ل.س` (configurable in settings; displayed as whole numbers by default).
- Equal permissions for owner and shift workers (no login/password barriers).
- Barcode support: HID external scanner (keyboard input + Enter) and manual search/entry; products without barcodes allowed.
- Weighted items: decimal quantities allowed (e.g., `0.5` kg).
- Optional fields: `costPrice` (سعر الشراء) and `expiryDate` (تاريخ الصلاحية) must never block creating or editing a product.

## Review Focus

1. **Duplicate barcode entry:** Adding or updating a product with a non-empty barcode already used by another product must throw a clear Arabic error rather than creating duplicate entries. (Pinned in Task 2)
2. **Negative or NaN prices on bulk market drops:** Applying a negative fixed amount or >100% drop must never produce negative or `NaN` prices; prices clamp to a minimum of `0` (or reject invalid non-numeric inputs). (Pinned in Task 2)
3. **Arabic-Indic digits (`٠١٢٣٤٥٦٧٨٩`) & whitespace:** Mobile Arabic keyboards frequently input Arabic-Indic numerals or trailing spaces in barcodes and prices; inputs must normalize cleanly before parsing or matching. (Pinned in Task 1 & Task 2)
4. **Non-barcode & weighted items:** Multiple products with empty barcode `""` must coexist without colliding on uniqueness, and decimal quantities (`0.25`, `0.5`) must be preserved accurately. (Pinned in Task 2)
5. **Partial updates preserving fields:** Fast price updates must modify only `price` and `updatedAt`, leaving `quantity`, `minStock`, `category`, `costPrice`, and `expiryDate` intact. (Pinned in Task 2 & Task 3)

---

### Task 1: Project Skeleton & Arabic/Number Formatting Utilities

**Files:**
- Create: `package.json`
- Create: `.gitignore`
- Create: `src/utils/format.js`
- Test: `tests/format.test.js`

**Interfaces:**
- Consumes: None
- Produces:
  - `normalizeDigits(input: string | number): string`
  - `parseNumber(input: string | number): number | null`
  - `formatCurrency(amount: number, currency?: string): string`

- [ ] **Step 1: Initialize `package.json`, `.gitignore`, and Git repo**

Create `package.json` with `"name": "khair-al-sham"`, `"type": "module"`, `"scripts": { "test": "node --test" }`, and `.gitignore` ignoring `node_modules/`, `.DS_Store`, and `*.log`.

- [ ] **Step 2: Write the failing test in `tests/format.test.js`**

```js
import test from 'node:test';
import assert from 'node:assert/strict';
import { normalizeDigits, parseNumber, formatCurrency } from '../src/utils/format.js';

test('normalizeDigits converts Arabic-Indic and Eastern Arabic digits and trims', () => {
  assert.equal(normalizeDigits(' ٠١٢٣٤٥٦٧٨٩ '), '0123456789');
  assert.equal(normalizeDigits('١٢٥٠٠'), '12500');
  assert.equal(normalizeDigits('۰٫۵'), '0.5');
});

test('parseNumber parses Arabic/Latin numbers and returns null for invalid input', () => {
  assert.equal(parseNumber('١٥٠٠٠'), 15000);
  assert.equal(parseNumber('0.5'), 0.5);
  assert.equal(parseNumber(''), null);
  assert.equal(parseNumber('abc'), null);
});

test('formatCurrency formats integer amounts with default SYP currency', () => {
  assert.equal(formatCurrency(15000), '15,000 ل.س');
  assert.equal(formatCurrency(0, 'ل.س'), '0 ل.س');
});
```

- [ ] **Step 3: Run test to verify it fails**

Run: `node --test tests/format.test.js`
Expected: FAIL (module not found)

- [ ] **Step 4: Implement `src/utils/format.js`**

Implement `normalizeDigits`, `parseNumber`, and `formatCurrency(amount, currency = 'ل.س')` using pure JS (mapping `\u0660-\u0669` and `\u06F0-\u06F9` to `0-9`, Arabic decimal separator `٫` to `.`, and `Intl.NumberFormat('en-US', { maximumFractionDigits: 0 })`).

- [ ] **Step 5: Run test to verify it passes**

Run: `node --test tests/format.test.js`
Expected: PASS (3 tests passing)

- [ ] **Step 6: Commit**

```bash
git add package.json .gitignore src/utils/format.js tests/format.test.js
git commit -m "chore: initialize project and add Arabic number formatting utils"
```

---

### Task 2: Product Catalog & Fast/Bulk Market Price Logic

**Files:**
- Create: `src/domain/products.js`
- Test: `tests/products.test.js`

**Interfaces:**
- Consumes: `normalizeDigits`, `parseNumber` from `src/utils/format.js`
- Produces:
  - `createProductRecord(input, existingProducts): Product`
  - `updateProductRecord(existing, patch, existingProducts): Product`
  - `findProductByBarcode(products, rawBarcode): Product | undefined`
  - `searchProducts(products, query): Product[]`
  - `applyBulkPriceChange(products, options): Array<{ product: Product, oldPrice: number, newPrice: number }>`
  - `Product` shape: `{ id, name, barcode, price, quantity, minStock, unit, category, costPrice, expiryDate, createdAt, updatedAt }`

- [ ] **Step 1: Write the failing test in `tests/products.test.js`**

Tests must assert:
1. Creating a valid product normalizes Arabic digits in barcode/price/quantity, allows decimal `quantity: 0.5` for `unit: 'kg'`, and keeps `costPrice: null` and `expiryDate: ''` optional.
2. Creating a product with a duplicate non-empty barcode throws an error; multiple products with empty barcode `''` succeed.
3. `findProductByBarcode` matches normalized Arabic-Indic digits with surrounding whitespace.
4. `updateProductRecord` with `{ price: '١٨٠٠٠' }` updates `price` and `updatedAt` while preserving `quantity`, `minStock`, `category`, `costPrice`, and `expiryDate`.
5. `applyBulkPriceChange` supports:
   - Percentage rise (`mode: 'percent', value: 10, roundTo: 500`) scoped to a category or `'all'`.
   - Fixed drop (`mode: 'fixed', value: -50000`) clamping `newPrice` to `0` (never negative or `NaN`).

- [ ] **Step 2: Run test to verify it fails**

Run: `node --test tests/products.test.js`
Expected: FAIL (module not found)

- [ ] **Step 3: Implement `src/domain/products.js`**

Implement all 5 exported functions cleanly with explicit Arabic validation error messages, `crypto.randomUUID()` for `id` (with fallback), rounding helper for `roundTo`, and non-negative clamping (`Math.max(0, ...)`).

- [ ] **Step 4: Run test to verify it passes**

Run: `node --test tests/products.test.js`
Expected: PASS (all product and bulk-pricing tests passing)

- [ ] **Step 5: Commit**

```bash
git add src/domain/products.js tests/products.test.js
git commit -m "feat: add product domain logic and bulk market price adjustments"
```

---

### Task 3: Offline Storage Layer (Memory + IndexedDB)

**Files:**
- Create: `src/storage/db.js`
- Test: `tests/storage.test.js`

**Interfaces:**
- Consumes: None
- Produces:
  - `createMemoryStore(): Store`
  - `createIndexedDbStore(dbName?: string): Promise<Store>`
  - `Store` methods:
    - `listProducts(): Promise<Product[]>`
    - `saveProduct(product): Promise<Product>`
    - `saveProducts(products): Promise<void>`
    - `deleteProduct(id): Promise<void>`
    - `getSettings(): Promise<{ currency: string }>`
    - `saveSettings(settings): Promise<{ currency: string }>`

- [ ] **Step 1: Write the failing test in `tests/storage.test.js`**

Test `createMemoryStore()` covering: empty initial list, saving and listing products, updating an existing product by `id`, batch `saveProducts`, deleting by `id`, and reading/updating `settings` with default `{ currency: 'ل.س' }`.

- [ ] **Step 2: Run test to verify it fails**

Run: `node --test tests/storage.test.js`
Expected: FAIL (module not found)

- [ ] **Step 3: Implement `src/storage/db.js`**

Implement `createMemoryStore()` (returning defensive clones) and `createIndexedDbStore(dbName = 'khair-al-sham-db')` with object stores `products` (`keyPath: 'id'`) and `settings` (`keyPath: 'key'`).

- [ ] **Step 4: Run test to verify it passes**

Run: `node --test tests/storage.test.js`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add src/storage/db.js tests/storage.test.js
git commit -m "feat: add offline IndexedDB and in-memory storage adapters"
```

---

### Task 4: Mobile-First RTL PWA Shell, Products UI & Fast Price Update UI

**Files:**
- Create: `index.html`
- Create: `manifest.json`
- Create: `sw.js`
- Create: `styles/app.css`
- Create: `src/ui/productsView.js`
- Create: `src/app.js`

**Interfaces:**
- Consumes: `formatCurrency`, `normalizeDigits` from `src/utils/format.js`; all exports from `src/domain/products.js`; `createIndexedDbStore` from `src/storage/db.js`.
- Produces: Complete usable Phase 1 PWA rendered in `index.html`.

- [ ] **Step 1: Create `manifest.json` and `sw.js`**

Configure Arabic app name `خير الشام`, `dir: "rtl"`, `lang: "ar"`, `display: "standalone"`, clean theme color, and cache-first offline Service Worker caching all static assets.

- [ ] **Step 2: Create `index.html` and `styles/app.css`**

Build the clean mobile-first RTL layout:
- Top bar: `خير الشام` + shift badge placeholder.
- Main content area with clean cards, large touch targets (`>= 44px`), high-contrast readable typography, and responsive desktop centering.
- Bottom 4-tab navigation: `البيع` (placeholder for Phase 2), `المواد` (active in Phase 1), `النواقص` (placeholder for Phase 3), `الديون` (placeholder for Phase 4).

- [ ] **Step 3: Implement `src/ui/productsView.js` and `src/app.js`**

Inside the `المواد` tab, provide three clean sub-modes via segmented buttons:
1. **قائمة المواد:** Search/barcode scan input (auto-focus friendly for HID scanner), product list showing name, price, stock, unit, and Edit/Delete actions, plus "+ إضافة مادة جديدة" button (barcode optional, costPrice optional, expiryDate optional, unit قطعة/كغ).
2. **تعديل سعر سريع:** Dedicated scan-and-update bar — scan barcode (Enter) -> product appears immediately with focus in the new price input -> hit Enter/حفظ to update in 2 seconds!
3. **تعديل أسعار السوق (جماعي):** Choose scope (كل المواد أو تصنيف محدد), direction (ارتفاع `+` أو انخفاض `-`), type (نسبة `%` أو مبلغ ثابت), optional rounding (`100` أو `500` ل.س), live preview of affected products before clicking "اعتماد التعديل".

- [ ] **Step 4: Run full test suite and verify no syntax/runtime errors**

Run: `node --test` and verify all ES module imports parse cleanly.
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add index.html manifest.json sw.js styles/app.css src/ui/productsView.js src/app.js
git commit -m "feat: add Phase 1 PWA UI for products and fast market price updates"
```
