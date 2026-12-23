import 'dart:convert';

import '../models/models.dart';

const String backupAppId = 'khair-al-sham';
const int backupSchemaVersion = 4;

class BackupBundle {
  const BackupBundle({
    required this.app,
    required this.schemaVersion,
    required this.exportedAt,
    required this.settings,
    required this.products,
    required this.shifts,
    required this.sales,
    required this.shortages,
    required this.customers,
    required this.debtEntries,
  });

  final String app;
  final int schemaVersion;
  final String exportedAt;
  final AppSettings settings;
  final List<Product> products;
  final List<Shift> shifts;
  final List<Sale> sales;
  final List<Shortage> shortages;
  final List<Customer> customers;
  final List<DebtEntry> debtEntries;
}

String encodeBackupJson({
  required AppSettings settings,
  required List<Product> products,
  required List<Shift> shifts,
  required List<Sale> sales,
  required List<Shortage> shortages,
  required List<Customer> customers,
  required List<DebtEntry> debtEntries,
}) {
  final payload = {
    'app': backupAppId,
    'schemaVersion': backupSchemaVersion,
    'exportedAt': DateTime.now().toIso8601String(),
    'data': {
      'settings': settings.toJson(),
      'products': products.map((e) => e.toJson()).toList(),
      'shifts': shifts.map((e) => e.toJson()).toList(),
      'sales': sales.map((e) => e.toJson()).toList(),
      'shortages': shortages.map((e) => e.toJson()).toList(),
      'customers': customers.map((e) => e.toJson()).toList(),
      'debtEntries': debtEntries.map((e) => e.toJson()).toList(),
    },
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

BackupBundle parseBackupJson(String jsonText) {
  dynamic raw;
  try {
    raw = jsonDecode(jsonText);
  } catch (_) {
    throw const FormatException('ملف النسخة الاحتياطية غير صالح (تنسيق JSON تالف)');
  }

  if (raw is! Map || raw['app'] != backupAppId) {
    throw const FormatException('هذا الملف لا يخص تطبيق «خير الشام»');
  }

  final data = raw['data'];
  if (data is! Map) {
    throw const FormatException('ملف النسخة الاحتياطية لا يحتوي على بيانات صالحة');
  }

  List<Map<String, dynamic>> readList(String key) {
    final list = data[key];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  final rawSettings = data['settings'] is Map
      ? Map<String, dynamic>.from(data['settings'] as Map)
      : null;

  return BackupBundle(
    app: raw['app'].toString(),
    schemaVersion: (raw['schemaVersion'] as num?)?.toInt() ?? 1,
    exportedAt: (raw['exportedAt'] ?? '').toString(),
    settings: AppSettings.fromJson(rawSettings),
    products: readList('products').map(Product.fromJson).toList(),
    shifts: readList('shifts').map(Shift.fromJson).toList(),
    sales: readList('sales').map(Sale.fromJson).toList(),
    shortages: readList('shortages').map(Shortage.fromJson).toList(),
    customers: readList('customers').map(Customer.fromJson).toList(),
    debtEntries: readList('debtEntries').map(DebtEntry.fromJson).toList(),
  );
}
