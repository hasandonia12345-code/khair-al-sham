import { openCameraScanner } from './cameraScanner.js';
import { confirmAction } from './confirmModal.js';
import { startArabicVoiceInput, parseSpokenProductEntry, isLikelyBarcode } from '../utils/voiceInput.js';
import { formatCurrency } from '../utils/format.js';
import { getTopSellingProducts, applyQuickCashChip } from '../utils/uiHelpers.js';
import { playPosFeedback, isPosSoundMuted, togglePosSoundMuted } from '../utils/posFeedback.js';
import {
  createProductRecord,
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
import { buildSalesReport } from '../domain/reports.js';
import {
  createCustomerRecord,
  createDebtEntryRecord,
} from '../domain/debts.js';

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
  let subTab = 'pos'; // 'pos' | 'summary' | 'reports'
  let reportPeriod = 'week'; // 'today' | 'week' | 'month' | 'all'
  let cart = [];
  let paidSyp = '';
  let paymentMethod = 'cash'; // 'cash' | 'credit'
  let selectedCustomerId = '';
  let showQuickCustomer = false;
  let searchQuery = '';
  let quickAddDraft = null;
  let quickAddCurrency = 'usd';
  let expandedSaleId = null;

  function render(container) {
    const { products, shifts, sales, customers = [], debtEntries = [], settings } = getState();
    const activeShift = getActiveShift(shifts);
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;
    const todayPrefix = getTodayPrefix();
    const todaySummary = summarizeSales(sales, todayPrefix);

    container.innerHTML = `
      <div class="segmented" role="tablist">
        <button type="button" class="seg-btn ${subTab === 'pos' ? 'active' : ''}" data-sales-tab="pos">شاشة البيع</button>
        <button type="button" class="seg-btn ${subTab === 'summary' ? 'active' : ''}" data-sales-tab="summary">اليوم (${todaySummary.invoiceCount})</button>
        <button type="button" class="seg-btn ${subTab === 'reports' ? 'active' : ''}" data-sales-tab="reports">📊 التقارير</button>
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
      renderPosView(sub, { products, shifts, sales, customers, activeShift, currency, exchangeRate }, container);
    } else if (subTab === 'summary') {
      renderSummaryView(sub, { products, shifts, sales, debtEntries, todaySummary, todayPrefix, currency }, container);
    } else {
      renderReportsView(sub, { products, sales, currency }, container);
    }
  }

  function updateChangeDisplay(target, totals, currency) {
    const labelEl = target.querySelector('#pos-change-label');
    const changeBox = target.querySelector('#pos-change-value');
    if (!changeBox) return;

    if (paymentMethod === 'credit') {
      if (labelEl) labelEl.textContent = 'يُسجّل ديناً على الزبون';
      changeBox.textContent = formatCurrency(totals.debtAmountSyp, currency);
      changeBox.style.background = totals.debtAmountSyp > 0 ? 'var(--warn-soft-bg)' : 'var(--surface-soft)';
      changeBox.style.color = totals.debtAmountSyp > 0 ? 'var(--warn-soft-text)' : 'var(--primary-dark)';
      return;
    }

    if (totals.shortfallSyp > 0) {
      if (labelEl) labelEl.textContent = 'المبلغ الناقص';
      changeBox.textContent = formatCurrency(totals.shortfallSyp, currency);
      changeBox.style.background = 'var(--danger-soft)';
      changeBox.style.color = 'var(--danger-text)';
    } else {
      if (labelEl) labelEl.textContent = 'الباقي للزبون';
      changeBox.textContent = formatCurrency(totals.changeSyp, currency);
      changeBox.style.background = 'var(--surface-soft)';
      changeBox.style.color = 'var(--primary-dark)';
    }
  }

  function renderPosView(target, ctx, rootContainer) {
    const { products, shifts, sales, customers, activeShift, currency, exchangeRate } = ctx;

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

    const totals = calculateCartTotals(cart, paidSyp, paymentMethod);
    const searchMatches = searchQuery ? searchProducts(products, searchQuery).slice(0, 6) : [];
    const topProducts = !searchQuery ? getTopSellingProducts(products, sales, 8) : [];
    const shiftSales = sales.filter((s) => s.shiftId === activeShift.id && s.status !== 'voided');
    const shiftTotalSyp = shiftSales.reduce((sum, s) => sum + (s.totalSyp || 0), 0);
    const sortedCustomers = [...customers].sort((a, b) => (a.name || '').localeCompare(b.name || '', 'ar'));

    const boxBg =
      paymentMethod === 'credit'
        ? totals.debtAmountSyp > 0
          ? 'var(--warn-soft-bg)'
          : 'var(--surface-soft)'
        : totals.shortfallSyp > 0
          ? 'var(--danger-soft)'
          : 'var(--surface-soft)';
    const boxColor =
      paymentMethod === 'credit'
        ? totals.debtAmountSyp > 0
          ? 'var(--warn-soft-text)'
          : 'var(--primary-dark)'
        : totals.shortfallSyp > 0
          ? 'var(--danger-text)'
          : 'var(--primary-dark)';
    const boxLabel =
      paymentMethod === 'credit'
        ? 'يُسجّل ديناً على الزبون'
        : totals.shortfallSyp > 0
          ? 'المبلغ الناقص'
          : 'الباقي للزبون';
    const boxAmount =
      paymentMethod === 'credit'
        ? totals.debtAmountSyp
        : totals.shortfallSyp > 0
          ? totals.shortfallSyp
          : totals.changeSyp;

    target.innerHTML = `
      <div class="pos-layout">
        <div class="pos-col-main">
      <div class="card">
        <form id="pos-scan-form" class="pos-search-form">
          <input id="pos-barcode-input" class="pos-search-input" type="search" placeholder="امسح الباركود أو ابحث باسم المادة..." value="${escapeHtml(searchQuery)}" autocomplete="off" />
          <div class="pos-search-actions">
            <button type="button" id="btn-scan-pos-barcode" class="btn btn-secondary" title="مسح بالكاميرا" aria-label="مسح بالكاميرا">📷 كاميرا</button>
            <button type="button" id="btn-voice-pos-search" class="btn btn-secondary btn-voice" title="بحث صوتي بالعربية" aria-label="بحث صوتي بالعربية" aria-pressed="false">🎤 صوت</button>
            <button type="submit" class="btn btn-primary">إضافة</button>
          </div>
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
            : topProducts.length
              ? `<div class="quick-chips-wrap">
                  <div class="quick-chips-label">⚡ الأكثر مبيعاً (لمسة واحدة):</div>
                  <div class="quick-chips-scroll">
                    ${topProducts
                      .map(
                        (p) => `
                      <button type="button" class="quick-chip" data-add-product="${escapeHtml(p.id)}">
                        <span class="quick-chip-name">${escapeHtml(p.name)}</span>
                        <span class="quick-chip-price">${escapeHtml(formatCurrency(getProductSypPrice(p, exchangeRate), currency))}</span>
                      </button>
                    `
                      )
                      .join('')}
                  </div>
                </div>`
              : ''
        }
      </div>

      ${
        quickAddDraft !== null
          ? `<form id="quick-add-pos-form" class="card quick-add-card">
              <h2 class="card-title">إضافة سريعة أثناء البيع</h2>
              <p style="margin:0 0 10px; font-size:0.85rem; color:var(--muted);">
                المادة غير مسجّلة بعد — أكمل الاسم والسعر لتُحفظ المادة وتُضاف للسلة فوراً.
              </p>
              <div class="field">
                <label>اسم المادة *</label>
                <div class="row" style="gap:6px;">
                  <input id="qa-name" required placeholder="مثال: بسكويت شوكولا" value="${escapeHtml(quickAddDraft.name)}" autocomplete="off" />
                  <button type="button" id="btn-voice-qa-name" class="btn btn-secondary btn-icon btn-voice" title="إدخال صوتي للاسم والسعر" aria-label="إدخال صوتي بالعربية" aria-pressed="false">🎤</button>
                </div>
              </div>
              <div class="field">
                <label>الباركود (اختياري)</label>
                <input id="qa-barcode" placeholder="امسح أو اكتب الباركود إن وجد" value="${escapeHtml(quickAddDraft.barcode)}" autocomplete="off" />
              </div>
              <div class="row" style="align-items:flex-end; margin-bottom:10px;">
                <div class="field" style="flex:1; margin-bottom:0;">
                  <label>السعر (${quickAddCurrency === 'usd' ? 'دولار $' : currency}) *</label>
                  <input id="qa-price" inputmode="decimal" required placeholder="${quickAddCurrency === 'usd' ? 'مثال: 0.5' : 'مثال: 7500'}" value="${escapeHtml(quickAddDraft.price)}" />
                </div>
                <button type="button" id="qa-toggle-cur" class="btn btn-secondary" style="white-space:nowrap;">
                  ${quickAddCurrency === 'usd' ? 'تحويل لليرة' : 'تحويل لدولار'}
                </button>
              </div>
              <div class="row">
                <button type="submit" class="btn btn-primary" style="flex:1;">حفظ وإضافة للسلة</button>
                <button type="button" id="qa-cancel" class="btn btn-secondary">إلغاء</button>
              </div>
            </form>`
          : ''
      }

        </div>
        <div class="pos-col-cart">
      <div class="card">
        <div class="row" style="justify-content:space-between; margin-bottom:8px;">
          <h2 class="card-title" style="margin:0;">سلة الفاتورة (${cart.length})</h2>
          <div class="row" style="gap:6px;">
            <button type="button" id="btn-pos-sound-toggle" class="btn btn-secondary btn-sm" title="${isPosSoundMuted() ? 'تشغيل صوت البيب' : 'كتم صوت البيب'}" aria-label="تبديل الصوت" style="min-width:38px; padding:5px 8px;">${isPosSoundMuted() ? '🔇' : '🔊'}</button>
            ${cart.length ? `<button type="button" id="btn-clear-cart" class="btn btn-danger btn-sm">تفريغ</button>` : ''}
          </div>
        </div>
        ${
          cart.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:12px 0; font-size:0.9rem;">السلة فارغة — امسح باركود أو اختر من الأصناف السريعة.</p>`
            : `<div class="cart-list">${cart
                .map(
                  (item) => `
              <div class="cart-row">
                <div class="cart-row-info">
                  <div class="cart-row-name">${escapeHtml(item.name)}</div>
                  <div class="cart-row-meta">
                    <span>${escapeHtml(formatCurrency(item.unitPriceSyp, currency))}</span>
                    <span>•</span>
                    <strong>${escapeHtml(formatCurrency(item.lineTotalSyp, currency))}</strong>
                  </div>
                </div>
                <div class="cart-stepper">
                  <button type="button" class="btn btn-secondary cart-step-btn" data-qty-dec="${escapeHtml(item.productId)}" aria-label="إنقاص">-</button>
                  <input type="text" inputmode="decimal" class="cart-qty-input" data-qty-input="${escapeHtml(item.productId)}" value="${escapeHtml(item.qty)}" />
                  <button type="button" class="btn btn-secondary cart-step-btn" data-qty-inc="${escapeHtml(item.productId)}" aria-label="زيادة">+</button>
                </div>
              </div>
            `
                )
                .join('')}</div>`
        }

        <div style="border-top:1.5px solid var(--border); margin-top:12px; padding-top:12px;">
          <div class="row" style="justify-content:space-between; margin-bottom:10px;">
            <span style="font-size:1.05rem; font-weight:700;">الإجمالي:</span>
            <span class="price-tag" style="font-size:1.35rem;">${escapeHtml(formatCurrency(totals.totalSyp, currency))}</span>
          </div>

          <div class="segmented" style="grid-template-columns:1fr 1fr; margin-bottom:10px;">
            <button type="button" class="seg-btn ${paymentMethod === 'cash' ? 'active' : ''}" data-pay-method="cash">نقداً</button>
            <button type="button" class="seg-btn ${paymentMethod === 'credit' ? 'active' : ''}" data-pay-method="credit">على الحساب (دين)</button>
          </div>

          ${
            paymentMethod === 'credit'
              ? `<div class="field" style="margin-bottom:10px;">
                  <label for="pos-customer-select">اختر الزبون *</label>
                  <div class="row">
                    <select id="pos-customer-select" style="flex:1;">
                      <option value="">-- اختر زبوناً --</option>
                      ${sortedCustomers
                        .map(
                          (c) =>
                            `<option value="${escapeHtml(c.id)}" ${selectedCustomerId === c.id ? 'selected' : ''}>${escapeHtml(c.name)}</option>`
                        )
                        .join('')}
                    </select>
                    <button type="button" id="btn-pos-quick-customer" class="btn btn-secondary" style="white-space:nowrap;">+ زبون</button>
                  </div>
                </div>
                ${
                  showQuickCustomer
                    ? `<div class="row" style="margin-bottom:10px; padding:8px; background:var(--surface-soft); border-radius:10px;">
                        <input id="pos-new-cust-name" placeholder="اسم الزبون الجديد..." autocomplete="off" />
                        <button type="button" id="btn-save-pos-cust" class="btn btn-primary btn-sm" style="white-space:nowrap;">حفظ</button>
                      </div>`
                    : ''
                }`
              : ''
          }

          <div class="grid-2" style="align-items:end; margin-bottom:8px;">
            <div class="field" style="margin-bottom:0;">
              <label for="pos-paid-input">${paymentMethod === 'credit' ? 'دفعة نقدية الآن (اختياري)' : 'المبلغ المدفوع (اختياري)'}</label>
              <input id="pos-paid-input" inputmode="decimal" placeholder="${paymentMethod === 'credit' ? '0 لكامل المبلغ دين' : escapeHtml(totals.totalSyp)}" value="${escapeHtml(paidSyp)}" />
            </div>
            <div class="field" style="margin-bottom:0;">
              <label id="pos-change-label">${boxLabel}</label>
              <div id="pos-change-value" style="min-height:44px; display:flex; align-items:center; padding:0 12px; border-radius:10px; background:${boxBg}; font-weight:800; color:${boxColor}; font-variant-numeric:tabular-nums;">
                ${escapeHtml(formatCurrency(boxAmount, currency))}
              </div>
            </div>
          </div>
          ${
            cart.length > 0
              ? `<div class="cash-chips" aria-label="فئات نقدية سريعة">
                  <button type="button" class="cash-chip cash-chip-accent" data-cash-chip="exact">كامل</button>
                  <button type="button" class="cash-chip" data-cash-chip="5000">+5,000</button>
                  <button type="button" class="cash-chip" data-cash-chip="10000">+10,000</button>
                  <button type="button" class="cash-chip" data-cash-chip="25000">+25,000</button>
                  <button type="button" class="cash-chip" data-cash-chip="50000">+50,000</button>
                  <button type="button" class="cash-chip cash-chip-clear" data-cash-chip="clear">مسح</button>
                </div>`
              : ''
          }
          <button type="button" id="btn-complete-sale" class="btn btn-primary btn-full" ${cart.length === 0 ? 'disabled style="opacity:0.55;"' : ''}>
            ${paymentMethod === 'credit' ? 'إتمام البيع (على الحساب)' : 'إتمام البيع (نقداً)'}
          </button>
        </div>
      </div>
        </div>
      </div>
    `;

    const voicePosBtn = target.querySelector('#btn-voice-pos-search');
    if (voicePosBtn) {
      voicePosBtn.addEventListener('click', () => {
        startArabicVoiceInput({
          button: voicePosBtn,
          onResult: (text) => {
            searchQuery = text;
            notify(`بحث صوتي: ${text}`);
            render(rootContainer);
          },
          onError: (msg) => notify(msg, true),
        });
      });
    }

    const scanInput = target.querySelector('#pos-barcode-input');
    if (quickAddDraft === null && !showQuickCustomer && window.matchMedia && window.matchMedia('(pointer: fine)').matches) {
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
              quickAddDraft = { barcode: code, name: '', price: '' };
              searchQuery = '';
              notify('الباركود غير مسجّل — أضف المادة بسرعة من البطاقة بالأسفل');
              render(rootContainer);
              return;
            }
            quickAddDraft = null;
            cart = addItemToCart(cart, prod, exchangeRate, 1);
            playPosFeedback('add');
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
        if (isLikelyBarcode(raw)) {
          quickAddDraft = { barcode: raw, name: '', price: '' };
        } else {
          const parsed = parseSpokenProductEntry(raw);
          if (parsed.currency) quickAddCurrency = parsed.currency;
          quickAddDraft = {
            barcode: '',
            name: parsed.name || raw,
            price: parsed.price || '',
          };
        }
        searchQuery = '';
        notify('المادة غير موجودة — يمكنك إضافتها بسرعة الآن');
        render(rootContainer);
        return;
      }

      quickAddDraft = null;
      cart = addItemToCart(cart, targetProduct, exchangeRate, 1);
      playPosFeedback('add');
      searchQuery = '';
      notify(`أُضيفت: ${targetProduct.name}`);
      render(rootContainer);
    });

    const qaForm = target.querySelector('#quick-add-pos-form');
    if (qaForm) {
      const voiceQaBtn = target.querySelector('#btn-voice-qa-name');
      if (voiceQaBtn) {
        voiceQaBtn.addEventListener('click', () => {
          startArabicVoiceInput({
            button: voiceQaBtn,
            onResult: (text) => {
              const parsed = parseSpokenProductEntry(text);
              const qaName = target.querySelector('#qa-name');
              const qaPrice = target.querySelector('#qa-price');
              if (qaName && parsed.name) qaName.value = parsed.name;
              if (parsed.price !== null && qaPrice) {
                if (parsed.currency && parsed.currency !== quickAddCurrency) {
                  const savedName = qaName ? qaName.value : parsed.name;
                  quickAddCurrency = parsed.currency;
                  render(rootContainer);
                  const nextName = target.querySelector('#qa-name');
                  const nextPrice = target.querySelector('#qa-price');
                  if (nextName) nextName.value = savedName;
                  if (nextPrice) nextPrice.value = parsed.price;
                } else {
                  qaPrice.value = parsed.price;
                }
                notify(`تم إدخال: ${parsed.name || text} — السعر: ${parsed.price}`);
              } else {
                notify(`تم إدخال الاسم: ${parsed.name || text}`);
              }
            },
            onError: (msg) => notify(msg, true),
          });
        });
      }
      target.querySelector('#qa-toggle-cur').addEventListener('click', () => {
        quickAddDraft = {
          barcode: target.querySelector('#qa-barcode')?.value || '',
          name: target.querySelector('#qa-name')?.value || '',
          price: target.querySelector('#qa-price')?.value || '',
        };
        quickAddCurrency = quickAddCurrency === 'usd' ? 'syp' : 'usd';
        render(rootContainer);
      });
      target.querySelector('#qa-cancel').addEventListener('click', () => {
        quickAddDraft = null;
        render(rootContainer);
      });
      qaForm.addEventListener('submit', async (e) => {
        e.preventDefault();
        try {
          const newProduct = createProductRecord(
            {
              barcode: target.querySelector('#qa-barcode').value,
              name: target.querySelector('#qa-name').value,
              price: target.querySelector('#qa-price').value,
              priceInputCurrency: quickAddCurrency,
              quantity: 1,
            },
            getState().products,
            exchangeRate
          );
          await store.saveProduct(newProduct);
          await refreshState();
          cart = addItemToCart(cart, newProduct, exchangeRate, 1);
          playPosFeedback('add');
          quickAddDraft = null;
          searchQuery = '';
          notify(`تم حفظ وإضافة: ${newProduct.name}`);
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });
    }

    target.querySelectorAll('[data-add-product]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const prod = products.find((p) => p.id === btn.dataset.addProduct);
        if (!prod) return;
        quickAddDraft = null;
        cart = addItemToCart(cart, prod, exchangeRate, 1);
        playPosFeedback('add');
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

    const soundToggleBtn = target.querySelector('#btn-pos-sound-toggle');
    if (soundToggleBtn) {
      soundToggleBtn.addEventListener('click', () => {
        const muted = togglePosSoundMuted();
        soundToggleBtn.textContent = muted ? '🔇' : '🔊';
        soundToggleBtn.title = muted ? 'تشغيل صوت البيب' : 'كتم صوت البيب';
        if (!muted) playPosFeedback('add');
      });
    }

    const clearBtn = target.querySelector('#btn-clear-cart');
    if (clearBtn) {
      clearBtn.addEventListener('click', () => {
        cart = [];
        paidSyp = '';
        paymentMethod = 'cash';
        selectedCustomerId = '';
        showQuickCustomer = false;
        render(rootContainer);
      });
    }

    target.querySelectorAll('[data-pay-method]').forEach((btn) => {
      btn.addEventListener('click', () => {
        paymentMethod = btn.dataset.payMethod;
        showQuickCustomer = false;
        render(rootContainer);
      });
    });

    const custSelect = target.querySelector('#pos-customer-select');
    if (custSelect) {
      custSelect.addEventListener('change', (e) => {
        selectedCustomerId = e.target.value;
      });
    }

    const quickCustBtn = target.querySelector('#btn-pos-quick-customer');
    if (quickCustBtn) {
      quickCustBtn.addEventListener('click', () => {
        showQuickCustomer = !showQuickCustomer;
        render(rootContainer);
      });
    }

    const savePosCustBtn = target.querySelector('#btn-save-pos-cust');
    if (savePosCustBtn) {
      savePosCustBtn.addEventListener('click', async () => {
        const nameEl = target.querySelector('#pos-new-cust-name');
        try {
          const customer = createCustomerRecord({ name: nameEl.value }, getState().customers);
          await store.saveCustomer(customer);
          await refreshState();
          selectedCustomerId = customer.id;
          showQuickCustomer = false;
          notify(`تمت إضافة الزبون: ${customer.name}`);
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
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
        const nextTotals = calculateCartTotals(cart, paidSyp, paymentMethod);
        updateChangeDisplay(target, nextTotals, currency);
      });
    }

    target.querySelectorAll('[data-cash-chip]').forEach((chip) => {
      chip.addEventListener('click', () => {
        const currentTotals = calculateCartTotals(cart, paidSyp, paymentMethod);
        paidSyp = applyQuickCashChip(paidSyp, chip.dataset.cashChip, currentTotals.totalSyp);
        if (paidInput) paidInput.value = paidSyp;
        const nextTotals = calculateCartTotals(cart, paidSyp, paymentMethod);
        updateChangeDisplay(target, nextTotals, currency);
      });
    });

    target.querySelector('#btn-complete-sale').addEventListener('click', async () => {
      try {
        const custObj =
          paymentMethod === 'credit'
            ? getState().customers.find((c) => c.id === selectedCustomerId)
            : null;
        const sale = createSaleRecord({
          cart,
          shift: activeShift,
          paidSyp,
          exchangeRate,
          paymentMethod,
          customerId: custObj?.id || null,
          customerName: custObj?.name || '',
        });
        const updatedProducts = applySaleStockDeduction(getState().products, sale);
        await store.saveSale(sale);
        if (updatedProducts.length) {
          await store.saveProducts(updatedProducts);
        }
        if (sale.paymentMethod === 'credit' && sale.debtAmountSyp > 0 && sale.customerId) {
          const debtEntry = createDebtEntryRecord({
            customerId: sale.customerId,
            type: 'debt',
            amountSyp: sale.debtAmountSyp,
            note: `فاتورة مبيعات (${sale.items.length} مواد)`,
            saleId: sale.id,
            workerName: activeShift.workerName,
          });
          await store.saveDebtEntry(debtEntry);
        }

        await refreshState();
        cart = [];
        paidSyp = '';
        paymentMethod = 'cash';
        selectedCustomerId = '';
        showQuickCustomer = false;
        searchQuery = '';
        quickAddDraft = null;
        playPosFeedback('sale');
        notify(
          sale.paymentMethod === 'credit'
            ? `تم تسجيل الفاتورة على حساب ${sale.customerName} (${formatCurrency(sale.debtAmountSyp, currency)} دين)`
            : `تمت الفاتورة بنجاح — ${formatCurrency(sale.totalSyp, currency)}`
        );
        render(rootContainer);
      } catch (err) {
        playPosFeedback('error');
        notify(err.message, true);
      }
    });


  }

  function renderSummaryView(target, ctx, rootContainer) {
    const { products, sales, debtEntries, todaySummary, todayPrefix, currency } = ctx;
    const todaySales = sales
      .filter((s) => (s.createdAt || '').startsWith(todayPrefix))
      .sort((a, b) => (b.createdAt || '').localeCompare(a.createdAt || ''));
    const shiftRows = Object.values(todaySummary.byShift);

    target.innerHTML = `
      <div class="kpi-grid">
        <div class="kpi-card">
          <span class="kpi-label">إجمالي اليوم</span>
          <strong class="kpi-value">${escapeHtml(formatCurrency(todaySummary.totalSyp, currency))}</strong>
        </div>
        <div class="kpi-card">
          <span class="kpi-label">عدد الفواتير</span>
          <strong class="kpi-value">${todaySummary.invoiceCount}</strong>
        </div>
        <div class="kpi-card">
          <span class="kpi-label">النقد المقبوض</span>
          <strong class="kpi-value" style="color:var(--success-text);">${escapeHtml(formatCurrency(todaySummary.cashSyp, currency))}</strong>
        </div>
        <div class="kpi-card">
          <span class="kpi-label">الآجل (دين)</span>
          <strong class="kpi-value" style="color:${todaySummary.creditSyp > 0 ? 'var(--warn-soft-text)' : 'var(--muted)'};">${escapeHtml(formatCurrency(todaySummary.creditSyp, currency))}</strong>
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
                  const isCredit = sale.paymentMethod === 'credit';
                  const isExpanded = expandedSaleId === sale.id;
                  return `
                    <div class="product-item" data-toggle-sale="${escapeHtml(sale.id)}" style="flex-direction:column; align-items:stretch; gap:8px; cursor:pointer; ${isVoided ? 'opacity:0.6;' : ''}">
                      <div class="row" style="justify-content:space-between; align-items:center;">
                        <div>
                          <div class="product-name" style="${isVoided ? 'text-decoration:line-through;' : ''}">
                            ${escapeHtml(formatCurrency(sale.totalSyp, currency))}
                            ${isCredit ? `<span class="badge badge-warn" style="background:var(--warn-soft-bg); color:var(--warn-soft-text);">دين: ${escapeHtml(sale.customerName || 'زبون')}</span>` : ''}
                            ${isVoided ? '<span class="badge badge-warn">ملغاة</span>' : ''}
                            <span style="font-size:0.8rem; color:var(--muted); margin-right:6px;">${isExpanded ? '▴ إخفاء' : '▾ التفاصيل'}</span>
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
                      ${
                        isExpanded
                          ? `<div style="border-top:1px dashed var(--border); background:var(--surface-soft); border-radius:8px; padding:8px 10px;">
                              ${sale.items
                                .map(
                                  (item) => `
                                <div class="preview-row" style="padding:4px 0; font-size:0.9rem;">
                                  <span>
                                    <strong>${escapeHtml(item.name)}</strong>
                                    <span style="color:var(--muted); font-size:0.82rem;"> (${escapeHtml(item.qty)} ${item.unit === 'kg' ? 'كغ' : 'قطعة'} × ${escapeHtml(formatCurrency(item.unitPriceSyp, currency))})</span>
                                  </span>
                                  <strong>${escapeHtml(formatCurrency(item.lineTotalSyp, currency))}</strong>
                                </div>
                              `
                                )
                                .join('')}
                              <div class="preview-row" style="border-top:1px solid var(--border); margin-top:6px; padding-top:6px; font-size:0.85rem; color:var(--muted);">
                                <span>المدفوع نقداً: ${escapeHtml(formatCurrency(sale.paidSyp ?? sale.totalSyp, currency))}</span>
                                ${
                                  isCredit
                                    ? `<span style="color:var(--warn-soft-text); font-weight:700;">المسجّل ديناً: ${escapeHtml(formatCurrency(sale.debtAmountSyp || 0, currency))}</span>`
                                    : `<span>الباقي: ${escapeHtml(formatCurrency(sale.changeSyp ?? 0, currency))}</span>`
                                }
                              </div>
                            </div>`
                          : ''
                      }
                    </div>
                  `;
                })
                .join('')
        }
      </div>
    `;

    target.querySelectorAll('[data-toggle-sale]').forEach((card) => {
      card.addEventListener('click', () => {
        const id = card.dataset.toggleSale;
        expandedSaleId = expandedSaleId === id ? null : id;
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-void-sale]').forEach((btn) => {
      btn.addEventListener('click', async (e) => {
        e.stopPropagation();
        const sale = sales.find((s) => s.id === btn.dataset.voidSale);
        if (!sale) return;
        const ok = await confirmAction({
          title: 'إلغاء الفاتورة وإرجاع المخزون',
          message: `هل تريد إلغاء هذه الفاتورة (${formatCurrency(sale.totalSyp, currency)}) وإرجاع الكميات للمخزون؟`,
          confirmText: 'نعم، إلغاء الفاتورة',
        });
        if (!ok) {
          return;
        }
        try {
          const { sale: voidedSale, updatedProducts } = voidSaleRecord(sale, products);
          await store.saveSale(voidedSale);
          if (updatedProducts.length) {
            await store.saveProducts(updatedProducts);
          }
          // Remove any linked debt entry if this was a credit sale
          const linkedEntries = (debtEntries || []).filter((de) => de.saleId === sale.id);
          for (const de of linkedEntries) {
            await store.deleteDebtEntry(de.id);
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

  function renderReportsView(target, ctx, rootContainer) {
    const { products, sales, currency } = ctx;
    const report = buildSalesReport({ sales, products, period: reportPeriod });
    const periodLabels = {
      today: 'اليوم',
      week: 'آخر 7 أيام',
      month: 'هذا الشهر',
      all: 'الكل',
    };

    target.innerHTML = `
      <div class="quick-chips-scroll" style="margin-bottom:12px;" role="tablist" aria-label="فترة التقرير">
        ${Object.entries(periodLabels)
          .map(
            ([key, label]) =>
              `<button type="button" class="category-chip ${reportPeriod === key ? 'active' : ''}" data-report-period="${key}">${label}</button>`
          )
          .join('')}
      </div>

      <div class="kpi-grid">
        <div class="kpi-card">
          <span class="kpi-label">إجمالي المبيعات</span>
          <strong class="kpi-value">${escapeHtml(formatCurrency(report.totalSalesSyp, currency))}</strong>
        </div>
        <div class="kpi-card">
          <span class="kpi-label">الربح التقديري</span>
          <strong class="kpi-value" style="color:var(--success-text);">${
            report.costCoveredLines > 0
              ? escapeHtml(formatCurrency(report.estimatedProfitSyp, currency))
              : '—'
          }</strong>
          <small class="kpi-sub">${
            report.totalLines > 0
              ? `مغطى لـ ${report.costCoveredLines}/${report.totalLines} بند بسعر شراء`
              : 'لا توجد مبيعات بعد'
          }</small>
        </div>
        <div class="kpi-card">
          <span class="kpi-label">النقدي / الآجل</span>
          <strong class="kpi-value" style="font-size:0.94rem; color:var(--success-text);">${escapeHtml(formatCurrency(report.cashSyp, currency))}</strong>
          <small class="kpi-sub" style="color:${report.creditSyp > 0 ? 'var(--warn-soft-text)' : 'var(--muted)'};">دين: ${escapeHtml(formatCurrency(report.creditSyp, currency))}</small>
        </div>
        <div class="kpi-card">
          <span class="kpi-label">الفواتير / المتوسط</span>
          <strong class="kpi-value">${report.invoiceCount} فاتورة</strong>
          <small class="kpi-sub">المتوسط: ${escapeHtml(formatCurrency(report.avgInvoiceSyp, currency))}</small>
        </div>
      </div>

      <div class="card">
        <h2 class="card-title">🏆 الأكثر مبيعاً (${periodLabels[reportPeriod]})</h2>
        ${
          report.topProducts.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:12px 0;">لا توجد مبيعات في هذه الفترة.</p>`
            : report.topProducts
                .map(
                  (item, idx) => `
              <div class="report-item">
                <div class="row" style="justify-content:space-between; margin-bottom:4px;">
                  <span style="font-weight:700; font-size:0.9rem;">${idx + 1}. ${escapeHtml(item.name)} <small style="color:var(--muted);">(${escapeHtml(item.qty)})</small></span>
                  <strong class="price-tag" style="font-size:0.9rem;">${escapeHtml(formatCurrency(item.revenueSyp, currency))}</strong>
                </div>
                <div class="report-bar-track">
                  <div class="report-bar-fill" style="width:${Math.max(4, item.sharePct)}%;"></div>
                </div>
              </div>
            `
                )
                .join('')
        }
      </div>

      ${
        report.workerBreakdown.length
          ? `<div class="card">
              <h2 class="card-title">👥 المبيعات حسب العامل</h2>
              ${report.workerBreakdown
                .map(
                  (w) => `
                <div class="preview-row">
                  <span><strong>${escapeHtml(w.workerName)}</strong> (${w.invoiceCount} فاتورة)</span>
                  <strong class="price-tag" style="font-size:0.92rem;">${escapeHtml(formatCurrency(w.totalSalesSyp, currency))}</strong>
                </div>
              `
                )
                .join('')}
            </div>`
          : ''
      }
    `;

    target.querySelectorAll('[data-report-period]').forEach((btn) => {
      btn.addEventListener('click', () => {
        reportPeriod = btn.dataset.reportPeriod;
        renderReportsView(target, ctx, rootContainer);
      });
    });
  }

  function onShiftClosed() {
    cart = [];
    paidSyp = '';
    paymentMethod = 'cash';
    selectedCustomerId = '';
    quickAddDraft = null;
  }

  return { render, onShiftClosed };
}
