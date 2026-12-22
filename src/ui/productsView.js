import { formatCurrency } from '../utils/format.js';
import {
  createProductRecord,
  updateProductRecord,
  findProductByBarcode,
  searchProducts,
  applyBulkPriceChange,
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

export function createProductsView({ store, getState, refreshState, notify }) {
  let subTab = 'list'; // 'list' | 'quick-price' | 'bulk-price'
  let searchQuery = '';
  let editingProduct = null;
  let showForm = false;
  let quickFoundProduct = null;
  let bulkDraft = {
    scope: 'all',
    category: '',
    direction: 'rise',
    mode: 'percent',
    amount: '',
    roundTo: '500',
  };

  function render(container) {
    const { products, settings } = getState();
    const currency = settings.currency || 'ل.س';

    container.innerHTML = `
      <div class="segmented" role="tablist">
        <button type="button" class="seg-btn ${subTab === 'list' ? 'active' : ''}" data-subtab="list">قائمة المواد (${products.length})</button>
        <button type="button" class="seg-btn ${subTab === 'quick-price' ? 'active' : ''}" data-subtab="quick-price">تعديل سعر سريع</button>
        <button type="button" class="seg-btn ${subTab === 'bulk-price' ? 'active' : ''}" data-subtab="bulk-price">تعديل أسعار السوق</button>
      </div>
      <div id="products-subview"></div>
    `;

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
      renderListView(subContainer, products, currency, container);
    } else if (subTab === 'quick-price') {
      renderQuickPriceView(subContainer, products, currency, container);
    } else {
      renderBulkPriceView(subContainer, products, currency, container);
    }
  }

  function renderListView(target, products, currency, rootContainer) {
    const filtered = searchProducts(products, searchQuery);
    const categories = getCategories(products);

    target.innerHTML = `
      <div class="card">
        <div class="row">
          <input id="product-search" type="search" placeholder="ابحث بالاسم أو التصنيف أو امسح الباركود..." value="${escapeHtml(searchQuery)}" />
          <button type="button" id="btn-add-product" class="btn btn-primary" style="white-space:nowrap;">+ مادة</button>
        </div>
      </div>

      ${showForm ? renderProductForm(editingProduct, categories, currency) : ''}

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
                        <div class="price-tag">${escapeHtml(formatCurrency(p.price, currency))}</div>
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
      renderListView(target, products, currency, rootContainer);
      const nextInput = target.querySelector('#product-search');
      nextInput.focus();
      nextInput.setSelectionRange(nextInput.value.length, nextInput.value.length);
    });

    target.querySelector('#btn-add-product').addEventListener('click', () => {
      editingProduct = null;
      showForm = !showForm;
      render(rootContainer);
    });

    const form = target.querySelector('#product-form');
    if (form) {
      const barcodeField = form.querySelector('input[name="barcode"]');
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
      form.addEventListener('submit', async (e) => {
        e.preventDefault();
        const fd = new FormData(form);
        const payload = {
          name: fd.get('name'),
          barcode: fd.get('barcode'),
          price: fd.get('price'),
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
            ? updateProductRecord(editingProduct, payload, allProducts)
            : createProductRecord(payload, allProducts);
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
        if (!confirm(`هل تريد حذف "${item.name}"؟`)) return;
        await store.deleteProduct(item.id);
        await refreshState();
        notify('تم حذف المادة');
        render(rootContainer);
      });
    });
  }

  function renderProductForm(product, categories, currency) {
    const p = product || {
      name: '',
      barcode: '',
      price: '',
      quantity: '0',
      minStock: '2',
      unit: 'piece',
      category: 'مواد أساسية',
      costPrice: '',
      expiryDate: '',
    };

    return `
      <form id="product-form" class="card">
        <h2 class="card-title">${product ? 'تعديل مادة' : 'إضافة مادة جديدة'}</h2>
        <div class="field">
          <label>اسم المادة *</label>
          <input name="name" required placeholder="مثال: رز بسمتي 1 كغ" value="${escapeHtml(p.name)}" />
        </div>
        <div class="grid-2">
          <div class="field">
            <label>سعر البيع (${escapeHtml(currency)}) *</label>
            <input name="price" inputmode="decimal" required placeholder="مثال: 18000" value="${escapeHtml(p.price)}" />
          </div>
          <div class="field">
            <label>الباركود (اختياري — امسح بالجهاز)</label>
            <input name="barcode" inputmode="numeric" placeholder="اتركه فارغاً للمواد بدون باركود" value="${escapeHtml(p.barcode)}" />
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

  function renderQuickPriceView(target, products, currency, rootContainer) {
    target.innerHTML = `
      <div class="card">
        <h2 class="card-title">تعديل سعر سريع بالباركود</h2>
        <p style="margin:0 0 10px; color:var(--muted); font-size:0.9rem;">
          امسح باركود المادة بالجهاز (أو اكتب الباركود واضغط Enter) لتعديل سعرها في ثانيتين.
        </p>
        <form id="quick-scan-form" class="row">
          <input id="quick-barcode-input" inputmode="numeric" placeholder="امسح الباركود هنا..." autocomplete="off" />
          <button type="submit" class="btn btn-primary">بحث</button>
        </form>
      </div>

      ${
        quickFoundProduct
          ? `
        <form id="quick-price-form" class="card">
          <div class="product-name">${escapeHtml(quickFoundProduct.name)}</div>
          <p style="margin:4px 0 12px; color:var(--muted);">
            السعر الحالي: <strong>${escapeHtml(formatCurrency(quickFoundProduct.price, currency))}</strong>
          </p>
          <div class="field">
            <label>السعر الجديد (${escapeHtml(currency)})</label>
            <input id="quick-new-price" name="price" inputmode="decimal" required value="${escapeHtml(quickFoundProduct.price)}" />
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
      priceForm.addEventListener('submit', async (e) => {
        e.preventDefault();
        try {
          const updated = updateProductRecord(
            quickFoundProduct,
            { price: priceInput.value },
            getState().products
          );
          await store.saveProduct(updated);
          await refreshState();
          notify(`تم تحديث سعر "${updated.name}" إلى ${formatCurrency(updated.price, currency)}`);
          quickFoundProduct = null;
          render(rootContainer);
        } catch (err) {
          notify(err.message, true);
        }
      });
    }
  }

  function renderBulkPriceView(target, products, currency, rootContainer) {
    const categories = Array.from(new Set(products.map((p) => p.category).filter(Boolean)));
    let preview = [];
    let previewError = '';

    if (bulkDraft.amount !== '') {
      try {
        const signedValue =
          bulkDraft.direction === 'drop'
            ? `-${String(bulkDraft.amount).replace(/^-/, '')}`
            : String(bulkDraft.amount).replace(/^-/, '');
        preview = applyBulkPriceChange(products, {
          scope: bulkDraft.scope,
          category: bulkDraft.category,
          mode: bulkDraft.mode,
          value: signedValue,
          roundTo: bulkDraft.roundTo,
        });
      } catch (err) {
        previewError = err.message;
      }
    }

    target.innerHTML = `
      <div class="card">
        <h2 class="card-title">تعديل أسعار السوق (ارتفاع / انخفاض جماعي)</h2>
        <div class="grid-2">
          <div class="field">
            <label>نطاق التعديل</label>
            <select id="bulk-scope">
              <option value="all" ${bulkDraft.scope === 'all' ? 'selected' : ''}>كل المواد (${products.length})</option>
              <option value="category" ${bulkDraft.scope === 'category' ? 'selected' : ''}>تصنيف محدد</option>
            </select>
          </div>
          ${
            bulkDraft.scope === 'category'
              ? `
            <div class="field">
              <label>اختر التصنيف</label>
              <select id="bulk-category">
                <option value="">-- اختر --</option>
                ${categories
                  .map(
                    (c) =>
                      `<option value="${escapeHtml(c)}" ${bulkDraft.category === c ? 'selected' : ''}>${escapeHtml(c)}</option>`
                  )
                  .join('')}
              </select>
            </div>
          `
              : `
            <div class="field">
              <label>التقريب لأقرب</label>
              <select id="bulk-round">
                <option value="0" ${bulkDraft.roundTo === '0' ? 'selected' : ''}>بدون تقريب</option>
                <option value="100" ${bulkDraft.roundTo === '100' ? 'selected' : ''}>100 ${escapeHtml(currency)}</option>
                <option value="500" ${bulkDraft.roundTo === '500' ? 'selected' : ''}>500 ${escapeHtml(currency)}</option>
                <option value="1000" ${bulkDraft.roundTo === '1000' ? 'selected' : ''}>1000 ${escapeHtml(currency)}</option>
              </select>
            </div>
          `
          }
        </div>

        <div class="grid-2">
          <div class="field">
            <label>الاتجاه</label>
            <select id="bulk-direction">
              <option value="rise" ${bulkDraft.direction === 'rise' ? 'selected' : ''}>ارتفاع الأسعار (+)</option>
              <option value="drop" ${bulkDraft.direction === 'drop' ? 'selected' : ''}>انخفاض الأسعار (-)</option>
            </select>
          </div>
          <div class="field">
            <label>طريقة الحساب</label>
            <select id="bulk-mode">
              <option value="percent" ${bulkDraft.mode === 'percent' ? 'selected' : ''}>نسبة مئوية (%)</option>
              <option value="fixed" ${bulkDraft.mode === 'fixed' ? 'selected' : ''}>مبلغ ثابت (${escapeHtml(currency)})</option>
            </select>
          </div>
        </div>

        <div class="grid-2">
          <div class="field">
            <label>القيمة ${bulkDraft.mode === 'percent' ? '(%)' : `(${escapeHtml(currency)})`}</label>
            <input id="bulk-amount" inputmode="decimal" placeholder="${bulkDraft.mode === 'percent' ? 'مثال: 10' : 'مثال: 1000'}" value="${escapeHtml(bulkDraft.amount)}" />
          </div>
          ${
            bulkDraft.scope === 'category'
              ? `
            <div class="field">
              <label>التقريب لأقرب</label>
              <select id="bulk-round">
                <option value="0" ${bulkDraft.roundTo === '0' ? 'selected' : ''}>بدون تقريب</option>
                <option value="100" ${bulkDraft.roundTo === '100' ? 'selected' : ''}>100 ${escapeHtml(currency)}</option>
                <option value="500" ${bulkDraft.roundTo === '500' ? 'selected' : ''}>500 ${escapeHtml(currency)}</option>
                <option value="1000" ${bulkDraft.roundTo === '1000' ? 'selected' : ''}>1000 ${escapeHtml(currency)}</option>
              </select>
            </div>
          `
              : ''
          }
        </div>

        ${previewError ? `<p style="color:var(--danger); font-weight:700;">${escapeHtml(previewError)}</p>` : ''}

        ${
          preview.length > 0
            ? `
          <div style="margin-top:8px;">
            <strong>معاينة التعديل (${preview.length} مادة):</strong>
            <div class="preview-list">
              ${preview
                .map(
                  (row) => `
                <div class="preview-row">
                  <span>${escapeHtml(row.product.name)}</span>
                  <span>${escapeHtml(formatCurrency(row.oldPrice, currency))} ← <strong>${escapeHtml(formatCurrency(row.newPrice, currency))}</strong></span>
                </div>
              `
                )
                .join('')}
            </div>
            <button type="button" id="btn-apply-bulk" class="btn btn-primary btn-full">اعتماد وتحديث ${preview.length} مادة</button>
          </div>
        `
            : `<p style="color:var(--muted); font-size:0.88rem;">أدخل قيمة التعديل لمعاينة الأسعار الجديدة قبل اعتمادها.</p>`
        }
      </div>
    `;

    target.querySelector('#bulk-scope').addEventListener('change', (e) => {
      bulkDraft.scope = e.target.value;
      render(rootContainer);
    });
    const catSelect = target.querySelector('#bulk-category');
    if (catSelect) {
      catSelect.addEventListener('change', (e) => {
        bulkDraft.category = e.target.value;
        render(rootContainer);
      });
    }
    target.querySelector('#bulk-direction').addEventListener('change', (e) => {
      bulkDraft.direction = e.target.value;
      render(rootContainer);
    });
    target.querySelector('#bulk-mode').addEventListener('change', (e) => {
      bulkDraft.mode = e.target.value;
      render(rootContainer);
    });
    const roundSelect = target.querySelector('#bulk-round');
    if (roundSelect) {
      roundSelect.addEventListener('change', (e) => {
        bulkDraft.roundTo = e.target.value;
        render(rootContainer);
      });
    }
    const amountInput = target.querySelector('#bulk-amount');
    amountInput.addEventListener('input', (e) => {
      bulkDraft.amount = e.target.value;
      render(rootContainer);
      const next = rootContainer.querySelector('#bulk-amount');
      if (next) {
        next.focus();
        next.setSelectionRange(next.value.length, next.value.length);
      }
    });

    const applyBtn = target.querySelector('#btn-apply-bulk');
    if (applyBtn) {
      applyBtn.addEventListener('click', async () => {
        await store.saveProducts(preview.map((r) => r.product));
        await refreshState();
        notify(`تم تحديث أسعار ${preview.length} مادة بنجاح`);
        bulkDraft.amount = '';
        render(rootContainer);
      });
    }
  }

  return { render };
}
