import test from 'node:test';
import assert from 'node:assert/strict';
import {
  isVoiceSupported,
  cleanVoiceText,
  parseArabicDigits,
  parseSpokenProductEntry,
  getVoiceErrorMessage,
  isLikelyBarcode,
} from '../src/utils/voiceInput.js';

test('isVoiceSupported detects standard and webkit SpeechRecognition', () => {
  assert.equal(isVoiceSupported({}), false);
  assert.equal(isVoiceSupported({ SpeechRecognition: function () {} }), true);
  assert.equal(isVoiceSupported({ webkitSpeechRecognition: function () {} }), true);
  assert.equal(isVoiceSupported(null), false);
});

test('parseArabicDigits converts Arabic-Indic digits to ASCII', () => {
  assert.equal(parseArabicDigits('رز بسمتي ١ كغ'), 'رز بسمتي 1 كغ');
  assert.equal(parseArabicDigits('١٢٣٤٥٦٧٨٩٠'), '1234567890');
  assert.equal(parseArabicDigits('سعر ١٫٥'), 'سعر 1.5');
});

test('cleanVoiceText trims, normalizes spaces, and strips trailing punctuation', () => {
  assert.equal(cleanVoiceText('  حليب   كامل الدسم؟  '), 'حليب كامل الدسم');
  assert.equal(cleanVoiceText('سكر ناعم،.'), 'سكر ناعم');
  assert.equal(cleanVoiceText('   '), '');
});

test('parseSpokenProductEntry keeps plain product name intact', () => {
  const result = parseSpokenProductEntry('حليب كامل الدسم 1 لتر');
  assert.equal(result.name, 'حليب كامل الدسم 1 لتر');
  assert.equal(result.price, null);
  assert.equal(result.currency, null);
});

test('parseSpokenProductEntry extracts price and USD currency from spoken phrase', () => {
  const result = parseSpokenProductEntry('رز بسمتي سعر 1.5 دولار');
  assert.equal(result.name, 'رز بسمتي');
  assert.equal(result.price, '1.5');
  assert.equal(result.currency, 'usd');
});

test('parseSpokenProductEntry extracts price and SYP currency with Arabic digits', () => {
  const result = parseSpokenProductEntry('سكر أبيض بسعر ١٨٠٠٠ ليرة');
  assert.equal(result.name, 'سكر أبيض');
  assert.equal(result.price, '18000');
  assert.equal(result.currency, 'syp');
});

test('parseSpokenProductEntry extracts price when only السعر keyword is used', () => {
  const result = parseSpokenProductEntry('شاي أسود السعر 2.25');
  assert.equal(result.name, 'شاي أسود');
  assert.equal(result.price, '2.25');
  assert.equal(result.currency, null);
});

test('parseSpokenProductEntry detects kg unit hint without removing product size text', () => {
  const result = parseSpokenProductEntry('عدس أحمر بالكيلو سعر 1.2 دولار');
  assert.equal(result.price, '1.2');
  assert.equal(result.currency, 'usd');
  assert.equal(result.unit, 'kg');
});

test('getVoiceErrorMessage returns clear Arabic messages for common error codes', () => {
  assert.match(getVoiceErrorMessage('not-allowed'), /الميكروفون/);
  assert.match(getVoiceErrorMessage('no-speech'), /لم يُلتقط/);
  assert.match(getVoiceErrorMessage('network'), /الإنترنت/);
  assert.match(getVoiceErrorMessage('unsupported'), /لا يدعم/);
});

test('isLikelyBarcode distinguishes barcode codes from Arabic product names', () => {
  assert.equal(isLikelyBarcode('6211004521'), true);
  assert.equal(isLikelyBarcode('٦٢١١٠٠٤٥٢١'), true);
  assert.equal(isLikelyBarcode('SKU-104A'), true);
  assert.equal(isLikelyBarcode('متة'), false);
  assert.equal(isLikelyBarcode('متي'), false);
  assert.equal(isLikelyBarcode('حليب 1 لتر'), false);
  assert.equal(isLikelyBarcode(''), false);
});
