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
  var cleaned = normalizeDigits(raw.toString())
      .replaceAll(RegExp(r'\s+'), '')
      .trim();
  if (cleaned.isEmpty) return null;

  if (cleaned.contains(',')) {
    if (cleaned.contains('.')) {
      // Both comma and dot present -> commas are thousands separators (e.g. 1,500.25)
      cleaned = cleaned.replaceAll(',', '');
    } else if (RegExp(r'^-?\d{1,3}(,\d{3})+$').hasMatch(cleaned)) {
      // Standard thousands grouping (e.g. 15,000 or 1,500,000)
      cleaned = cleaned.replaceAll(',', '');
    } else if (cleaned.indexOf(',') == cleaned.lastIndexOf(',')) {
      // Single decimal comma (e.g. 1,5 or 0,25)
      cleaned = cleaned.replaceFirst(',', '.');
    } else {
      return null;
    }
  }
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
  if (product.priceCurrency == 'syp') {
    return product.price < 0 ? 0 : product.price;
  }
  final safeRate = exchangeRate > 0 ? exchangeRate : 15000.0;
  final usd = getProductUsdPrice(product, safeRate);
  final syp = (usd * safeRate).round();
  return syp < 0 ? 0 : syp;
}

double? getProductUsdCost(Product product, [double exchangeRate = 15000.0]) {
  if (product.costPriceUsd != null &&
      product.costPriceUsd!.isFinite &&
      product.costPriceUsd! >= 0) {
    return product.costPriceUsd!;
  }
  if (product.costPrice != null && product.costPrice! >= 0) {
    final safeRate = exchangeRate > 0 ? exchangeRate : 15000.0;
    return roundUsd(product.costPrice! / safeRate);
  }
  return null;
}

int? getProductSypCost(Product product, [double exchangeRate = 15000.0]) {
  if (product.costCurrency == 'syp') {
    return product.costPrice;
  }
  final safeRate = exchangeRate > 0 ? exchangeRate : 15000.0;
  if (product.costPriceUsd != null &&
      product.costPriceUsd!.isFinite &&
      product.costPriceUsd! >= 0) {
    final syp = (product.costPriceUsd! * safeRate).round();
    return syp < 0 ? 0 : syp;
  }
  return product.costPrice;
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
