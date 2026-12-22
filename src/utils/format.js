const ARABIC_INDIC_ZERO = 0x0660;
const EASTERN_ARABIC_ZERO = 0x06f0;

export function normalizeDigits(input) {
  if (input === null || input === undefined) {
    return '';
  }

  return String(input)
    .trim()
    .replace(/[\u0660-\u0669]/g, (char) => String(char.charCodeAt(0) - ARABIC_INDIC_ZERO))
    .replace(/[\u06F0-\u06F9]/g, (char) => String(char.charCodeAt(0) - EASTERN_ARABIC_ZERO))
    .replace(/[٫،]/g, (char) => (char === '٫' ? '.' : ''));
}

export function parseNumber(input) {
  if (typeof input === 'number') {
    return Number.isFinite(input) ? input : null;
  }

  const normalized = normalizeDigits(input).replace(/,/g, '');
  if (normalized === '') {
    return null;
  }

  const parsed = Number(normalized);
  return Number.isFinite(parsed) ? parsed : null;
}

const integerFormatter = new Intl.NumberFormat('en-US', {
  maximumFractionDigits: 0,
});

export function formatCurrency(amount, currency = 'ل.س') {
  const safeAmount = Number.isFinite(amount) ? Math.round(amount) : 0;
  return `${integerFormatter.format(safeAmount)} ${currency}`;
}
