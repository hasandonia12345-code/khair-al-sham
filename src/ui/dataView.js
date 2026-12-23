import {
  buildBackupPayload,
  parseBackupPayload,
  restoreBackupToStore,
} from '../domain/backup.js';
import { confirmAction } from './confirmModal.js';
import {
  parseCsvRows,
  importProductsFromRows,
  buildSampleCsvTemplate,
} from '../domain/importProducts.js';
import { readXlsxRows } from '../utils/xlsxReader.js';

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function downloadTextFile(filename, content, mimeType) {
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function getTodayStamp() {
  const now = new Date();
  const y = now.getFullYear();
  const m = String(now.getMonth() + 1).padStart(2, '0');
  const d = String(now.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function createDataView({ store, getState, refreshState, notify, updateShiftBadge }) {
  let importPreview = null; // { fileName, result }

  function render(container) {
    const state = getState();
    const {
      products = [],
      shifts = [],
      sales = [],
      shortages = [],
      customers = [],
      debtEntries = [],
      settings = { exchangeRate: 15000 },
    } = state;

    container.innerHTML = `
      <div class="card">
        <h2 class="card-title">النسخ الاحتياطي والاستعادة (JSON)</h2>
        <p style="margin:0 0 12px; color:var(--muted); font-size:0.88rem;">
          احفظ نسخة احتياطية كاملة لبيانات المحل على جهازك أو أرسلها لنفسك عبر واتساب/تلغرام لتتمكن من استعادتها على أي جهاز آخر في ثوانٍ.
        </p>

        <div class="grid-2" style="margin-bottom:12px;">
          <div class="preview-row" style="background:var(--surface-soft); padding:8px 10px; border-radius:8px;">
            <span>المواد</span><strong>${products.length}</strong>
          </div>
          <div class="preview-row" style="background:var(--surface-soft); padding:8px 10px; border-radius:8px;">
            <span>الفواتير</span><strong>${sales.length}</strong>
          </div>
          <div class="preview-row" style="background:var(--surface-soft); padding:8px 10px; border-radius:8px;">
            <span>الزبائن</span><strong>${customers.length}</strong>
          </div>
          <div class="preview-row" style="background:var(--surface-soft); padding:8px 10px; border-radius:8px;">
            <span>حركات الديون</span><strong>${debtEntries.length}</strong>
          </div>
          <div class="preview-row" style="background:var(--surface-soft); padding:8px 10px; border-radius:8px;">
            <span>النواقص اليدوية</span><strong>${shortages.length}</strong>
          </div>
          <div class="preview-row" style="background:var(--surface-soft); padding:8px 10px; border-radius:8px;">
            <span>الورديات</span><strong>${shifts.length}</strong>
          </div>
        </div>

        <div style="display:flex; flex-direction:column; gap:8px;">
          <button type="button" id="btn-export-backup" class="btn btn-primary btn-full">
            تنزيل نسخة احتياطية كاملة (JSON)
          </button>
          <label class="btn btn-secondary btn-full" style="cursor:pointer; text-align:center;">
            استعادة من ملف نسخة احتياطية (JSON)
            <input type="file" id="input-restore-backup" accept=".json,application/json" style="display:none;" />
          </label>
        </div>
      </div>

      <div class="card">
        <h2 class="card-title">استيراد المواد من إكسل / CSV</h2>
        <p style="margin:0 0 12px; color:var(--muted); font-size:0.88rem;">
          اختر قالب الإكسل المعبّأ (<code>.xlsx</code>) أو ملف <code>.csv</code> المطابق لأعمدة «خير الشام». المواد التي لها نفس الباركود تُحدّث تلقائياً، والباقي يُضاف كمواد جديدة.
        </p>

        <div style="display:flex; flex-direction:column; gap:8px;">
          <label class="btn btn-primary btn-full" style="cursor:pointer; text-align:center;">
            اختيار ملف Excel (.xlsx) أو CSV
            <input type="file" id="input-import-products" accept=".xlsx,.csv,text/csv,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" style="display:none;" />
          </label>
          <button type="button" id="btn-download-csv-sample" class="btn btn-secondary btn-full">
            تنزيل قالب CSV سريع
          </button>
        </div>

        ${
          importPreview
            ? `<div style="margin-top:12px; padding:12px; border-radius:10px; background:var(--surface-soft); border:1px solid var(--border);">
                <div style="font-weight:700; margin-bottom:6px;">معاينة الملف: ${escapeHtml(importPreview.fileName)}</div>
                <div class="preview-row"><span>مواد جديدة ستُضاف</span><strong>${importPreview.result.createdCount}</strong></div>
                <div class="preview-row"><span>مواد موجودة ستُحدّث</span><strong>${importPreview.result.updatedCount}</strong></div>
                ${
                  importPreview.result.errors.length
                    ? `<div style="margin-top:8px; color:var(--danger-text); font-size:0.84rem;">
                        <strong>ملاحظات/أخطاء (${importPreview.result.errors.length}):</strong>
                        <ul style="margin:4px 0 0; padding-right:18px;">
                          ${importPreview.result.errors
                            .slice(0, 5)
                            .map((err) => `<li>${escapeHtml(err)}</li>`)
                            .join('')}
                        </ul>
                      </div>`
                    : ''
                }
                <div class="row" style="margin-top:10px;">
                  <button type="button" id="btn-confirm-import" class="btn btn-primary" style="flex:1;" ${importPreview.result.toSave.length === 0 ? 'disabled style="opacity:0.55;"' : ''}>
                    اعتماد واستيراد (${importPreview.result.toSave.length})
                  </button>
                  <button type="button" id="btn-cancel-import" class="btn btn-secondary">إلغاء</button>
                </div>
              </div>`
            : ''
        }
      </div>
    `;

    container.querySelector('#btn-export-backup').addEventListener('click', () => {
      const payload = buildBackupPayload(getState());
      const filename = `khair-al-sham-backup-${getTodayStamp()}.json`;
      downloadTextFile(filename, JSON.stringify(payload, null, 2), 'application/json;charset=utf-8');
      notify(`تم تنزيل النسخة الاحتياطية: ${filename}`);
    });

    container.querySelector('#input-restore-backup').addEventListener('change', async (e) => {
      const file = e.target.files?.[0];
      if (!file) return;
      try {
        const text = await file.text();
        const parsed = parseBackupPayload(text);
        const ok = await confirmAction({
          title: 'استعادة النسخة الاحتياطية',
          message:
            `سيتم استبدال البيانات الحالية بالكامل:\n` +
            `• المواد: ${parsed.counts.products}\n` +
            `• الفواتير: ${parsed.counts.sales}\n` +
            `• الزبائن: ${parsed.counts.customers}\n` +
            `• حركات الديون: ${parsed.counts.debtEntries}\n` +
            `• النواقص: ${parsed.counts.shortages}`,
          confirmText: 'استعادة الآن',
        });
        if (!ok) {
          e.target.value = '';
          return;
        }
        await restoreBackupToStore(store, parsed);
        await refreshState();
        updateShiftBadge();
        notify('تمت استعادة النسخة الاحتياطية بنجاح');
        render(container);
      } catch (err) {
        notify(err.message, true);
        e.target.value = '';
      }
    });

    container.querySelector('#btn-download-csv-sample').addEventListener('click', () => {
      downloadTextFile(
        'khair_al_sham_products_template.csv',
        buildSampleCsvTemplate(),
        'text/csv;charset=utf-8'
      );
      notify('تم تنزيل قالب CSV');
    });

    container.querySelector('#input-import-products').addEventListener('change', async (e) => {
      const file = e.target.files?.[0];
      if (!file) return;
      try {
        const lowerName = file.name.toLowerCase();
        let rows;
        if (lowerName.endsWith('.xlsx')) {
          const buf = await file.arrayBuffer();
          rows = await readXlsxRows(buf);
        } else {
          const text = await file.text();
          rows = parseCsvRows(text);
        }
        const result = importProductsFromRows(rows, getState().products, settings.exchangeRate || 15000);
        importPreview = { fileName: file.name, result };
        render(container);
      } catch (err) {
        notify(err.message, true);
        e.target.value = '';
      }
    });

    const cancelImportBtn = container.querySelector('#btn-cancel-import');
    if (cancelImportBtn) {
      cancelImportBtn.addEventListener('click', () => {
        importPreview = null;
        render(container);
      });
    }

    const confirmImportBtn = container.querySelector('#btn-confirm-import');
    if (confirmImportBtn && importPreview) {
      confirmImportBtn.addEventListener('click', async () => {
        try {
          const { toSave, createdCount, updatedCount } = importPreview.result;
          if (toSave.length) {
            await store.saveProducts(toSave);
          }
          await refreshState();
          importPreview = null;
          notify(`تم الاستيراد بنجاح: ${createdCount} جديدة و${updatedCount} محدثة`);
          render(container);
        } catch (err) {
          notify(err.message, true);
        }
      });
    }
  }

  return { render };
}
