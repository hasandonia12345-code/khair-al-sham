import 'dart:convert';

import '../models/models.dart';
import '../services/usb_barcode_listener.dart';
import 'arabic_search.dart';
import 'pricing.dart';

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


class ProductMergePlan {
  const ProductMergePlan({
    required this.toAdd,
    required this.toUpdate,
    required this.unchangedCount,
    required this.totalIncoming,
  });

  final List<Product> toAdd;
  final List<Product> toUpdate;
  final int unchangedCount;
  final int totalIncoming;
}

ProductMergePlan planProductMerge({
  required List<Product> existing,
  required List<Product> incoming,
  required double exchangeRate,
  bool overwriteStock = false,
}) {
  final byId = <String, Product>{};
  final byBarcode = <String, Product>{};
  final byName = <String, Product>{};

  for (final p in existing) {
    byId[p.id] = p;
    final normBar = normalizeBarcodeInput(p.barcode);
    if (normBar.isNotEmpty) {
      byBarcode[normBar] = p;
    }
    final normName = normalizeArabicBase(p.name);
    if (normName.isNotEmpty) {
      byName[normName] = p;
    }
  }

  final toAdd = <Product>[];
  final toUpdate = <Product>[];
  var unchangedCount = 0;
  final now = DateTime.now().toIso8601String();

  for (final raw in incoming) {
    final cleanName = raw.name.trim();
    if (cleanName.isEmpty) continue;

    final cleanBarcode = normalizeBarcodeInput(raw.barcode);
    final normName = normalizeArabicBase(cleanName);

    final matched = byId[raw.id] ??
        (cleanBarcode.isNotEmpty ? byBarcode[cleanBarcode] : null) ??
        (normName.isNotEmpty ? byName[normName] : null);

    final usd = getProductUsdPrice(raw, exchangeRate);
    final syp = getProductSypPrice(raw, exchangeRate);
    final rawCostUsd = getProductUsdCost(raw, exchangeRate);
    final rawCostSyp = getProductSypCost(raw, exchangeRate);

    if (matched == null) {
      final created = raw.copyWith(
        name: cleanName,
        barcode: cleanBarcode,
        priceUsd: usd,
        price: syp,
        priceCurrency: raw.priceCurrency,
        costPrice: rawCostSyp,
        costPriceUsd: rawCostUsd,
        costCurrency: raw.costCurrency,
        updatedAt: now,
      );
      toAdd.add(created);
      byId[created.id] = created;
      if (cleanBarcode.isNotEmpty) byBarcode[cleanBarcode] = created;
      if (normName.isNotEmpty) byName[normName] = created;
      continue;
    }

    final mergedBarcode =
        cleanBarcode.isNotEmpty ? cleanBarcode : matched.barcode;
    final mergedQty = overwriteStock ? raw.quantity : matched.quantity;
    final mergedCostUsd = rawCostUsd ?? getProductUsdCost(matched, exchangeRate);
    final mergedCost = rawCostSyp ?? getProductSypCost(matched, exchangeRate);
    final mergedCategory =
        raw.category.trim().isNotEmpty ? raw.category.trim() : matched.category;
    final mergedUnit =
        raw.unit.trim().isNotEmpty ? raw.unit.trim() : matched.unit;
    final mergedExpiry =
        raw.expiryDate.trim().isNotEmpty ? raw.expiryDate.trim() : matched.expiryDate;

    final changed = matched.name != cleanName ||
        matched.barcode != mergedBarcode ||
        (matched.priceUsd - usd).abs() > 0.000001 ||
        matched.price != syp ||
        (matched.quantity - mergedQty).abs() > 0.0001 ||
        (matched.minStock - raw.minStock).abs() > 0.0001 ||
        matched.costPrice != mergedCost ||
        matched.category != mergedCategory ||
        matched.unit != mergedUnit ||
        matched.expiryDate != mergedExpiry;

    if (!changed) {
      unchangedCount++;
      continue;
    }

    final updated = matched.copyWith(
      name: cleanName,
      barcode: mergedBarcode,
      priceUsd: usd,
      price: syp,
      quantity: mergedQty,
      minStock: raw.minStock,
      priceCurrency: raw.priceCurrency,
      costPrice: mergedCost,
      costPriceUsd: mergedCostUsd,
      costCurrency: raw.costPrice != null ? raw.costCurrency : matched.costCurrency,
      category: mergedCategory,
      unit: mergedUnit,
      expiryDate: mergedExpiry,
      updatedAt: now,
    );
    toUpdate.add(updated);
    byId[updated.id] = updated;
    if (mergedBarcode.isNotEmpty) byBarcode[mergedBarcode] = updated;
    if (normName.isNotEmpty) byName[normName] = updated;
  }

  return ProductMergePlan(
    toAdd: toAdd,
    toUpdate: toUpdate,
    unchangedCount: unchangedCount,
    totalIncoming: incoming.length,
  );
}
