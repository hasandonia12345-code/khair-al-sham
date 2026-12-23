import test from 'node:test';
import assert from 'node:assert/strict';
import { filterSalesByPeriod, buildSalesReport } from '../src/domain/reports.js';

const NOW = new Date('2026-12-23T12:00:00Z');

const SAMPLE_PRODUCTS = [
  { id: 'p1', name: 'متة خارطة', costPrice: 20000 },
  { id: 'p2', name: 'رز بسمتي', costPrice: 15000 },
  { id: 'p3', name: 'خبز', costPrice: null },
];

const SAMPLE_SALES = [
  {
    id: 's1',
    createdAt: '2026-12-23T09:00:00Z',
    workerName: 'أحمد',
    totalSyp: 50000,
    paidSyp: 50000,
    debtAmountSyp: 0,
    paymentMethod: 'cash',
    voided: false,
    items: [
      { productId: 'p1', name: 'متة خارطة', qty: 2, unitPriceSyp: 25000, lineTotalSyp: 50000 },
    ],
  },
  {
    id: 's2',
    createdAt: '2026-12-20T14:00:00Z',
    workerName: 'محمد',
    totalSyp: 45000,
    paidSyp: 15000,
    debtAmountSyp: 30000,
    paymentMethod: 'credit',
    voided: false,
    items: [
      { productId: 'p2', name: 'رز بسمتي', qty: 2, unitPriceSyp: 20000, lineTotalSyp: 40000 },
      { productId: 'p3', name: 'خبز', qty: 1, unitPriceSyp: 5000, lineTotalSyp: 5000 },
    ],
  },
  {
    id: 's3',
    createdAt: '2026-12-05T10:00:00Z',
    workerName: 'أحمد',
    totalSyp: 25000,
    paidSyp: 25000,
    debtAmountSyp: 0,
    paymentMethod: 'cash',
    voided: false,
    items: [
      { productId: 'p1', name: 'متة خارطة', qty: 1, unitPriceSyp: 25000, lineTotalSyp: 25000 },
    ],
  },
  {
    id: 's4',
    createdAt: '2026-11-15T10:00:00Z',
    workerName: 'أحمد',
    totalSyp: 100000,
    paidSyp: 100000,
    debtAmountSyp: 0,
    paymentMethod: 'cash',
    voided: false,
    items: [
      { productId: 'p2', name: 'رز بسمتي', qty: 5, unitPriceSyp: 20000, lineTotalSyp: 100000 },
    ],
  },
  {
    id: 's5',
    createdAt: '2026-12-23T11:00:00Z',
    workerName: 'أحمد',
    totalSyp: 99999,
    paidSyp: 99999,
    debtAmountSyp: 0,
    paymentMethod: 'cash',
    voided: true,
    items: [{ productId: 'p1', name: 'متة خارطة', qty: 4, unitPriceSyp: 25000, lineTotalSyp: 100000 }],
  },
];

test('filterSalesByPeriod filters today, week, month, and all while excluding voided sales', () => {
  assert.equal(filterSalesByPeriod(SAMPLE_SALES, 'today', NOW).length, 1);
  assert.equal(filterSalesByPeriod(SAMPLE_SALES, 'week', NOW).length, 2);
  assert.equal(filterSalesByPeriod(SAMPLE_SALES, 'month', NOW).length, 3);
  assert.equal(filterSalesByPeriod(SAMPLE_SALES, 'all', NOW).length, 4);
});

test('buildSalesReport calculates revenue, cash/credit split, profit coverage, top products, and worker breakdown', () => {
  const report = buildSalesReport({
    sales: SAMPLE_SALES,
    products: SAMPLE_PRODUCTS,
    period: 'week',
    now: NOW,
  });

  assert.equal(report.invoiceCount, 2);
  assert.equal(report.totalSalesSyp, 95000);
  assert.equal(report.cashSyp, 65000);
  assert.equal(report.creditSyp, 30000);
  assert.equal(report.avgInvoiceSyp, 47500);

  // Profit: p1 (25000-20000)*2 = 10000; p2 (20000-15000)*2 = 10000; p3 has no costPrice
  assert.equal(report.estimatedProfitSyp, 20000);
  assert.equal(report.costCoveredLines, 2);
  assert.equal(report.totalLines, 3);

  assert.equal(report.topProducts[0].name, 'متة خارطة');
  assert.equal(report.topProducts[0].revenueSyp, 50000);
  assert.equal(report.topProducts[1].name, 'رز بسمتي');
  assert.equal(report.workerBreakdown[0].workerName, 'أحمد');
  assert.equal(report.workerBreakdown[0].totalSalesSyp, 50000);
});
