import test from 'node:test';
import assert from 'node:assert/strict';
import {
  createCustomerRecord,
  createDebtEntryRecord,
  calculateCustomerBalance,
  getCustomersWithBalances,
  summarizeDebts,
} from '../src/domain/debts.js';

test('createCustomerRecord validates name, normalizes phone digits, and rejects duplicate names', () => {
  assert.throws(() => createCustomerRecord({ name: '   ' }, []), /اسم الزبون/);

  const c1 = createCustomerRecord({ name: 'أبو علي', phone: '٠٩٣٣١٢٣٤٥٦', note: 'جيران المحل' }, []);
  assert.equal(c1.name, 'أبو علي');
  assert.equal(c1.phone, '0933123456');
  assert.equal(c1.note, 'جيران المحل');

  assert.throws(() => createCustomerRecord({ name: 'أبو علي' }, [c1]), /مسجل مسبقاً/);
});

test('createDebtEntryRecord validates positive amount and calculateCustomerBalance sums debts minus payments', () => {
  const c1 = createCustomerRecord({ name: 'محمود' }, []);
  assert.throws(() => createDebtEntryRecord({ customerId: c1.id, type: 'debt', amountSyp: '0' }), /أكبر من صفر/);

  const d1 = createDebtEntryRecord({ customerId: c1.id, type: 'debt', amountSyp: '٥٠٠٠٠', note: 'فاتورة' });
  const p1 = createDebtEntryRecord({ customerId: c1.id, type: 'payment', amountSyp: '20000', note: 'دفعة أولى' });
  const d2 = createDebtEntryRecord({ customerId: c1.id, type: 'debt', amountSyp: 15000 });

  assert.equal(d1.amountSyp, 50000);
  assert.equal(p1.amountSyp, 20000);
  assert.equal(calculateCustomerBalance([d1, p1, d2], c1.id), 45000);
});

test('getCustomersWithBalances sorts highest debtors first and summarizeDebts computes totals', () => {
  const c1 = createCustomerRecord({ name: 'خالد' }, []);
  const c2 = createCustomerRecord({ name: 'سعيد' }, [c1]);
  const c3 = createCustomerRecord({ name: 'فادي' }, [c1, c2]);

  const entries = [
    createDebtEntryRecord({ customerId: c1.id, type: 'debt', amountSyp: 10000 }),
    createDebtEntryRecord({ customerId: c2.id, type: 'debt', amountSyp: 60000 }),
    createDebtEntryRecord({ customerId: c2.id, type: 'payment', amountSyp: 10000 }),
  ];

  const ranked = getCustomersWithBalances([c1, c2, c3], entries);
  assert.deepEqual(ranked.map((c) => c.name), ['سعيد', 'خالد', 'فادي']);
  assert.equal(ranked[0].balanceSyp, 50000);
  assert.equal(ranked[1].balanceSyp, 10000);
  assert.equal(ranked[2].balanceSyp, 0);

  const summary = summarizeDebts([c1, c2, c3], entries);
  assert.equal(summary.totalDebtSyp, 60000);
  assert.equal(summary.activeDebtorsCount, 2);
  assert.equal(summary.totalCustomers, 3);
});
