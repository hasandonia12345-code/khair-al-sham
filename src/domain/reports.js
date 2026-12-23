function toLocalDateStr(date) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function filterSalesByPeriod(sales = [], period = 'today', now = new Date()) {
  const active = (sales || []).filter((s) => s && !s.voided);
  if (period === 'all') return active;

  const todayStr = toLocalDateStr(now);

  if (period === 'today') {
    return active.filter((s) => String(s.createdAt || '').slice(0, 10) === todayStr);
  }

  if (period === 'week') {
    const start = new Date(now);
    start.setDate(start.getDate() - 6);
    const startStr = toLocalDateStr(start);
    return active.filter((s) => {
      const day = String(s.createdAt || '').slice(0, 10);
      return day >= startStr && day <= todayStr;
    });
  }

  if (period === 'month') {
    const monthPrefix = todayStr.slice(0, 7);
    return active.filter((s) => String(s.createdAt || '').slice(0, 7) === monthPrefix);
  }

  return active;
}

export function buildSalesReport({ sales = [], products = [], period = 'today', now = new Date() } = {}) {
  const filtered = filterSalesByPeriod(sales, period, now);
  const productMap = new Map((products || []).map((p) => [p.id, p]));

  let totalSalesSyp = 0;
  let cashSyp = 0;
  let creditSyp = 0;
  let estimatedProfitSyp = 0;
  let costCoveredLines = 0;
  let totalLines = 0;

  const productStats = new Map();
  const workerStats = new Map();

  for (const sale of filtered) {
    const total = Number(sale.totalSyp) || 0;
    const debt = sale.paymentMethod === 'credit' ? Math.max(0, Number(sale.debtAmountSyp) || 0) : 0;
    const cash = Math.max(0, total - debt);

    totalSalesSyp += total;
    cashSyp += cash;
    creditSyp += debt;

    const workerName = (sale.workerName || 'غير محدد').trim() || 'غير محدد';
    const w = workerStats.get(workerName) || { workerName, invoiceCount: 0, totalSalesSyp: 0 };
    w.invoiceCount += 1;
    w.totalSalesSyp += total;
    workerStats.set(workerName, w);

    for (const item of sale.items || []) {
      if (!item) continue;
      totalLines += 1;
      const qty = Number(item.qty) || 0;
      const unitPrice = Number(item.unitPriceSyp) || 0;
      const lineTotal = Number(item.lineTotalSyp) || Math.round(unitPrice * qty);

      const prod = productMap.get(item.productId);
      if (prod && typeof prod.costPrice === 'number' && prod.costPrice >= 0) {
        costCoveredLines += 1;
        estimatedProfitSyp += Math.round((unitPrice - prod.costPrice) * qty);
      }

      const key = item.productId || item.name || 'unknown';
      const existing = productStats.get(key) || {
        productId: item.productId || null,
        name: item.name || prod?.name || 'مادة',
        qty: 0,
        revenueSyp: 0,
      };
      existing.qty = Math.round((existing.qty + qty) * 1000) / 1000;
      existing.revenueSyp += lineTotal;
      productStats.set(key, existing);
    }
  }

  const invoiceCount = filtered.length;
  const avgInvoiceSyp = invoiceCount > 0 ? Math.round(totalSalesSyp / invoiceCount) : 0;

  const topProducts = [...productStats.values()]
    .sort((a, b) => b.revenueSyp - a.revenueSyp || b.qty - a.qty)
    .slice(0, 10)
    .map((p) => ({
      ...p,
      sharePct: totalSalesSyp > 0 ? Math.round((p.revenueSyp / totalSalesSyp) * 100) : 0,
    }));

  const workerBreakdown = [...workerStats.values()].sort(
    (a, b) => b.totalSalesSyp - a.totalSalesSyp
  );

  return {
    period,
    invoiceCount,
    totalSalesSyp,
    cashSyp,
    creditSyp,
    avgInvoiceSyp,
    estimatedProfitSyp,
    costCoveredLines,
    totalLines,
    topProducts,
    workerBreakdown,
  };
}
