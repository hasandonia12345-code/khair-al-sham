import { openCameraScanner } from './cameraScanner.js';
import { confirmAction } from './confirmModal.js';
import { startArabicVoiceInput, parseSpokenProductEntry } from '../utils/voiceInput.js';
import { formatCurrency, parseNumber } from '../utils/format.js';
import {
  createProductRecord,
  updateProductRecord,
  findProductByBarcode,
  searchProducts,
  getProductUsdPrice,
  getProductSypPrice,
} from '../domain/products.js';

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function getCategories(products) {
  const set = new Set(['مواد أساسية', 'ألبان وأجبان', 'مشروبات', 'بقوليات', 'خضار وفواكه', 'منظفات', 'عام']);
  for (const p of products) {
    if (p.category) {
      set.add(p.category);
    }
  }
  return Array.from(set);
}

function formatUsdInput(value) {
  if (!Number.isFinite(value)) return '';
  return String(Number(value.toFixed(4)));
}

export function createProductsView({ store, getState, refreshState, notify }) {
  let subTab = 'list'; // 'list' | 'quick-price'
  let searchQuery = '';
  let selectedCategory = 'all';
  let showRateEditor = false;
  let editingProduct = null;
  let showForm = false;
  let formPriceCurrency = 'usd'; // 'usd' | 'syp'
  let quickFoundProduct = null;
  let quickPriceCurrency = 'usd'; // 'usd' | 'syp'

  function render(container) {
    const { products, settings } = getState();
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;

    container.innerHTML = `
      <div class="rate-strip">
        <div class="rate-strip-info">
          <span>💵 سعر الصرف اليوم:</span>
          <strong class="price-tag">${escapeHtml(formatCurrency(exchangeRate, currency))}</strong>
        </div>
        <button type="button" id="btn-toggle-rate" class="btn btn-secondary btn-sm">${showRateEditor ? 'إغلاق' : 'تعديل'}</button>
      </div>
      ${
        showRateEditor
          ? `<form id="exchange-rate-bar" class="card" style="background:var(--surface-soft); border-color:var(--border); padding:10px 12px;">
              <div class="row" style="align-items:flex-end;">
                <div class="field" style="flex:1; margin-bottom:0;">
                  <label for="daily-exchange-rate">سعر صرف الدولار الجديد (${escapeHtml(currency)})</label>
                  <input id="daily-exchange-rate" inputmode="decimal" required value="${escapeHtml(exchangeRate)}" />
                </div>
                <button type="submit" class="btn btn-primary">تحديث</button>
              </div>
            </form>`
          : ''
      }

      <div class="segmented" style="grid-template-columns:1fr 1fr;" role="tablist">
        <button type="button" class="seg-btn ${subTab === 'list' ? 'active' : ''}" data-subtab="list">قائمة المواد (${products.length})</button>
        <button type="button" class="seg-btn ${subTab === 'quick-price' ? 'active' : ''}" data-subtab="quick-price">تعديل سعر سريع</button>
      </div>
      <div id="products-subview"></div>
    `;

    const toggleRateBtn = container.querySelector('#btn-toggle-rate');
    if (toggleRateBtn) {
      toggleRateBtn.addEventListener('click', () => {
        showRateEditor = !showRateEditor;
        render(container);
      });
    }

    const rateForm = container.querySelector('#exchange-rate-bar');
    const rateInput = container.querySelector('#daily-exchange-rate');
    if (rateForm && rateInput) {
      rateForm.addEventListener('submit', async (e) => {
        e.preventDefault();
        const nextRate = parseNumber(rateInput.value);
        if (nextRate === null || nextRate <= 0) {
          notify('يرجى إدخال سعر صرف صحيح أكبر من صفر', true);
          return;
        }
        await store.saveSettings({ exchangeRate: nextRate });
        await refreshState();
        showRateEditor = false;
        notify(`تم تحديث سعر الصرف إلى ${formatCurrency(nextRate, currency)}`);
        render(container);
      });
    }

    container.querySelectorAll('[data-subtab]').forEach((btn) => {
      btn.addEventListener('click', () => {
        subTab = btn.dataset.subtab;
        showForm = false;
        editingProduct = null;
        render(container);
      });
    });

    const subContainer = container.querySelector('#products-subview');
    if (subTab === 'list') {
      renderListView(subContainer, products, settings, container);
    } else {
      renderQuickPriceView(subContainer, products, settings, container);
    }
  }

  function renderListView(target, products, settings, rootContainer) {
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;
    const categories = getCategories(products);
    const categoryCounts = new Map();
    for (const p of products) {
      const cat = (p.category || 'عام').trim() || 'عام';
      categoryCounts.set(cat, (categoryCounts.get(cat) || 0) + 1);
    }
    const activeCatList = [...categoryCounts.entries()].sort((a, b) => b[1] - a[1]);
    if (selectedCategory !== 'all' && !categoryCounts.has(selectedCategory)) {
      selectedCategory = 'all';
    }
    const baseList =
      selectedCategory === 'all'
        ? products
        : products.filter((p) => ((p.category || 'عام').trim() || 'عام') === selectedCategory);
    const filtered = searchProducts(baseList, searchQuery);

    target.innerHTML = `
      <div class="card">
        <div class="pos-search-form">
          <input id="product-search" class="pos-search-input" type="search" placeholder="ابحث بالاسم أو التصنيف أو امسح الباركود..." value="${escapeHtml(searchQuery)}" />
          <div class="pos-search-actions pos-search-actions-2">
            <button type="button" id="btn-voice-product-search" class="btn btn-secondary btn-voice" title="بحث صوتي بالعربية" aria-label="بحث صوتي بالعربية" aria-pressed="false">🎤 بحث صوتي</button>
            <button type="button" id="btn-add-product" class="btn btn-primary">+ إضافة مادة</button>
          </div>
        </div>
        ${
          activeCatList.length > 1
            ? `<div class="quick-chips-scroll" style="margin-top:10px;" aria-label="تصفية حسب التصنيف">
                <button type="button" class="category-chip ${selectedCategory === 'all' ? 'active' : ''}" data-cat-filter="all">الكل (${products.length})</button>
                ${activeCatList
                  .map(
                    ([cat, cnt]) =>
                      `<button type="button" class="category-chip ${selectedCategory === cat ? 'active' : ''}" data-cat-filter="${escapeHtml(cat)}">${escapeHtml(cat)} (${cnt})</button>`
                  )
                  .join('')}
              </div>`
            : ''
        }
      </div>

      ${showForm ? renderProductForm(editingProduct, categories, settings) : ''}

      <div id="product-items">
        ${
          filtered.length === 0
            ? `<div class="card empty-state">
                <p>لا توجد مواد مطابقة حالياً.</p>
                <p>اضغط على <strong>+ مادة</strong> لإضافة أول مادة غذائية في خير الشام.</p>
              </div>`
            : filtered
                .map((p) => {
                  const unitLabel = p.unit === 'kg' ? 'كغ' : 'قطعة';
                  const lowStock = p.minStock > 0 && p.quantity <= p.minStock;
                  const sypPrice = getProductSypPrice(p, exchangeRate);
                  return `
                    <div class="product-item">
                      <div>
                        <div class="product-name">${escapeHtml(p.name)}</div>
                        <div class="product-meta">
                          <span class="badge">${escapeHtml(p.category)}</span>
                          <span class="badge ${lowStock ? 'badge-warn' : ''}">الكمية: ${p.quantity} ${unitLabel}</span>
                          ${p.barcode ? `<span>باركود: ${escapeHtml(p.barcode)}</span>` : '<span>بدون باركود</span>'}
                        </div>
                      </div>
                      <div style="text-align:left;">
                        <div class="price-tag">${escapeHtml(formatCurrency(sypPrice, currency))}</div>
                        <div class="row" style="margin-top:6px; justify-content:flex-end;">
                          <button type="button" class="btn btn-secondary btn-sm" data-edit="${escapeHtml(p.id)}">تعديل</button>
                          <button type="button" class="btn btn-danger btn-sm" data-delete="${escapeHtml(p.id)}">حذف</button>
                        </div>
                      </div>
                    </div>
                  `;
                })
                .join('')
        }
      </div>
    `;

    const searchInput = target.querySelector('#product-search');
    searchInput.addEventListener('input', (e) => {
      searchQuery = e.target.value;
      renderListView(target, products, settings, rootContainer);
      const nextInput = target.querySelector('#product-search');
      nextInput.focus();
      nextInput.setSelectionRange(nextInput.value.length, nextInput.value.length);
    });

    target.querySelectorAll('[data-cat-filter]').forEach((chip) => {
      chip.addEventListener('click', () => {
        selectedCategory = chip.dataset.catFilter;
        renderListView(target, products, settings, rootContainer);
      });
    });

    const voiceSearchBtn = target.querySelector('#btn-voice-product-search');
    if (voiceSearchBtn) {
      voiceSearchBtn.addEventListener('click', () => {
        startArabicVoiceInput({
          button: voiceSearchBtn,
          onResult: (text) => {
            searchQuery = text;
            notify(`بحث صوتي: ${text}`);
            renderListView(target, products, settings, rootContainer);
          },
          onError: (msg) => notify(msg, true),
        });
      });
    }

    target.querySelector('#btn-add-product').addEventListener('click', () => {
      editingProduct = null;
      showForm = !showForm;
      render(rootContainer);
    });

    const form = target.querySelector('#product-form');
    if (form) {
      const barcodeField = form.querySelector('input[name="barcode"]');
      const scanFormBtn = form.querySelector('#btn-scan-form-barcode');
      if (scanFormBtn && barcodeField) {
        scanFormBtn.addEventListener('click', () => {
          openCameraScanner({
            onDetected: (code) => {
              barcodeField.value = code;
              notify('تمت قراءة الباركود: ' + code);
            },
            onError: (msg) => notify(msg, true),
          });
        });
      }
      if (barcodeField) {
        barcodeField.addEventListener('keydown', (e) => {
          if (e.key === 'Enter') {
            e.preventDefault();
            const nameField = form.querySelector('input[name="name"]');
            const priceField = form.querySelector('input[name="price"]');
            if (nameField && !nameField.value.trim()) {
              nameField.focus();
            } else if (priceField) {
              priceField.focus();
            }
          }
        });
      }

      const priceInput = form.querySelector('input[name="price"]');
      const priceHint = form.querySelector('#form-price-hint');

      function updatePriceHint() {
        const val = parseNumber(priceInput.value);
        if (val === null || val < 0) {
          priceHint.textContent = '';
          return;
        }
        if (formPriceCurrency === 'usd') {
          priceHint.textContent = `سيظهر بالليرة: ${formatCurrency(val * exchangeRate, currency)}`;
        } else {
          const usd = val / exchangeRate;
          priceHint.textContent = `يُحفظ أساسياً: ${Number(usd.toFixed(4))} $`;
        }
      }

      priceInput.addEventListener('input', updatePriceHint);
      updatePriceHint();

      const voiceNameBtn = form.querySelector('#btn-voice-form-name');
      const nameInput = form.querySelector('input[name="name"]');
      const unitSelect = form.querySelector('select[name="unit"]');
      if (voiceNameBtn && nameInput) {
        voiceNameBtn.addEventListener('click', () => {
          startArabicVoiceInput({
            button: voiceNameBtn,
            onResult: (text) => {
              const parsed = parseSpokenProductEntry(text);
              if (parsed.name) nameInput.value = parsed.name;
              if (parsed.unit && unitSelect) unitSelect.value = parsed.unit;
              if (parsed.price !== null) {
                if (parsed.currency && parsed.currency !== formPriceCurrency) {
                  formPriceCurrency = parsed.currency;
                  form.querySelectorAll('[data-form-currency]').forEach((b) => {
                    b.classList.toggle('active', b.dataset.formCurrency === formPriceCurrency);
                  });
                  form.querySelector('#form-price-label').textContent =
                    formPriceCurrency === 'usd' ? 'سعر البيع بالدولار ($) *' : `سعر البيع بالليرة (${currency}) *`;
                  priceInput.placeholder = formPriceCurrency === 'usd' ? 'مثال: 1.25' : 'مثال: 18000';
                }
                priceInput.value = parsed.price;
                updatePriceHint();
                notify(`تم إدخال: ${parsed.name || text} — السعر: ${parsed.price}`);
              } else {
                notify(`تم إدخال الاسم: ${parsed.name || text}`);
              }
            },
            onError: (msg) => notify(msg, true),
          });
        });
      }

      form.querySelectorAll('[data-form-currency]').forEach((btn) => {
        btn.addEventListener('click', () => {
          const nextCurr = btn.dataset.formCurrency;
          if (nextCurr === formPriceCurrency) return;
          const currentVal = parseNumber(priceInput.value);
          if (currentVal !== null && currentVal >= 0) {
            priceInput.value =
              nextCurr === 'usd'
                ? formatUsdInput(currentVal / exchangeRate)
                : String(Math.round(currentVal * exchangeRate));
          }
          formPriceCurrency = nextCurr;
          form.querySelectorAll('[data-form-currency]').forEach((b) => {
            b.classList.toggle('active', b.dataset.formCurrency === formPriceCurrency);
          });
          form.querySelector('#form-price-label').textContent =
            formPriceCurrency === 'usd' ? 'سعر البيع بالدولار ($) *' : `سعر البيع بالليرة (${currency}) *`;
          priceInput.placeholder = formPriceCurrency === 'usd' ? 'مثال: 1.25' : 'مثال: 18000';
          updatePriceHint();
        });
      });

      form.addEventListener('submit', async (e) => {
        e.preventDefault();
        const fd = new FormData(form);
        const payload = {
          name: fd.get('name'),
          barcode: fd.get('barcode'),
          price: fd.get('price'),
          priceInputCurrency: formPriceCurrency,
          quantity: fd.get('quantity'),
          minStock: fd.get('minStock'),
          unit: fd.get('unit'),
          category: fd.get('category'),
          costPrice: fd.get('costPrice'),
          expiryDate: fd.get('expiryDate'),
        };

        try {
          const allProducts = getState().products;
          const record = editingProduct
            ? updateProductRecord(editingProduct, payload, allProducts, exchangeRate)
            : createProductRecord(payload, allProducts, exchangeRate);
          await store.saveProduct(record);
          await refreshState();
          notify(editingProduct ? 'تم تحديث المادة بنجاح' : 'تمت إضافة المادة بنجاح');
          showForm = false;
          editingProduct = null;
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });

      target.querySelector('#btn-cancel-form').addEventListener('click', () => {
        showForm = false;
        editingProduct = null;
        render(rootContainer);
      });
    }

    target.querySelectorAll('[data-edit]').forEach((btn) => {
      btn.addEventListener('click', () => {
        editingProduct = products.find((p) => p.id === btn.dataset.edit) || null;
        showForm = true;
        render(rootContainer);
      });
    });

    target.querySelectorAll('[data-delete]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const item = products.find((p) => p.id === btn.dataset.delete);
        if (!item) return;
        const ok = await confirmAction({
          title: 'حذف مادة',
          message: `هل تريد حذف "${item.name}" من قائمة المواد؟`,
          confirmText: 'نعم، حذف',
        });
        if (!ok) return;
        await store.deleteProduct(item.id);
        await refreshState();
        notify('تم حذف المادة');
        render(rootContainer);
      });
    });
  }

  function renderProductForm(product, categories, settings) {
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;
    const p = product || {
      name: '',
      barcode: '',
      quantity: '0',
      minStock: '2',
      unit: 'piece',
      category: 'مواد أساسية',
      costPrice: '',
      expiryDate: '',
    };

    const initialPriceValue = product
      ? formPriceCurrency === 'usd'
        ? formatUsdInput(getProductUsdPrice(product, exchangeRate))
        : String(getProductSypPrice(product, exchangeRate))
      : '';

    return `
      <form id="product-form" class="card">
        <h2 class="card-title">${product ? 'تعديل مادة' : 'إضافة مادة جديدة'}</h2>
        <div class="field">
          <label>اسم المادة *</label>
          <div class="row" style="gap:6px;">
            <input name="name" required placeholder="مثال: رز بسمتي 1 كغ" value="${escapeHtml(p.name)}" />
            <button type="button" id="btn-voice-form-name" class="btn btn-secondary btn-icon btn-voice" title="إدخال صوتي للاسم والسعر" aria-label="إدخال صوتي بالعربية" aria-pressed="false">🎤</button>
          </div>
        </div>
        <div class="field">
          <label>إدخال السعر بـ</label>
          <div class="segmented" style="grid-template-columns:1fr 1fr; margin-bottom:6px;">
            <button type="button" class="seg-btn ${formPriceCurrency === 'usd' ? 'active' : ''}" data-form-currency="usd">بالدولار ($)</button>
            <button type="button" class="seg-btn ${formPriceCurrency === 'syp' ? 'active' : ''}" data-form-currency="syp">بالليرة (${escapeHtml(currency)})</button>
          </div>
        </div>
        <div class="grid-2">
          <div class="field">
            <label id="form-price-label">${formPriceCurrency === 'usd' ? 'سعر البيع بالدولار ($) *' : `سعر البيع بالليرة (${escapeHtml(currency)}) *`}</label>
            <input name="price" inputmode="decimal" required placeholder="${formPriceCurrency === 'usd' ? 'مثال: 1.25' : 'مثال: 18000'}" value="${escapeHtml(initialPriceValue)}" />
            <small id="form-price-hint" style="color:var(--primary-dark); font-weight:700; min-height:18px;"></small>
          </div>
          <div class="field">
            <label>الباركود (اختياري — أرقام أو أحرف)</label>
            <div class="row" style="gap:6px;">
              <input name="barcode" type="text" placeholder="امسح أو اكتب الباركود" value="${escapeHtml(p.barcode)}" />
              <button type="button" id="btn-scan-form-barcode" class="btn btn-secondary" title="مسح بالكاميرا" style="white-space:nowrap;">📷 مسح</button>
            </div>
          </div>
        </div>
        <div class="grid-2">
          <div class="field">
            <label>الكمية الحالية</label>
            <input name="quantity" inputmode="decimal" value="${escapeHtml(p.quantity)}" />
          </div>
          <div class="field">
            <label>وحدة البيع</label>
            <select name="unit">
              <option value="piece" ${p.unit === 'piece' ? 'selected' : ''}>قطعة / علبة</option>
              <option value="kg" ${p.unit === 'kg' ? 'selected' : ''}>وزن (كغ)</option>
            </select>
          </div>
        </div>
        <div class="grid-2">
          <div class="field">
            <label>التصنيف</label>
            <input name="category" list="category-options" value="${escapeHtml(p.category)}" />
            <datalist id="category-options">
              ${categories.map((c) => `<option value="${escapeHtml(c)}"></option>`).join('')}
            </datalist>
          </div>
          <div class="field">
            <label>حد النقص (للتنبيه)</label>
            <input name="minStock" inputmode="decimal" value="${escapeHtml(p.minStock)}" />
          </div>
        </div>
        <details style="margin-bottom:12px;">
          <summary style="cursor:pointer; font-weight:700; color:var(--muted);">حقول اختيارية (سعر الشراء وتاريخ الصلاحية)</summary>
          <div class="grid-2" style="margin-top:10px;">
            <div class="field">
              <label>سعر الشراء (اختياري)</label>
              <input name="costPrice" inputmode="decimal" value="${escapeHtml(p.costPrice ?? '')}" />
            </div>
            <div class="field">
              <label>تاريخ الصلاحية (اختياري)</label>
              <input name="expiryDate" type="date" value="${escapeHtml(p.expiryDate ?? '')}" />
            </div>
          </div>
        </details>
        <div class="row">
          <button type="submit" class="btn btn-primary btn-full">${product ? 'حفظ التعديلات' : 'حفظ المادة'}</button>
          <button type="button" id="btn-cancel-form" class="btn btn-secondary">إلغاء</button>
        </div>
      </form>
    `;
  }

  function renderQuickPriceView(target, products, settings, rootContainer) {
    const currency = settings.currency || 'ل.س';
    const exchangeRate = settings.exchangeRate || 15000;
    const currentSyp = quickFoundProduct ? getProductSypPrice(quickFoundProduct, exchangeRate) : 0;
    const initialQuickVal = quickFoundProduct
      ? quickPriceCurrency === 'usd'
        ? formatUsdInput(getProductUsdPrice(quickFoundProduct, exchangeRate))
        : String(currentSyp)
      : '';

    target.innerHTML = `
      <div class="card">
        <h2 class="card-title">تعديل سعر سريع بالباركود</h2>
        <p style="margin:0 0 10px; color:var(--muted); font-size:0.9rem;">
          امسح باركود المادة بالجهاز (أو اكتب الباركود واضغط Enter) لتعديل سعرها في ثانيتين.
        </p>
        <form id="quick-scan-form" class="row">
          <input id="quick-barcode-input" type="text" placeholder="امسح الباركود أو اكتبه..." autocomplete="off" />
          <button type="button" id="btn-scan-quick-barcode" class="btn btn-secondary" title="مسح بالكاميرا">📷</button>
          <button type="submit" class="btn btn-primary">بحث</button>
        </form>
      </div>

      ${
        quickFoundProduct
          ? `
        <form id="quick-price-form" class="card">
          <div class="product-name">${escapeHtml(quickFoundProduct.name)}</div>
          <p style="margin:4px 0 12px; color:var(--muted);">
            السعر الحالي: <strong>${escapeHtml(formatCurrency(currentSyp, currency))}</strong>
          </p>
          <div class="segmented" style="grid-template-columns:1fr 1fr; margin-bottom:10px;">
            <button type="button" class="seg-btn ${quickPriceCurrency === 'usd' ? 'active' : ''}" data-quick-currency="usd">بالدولار ($)</button>
            <button type="button" class="seg-btn ${quickPriceCurrency === 'syp' ? 'active' : ''}" data-quick-currency="syp">بالليرة (${escapeHtml(currency)})</button>
          </div>
          <div class="field">
            <label id="quick-price-label">${quickPriceCurrency === 'usd' ? 'السعر الجديد بالدولار ($)' : `السعر الجديد بالليرة (${escapeHtml(currency)})`}</label>
            <input id="quick-new-price" name="price" inputmode="decimal" required value="${escapeHtml(initialQuickVal)}" />
            <small id="quick-price-hint" style="color:var(--primary-dark); font-weight:700; min-height:18px;"></small>
          </div>
          <button type="submit" class="btn btn-primary btn-full">حفظ السعر الجديد</button>
        </form>
      `
          : ''
      }
    `;

    const scanInput = target.querySelector('#quick-barcode-input');
    const priceInput = target.querySelector('#quick-new-price');
    if (priceInput) {
      priceInput.focus();
      priceInput.select();
    } else {
      scanInput.focus();
    }

    const scanQuickBtn = target.querySelector('#btn-scan-quick-barcode');
    if (scanQuickBtn) {
      scanQuickBtn.addEventListener('click', () => {
        openCameraScanner({
          onDetected: (code) => {
            const found = findProductByBarcode(products, code);
            if (!found) {
              quickFoundProduct = null;
              notify('لم يتم العثور على مادة بالباركود: ' + code, true);
            } else {
              quickFoundProduct = found;
            }
            render(rootContainer);
          },
          onError: (msg) => notify(msg, true),
        });
      });
    }

    target.querySelector('#quick-scan-form').addEventListener('submit', (e) => {
      e.preventDefault();
      const found = findProductByBarcode(products, scanInput.value);
      if (!found) {
        quickFoundProduct = null;
        notify('لم يتم العثور على مادة بهذا الباركود', true);
      } else {
        quickFoundProduct = found;
      }
      render(rootContainer);
    });

    const priceForm = target.querySelector('#quick-price-form');
    if (priceForm) {
      const quickHint = priceForm.querySelector('#quick-price-hint');

      function updateQuickHint() {
        const val = parseNumber(priceInput.value);
        if (val === null || val < 0) {
          quickHint.textContent = '';
          return;
        }
        quickHint.textContent =
          quickPriceCurrency === 'usd'
            ? `سيظهر بالليرة: ${formatCurrency(val * exchangeRate, currency)}`
            : `يُحفظ أساسياً: ${Number((val / exchangeRate).toFixed(4))} $`;
      }

      priceInput.addEventListener('input', updateQuickHint);
      updateQuickHint();

      priceForm.querySelectorAll('[data-quick-currency]').forEach((btn) => {
        btn.addEventListener('click', () => {
          const nextCurr = btn.dataset.quickCurrency;
          if (nextCurr === quickPriceCurrency) return;
          quickPriceCurrency = nextCurr;
          render(rootContainer);
        });
      });

      priceForm.addEventListener('submit', async (e) => {
        e.preventDefault();
        try {
          const updated = updateProductRecord(
            quickFoundProduct,
            { price: priceInput.value, priceInputCurrency: quickPriceCurrency },
            getState().products,
            exchangeRate
          );
          await store.saveProduct(updated);
          await refreshState();
          const updatedSyp = getProductSypPrice(updated, getState().settings.exchangeRate);
          notify(`تم تحديث سعر "${updated.name}" إلى ${formatCurrency(updatedSyp, currency)}`);
          quickFoundProduct = null;
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });
    }
  }

  return { render };
}
