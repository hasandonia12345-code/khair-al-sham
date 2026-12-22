# Khair Al-Sham — Phase 2: Fast Sales (POS) & Daily Shifts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build Phase 2 of **خير الشام**: shift management (open/close/handover by worker name), fast barcode/search checkout cart with automatic stock deduction and change calculation, and daily/shift sales reporting with invoice void/return support.

**Architecture:** Extend the existing zero-dependency ES Modules PWA. Add pure domain modules `src/domain/shifts.js` and `src/domain/sales.js` (100% unit-tested with `node --test`), upgrade `src/storage/db.js` (IndexedDB v2 adding `shifts` and `sales` stores), and add `src/ui/salesView.js` wired into `src/app.js` and the top bar shift badge.

**Tech Stack:** HTML5, CSS3, ES Modules JS, IndexedDB (v2), Service Worker (`khair-al-sham-v4`), Node 18 `node --test`.

**Spec:** `docs/superpowers/specs/2026-12-22-khair-al-sham-design.md`

## Global Constraints

- App name: `خير الشام`, Arabic RTL, mobile-first with large touch targets (`>= 44px`).
- Offline-first, zero external dependencies.
- Equal permissions for all workers and owner (no passwords; workers simply pick/enter their name to start a shift).
- All displayed prices and sale totals are in **SYP only (`ل.س`)**, computed live from `product.priceUsd * settings.exchangeRate` at the time of sale, and snapshotted on each saved invoice so future exchange rate changes never alter past sales history.
- Weighted items (`unit === 'kg'`) support decimal quantities in the cart (e.g., `0.25`, `0.5`).
- Delivery format: clean Git commits packaged as a single `.bundle` file.

## Review Focus

1. **Historical sale immutability on exchange rate change:** Changing tomorrow's USD exchange rate must NEVER retroactively alter past invoices' `totalSyp` or `unitPriceSyp`; every sale item snapshots its SYP price at checkout. (Pinned in Task 2)
2. **Never block a live customer checkout on zero recorded stock:** Deducting sold quantity from inventory must clamp at `0` (`Math.max(0, qty - sold)`) rather than throwing an error when a worker sells an item whose stock count wasn't entered yet. (Pinned in Task 2)
3. **Weighted decimal quantities & Arabic digits in cart/paid amount:** Typing `٠٫٥` kg or paid amount `٥٠٠٠٠` must parse cleanly and compute exact line totals and customer change. (Pinned in Task 2)
4. **Prevent double active shifts:** Opening a new shift while another shift is still open must cleanly close or reject until the active shift is closed, ensuring every sale belongs to exactly one active shift. (Pinned in Task 1)
5. **Voiding/returning an invoice restores stock cleanly:** Canceling a mistaken invoice must mark it voided (excluding it from daily/shift revenue totals) and restore the sold quantities back to product stock. (Pinned in Task 2 & Task 3)

---

### Task 1: Shifts Domain Logic (`src/domain/shifts.js`)

**Files:**
- Create: `src/domain/shifts.js`
- Test: `tests/shifts.test.js`

**Interfaces:**
- Consumes: None
- Produces:
  - `openShift(workerName, existingShifts): Shift`
  - `closeShift(shift, sales): Shift`
  - `getActiveShift(shifts): Shift | undefined`
  - `getKnownWorkers(shifts): string[]`
  - `Shift` shape: `{ id, workerName, status: 'open' | 'closed', openedAt, closedAt, totalSalesSyp, invoiceCount }`

- [ ] **Step 1: Write failing tests in `tests/shifts.test.js`** (open shift, reject empty name, reject opening second active shift while one is open, close shift computing `totalSalesSyp` and `invoiceCount` excluding voided sales, extract unique `getKnownWorkers`).
- [ ] **Step 2: Run `node --test tests/shifts.test.js` -> Verify RED.**
- [ ] **Step 3: Implement `src/domain/shifts.js`.**
- [ ] **Step 4: Run `npm test` -> Verify GREEN.**
- [ ] **Step 5: Commit.**

---

### Task 2: Sales Cart, Checkout, Stock Deduction & Daily Summaries (`src/domain/sales.js`)

**Files:**
- Create: `src/domain/sales.js`
- Test: `tests/sales.test.js`

**Interfaces:**
- Consumes: `parseNumber` from `src/utils/format.js`, `getProductSypPrice`, `getProductUsdPrice` from `src/domain/products.js`
- Produces:
  - `addItemToCart(cart, product, exchangeRate, qty?: number): CartItem[]`
  - `updateCartItemQty(cart, productId, rawQty): CartItem[]`
  - `calculateCartTotals(cart, rawPaidSyp?): { totalSyp, paidSyp, changeSyp }`
  - `createSaleRecord({ cart, shift, paidSyp, exchangeRate }): Sale`
  - `applySaleStockDeduction(products, sale): Product[]`
  - `voidSaleRecord(sale, products): { sale: Sale, updatedProducts: Product[] }`
  - `summarizeSales(sales, datePrefix?): { totalSyp, invoiceCount, byShift: Record<string, { workerName, totalSyp, invoiceCount }> }`

- [ ] **Step 1: Write failing tests in `tests/sales.test.js`** (adding barcode item increments qty, weighted decimal `٠٫٥` kg calculation, Arabic digits in `paidSyp` and `changeSyp`, snapshotting SYP price independent of future exchange rate changes, stock deduction clamping at 0, voiding sale restores stock and excludes from `summarizeSales`, daily summary groups by shift).
- [ ] **Step 2: Run `node --test tests/sales.test.js` -> Verify RED.**
- [ ] **Step 3: Implement `src/domain/sales.js`.**
- [ ] **Step 4: Run `npm test` -> Verify GREEN.**
- [ ] **Step 5: Commit.**

---

### Task 3: Offline Storage Upgrade — Shifts & Sales Stores (`src/storage/db.js`)

**Files:**
- Modify: `src/storage/db.js`
- Modify: `tests/storage.test.js`

**Interfaces:**
- Produces (added to both `createMemoryStore` and `createIndexedDbStore` v2):
  - `listShifts(): Promise<Shift[]>`
  - `saveShift(shift): Promise<Shift>`
  - `listSales(): Promise<Sale[]>`
  - `saveSale(sale): Promise<Sale>`

- [ ] **Step 1: Add failing storage tests for shifts & sales in `tests/storage.test.js`.**
- [ ] **Step 2: Run `node --test tests/storage.test.js` -> Verify RED.**
- [ ] **Step 3: Upgrade `src/storage/db.js` (IndexedDB version `1 -> 2` adding `shifts` and `sales` object stores cleanly without losing existing `products` or `settings`).**
- [ ] **Step 4: Run `npm test` -> Verify GREEN.**
- [ ] **Step 5: Commit.**

---

### Task 4: Fast Sales (POS) & Daily Shifts UI (`src/ui/salesView.js`, `src/app.js`, `sw.js`)

**Files:**
- Create: `src/ui/salesView.js`
- Modify: `src/app.js`
- Modify: `index.html`
- Modify: `sw.js` (add `./src/domain/shifts.js`, `./src/domain/sales.js`, `./src/ui/salesView.js`, bump cache to `khair-al-sham-v4`)

**Interfaces:**
- Consumes: `src/domain/shifts.js`, `src/domain/sales.js`, `src/domain/products.js`, `src/storage/db.js`, `src/utils/format.js`
- Produces: Complete Phase 2 interactive **البيع** tab (POS + Daily/Shift Reports) and live top-bar active shift indicator.

- [ ] **Step 1: Implement `src/ui/salesView.js`** with two sub-views:
  - **شاشة البيع:** Start-shift card if no active shift; barcode scan (`Enter` adds immediately & refocuses) + live name search; cart with `+/-` or decimal weight input; live total, paid amount & change calculator; big green `إتمام البيع (نقداً)` button; `تسليم/إغلاق الوردية` button.
  - **مبيعات اليوم والورديات:** Today's total SYP & invoice count, breakdown per shift, and today's invoice list with `إلغاء فاتورة` (void & restore stock).
- [ ] **Step 2: Wire `salesView` and live top-bar shift pill in `src/app.js` (make `البيع` the default active tab when a shift is open, or allow instant switching).**
- [ ] **Step 3: Update `sw.js` to cache new modules and bump cache to `khair-al-sham-v4`.**
- [ ] **Step 4: Run `node --check` on all JS files and `npm test` -> Verify all tests PASS.**
- [ ] **Step 5: Commit and generate `phase2-sales-shifts.bundle`.**
