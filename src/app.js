import { createIndexedDbStore } from './storage/db.js';
import { createProductsView } from './ui/productsView.js';
import { createSalesView } from './ui/salesView.js';
import { createShortagesView } from './ui/shortagesView.js';
import { getActiveShift } from './domain/shifts.js';

let activeTab = 'sales';
let state = {
  products: [],
  shifts: [],
  sales: [],
  shortages: [],
  settings: { currency: 'ل.س', exchangeRate: 15000 },
};
let toastTimer = null;

function notify(message, isError = false) {
  const toast = document.getElementById('toast');
  if (!toast) return;
  toast.textContent = message;
  toast.classList.toggle('error', isError);
  toast.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    toast.classList.add('hidden');
  }, 2800);
}

function renderComingSoon(container, title, phaseLabel, description) {
  container.innerHTML = `
    <div class="card empty-state">
      <h2 class="card-title">${title}</h2>
      <p>${description}</p>
      <span class="badge">${phaseLabel}</span>
    </div>
  `;
}

function updateShiftBadge() {
  const pill = document.getElementById('shift-pill');
  if (!pill) return;
  const active = getActiveShift(state.shifts);
  pill.textContent = active ? `الوردية: ${active.workerName}` : 'لا توجد وردية مفتوحة';
}

async function init() {
  const store = await createIndexedDbStore();
  const mainContent = document.getElementById('main-content');

  async function refreshState() {
    const [products, shifts, sales, shortages, settings] = await Promise.all([
      store.listProducts(),
      store.listShifts(),
      store.listSales(),
      store.listShortages(),
      store.getSettings(),
    ]);
    products.sort((a, b) => (b.updatedAt || '').localeCompare(a.updatedAt || ''));
    state = { products, shifts, sales, shortages, settings };
  }

  const productsView = createProductsView({
    store,
    getState: () => state,
    refreshState,
    notify,
  });

  const salesView = createSalesView({
    store,
    getState: () => state,
    refreshState,
    notify,
    updateShiftBadge,
  });

  const shortagesView = createShortagesView({
    store,
    getState: () => state,
    refreshState,
    notify,
  });

  function renderCurrentTab() {
    document.querySelectorAll('.nav-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.tab === activeTab);
    });

    if (activeTab === 'sales') {
      salesView.render(mainContent);
    } else if (activeTab === 'products') {
      productsView.render(mainContent);
    } else if (activeTab === 'shortages') {
      shortagesView.render(mainContent);
    } else if (activeTab === 'debts') {
      renderComingSoon(
        mainContent,
        'دفتر حسابات الديون',
        'المرحلة 4 القادمة',
        'متابعة ديون الزبائن، تسجيل الدفعات، والربط المباشر مع شاشة البيع.'
      );
    }
  }

  document.querySelectorAll('.nav-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      activeTab = btn.dataset.tab;
      renderCurrentTab();
    });
  });

  await refreshState();
  updateShiftBadge();
  renderCurrentTab();

  document.addEventListener('focusin', (e) => {
    if (e.target && /^(INPUT|TEXTAREA|SELECT)$/.test(e.target.tagName)) {
      document.body.classList.add('input-focused');
    }
  });
  document.addEventListener('focusout', () => {
    setTimeout(() => {
      const active = document.activeElement;
      if (!active || !/^(INPUT|TEXTAREA|SELECT)$/.test(active.tagName)) {
        document.body.classList.remove('input-focused');
      }
    }, 150);
  });

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js').catch(() => {});
  }
}

init();
