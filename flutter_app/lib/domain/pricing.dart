import '../models/models.dart';

const Map<String, String> _arabicDigits = {
  '٠': '0',
  '١': '1',
  '٢': '2',
  '٣': '3',
  '٤': '4',
  '٥': '5',
  '٦': '6',
  '٧': '7',
  '٨': '8',
  '٩': '9',
  '٫': '.',
  '٬': '',
};

String normalizeDigits(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final buffer = StringBuffer();
  for (final ch in raw.split('')) {
    buffer.write(_arabicDigits[ch] ?? ch);
  }
  return buffer.toString();
}

double? parseNumber(dynamic raw) {
  if (raw == null) return null;
  if (raw is num) {
    return raw.isFinite ? raw.toDouble() : null;
  }
  final cleaned = normalizeDigits(raw.toString())
      .replaceAll(',', '.')
      .replaceAll(RegExp(r'\s+'), '')
      .trim();
  if (cleaned.isEmpty) return null;
  return double.tryParse(cleaned);
}

double roundUsd(double value) => (value * 1000000).round() / 1000000.0;

double roundQty(double qty) => (qty * 1000).round() / 1000.0;

double getProductUsdPrice(Product product, [double exchangeRate = 15000.0]) {
  if (product.priceUsd.isFinite && product.priceUsd > 0) {
    return product.priceUsd;
  }
  final safeRate = exchangeRate > 0 ? exchangeRate : 15000.0;
  return roundUsd(product.price / safeRate);
}

int getProductSypPrice(Product product, [double exchangeRate = 15000.0]) {
  final safeRate = exchangeRate > 0 ? exchangeRate : 15000.0;
  final usd = getProductUsdPrice(product, safeRate);
  final syp = (usd * safeRate).round();
  return syp < 0 ? 0 : syp;
}

String formatIntWithCommas(int value) {
  final isNegative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    final posFromRight = digits.length - i;
    if (i > 0 && posFromRight % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return isNegative ? '-${buffer.toString()}' : buffer.toString();
}

String formatSyp(int amount, {String currency = 'ل.س'}) {
  return '${formatIntWithCommas(amount)} $currency';
}
