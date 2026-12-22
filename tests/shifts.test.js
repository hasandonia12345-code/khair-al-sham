import test from 'node:test';
import assert from 'node:assert/strict';
import {
  openShift,
  closeShift,
  getActiveShift,
  getKnownWorkers,
} from '../src/domain/shifts.js';

test('openShift creates an open shift and rejects empty names or double active shifts', () => {
  assert.throws(() => openShift('   ', []), /اسم الموظف مطلوب/);

  const shift = openShift('  أحمد  ', []);
  assert.ok(shift.id);
  assert.equal(shift.workerName, 'أحمد');
  assert.equal(shift.status, 'open');
  assert.ok(shift.openedAt);
  assert.equal(shift.closedAt, null);
  assert.equal(shift.totalSalesSyp, 0);
  assert.equal(shift.invoiceCount, 0);

  assert.throws(() => openShift('سامر', [shift]), /توجد وردية مفتوحة/);
});

test('getActiveShift and getKnownWorkers return active shift and unique worker list', () => {
  const closed = { ...openShift('أحمد', []), status: 'closed', closedAt: '2026-12-22T12:00:00.000Z' };
  const active = openShift('سامر', [closed]);
  const dup = { ...openShift('أحمد', []), status: 'closed', closedAt: '2026-12-21T12:00:00.000Z' };

  assert.equal(getActiveShift([closed, active, dup])?.id, active.id);
  assert.deepEqual(getKnownWorkers([closed, active, dup]).sort(), ['أحمد', 'سامر'].sort());
});

test('closeShift calculates totals excluding voided sales and marks shift closed', () => {
  const shift = openShift('أحمد', []);
  const sales = [
    { id: 's1', shiftId: shift.id, totalSyp: 20000, status: 'completed' },
    { id: 's2', shiftId: shift.id, totalSyp: 15000, status: 'completed' },
    { id: 's3', shiftId: shift.id, totalSyp: 50000, status: 'voided' },
    { id: 's4', shiftId: 'other-shift', totalSyp: 99000, status: 'completed' },
  ];

  const closed = closeShift(shift, sales);
  assert.equal(closed.status, 'closed');
  assert.ok(closed.closedAt);
  assert.equal(closed.totalSalesSyp, 35000);
  assert.equal(closed.invoiceCount, 2);
});
