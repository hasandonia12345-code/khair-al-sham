import { formatCurrency, parseNumber } from '../utils/format.js';
import { confirmAction } from './confirmModal.js';
import { getActiveShift } from '../domain/shifts.js';
import {
  createCustomerRecord,
  createDebtEntryRecord,
  calculateCustomerBalance,
  getCustomersWithBalances,
  summarizeDebts,
} from '../domain/debts.js';

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function formatDateTime(iso) {
  if (!iso) return '';
  try {
    return new Date(iso).toLocaleString('ar-SY', {
      month: 'numeric',
      day: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    });
  } catch {
    return '';
  }
}

export function createDebtsView({ store, getState, refreshState, notify }) {
  let searchQuery = '';
  let showAddForm = false;
  let selectedCustomerId = null;
  let entryType = 'payment'; // 'payment' | 'debt'

  function render(container) {
    const { customers = [], debtEntries = [], shifts = [], settings } = getState();
    const currency = settings.currency || 'ل.س';
    const activeShift = getActiveShift(shifts);

    if (selectedCustomerId) {
      const customer = customers.find((c) => c.id === selectedCustomerId);
      if (!customer) {
        selectedCustomerId = null;
      } else {
        renderCustomerDetail(container, { customer, debtEntries, activeShift, currency });
        return;
      }
    }

    const summary = summarizeDebts(customers, debtEntries);
    const ranked = getCustomersWithBalances(customers, debtEntries);
    const q = searchQuery.trim().toLowerCase();
    const filtered = q
      ? ranked.filter(
          (c) =>
            (c.name || '').toLowerCase().includes(q) ||
            (c.phone || '').toLowerCase().includes(q) ||
            (c.note || '').toLowerCase().includes(q)
        )
      : ranked;

    container.innerHTML = `
      <div class="grid-2" style="margin-bottom:12px;">
        <div class="card" style="margin-bottom:0; text-align:center;">
          <div style="font-size:0.85rem; color:var(--muted);">إجمالي الديون المستحقة</div>
          <div class="price-tag" style="font-size:1.25rem; margin-top:4px; color:${summary.totalDebtSyp > 0 ? 'var(--danger-text)' : 'var(--primary-dark)'};">
            ${escapeHtml(formatCurrency(summary.totalDebtSyp, currency))}
          </div>
        </div>
        <div class="card" style="margin-bottom:0; text-align:center;">
          <div style="font-size:0.85rem; color:var(--muted);">زبائن عليهم دين</div>
          <div class="price-tag" style="font-size:1.25rem; margin-top:4px;">${summary.activeDebtorsCount} / ${summary.totalCustomers}</div>
        </div>
      </div>

      <div class="card">
        <div class="row">
          <input id="debt-search-input" type="search" placeholder="ابحث باسم الزبون أو رقم الهاتف..." value="${escapeHtml(searchQuery)}" autocomplete="off" />
          <button type="button" id="btn-toggle-add-customer" class="btn btn-primary" style="white-space:nowrap;">${showAddForm ? 'إغلاق' : '+ زبون'}</button>
        </div>
      </div>

      ${
        showAddForm
          ? `<form id="add-customer-form" class="card" style="background:var(--surface-soft); border-color:var(--border);">
              <h2 class="card-title">إضافة زبون جديد</h2>
              <div class="field">
                <label for="cust-name">اسم الزبون *</label>
                <input id="cust-name" required placeholder="مثال: أبو علي" autocomplete="off" />
              </div>
              <div class="grid-2">
                <div class="field">
                  <label for="cust-phone">رقم الهاتف (اختياري)</label>
                  <input id="cust-phone" inputmode="tel" placeholder="09xxxxxxxx" autocomplete="off" />
                </div>
                <div class="field">
                  <label for="cust-opening-debt">دين سابق (${escapeHtml(currency)})</label>
                  <input id="cust-opening-debt" inputmode="decimal" placeholder="0" />
                </div>
              </div>
              <div class="field">
                <label for="cust-note">ملاحظة (اختياري)</label>
                <input id="cust-note" placeholder="مثال: جيران المحل" autocomplete="off" />
              </div>
              <button type="submit" class="btn btn-primary btn-full">حفظ الزبون</button>
            </form>`
          : ''
      }

      <div class="card">
        <h2 class="card-title">قائمة الزبائن (${filtered.length})</h2>
        ${
          filtered.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:16px 0;">
                ${customers.length === 0 ? 'لا يوجد زبائن مسجلون بعد — اضغط "+ زبون" لإضافة أول زبون.' : 'لا توجد نتائج مطابقة للبحث.'}
              </p>`
            : filtered
                .map(
                  (c) => `
              <div class="product-item" data-open-customer="${escapeHtml(c.id)}" style="cursor:pointer; padding:12px 10px; margin-bottom:8px;">
                <div>
                  <div class="product-name">${escapeHtml(c.name)}</div>
                  <div class="product-meta">
                    ${c.phone ? `<span>${escapeHtml(c.phone)}</span><span>•</span>` : ''}
                    <span>${c.entryCount} حركة</span>
                  </div>
                </div>
                <div style="text-align:left;">
                  ${
                    c.balanceSyp > 0
                      ? `<span class="badge badge-warn" style="background:var(--danger-soft); color:var(--danger-text); font-size:0.92rem;">${escapeHtml(formatCurrency(c.balanceSyp, currency))}</span>`
                      : `<span class="badge" style="background:var(--success-bg); color:var(--success-text);">خالٍ من الدين</span>`
                  }
                </div>
              </div>
            `
                )
                .join('')
        }
      </div>
    `;

    const searchInput = container.querySelector('#debt-search-input');
    searchInput.addEventListener('input', (e) => {
      searchQuery = e.target.value;
      render(container);
      const next = container.querySelector('#debt-search-input');
      if (next) {
        next.focus();
        next.setSelectionRange(next.value.length, next.value.length);
      }
    });

    container.querySelector('#btn-toggle-add-customer').addEventListener('click', () => {
      showAddForm = !showAddForm;
      render(container);
    });

    const addForm = container.querySelector('#add-customer-form');
    if (addForm) {
      addForm.addEventListener('submit', async (e) => {
        e.preventDefault();
        try {
          const customer = createCustomerRecord(
            {
              name: container.querySelector('#cust-name').value,
              phone: container.querySelector('#cust-phone').value,
              note: container.querySelector('#cust-note').value,
            },
            getState().customers
          );
          const openingRaw = container.querySelector('#cust-opening-debt').value.trim();
          const openingAmt = openingRaw ? parseNumber(openingRaw) : 0;
          if (openingRaw && (openingAmt === null || openingAmt < 0)) {
            throw new Error('رصيد الدين السابق يجب أن يكون رقماً غير سالب');
          }

          await store.saveCustomer(customer);
          if (openingAmt && openingAmt > 0) {
            const entry = createDebtEntryRecord({
              customerId: customer.id,
              type: 'debt',
              amountSyp: openingAmt,
              note: 'رصيد دين سابق',
              workerName: activeShift?.workerName || '',
            });
            await store.saveDebtEntry(entry);
          }

          await refreshState();
          showAddForm = false;
          notify(`تمت إضافة الزبون: ${customer.name}`);
          render(container);
        } catch (err) {
          notify(err.message, true);
        }
      });
    }

    container.querySelectorAll('[data-open-customer]').forEach((card) => {
      card.addEventListener('click', () => {
        selectedCustomerId = card.dataset.openCustomer;
        entryType = 'payment';
        render(container);
      });
    });
  }

  function renderCustomerDetail(container, { customer, debtEntries, activeShift, currency }) {
    const entries = debtEntries
      .filter((e) => e.customerId === customer.id)
      .sort((a, b) => (b.createdAt || '').localeCompare(a.createdAt || ''));
    const balance = calculateCustomerBalance(entries, customer.id);

    container.innerHTML = `
      <div class="card" style="background:var(--surface-soft); border-color:var(--border);">
        <div class="row" style="justify-content:space-between; margin-bottom:10px;">
          <button type="button" id="btn-back-customers" class="btn btn-secondary btn-sm">→ كل الزبائن</button>
          <button type="button" id="btn-delete-customer" class="btn btn-danger btn-sm">حذف الزبون</button>
        </div>
        <h2 class="card-title" style="margin-bottom:4px;">${escapeHtml(customer.name)}</h2>
        <div style="font-size:0.86rem; color:var(--muted); margin-bottom:10px;">
          ${customer.phone ? `هاتف: ${escapeHtml(customer.phone)}` : 'بدون رقم هاتف'}
          ${customer.note ? ` • ${escapeHtml(customer.note)}` : ''}
        </div>
        <div class="preview-row" style="background:var(--surface); padding:10px 12px; border-radius:10px; border:1px solid var(--border);">
          <span>الرصيد المستحق حالياً</span>
          <strong style="font-size:1.2rem; color:${balance > 0 ? 'var(--danger-text)' : 'var(--success-text)'};">
            ${escapeHtml(formatCurrency(balance, currency))}
          </strong>
        </div>
      </div>

      <form id="debt-entry-form" class="card">
        <div class="segmented" style="grid-template-columns:1fr 1fr; margin-bottom:12px;">
          <button type="button" class="seg-btn ${entryType === 'payment' ? 'active' : ''}" data-entry-type="payment">تسجيل سداد (قبض)</button>
          <button type="button" class="seg-btn ${entryType === 'debt' ? 'active' : ''}" data-entry-type="debt">إضافة دين يدوي</button>
        </div>
        <div class="field">
          <label for="debt-amount-input">المبلغ (${escapeHtml(currency)}) *</label>
          <input id="debt-amount-input" inputmode="decimal" required placeholder="مثال: 25000" />
        </div>
        <div class="field">
          <label for="debt-note-input">ملاحظة (اختياري)</label>
          <input id="debt-note-input" placeholder="${entryType === 'payment' ? 'مثال: دفعة نقدية' : 'مثال: مواد غذائية'}" autocomplete="off" />
        </div>
        <button type="submit" class="btn ${entryType === 'payment' ? 'btn-primary' : 'btn-danger'} btn-full">
          ${entryType === 'payment' ? 'حفظ دفعة السداد' : 'تسجيل الدين على الحساب'}
        </button>
      </form>

      <div class="card">
        <h2 class="card-title">كشف الحساب (${entries.length})</h2>
        ${
          entries.length === 0
            ? `<p style="color:var(--muted); text-align:center; margin:14px 0;">لا توجد حركات مسجلة لهذا الزبون بعد.</p>`
            : entries
                .map((e) => {
                  const isPayment = e.type === 'payment';
                  return `
                    <div class="product-item" style="padding:10px; margin-bottom:8px;">
                      <div>
                        <div class="product-name" style="color:${isPayment ? 'var(--success-text)' : 'var(--danger-text)'};">
                          ${isPayment ? '-' : '+'} ${escapeHtml(formatCurrency(e.amountSyp, currency))}
                          <span class="badge" style="background:${isPayment ? 'var(--success-bg)' : 'var(--danger-soft)'}; color:${isPayment ? 'var(--success-text)' : 'var(--danger-text)'};">
                            ${isPayment ? 'سداد' : e.saleId ? 'فاتورة آجلة' : 'دين'}
                          </span>
                        </div>
                        <div class="product-meta">
                          <span>${escapeHtml(formatDateTime(e.createdAt))}</span>
                          ${e.workerName ? `<span>•</span><span>${escapeHtml(e.workerName)}</span>` : ''}
                          ${e.note ? `<span>•</span><span>${escapeHtml(e.note)}</span>` : ''}
                        </div>
                      </div>
                      <button type="button" class="btn btn-danger btn-sm" data-del-entry="${escapeHtml(e.id)}">حذف</button>
                    </div>
                  `;
                })
                .join('')
        }
      </div>
    `;

    container.querySelector('#btn-back-customers').addEventListener('click', () => {
      selectedCustomerId = null;
      render(container);
    });

    container.querySelector('#btn-delete-customer').addEventListener('click', async () => {
      const ok = await confirmAction({
        title: 'حذف زبون وحسابه',
        message: `هل تريد حذف الزبون "${customer.name}" وجميع حركات حسابه؟`,
        confirmText: 'نعم، حذف',
      });
      if (!ok) {
        return;
      }
      for (const e of entries) {
        await store.deleteDebtEntry(e.id);
      }
      await store.deleteCustomer(customer.id);
      await refreshState();
      selectedCustomerId = null;
      notify(`تم حذف الزبون: ${customer.name}`);
      render(container);
    });

    container.querySelectorAll('[data-entry-type]').forEach((btn) => {
      btn.addEventListener('click', () => {
        entryType = btn.dataset.entryType;
        render(container);
      });
    });

    const amtInput = container.querySelector('#debt-amount-input');
    if (amtInput) {
      amtInput.addEventListener('focus', () => {
        setTimeout(() => amtInput.scrollIntoView({ behavior: 'smooth', block: 'center' }), 120);
      });
    }

    container.querySelector('#debt-entry-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        const entry = createDebtEntryRecord({
          customerId: customer.id,
          type: entryType,
          amountSyp: container.querySelector('#debt-amount-input').value,
          note: container.querySelector('#debt-note-input').value,
          workerName: activeShift?.workerName || '',
        });
        await store.saveDebtEntry(entry);
        await refreshState();
        notify(
          entryType === 'payment'
            ? `تم تسجيل سداد ${formatCurrency(entry.amountSyp, currency)}`
            : `تم تسجيل دين ${formatCurrency(entry.amountSyp, currency)}`
        );
        render(container);
      } catch (err) {
        notify(err.message, true);
      }
    });

    container.querySelectorAll('[data-del-entry]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const ok = await confirmAction({
          title: 'حذف حركة مالية',
          message: 'هل تريد حذف هذه الحركة من كشف الحساب؟',
          confirmText: 'نعم، حذف',
        });
        if (!ok) return;
        await store.deleteDebtEntry(btn.dataset.delEntry);
        await refreshState();
        notify('تم حذف الحركة');
        render(container);
      });
    });
  }

  return { render };
}
