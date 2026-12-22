import test from 'node:test';
import assert from 'node:assert/strict';
import { createProductRecord } from '../src/domain/products.js';
import { openShift } from '../src/domain/shifts.js';
import {
  addItemToCart,
  updateCartItemQty,
  calculateCartTotals,
  createSaleRecord,
  applySaleStockDeduction,
  voidSaleRecord,
  summarizeSales,
} from '../src/domain/sales.js';

const RATE = 15000;

test('addItemToCart increments existing item and updateCartItemQty supports Arabic decimal weights', () => {
  const rice = createProductRecord({ name: 'رز بسمتي', barcode: '1001', price: 1, priceInputCurrency: 'usd', unit: 'kg', quantity: 10 }, [], RATE);
  let cart = addItemToCart([], rice, RATE);
  assert.equal(cart.length, 1);
  assert.equal(cart[0].qty, 1);
  assert.equal(cart[0].unitPriceSyp, 15000);

  cart = addItemToCart(cart, rice, RATE);
  assert.equal(cart[0].qty, 2);
  assert.equal(cart[0].lineTotalSyp, 30000);

  cart = updateCartItemQty(cart, rice.id, '٠٫٥');
  assert.equal(cart[0].qty, 0.5);
  assert.equal(cart[0].lineTotalSyp, 7500);

  cart = updateCartItemQty(cart, rice.id, '0');
  assert.equal(cart.length, 0);
});

test('calculateCartTotals handles Arabic digits for paidSyp and computes change', () => {
  const item = createProductRecord({ name: 'سكر', barcode: '1002', price: 1.5, priceInputCurrency: 'usd' }, [], RATE);
  const cart = addItemToCart([], item, RATE); // 22500 SYP
  const totals = calculateCartTotals(cart, '٥٠٠٠٠');
  assert.equal(totals.totalSyp, 22500);
  assert.equal(totals.paidSyp, 50000);
  assert.equal(totals.changeSyp, 27500);
});

test('createSaleRecord snapshots SYP price so future exchange rate changes do not alter past invoices', () => {
  const shift = openShift('أحمد', []);
  const oil = createProductRecord({ name: 'زيت', barcode: '1003', price: 2, priceInputCurrency: 'usd', quantity: 5 }, [], 15000);
  const cart = addItemToCart([], oil, 15000);
  const sale = createSaleRecord({ cart, shift, paidSyp: '30000', exchangeRate: 15000 });

  assert.equal(sale.totalSyp, 30000);
  assert.equal(sale.items[0].unitPriceSyp, 30000);
  assert.equal(sale.exchangeRate, 15000);
  assert.equal(sale.status, 'completed');
  assert.equal(sale.workerName, 'أحمد');
});

test('applySaleStockDeduction clamps at 0 and voidSaleRecord restores stock and excludes sale from summarizeSales', () => {
  const shift = openShift('سامر', []);
  const milk = createProductRecord({ name: 'حليب', barcode: '1004', price: 1, priceInputCurrency: 'usd', quantity: 1 }, [], RATE);
  const cart = addItemToCart([], milk, RATE, 2);
  const sale = createSaleRecord({ cart, shift, paidSyp: '', exchangeRate: RATE });

  const afterDeduction = applySaleStockDeduction([milk], sale);
  assert.equal(afterDeduction[0].quantity, 0);

  const summaryBeforeVoid = summarizeSales([sale]);
  assert.equal(summaryBeforeVoid.totalSyp, 30000);
  assert.equal(summaryBeforeVoid.invoiceCount, 1);

  const voided = voidSaleRecord(sale, afterDeduction);
  assert.equal(voided.sale.status, 'voided');
  assert.equal(voided.updatedProducts[0].quantity, 2);

  const summaryAfterVoid = summarizeSales([voided.sale]);
  assert.equal(summaryAfterVoid.totalSyp, 0);
  assert.equal(summaryAfterVoid.invoiceCount, 0);
});

test('calculateCartTotals reports shortfallSyp and createSaleRecord rejects cash sale when paidSyp < totalSyp', () => {
  const shift = openShift('رامي', []);
  const sugar = createProductRecord({ name: 'سكر', barcode: '1009', price: 2, priceInputCurrency: 'usd' }, [], RATE);
  const cart = addItemToCart([], sugar, RATE); // 30000 SYP

  const totals = calculateCartTotals(cart, '20000');
  assert.equal(totals.totalSyp, 30000);
  assert.equal(totals.paidSyp, 20000);
  assert.equal(totals.changeSyp, 0);
  assert.equal(totals.shortfallSyp, 10000);

  assert.throws(
    () => createSaleRecord({ cart, shift, paidSyp: '20000', exchangeRate: RATE }),
    /أقل من الإجمالي/
  );
});

test('createSaleRecord supports full and partial credit sales and summarizeSales separates cashSyp and creditSyp', () => {
  const shift = openShift('أحمد', []);
  const oil = createProductRecord({ name: 'زيت', barcode: '1010', price: 2, priceInputCurrency: 'usd' }, [], RATE);
  const cart = addItemToCart([], oil, RATE); // 30000 SYP

  assert.throws(
    () => createSaleRecord({ cart, shift, paidSyp: '', exchangeRate: RATE, paymentMethod: 'credit' }),
    /اختيار زبون/
  );

  // Full credit sale (empty paidSyp => 0 paid, 30000 debt)
  const fullCredit = createSaleRecord({
    cart,
    shift,
    paidSyp: '',
    exchangeRate: RATE,
    paymentMethod: 'credit',
    customerId: 'cust_1',
    customerName: 'أبو علي',
  });
  assert.equal(fullCredit.paymentMethod, 'credit');
  assert.equal(fullCredit.paidSyp, 0);
  assert.equal(fullCredit.debtAmountSyp, 30000);
  assert.equal(fullCredit.customerName, 'أبو علي');

  // Partial credit sale (10000 paid cash, 20000 debt)
  const partialCredit = createSaleRecord({
    cart,
    shift,
    paidSyp: '10000',
    exchangeRate: RATE,
    paymentMethod: 'credit',
    customerId: 'cust_1',
    customerName: 'أبو علي',
  });
  assert.equal(partialCredit.paidSyp, 10000);
  assert.equal(partialCredit.debtAmountSyp, 20000);

  const cashSale = createSaleRecord({ cart, shift, paidSyp: '50000', exchangeRate: RATE });
  const summary = summarizeSales([fullCredit, partialCredit, cashSale]);
  assert.equal(summary.totalSyp, 90000);
  assert.equal(summary.cashSyp, 40000); // 0 + 10000 + 30000
  assert.equal(summary.creditSyp, 50000); // 30000 + 20000 + 0
});
