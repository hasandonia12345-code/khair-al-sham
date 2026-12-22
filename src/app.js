import { createIndexedDbStore } from './storage/db.js';
import { createProductsView } from './ui/productsView.js';

let activeTab = 'products';
let state = {
  products: [],
  settings: { currency: 'ل.س' },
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

async function init() {
  const store = await createIndexedDbStore();
  const mainContent = document.getElementById('main-content');

  async function refreshState() {
    const [products, settings] = await Promise.all([
      store.listProducts(),
      store.getSettings(),
    ]);
    products.sort((a, b) => (b.updatedAt || '').localeCompare(a.updatedAt || ''));
    state = { products, settings };
  }

  const productsView = createProductsView({
    store,
    getState: () => state,
    refreshState,
    notify,
  });

  function renderCurrentTab() {
    document.querySelectorAll('.nav-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.tab === activeTab);
    });

    if (activeTab === 'products') {
      productsView.render(mainContent);
    } else if (activeTab === 'sales') {
      renderComingSoon(
        mainContent,
        'شاشة البيع والورديات',
        'المرحلة 2 القادمة',
        'البيع السريع بالباركود، فتح وإغلاق الوردية باسم الموظف، ومتابعة مبيعات اليوم.'
      );
    } else if (activeTab === 'shortages') {
      renderComingSoon(
        mainContent,
        'النواقص وجرد الموجود',
        'المرحلة 3 القادمة',
        'تنبيهات النواقص التلقائية واليدوية، وشاشة جرد سريع لمقارنة الموجود على الرف.'
      );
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
  renderCurrentTab();

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js').catch(() => {});
  }
}

init();
