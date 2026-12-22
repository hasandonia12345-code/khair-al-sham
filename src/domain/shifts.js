function generateShiftId() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `shift_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
}

export function getActiveShift(shifts = []) {
  return shifts.find((s) => s.status === 'open');
}

export function getKnownWorkers(shifts = []) {
  const names = new Set();
  for (const s of shifts) {
    const clean = String(s?.workerName ?? '').trim();
    if (clean) {
      names.add(clean);
    }
  }
  return Array.from(names);
}

export function openShift(workerName, existingShifts = []) {
  const cleanName = String(workerName ?? '').trim();
  if (!cleanName) {
    throw new Error('اسم الموظف مطلوب لفتح الوردية');
  }

  const active = getActiveShift(existingShifts);
  if (active) {
    throw new Error(`توجد وردية مفتوحة حالياً باسم: ${active.workerName}. أغلقها أولاً.`);
  }

  return {
    id: generateShiftId(),
    workerName: cleanName,
    status: 'open',
    openedAt: new Date().toISOString(),
    closedAt: null,
    totalSalesSyp: 0,
    invoiceCount: 0,
  };
}

export function closeShift(shift, sales = []) {
  if (!shift || !shift.id) {
    throw new Error('لا توجد وردية مفتوحة لإغلاقها');
  }

  const completed = sales.filter(
    (sale) => sale.shiftId === shift.id && sale.status !== 'voided'
  );
  const totalSalesSyp = completed.reduce((sum, sale) => sum + (sale.totalSyp || 0), 0);

  return {
    ...shift,
    status: 'closed',
    closedAt: new Date().toISOString(),
    totalSalesSyp,
    invoiceCount: completed.length,
  };
}
