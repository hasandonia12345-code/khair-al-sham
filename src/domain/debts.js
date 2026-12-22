import { normalizeDigits, parseNumber } from '../utils/format.js';

function generateId(prefix) {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `${prefix}_${Date.now()}_${Math.random().toString(36).slice(2, 9)}`;
}

export function createCustomerRecord(input = {}, existingCustomers = []) {
  const name = String(input.name ?? '').trim();
  if (!name) {
    throw new Error('اسم الزبون مطلوب');
  }

  const lower = name.toLowerCase();
  const duplicate = existingCustomers.find((c) => (c.name || '').trim().toLowerCase() === lower);
  if (duplicate) {
    throw new Error(`الزبون "${duplicate.name}" مسجل مسبقاً`);
  }

  const phone = normalizeDigits(input.phone ?? '').replace(/\s+/g, '');
  const note = String(input.note ?? '').trim();
  const now = new Date().toISOString();

  return {
    id: generateId('cust'),
    name,
    phone,
    note,
    createdAt: now,
    updatedAt: now,
  };
}

export function createDebtEntryRecord({
  customerId,
  type = 'debt',
  amountSyp,
  note = '',
  saleId = null,
  workerName = '',
} = {}) {
  if (!customerId) {
    throw new Error('يجب اختيار زبون أولاً');
  }

  const safeType = type === 'payment' ? 'payment' : 'debt';
  const parsed = parseNumber(amountSyp);
  if (parsed === null || parsed <= 0) {
    throw new Error('المبلغ يجب أن يكون رقماً أكبر من صفر');
  }

  return {
    id: generateId('debt'),
    customerId,
    type: safeType,
    amountSyp: Math.round(parsed),
    note: String(note ?? '').trim(),
    saleId: saleId || null,
    workerName: String(workerName ?? '').trim(),
    createdAt: new Date().toISOString(),
  };
}

export function calculateCustomerBalance(entries = [], customerId) {
  let balance = 0;
  for (const entry of entries) {
    if (entry.customerId !== customerId) continue;
    const amt = Math.round(entry.amountSyp || 0);
    if (entry.type === 'payment') {
      balance -= amt;
    } else {
      balance += amt;
    }
  }
  return balance;
}

export function getCustomersWithBalances(customers = [], entries = []) {
  return customers
    .map((c) => {
      const custEntries = entries.filter((e) => e.customerId === c.id);
      return {
        ...c,
        balanceSyp: calculateCustomerBalance(custEntries, c.id),
        entryCount: custEntries.length,
      };
    })
    .sort((a, b) => {
      if (b.balanceSyp !== a.balanceSyp) return b.balanceSyp - a.balanceSyp;
      return (a.name || '').localeCompare(b.name || '', 'ar');
    });
}

export function summarizeDebts(customers = [], entries = []) {
  const list = getCustomersWithBalances(customers, entries);
  let totalDebtSyp = 0;
  let activeDebtorsCount = 0;

  for (const c of list) {
    if (c.balanceSyp > 0) {
      totalDebtSyp += c.balanceSyp;
      activeDebtorsCount += 1;
    }
  }

  return {
    totalDebtSyp,
    activeDebtorsCount,
    totalCustomers: customers.length,
  };
}
