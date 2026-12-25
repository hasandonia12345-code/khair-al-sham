import '../models/models.dart';
import 'pricing.dart';

String normalizeBarcode(String? raw) {
  return normalizeDigits(raw).replaceAll(RegExp(r'\s+'), '').toUpperCase();
}

bool isLikelyBarcode(String? raw) {
  final normalized = normalizeDigits(raw).trim();
  if (normalized.isEmpty || RegExp(r'\s').hasMatch(normalized)) return false;
  if (RegExp(r'[\u0600-\u06FF]').hasMatch(normalized)) return false;
  return RegExp(r'^[A-Za-z0-9\-_./]+$').hasMatch(normalized);
}

String cleanVoiceText(String? raw) {
  return normalizeDigits(raw)
      .trim()
      .replaceAll(RegExp(r'[،,.؟?!؛;]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String normalizeArabicBase(String? raw) {
  return normalizeDigits(raw)
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<String> toArabicPhoneticTokens(String? raw) {
  final base = normalizeArabicBase(raw);
  if (base.isEmpty) return const [];
  return base
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((word) {
        var w = word;
        if (w.length >= 4 && w.startsWith('ال')) {
          w = w.substring(2);
        }
        if (w.length >= 3 && (w.endsWith('ي') || w.endsWith('ه'))) {
          w = '${w.substring(0, w.length - 1)}ه';
        }
        return w;
      })
      .toList();
}

Product? findProductByBarcode(List<Product> products, String? rawBarcode) {
  final barcode = normalizeBarcode(rawBarcode);
  if (barcode.isEmpty) return null;
  for (final item in products) {
    if (normalizeBarcode(item.barcode) == barcode) {
      return item;
    }
  }
  return null;
}

List<Product> searchProducts(List<Product> products, String? query) {
  final normalizedQuery = normalizeDigits(query).toLowerCase().trim();
  if (normalizedQuery.isEmpty) {
    return List<Product>.from(products);
  }

  final baseQuery = normalizeArabicBase(normalizedQuery);
  final phoneticQueryTokens = toArabicPhoneticTokens(normalizedQuery);

  final scored = <({Product item, int score})>[];
  for (final item in products) {
    final rawName = item.name.toLowerCase();
    final rawBarcode = item.barcode.toLowerCase();

    final baseName = normalizeArabicBase(rawName);
    final phoneticTokens = toArabicPhoneticTokens(rawName);

    final startsWithMatch = baseQuery.isNotEmpty && baseName.startsWith(baseQuery);
    final phoneticPrefixMatch = phoneticQueryTokens.isNotEmpty &&
        phoneticQueryTokens.every(
          (qt) => phoneticTokens.any((pt) => pt.startsWith(qt)),
        );

    final baseDirectMatch =
        rawBarcode.contains(normalizedQuery) || baseName.contains(baseQuery);

    if (startsWithMatch || phoneticPrefixMatch || baseDirectMatch) {
      final score = startsWithMatch
          ? 3
          : (phoneticPrefixMatch ? 2 : 1);
      scored.add((item: item, score: score));
    }
  }

  scored.sort((a, b) => b.score.compareTo(a.score));
  return scored.map((e) => e.item).toList();
}

class SpokenProductEntry {
  const SpokenProductEntry({
    required this.name,
    this.price,
    this.currency,
    this.unit,
  });

  final String name;
  final String? price;
  final String? currency;
  final String? unit;
}

SpokenProductEntry parseSpokenProductEntry(String? rawText) {
  var working = cleanVoiceText(rawText);
  if (working.isEmpty) {
    return const SpokenProductEntry(name: '');
  }

  String? unit;
  final unitRegex = RegExp(r'(?:^|\s)(بالكيلو|كيلو\s+وزن)(?=\s|$)');
  if (unitRegex.hasMatch(working)) {
    unit = 'kg';
    working = working.replaceAll(unitRegex, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String? price;
  String? currency;

  final priceRegex = RegExp(
    r'(?:^|\s)(?:بسعر|السعر|سعر)\s+(\d+(?:[.,]\d+)?)\s*(دولار|دولاراً|ليرة|ليره|ل\.?س|\$)?(?=\s|$)',
    caseSensitive: false,
  );
  final priceMatch = priceRegex.firstMatch(working);

  if (priceMatch != null) {
    price = priceMatch.group(1)?.replaceAll(',', '.');
    final curWord = (priceMatch.group(2) ?? '').toLowerCase();
    if (curWord == 'دولار' || curWord == 'دولاراً' || curWord == r'$') {
      currency = 'usd';
    } else if (curWord == 'ليرة' || curWord == 'ليره' || curWord == 'ل.س' || curWord == 'لس') {
      currency = 'syp';
    }
    working = working
        .replaceFirst(priceMatch.group(0)!, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  } else {
    final trailingRegex = RegExp(
      r'(?:^|\s)(\d+(?:[.,]\d+)?)\s*(دولار|دولاراً|ليرة|ليره|ل\.?س|\$)$',
      caseSensitive: false,
    );
    final trailingMatch = trailingRegex.firstMatch(working);
    if (trailingMatch != null) {
      price = trailingMatch.group(1)?.replaceAll(',', '.');
      final curWord = (trailingMatch.group(2) ?? '').toLowerCase();
      currency = (curWord == 'دولار' || curWord == 'دولاراً' || curWord == r'$') ? 'usd' : 'syp';
      working = working.substring(0, trailingMatch.start).trim();
    }
  }

  return SpokenProductEntry(
    name: cleanVoiceText(working),
    price: price,
    currency: currency,
    unit: unit,
  );
}
