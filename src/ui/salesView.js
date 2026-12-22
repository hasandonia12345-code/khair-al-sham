import { openCameraScanner } from './cameraScanner.js';
import { formatCurrency } from '../utils/format.js';
import {
  findProductByBarcode,
  searchProducts,
  getProductSypPrice,
} from '../domain/products.js';
import {
  openShift,
  closeShift,
  getActiveShift,
  getKnownWorkers,
} from '../domain/shifts.js';
import {
  addItemToCart,
  updateCartItemQty,
  calculateCartTotals,
  createSaleRecord,
  applySaleStockDeduction,
  voidSaleRecord,
  summarizeSales,
} from '../domain/sales.js';

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function getTodayPrefix() {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

function formatTime(iso) {
  if (!iso) return '';
  try {
    return new Date(iso).toLocaleTimeString('ar-SY', { hour: '2-digit', minute: '2-digit' });
  } catch {
    return '';
  }
}

export function createSalesView({ store, getState, refreshState, notify, updateShiftBadge }) {
  let subTab = 'pos'; // 'pos' | 'summary'
  let cart = [];
  let paidSyp = '';
  let searchQuery = '';

  function render(container) {
    const { products, shifts, sales, settings } = getState();
    const activeShift = getActiveShift(shifts);
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;
    const todayPrefix = getTodayPrefix();
    const todaySummary = summarizeSales(sales, todayPrefix);

    container.innerHTML = `
      <div class="segmented" style="grid-template-columns:1fr 1fr;" role="tablist">
        <button type="button" class="seg-btn ${subTab === 'pos' ? 'active' : ''}" data-sales-tab="pos">شاشة البيع</button>
        <button type="button" class="seg-btn ${subTab === 'summary' ? 'active' : ''}" data-sales-tab="summary">مبيعات اليوم (${todaySummary.invoiceCount})</button>
      </div>
      <div id="sales-subview"></div>
    `;

    container.querySelectorAll('[data-sales-tab]').forEach((btn) => {
      btn.addEventListener('click', () => {
        subTab = btn.dataset.salesTab;
        render(container);
      });
    });

    const sub = container.querySelector('#sales-subview');
    if (subTab === 'pos') {
      renderPosView(sub, { products, shifts, sales, activeShift, currency, exchangeRate }, container);
    } else {
      renderSummaryView(sub, { products, shifts, sales, todaySummary, todayPrefix, currency }, container);
    }
  }

  function renderPosView(target, ctx, rootContainer) {
    const { products, shifts, sales, activeShift, currency, exchangeRate } = ctx;

    if (!activeShift) {
      const knownWorkers = getKnownWorkers(shifts);
      target.innerHTML = `
        <form id="open-shift-form" class="card">
          <h2 class="card-title">فتح وردية جديدة</h2>
          <p style="margin:0 0 12px; color:var(--muted); font-size:0.9rem;">
            اكتب اسم الموظف لبدء البيع وحساب مبيعات هذه الوردية بشكل منفصل.
          </p>
          ${
            knownWorkers.length
              ? `<div class="row-wrap" style="margin-bottom:10px;">
                  ${knownWorkers
                    .map(
                      (name) =>
                        `<button type="button" class="btn btn-secondary btn-sm" data-worker-chip="${escapeHtml(name)}">${escapeHtml(name)}</button>`
                    )
                    .join('')}
                </div>`
              : ''
          }
          <div class="field">
            <label>اسم الموظف *</label>
            <input id="worker-name-input" name="workerName" required placeholder="مثال: أحمد" autocomplete="off" />
          </div>
          <button type="submit" class="btn btn-primary btn-full">بدء الوردية</button>
        </form>
      `;

      target.querySelectorAll('[data-worker-chip]').forEach((btn) => {
        btn.addEventListener('click', () => {
          target.querySelector('#worker-name-input').value = btn.dataset.workerChip;
        });
      });

      target.querySelector('#open-shift-form').addEventListener('submit', async (e) => {
        e.preventDefault();
        const name = target.querySelector('#worker-name-input').value;
        try {
          const shift = openShift(name, getState().shifts);
          await store.saveShift(shift);
          await refreshState();
          updateShiftBadge();
          notify(`تم فتح وردية باسم: ${shift.workerName}`);
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });
      return;
    }

    const totals = calculateCartTotals(cart, paidSyp);
    const searchMatches = searchQuery ? searchProducts(products, searchQuery).slice(0, 6) : [];
    const shiftSales = sales.filter((s) => s.shiftId === activeShift.id && s.status !== 'voided');
    const shiftTotalSyp = shiftSales.reduce((sum, s) => sum + (s.totalSyp || 0), 0);

    target.innerHTML = `
      <div class="card" style="background:var(--surface-soft); border-color:#b7d7c5; padding:10px 14px;">
        <div class="row" style="justify-content:space-between; flex-wrap:wrap;">
          <div>
            <strong>وردية: ${escapeHtml(activeShift.workerName)}</strong>
            <div style="font-size:0.84rem; color:var(--muted);">
              مبيعات الوردية: <strong>${escapeHtml(formatCurrency(shiftTotalSyp, currency))}</strong> (${shiftSales.length} فاتورة)
            </div>
          </div>
          <button type="button" id="btn-close-shift" class="btn btn-danger btn-sm">إغلاق وتسليم الوردية</button>
        </div>
      </div>

      <div class="card">
        <form id="pos-scan-form" class="row">
          <input id="pos-barcode-input" type="search" placeholder="امسح الباركود أو ابحث باسم المادة..." value="${escapeHtml(searchQuery)}" autocomplete="off" />
          <button type="button" id="btn-scan-pos-barcode" class="btn btn-secondary" title="مسح بالكاميرا">📷</button>
          <button type="submit" class="btn btn-primary" style="white-space:nowrap;">إضافة</button>
        </form>
        ${
          searchMatches.length
            ? `<div style="margin-top:10px; display:flex; flex-direction:column; gap:6px;">
                ${searchMatches
                  .map(
                    (p) => `
                  <button type="button" class="btn btn-secondary" style="justify-content:space-between;" data-add-product="${escapeHtml(p.id)}">
                    <span>${escapeHtml(p.name)}</span>
                    <strong>${escapeHtml(formatCurrency(getProductSypPrice(p, exchangeRate), currency))}</strong>
                  </button>
                `
                  )
                  .join('')}
              </div>`
            : ''
        }
      </div>

      <div class="card">
        <div class="row" style="justify-content:space-between; margin-bottom:8px;">
          <h2 class="card-title" style="margin:0;">سلة الفاتورة (${cart.length})</h2>
          ${cart.length ? `<button type="button" id="btn-clear-cart" class="btn btn-danger btn-sm">تفريغ</button>` : ''}
        </div>
        ${
          cart.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:16px 0;">السلة فارغة — امسح باركود مادة أو ابحث بالاسم للبدء.</p>`
            : cart
                .map(
                  (item) => `
              <div class="product-item" style="padding:10px; margin-bottom:8px;">
                <div style="flex:1;">
                  <div class="product-name">${escapeHtml(item.name)}</div>
                  <div class="product-meta">
                    <span>سعر الوحدة: ${escapeHtml(formatCurrency(item.unitPriceSyp, currency))}</span>
                    <span>•</span>
                    <strong>${escapeHtml(formatCurrency(item.lineTotalSyp, currency))}</strong>
                  </div>
                </div>
                <div class="row" style="gap:6px;">
                  <button type="button" class="btn btn-secondary btn-sm" data-qty-dec="${escapeHtml(item.productId)}">-</button>
                  <input type="text" inputmode="decimal" style="width:64px; min-height:38px; text-align:center; padding:4px;" data-qty-input="${escapeHtml(item.productId)}" value="${escapeHtml(item.qty)}" />
                  <button type="button" class="btn btn-secondary btn-sm" data-qty-inc="${escapeHtml(item.productId)}">+</button>
                </div>
              </div>
            `
                )
                .join('')
        }

        <div style="border-top:1.5px solid var(--border); margin-top:12px; padding-top:12px;">
          <div class="row" style="justify-content:space-between; margin-bottom:10px;">
            <span style="font-size:1.05rem; font-weight:700;">الإجمالي:</span>
            <span class="price-tag" style="font-size:1.35rem;">${escapeHtml(formatCurrency(totals.totalSyp, currency))}</span>
          </div>
          <div class="grid-2" style="align-items:end; margin-bottom:10px;">
            <div class="field" style="margin-bottom:0;">
              <label for="pos-paid-input">المبلغ المدفوع (اختياري)</label>
              <input id="pos-paid-input" inputmode="decimal" placeholder="${escapeHtml(totals.totalSyp)}" value="${escapeHtml(paidSyp)}" />
            </div>
            <div class="field" style="margin-bottom:0;">
              <label>الباقي للزبون</label>
              <div id="pos-change-value" style="min-height:46px; display:flex; align-items:center; padding:0 12px; border-radius:10px; background:var(--surface-soft); font-weight:800; color:var(--primary-dark);">
                ${escapeHtml(formatCurrency(totals.changeSyp, currency))}
              </div>
            </div>
          </div>
          <button type="button" id="btn-complete-sale" class="btn btn-primary btn-full" ${cart.length === 0 ? 'disabled style="opacity:0.55;"' : ''}>
            إتمام البيع (نقداً)
          </button>
        </div>
      </div>
    `;

    const scanInput = target.querySelector('#pos-barcode-input');
    if (window.matchMedia && window.matchMedia('(pointer: fine)').matches) {
      scanInput.focus();
    }

    scanInput.addEventListener('input', (e) => {
      searchQuery = e.target.value;
      renderPosView(target, ctx, rootContainer);
      const nextInput = target.querySelector('#pos-barcode-input');
      if (nextInput) {
        nextInput.focus();
        nextInput.setSelectionRange(nextInput.value.length, nextInput.value.length);
      }
    });

    const scanPosBtn = target.querySelector('#btn-scan-pos-barcode');
    if (scanPosBtn) {
      scanPosBtn.addEventListener('click', () => {
        openCameraScanner({
          onDetected: (code) => {
            const prod = findProductByBarcode(products, code);
            if (!prod) {
              notify('لم يتم العثور على مادة بالباركود: ' + code, true);
              return;
            }
            cart = addItemToCart(cart, prod, exchangeRate, 1);
            searchQuery = '';
            notify('أُضيفت: ' + prod.name);
            render(rootContainer);
          },
          onError: (msg) => notify(msg, true),
        });
      });
    }

    target.querySelector('#pos-scan-form').addEventListener('submit', (e) => {
      e.preventDefault();
      const raw = scanInput.value.trim();
      if (!raw) return;

      const byBarcode = findProductByBarcode(products, raw);
      const targetProduct = byBarcode || searchProducts(products, raw)[0];

      if (!targetProduct) {
        notify('لم يتم العثور على مادة مطابقة', true);
        return;
      }

      cart = addItemToCart(cart, targetProduct, exchangeRate, 1);
      searchQuery = '';
      notify(`أُضيفت: ${targetProduct.name}`);
      render(rootContainer);
    });

    target.querySelectorAll('[data-add-product]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const prod = products.find((p) => p.id === btn.dataset.addProduct);
        if (!prod) return;
        cart = addItemToCart(cart, prod, exchangeRate, 1);
        searchQuery = '';
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-qty-dec]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.dataset.qtyDec;
        const item = cart.find((i) => i.productId === id);
        if (!item) return;
        const step = item.unit === 'kg' ? 0.5 : 1;
        cart = updateCartItemQty(cart, id, item.qty - step);
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-qty-inc]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.dataset.qtyInc;
        const item = cart.find((i) => i.productId === id);
        if (!item) return;
        const step = item.unit === 'kg' ? 0.5 : 1;
        cart = updateCartItemQty(cart, id, item.qty + step);
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-qty-input]').forEach((input) => {
      input.addEventListener('change', (e) => {
        cart = updateCartItemQty(cart, input.dataset.qtyInput, e.target.value);
        render(rootContainer);
      });
    });

    const clearBtn = target.querySelector('#btn-clear-cart');
    if (clearBtn) {
      clearBtn.addEventListener('click', () => {
        cart = [];
        paidSyp = '';
        render(rootContainer);
      });
    }

    const paidInput = target.querySelector('#pos-paid-input');
    if (paidInput) {
      paidInput.addEventListener('focus', () => {
        setTimeout(() => {
          paidInput.scrollIntoView({ behavior: 'smooth', block: 'center' });
        }, 120);
      });
      paidInput.addEventListener('input', (e) => {
        paidSyp = e.target.value;
        const nextTotals = calculateCartTotals(cart, paidSyp);
        const changeBox = target.querySelector('#pos-change-value');
        if (changeBox) {
          changeBox.textContent = formatCurrency(nextTotals.changeSyp, currency);
        }
      });
    }

    target.querySelector('#btn-complete-sale').addEventListener('click', async () => {
      try {
        const sale = createSaleRecord({
          cart,
          shift: activeShift,
          paidSyp,
          exchangeRate,
        });
        const updatedProducts = applySaleStockDeduction(getState().products, sale);
        await store.saveSale(sale);
        if (updatedProducts.length) {
          await store.saveProducts(updatedProducts);
        }
        await refreshState();
        cart = [];
        paidSyp = '';
        searchQuery = '';
        notify(`تمت الفاتورة بنجاح — ${formatCurrency(sale.totalSyp, currency)}`);
        render(rootContainer);
      } catch (err) {
        notify(err.message, true);
      }
    });

    target.querySelector('#btn-close-shift').addEventListener('click', async () => {
      const closed = closeShift(activeShift, sales);
      const confirmClose = confirm(
        `إغلاق وردية "${closed.workerName}"؟\nعدد الفواتير: ${closed.invoiceCount}\nإجمالي المبيعات: ${formatCurrency(closed.totalSalesSyp, currency)}`
      );
      if (!confirmClose) return;
      await store.saveShift(closed);
      await refreshState();
      updateShiftBadge();
      cart = [];
      paidSyp = '';
      notify(`تم إغلاق وردية ${closed.workerName} (${formatCurrency(closed.totalSalesSyp, currency)})`);
      render(rootContainer);
    });
  }

  function renderSummaryView(target, ctx, rootContainer) {
    const { products, sales, todaySummary, todayPrefix, currency } = ctx;
    const todaySales = sales
      .filter((s) => (s.createdAt || '').startsWith(todayPrefix))
      .sort((a, b) => (b.createdAt || '').localeCompare(a.createdAt || ''));
    const shiftRows = Object.values(todaySummary.byShift);

    target.innerHTML = `
      <div class="grid-2" style="margin-bottom:12px;">
        <div class="card" style="margin-bottom:0; text-align:center;">
          <div style="font-size:0.85rem; color:var(--muted);">إجمالي مبيعات اليوم</div>
          <div class="price-tag" style="font-size:1.3rem; margin-top:4px;">${escapeHtml(formatCurrency(todaySummary.totalSyp, currency))}</div>
        </div>
        <div class="card" style="margin-bottom:0; text-align:center;">
          <div style="font-size:0.85rem; color:var(--muted);">عدد فواتير اليوم</div>
          <div class="price-tag" style="font-size:1.3rem; margin-top:4px;">${todaySummary.invoiceCount}</div>
        </div>
      </div>

      ${
        shiftRows.length
          ? `<div class="card">
              <h2 class="card-title">توزيع المبيعات حسب الوردية</h2>
              ${shiftRows
                .map(
                  (row) => `
                <div class="preview-row">
                  <span><strong>${escapeHtml(row.workerName)}</strong> (${row.invoiceCount} فاتورة)</span>
                  <strong>${escapeHtml(formatCurrency(row.totalSyp, currency))}</strong>
                </div>
              `
                )
                .join('')}
            </div>`
          : ''
      }

      <div class="card">
        <h2 class="card-title">فواتير اليوم</h2>
        ${
          todaySales.length === 0
            ? `<p style="color:var(--muted); text-align:center;">لا توجد فواتير مسجلة اليوم بعد.</p>`
            : todaySales
                .map((sale) => {
                  const isVoided = sale.status === 'voided';
                  return `
                    <div class="product-item" style="${isVoided ? 'opacity:0.6;' : ''}">
                      <div>
                        <div class="product-name" style="${isVoided ? 'text-decoration:line-through;' : ''}">
                          ${escapeHtml(formatCurrency(sale.totalSyp, currency))}
                          ${isVoided ? '<span class="badge badge-warn">ملغاة</span>' : ''}
                        </div>
                        <div class="product-meta">
                          <span>${escapeHtml(sale.workerName)}</span>
                          <span>•</span>
                          <span>${escapeHtml(formatTime(sale.createdAt))}</span>
                          <span>•</span>
                          <span>${sale.items.length} مواد</span>
                        </div>
                      </div>
                      ${
                        !isVoided
                          ? `<button type="button" class="btn btn-danger btn-sm" data-void-sale="${escapeHtml(sale.id)}">إلغاء وإرجاع</button>`
                          : ''
                      }
                    </div>
                  `;
                })
                .join('')
        }
      </div>
    `;

    target.querySelectorAll('[data-void-sale]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const sale = sales.find((s) => s.id === btn.dataset.voidSale);
        if (!sale) return;
        if (!confirm(`هل تريد إلغاء هذه الفاتورة (${formatCurrency(sale.totalSyp, currency)}) وإرجاع الكميات للمخزون؟`)) {
          return;
        }
        try {
          const { sale: voidedSale, updatedProducts } = voidSaleRecord(sale, products);
          await store.saveSale(voidedSale);
          if (updatedProducts.length) {
            await store.saveProducts(updatedProducts);
          }
          await refreshState();
          notify('تم إلغاء الفاتورة وإرجاع الكميات للمخزون');
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });
    });
  }

  return { render };
}
