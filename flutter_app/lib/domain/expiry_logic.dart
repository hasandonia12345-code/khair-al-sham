import '../models/models.dart';
import 'pricing.dart';

enum ExpiryAlertStatus {
  expired,
  expiringSoon,
}

class ExpiryAlert {
  const ExpiryAlert({
    required this.product,
    required this.expiryDate,
    required this.daysRemaining,
    required this.status,
  });

  final Product product;
  final DateTime expiryDate;
  final int daysRemaining;
  final ExpiryAlertStatus status;

  bool get isExpired => status == ExpiryAlertStatus.expired;
}

/// Parses common expiry date formats with Arabic or Latin digits:
/// `YYYY-MM-DD`, `YYYY/MM/DD`, `DD/MM/YYYY`, `DD-MM-YYYY`, or `YYYY-MM`.
DateTime? parseProductExpiryDate(String? raw) {
  final text = normalizeDigits(raw).trim();
  if (text.isEmpty) return null;

  // YYYY-MM-DD or YYYY/MM/DD
  final ymd = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(text);
  if (ymd != null) {
    final y = int.tryParse(ymd.group(1)!);
    final m = int.tryParse(ymd.group(2)!);
    final d = int.tryParse(ymd.group(3)!);
    return _safeDate(y, m, d);
  }

  // DD/MM/YYYY or DD-MM-YYYY
  final dmy = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(text);
  if (dmy != null) {
    final d = int.tryParse(dmy.group(1)!);
    final m = int.tryParse(dmy.group(2)!);
    final y = int.tryParse(dmy.group(3)!);
    return _safeDate(y, m, d);
  }

  // YYYY-MM or YYYY/MM -> last day of that month
  final ym = RegExp(r'^(\d{4})[-/.](\d{1,2})$').firstMatch(text);
  if (ym != null) {
    final y = int.tryParse(ym.group(1)!);
    final m = int.tryParse(ym.group(2)!);
    if (y != null && m != null && m >= 1 && m <= 12) {
      return DateTime(y, m + 1, 0);
    }
  }

  return null;
}

DateTime? _safeDate(int? y, int? m, int? d) {
  if (y == null || m == null || d == null) return null;
  if (y < 2000 || y > 2150 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final dt = DateTime(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dt;
}

/// Returns products whose expiry date is expired or within [warningDays] days,
/// sorted with most urgent / already expired items first.
List<ExpiryAlert> getExpiringProducts(
  List<Product> products, {
  DateTime? now,
  int warningDays = 30,
}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  final alerts = <ExpiryAlert>[];

  for (final product in products) {
    if (product.expiryDate.trim().isEmpty) continue;
    final parsed = parseProductExpiryDate(product.expiryDate);
    if (parsed == null) continue;

    final diffDays = parsed.difference(today).inDays;
    if (diffDays <= warningDays) {
      alerts.add(
        ExpiryAlert(
          product: product,
          expiryDate: parsed,
          daysRemaining: diffDays,
          status: diffDays < 0
              ? ExpiryAlertStatus.expired
              : ExpiryAlertStatus.expiringSoon,
        ),
      );
    }
  }

  alerts.sort((a, b) => a.daysRemaining.compareTo(b.daysRemaining));
  return alerts;
}

String formatExpiryDate(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
