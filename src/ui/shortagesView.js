import { openCameraScanner } from './cameraScanner.js';
import { formatCurrency } from '../utils/format.js';
import { findProductByBarcode, searchProducts, getProductSypPrice } from '../domain/products.js';
import {
  getAutoLowStockProducts,
  createManualShortage,
  toggleShortageStatus,
  calculateStocktakeDiff,
  applyStocktakeAdjustment,
} from '../domain/shortages.js';

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function unitLabel(unit) {
  return unit === 'kg' ? 'كغ' : 'قطعة';
}

export function createShortagesView({ store, getState, refreshState, notify }) {
  let subTab = 'list'; // 'list' | 'stocktake'
  let searchQuery = '';
  let selectedProductId = null;
  let actualQtyInput = '';

  function render(container) {
    const { products, shortages = [], settings } = getState();
    const lowStock = getAutoLowStockProducts(products);
    const pendingManual = shortages.filter((s) => s.status !== 'ordered');
    const totalAlerts = lowStock.length + pendingManual.length;

    container.innerHTML = `
      <div class="segmented" style="grid-template-columns:1fr 1fr;" role="tablist">
        <button type="button" class="seg-btn ${subTab === 'list' ? 'active' : ''}" data-sh-tab="list">النواقص (${totalAlerts})</button>
        <button type="button" class="seg-btn ${subTab === 'stocktake' ? 'active' : ''}" data-sh-tab="stocktake">جرد سريع</button>
      </div>
      <div id="shortages-subview"></div>
    `;

    container.querySelectorAll('[data-sh-tab]').forEach((btn) => {
      btn.addEventListener('click', () => {
        subTab = btn.dataset.shTab;
        render(container);
      });
    });

    const sub = container.querySelector('#shortages-subview');
    if (subTab === 'list') {
      renderShortagesList(sub, { lowStock, shortages, settings }, container);
    } else {
      renderStocktakeView(sub, { products, settings }, container);
    }
  }

  function renderShortagesList(target, ctx, rootContainer) {
    const { lowStock, shortages, settings } = ctx;
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;

    const sortedManual = [...shortages].sort((a, b) => {
      if (a.status !== b.status) return a.status === 'pending' ? -1 : 1;
      return (b.createdAt || '').localeCompare(a.createdAt || '');
    });

    target.innerHTML = `
      <form id="manual-shortage-form" class="card">
        <h2 class="card-title">إضافة نقص يدوي</h2>
        <div class="field">
          <label for="sh-name-input">اسم المادة المطلوبة *</label>
          <input id="sh-name-input" name="name" required placeholder="مثال: أكياس نايلون، سكر 1 كغ..." autocomplete="off" />
        </div>
        <div class="row">
          <div class="field" style="flex:1; margin-bottom:0;">
            <input id="sh-note-input" name="note" placeholder="ملاحظة أو كمية مطلوبة (اختياري)" autocomplete="off" />
          </div>
          <button type="submit" class="btn btn-primary" style="white-space:nowrap;">+ إضافة</button>
        </div>
      </form>

      <div class="card">
        <h2 class="card-title">نواقص تلقائية من المخزون (${lowStock.length})</h2>
        ${
          lowStock.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:12px 0;">ممتاز! لا توجد مواد وصلت إلى حد النقص.</p>`
            : lowStock
                .map(
                  (p) => `
              <div class="product-item" style="padding:10px; margin-bottom:8px;">
                <div>
                  <div class="product-name">${escapeHtml(p.name)}</div>
                  <div class="product-meta">
                    <span class="badge badge-warn">المتوفر: ${escapeHtml(p.quantity)} ${unitLabel(p.unit)}</span>
                    <span>حد النقص: ${escapeHtml(p.minStock)}</span>
                    <span>•</span>
                    <span>${escapeHtml(formatCurrency(getProductSypPrice(p, exchangeRate), currency))}</span>
                  </div>
                </div>
                <button type="button" class="btn btn-secondary btn-sm" data-goto-stocktake="${escapeHtml(p.id)}">تحديث الكمية</button>
              </div>
            `
                )
                .join('')
        }
      </div>

      <div class="card">
        <h2 class="card-title">قائمة النواقص اليدوية (${sortedManual.length})</h2>
        ${
          sortedManual.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:12px 0;">لا توجد نواقص يدوية مسجلة حالياً.</p>`
            : sortedManual
                .map((item) => {
                  const isOrdered = item.status === 'ordered';
                  return `
                    <div class="product-item" style="padding:10px; margin-bottom:8px; ${isOrdered ? 'opacity:0.65;' : ''}">
                      <div style="flex:1;">
                        <div class="product-name" style="${isOrdered ? 'text-decoration:line-through;' : ''}">
                          ${escapeHtml(item.name)}
                          ${isOrdered ? '<span class="badge">تم الطلب</span>' : ''}
                        </div>
                        ${
                          item.note
                            ? `<div class="product-meta"><span>${escapeHtml(item.note)}</span></div>`
                            : ''
                        }
                      </div>
                      <div class="row" style="gap:6px;">
                        <button type="button" class="btn btn-secondary btn-sm" data-toggle-sh="${escapeHtml(item.id)}">
                          ${isOrdered ? 'إرجاع' : 'تم الطلب'}
                        </button>
                        <button type="button" class="btn btn-danger btn-sm" data-del-sh="${escapeHtml(item.id)}">حذف</button>
                      </div>
                    </div>
                  `;
                })
                .join('')
        }
      </div>
    `;

    target.querySelector('#manual-shortage-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const name = target.querySelector('#sh-name-input').value;
      const note = target.querySelector('#sh-note-input').value;
      try {
        const record = createManualShortage({ name, note });
        await store.saveShortage(record);
        await refreshState();
        notify(`أُضيف إلى النواقص: ${record.name}`);
        render(rootContainer);
      } catch (err) {
        notify(err.message, true);
      }
    });

    target.querySelectorAll('[data-goto-stocktake]').forEach((btn) => {
      btn.addEventListener('click', () => {
        selectedProductId = btn.dataset.gotoStocktake;
        actualQtyInput = '';
        subTab = 'stocktake';
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-toggle-sh]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const item = shortages.find((s) => s.id === btn.dataset.toggleSh);
        if (!item) return;
        const nextStatus = item.status === 'ordered' ? 'pending' : 'ordered';
        const updated = toggleShortageStatus(item, nextStatus);
        await store.saveShortage(updated);
        await refreshState();
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-del-sh]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        await store.deleteShortage(btn.dataset.delSh);
        await refreshState();
        notify('تم حذف العنصر من النواقص');
        render(rootContainer);
      });
    });
  }

  function renderStocktakeView(target, ctx, rootContainer) {
    const { products } = ctx;
    const selected = products.find((p) => p.id === selectedProductId) || null;
    const searchMatches = searchQuery ? searchProducts(products, searchQuery).slice(0, 6) : [];

    let diffHtml = '';
    if (selected && actualQtyInput.trim() !== '') {
      try {
        const d = calculateStocktakeDiff(selected, actualQtyInput);
        if (d.status === 'match') {
          diffHtml = `<div class="badge" style="background:var(--success-bg); color:var(--success-text); font-size:0.95rem; padding:6px 12px;">مطابق تماماً (الفرق: 0)</div>`;
        } else if (d.status === 'shortage') {
          diffHtml = `<div class="badge badge-warn" style="background:var(--danger-soft); color:var(--danger-text); font-size:0.95rem; padding:6px 12px;">عجز: ${escapeHtml(d.diff)} ${unitLabel(d.unit)}</div>`;
        } else {
          diffHtml = `<div class="badge" style="background:var(--info-bg); color:var(--info-text); font-size:0.95rem; padding:6px 12px;">زيادة: +${escapeHtml(d.diff)} ${unitLabel(d.unit)}</div>`;
        }
      } catch (err) {
        diffHtml = `<div style="color:var(--danger-text); font-size:0.88rem;">${escapeHtml(err.message)}</div>`;
      }
    }

    target.innerHTML = `
      <div class="card">
        <h2 class="card-title">بحث أو مسح مادة للجرد</h2>
        <form id="st-search-form" class="row">
          <input id="st-search-input" type="search" placeholder="امسح الباركود أو ابحث بالاسم..." value="${escapeHtml(searchQuery)}" autocomplete="off" />
          <button type="button" id="btn-scan-st-barcode" class="btn btn-secondary" title="مسح بالكاميرا">📷</button>
          <button type="submit" class="btn btn-primary">بحث</button>
        </form>
        ${
          searchMatches.length
            ? `<div style="margin-top:10px; display:flex; flex-direction:column; gap:6px;">
                ${searchMatches
                  .map(
                    (p) => `
                  <button type="button" class="btn btn-secondary" style="justify-content:space-between;" data-pick-st="${escapeHtml(p.id)}">
                    <span>${escapeHtml(p.name)}</span>
                    <strong>${escapeHtml(p.quantity)} ${unitLabel(p.unit)}</strong>
                  </button>
                `
                  )
                  .join('')}
              </div>`
            : ''
        }
      </div>

      ${
        selected
          ? `<form id="st-apply-form" class="card" style="background:var(--surface-soft); border-color:var(--border);">
              <h2 class="card-title">${escapeHtml(selected.name)}</h2>
              <div class="preview-row" style="margin-bottom:10px;">
                <span>الكمية المسجّلة في التطبيق</span>
                <strong>${escapeHtml(selected.quantity)} ${unitLabel(selected.unit)}</strong>
              </div>
              <div class="field">
                <label for="st-actual-input">الكمية الفعلية على الرف (${unitLabel(selected.unit)}) *</label>
                <input id="st-actual-input" inputmode="decimal" required placeholder="أدخل العدد الفعلي..." value="${escapeHtml(actualQtyInput)}" />
              </div>
              <div id="st-diff-box" style="margin-bottom:12px;">${diffHtml}</div>
              <div class="row">
                <button type="submit" class="btn btn-primary" style="flex:1;">اعتماد وتحديث الكمية</button>
                <button type="button" id="btn-st-cancel" class="btn btn-secondary">إلغاء</button>
              </div>
            </form>`
          : `<div class="card empty-state"><p>امسح باركود المادة أو ابحث عنها بالأعلى لبدء الجرد السريع.</p></div>`
      }
    `;

    const searchInput = target.querySelector('#st-search-input');
    searchInput.addEventListener('input', (e) => {
      searchQuery = e.target.value;
      renderStocktakeView(target, ctx, rootContainer);
      const next = target.querySelector('#st-search-input');
      if (next) {
        next.focus();
        next.setSelectionRange(next.value.length, next.value.length);
      }
    });

    target.querySelector('#st-search-form').addEventListener('submit', (e) => {
      e.preventDefault();
      const raw = searchInput.value.trim();
      if (!raw) return;
      const found = findProductByBarcode(products, raw) || searchProducts(products, raw)[0];
      if (!found) {
        notify('لم يتم العثور على مادة مطابقة', true);
        return;
      }
      selectedProductId = found.id;
      actualQtyInput = '';
      searchQuery = '';
      render(rootContainer);
    });

    const scanBtn = target.querySelector('#btn-scan-st-barcode');
    if (scanBtn) {
      scanBtn.addEventListener('click', () => {
        openCameraScanner({
          onDetected: (code) => {
            const found = findProductByBarcode(products, code);
            if (!found) {
              notify('لم يتم العثور على مادة بالباركود: ' + code, true);
              return;
            }
            selectedProductId = found.id;
            actualQtyInput = '';
            searchQuery = '';
            render(rootContainer);
          },
          onError: (msg) => notify(msg, true),
        });
      });
    }

    target.querySelectorAll('[data-pick-st]').forEach((btn) => {
      btn.addEventListener('click', () => {
        selectedProductId = btn.dataset.pickSt;
        actualQtyInput = '';
        searchQuery = '';
        render(rootContainer);
      });
    });

    const actualInput = target.querySelector('#st-actual-input');
    if (actualInput && selected) {
      actualInput.addEventListener('focus', () => {
        setTimeout(() => {
          actualInput.scrollIntoView({ behavior: 'smooth', block: 'center' });
        }, 120);
      });
      actualInput.addEventListener('input', (e) => {
        actualQtyInput = e.target.value;
        const diffBox = target.querySelector('#st-diff-box');
        if (!diffBox) return;
        if (actualQtyInput.trim() === '') {
          diffBox.innerHTML = '';
          return;
        }
        try {
          const d = calculateStocktakeDiff(selected, actualQtyInput);
          if (d.status === 'match') {
            diffBox.innerHTML = `<div class="badge" style="background:var(--success-bg); color:var(--success-text); font-size:0.95rem; padding:6px 12px;">مطابق تماماً (الفرق: 0)</div>`;
          } else if (d.status === 'shortage') {
            diffBox.innerHTML = `<div class="badge badge-warn" style="background:var(--danger-soft); color:var(--danger-text); font-size:0.95rem; padding:6px 12px;">عجز: ${escapeHtml(d.diff)} ${unitLabel(d.unit)}</div>`;
          } else {
            diffBox.innerHTML = `<div class="badge" style="background:var(--info-bg); color:var(--info-text); font-size:0.95rem; padding:6px 12px;">زيادة: +${escapeHtml(d.diff)} ${unitLabel(d.unit)}</div>`;
          }
        } catch (err) {
          diffBox.innerHTML = `<div style="color:var(--danger-text); font-size:0.88rem;">${escapeHtml(err.message)}</div>`;
        }
      });
    }

    const cancelBtn = target.querySelector('#btn-st-cancel');
    if (cancelBtn) {
      cancelBtn.addEventListener('click', () => {
        selectedProductId = null;
        actualQtyInput = '';
        render(rootContainer);
      });
    }

    const applyForm = target.querySelector('#st-apply-form');
    if (applyForm && selected) {
      applyForm.addEventListener('submit', async (e) => {
        e.preventDefault();
        try {
          const updated = applyStocktakeAdjustment(selected, actualQtyInput);
          await store.saveProduct(updated);
          await refreshState();
          notify(`تم تحديث مخزون "${updated.name}" إلى ${updated.quantity} ${unitLabel(updated.unit)}`);
          selectedProductId = null;
          actualQtyInput = '';
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });
    }
  }

  return { render };
}
