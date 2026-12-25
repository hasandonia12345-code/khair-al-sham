import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import 'arabic_search.dart';
import 'pricing.dart';

const _uuid = Uuid();

class ImportResult {
  const ImportResult({
    required this.toSave,
    required this.createdCount,
    required this.updatedCount,
    required this.skippedCount,
    required this.errors,
  });

  final List<Product> toSave;
  final int createdCount;
  final int updatedCount;
  final int skippedCount;
  final List<String> errors;
}

String _detectDelimiter(String text) {
  final firstLines = text.split(RegExp(r'\r?\n')).take(10).join('\n');
  final commas = ','.allMatches(firstLines).length;
  final semis = ';'.allMatches(firstLines).length;
  return semis > commas ? ';' : ',';
}

List<List<String>> parseCsvRows(String rawText) {
  final text = rawText.replaceFirst('\uFEFF', '');
  if (text.trim().isEmpty) return const [];

  final delimiter = _detectDelimiter(text);
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    final next = i + 1 < text.length ? text[i + 1] : '';

    if (inQuotes) {
      if (ch == '"' && next == '"') {
        field.write('"');
        i += 1;
      } else if (ch == '"') {
        inQuotes = false;
      } else {
        field.write(ch);
      }
      continue;
    }

    if (ch == '"') {
      inQuotes = true;
    } else if (ch == delimiter) {
      row.add(field.toString().trim());
      field.clear();
    } else if (ch == '\r' && next == '\n') {
      row.add(field.toString().trim());
      rows.add(row);
      row = <String>[];
      field.clear();
      i += 1;
    } else if (ch == '\n' || ch == '\r') {
      row.add(field.toString().trim());
      rows.add(row);
      row = <String>[];
      field.clear();
    } else {
      field.write(ch);
    }
  }

  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString().trim());
    rows.add(row);
  }
  return rows;
}

List<List<String>> parseXlsxRows(Uint8List bytes) {
  final excel = Excel.decodeBytes(bytes);
  if (excel.tables.isEmpty) return const [];
  final firstSheet = excel.tables.values.first;
  return firstSheet.rows
      .map(
        (row) => row
            .map((cell) => cell?.value?.toString().trim() ?? '')
            .toList(),
      )
      .toList();
}

String? _mapHeaderToField(String headerText) {
  final h = headerText
      .trim()
      .toLowerCase()
      .replaceAll('*', '')
      .replaceAll(RegExp(r'\s+'), ' ');
  if (h.isEmpty) return null;
  if (h.contains('تلقائي') || h.contains('auto')) return null;

  if (h.contains('باركود') || h == 'barcode') return 'barcode';
  if (h.contains('اسم المادة') || h == 'name' || h == 'الاسم') return 'name';
  if (h.contains('تصنيف') || h.contains('قسم') || h == 'category') return 'category';
  if (h.contains('وحدة') || h == 'unit') return 'unit';
  if (h.contains('عملة') || h == 'currency' || h == 'priceinputcurrency') return 'priceInputCurrency';
  if (h.contains('سعر الشراء') || h == 'costprice' || h == 'cost') return 'costPrice';
  if (h.contains('سعر البيع') || h == 'السعر' || h == 'price' || h == 'priceusd') return 'price';
  if (h.contains('كمية') || h == 'quantity' || h == 'qty') return 'quantity';
  if (h.contains('حد النقص') || h == 'minstock') return 'minStock';
  if (h.contains('انتهاء') || h == 'expirydate' || h == 'expiry') return 'expiryDate';

  return null;
}

({int headerRowIndex, Map<String, int> colMap})? _findHeaderRow(List<List<String>> rows) {
  final maxScan = rows.length < 15 ? rows.length : 15;
  for (var r = 0; r < maxScan; r++) {
    final row = rows[r];
    final colMap = <String, int>{};
    for (var c = 0; c < row.length; c++) {
      final field = _mapHeaderToField(row[c]);
      if (field != null && !colMap.containsKey(field)) {
        colMap[field] = c;
      }
    }
    if (colMap.containsKey('name') && colMap.containsKey('price')) {
      return (headerRowIndex: r, colMap: colMap);
    }
  }
  return null;
}

String _parseUnit(String raw) {
  final v = raw.trim().toLowerCase();
  if (v == 'kg' || v == 'كغ' || v.contains('كيلو')) return 'kg';
  return 'piece';
}

String _parseCurrency(String raw) {
  final v = raw.trim().toLowerCase();
  if (v == 'syp' || v.contains('ليرة') || v.contains('ل.س')) return 'syp';
  return 'usd';
}

bool _isExampleRow(String barcode, String name) {
  final b = barcode.trim().toUpperCase();
  final n = name.trim();
  return b == 'EX-621001' || n.startsWith('[مثال]') || n.contains('احذفه قبل الاستيراد');
}

ImportResult importProductsFromRows(
  List<List<String>> rows,
  List<Product> existingProducts, {
  double exchangeRate = 15000.0,
}) {
  final detected = _findHeaderRow(rows);
  if (detected == null) {
    throw const FormatException(
      'لم يتم العثور على أعمدة «اسم المادة» و«سعر البيع» في الملف. تأكد من استخدام قالب «خير الشام».',
    );
  }

  final safeRate = exchangeRate > 0 ? exchangeRate : 15000.0;
  final workingList = List<Product>.from(existingProducts);
  final toSave = <Product>[];
  final errors = <String>[];
  var createdCount = 0;
  var updatedCount = 0;
  var skippedCount = 0;

  for (var r = detected.headerRowIndex + 1; r < rows.length; r++) {
    final row = rows[r];
    String get(String field) {
      final idx = detected.colMap[field];
      if (idx == null || idx >= row.length) return '';
      return row[idx].trim();
    }

    final rawBarcode = get('barcode');
    final name = get('name');
    final rawPriceStr = get('price');

    if (rawBarcode.isEmpty && name.isEmpty && rawPriceStr.isEmpty) {
      continue;
    }
    if (_isExampleRow(rawBarcode, name)) {
      skippedCount += 1;
      continue;
    }

    if (name.isEmpty) {
      errors.add('صف ${r + 1}: اسم المادة مطلوب');
      continue;
    }
    final rawPrice = parseNumber(rawPriceStr);
    if (rawPrice == null || rawPrice < 0) {
      errors.add('صف ${r + 1} ($name): سعر البيع غير صالح');
      continue;
    }

    final currency = _parseCurrency(get('priceInputCurrency'));
    final priceUsd = currency == 'syp' ? roundUsd(rawPrice / safeRate) : roundUsd(rawPrice);
    final sypPrice = (priceUsd * safeRate).round();
    final qty = parseNumber(get('quantity')) ?? 0.0;
    final minStock = parseNumber(get('minStock')) ?? 0.0;
    final costStr = get('costPrice');
    final costPrice = costStr.isEmpty ? null : parseNumber(costStr)?.round();
    final double? costPriceUsd = null;
    final barcode = normalizeBarcode(rawBarcode);
    final unit = _parseUnit(get('unit'));
    final category = get('category').isEmpty ? 'عام' : get('category');
    final expiryDate = get('expiryDate');
    final now = DateTime.now().toIso8601String();

    final existing = barcode.isNotEmpty ? findProductByBarcode(workingList, barcode) : null;
    if (existing != null) {
      final updated = existing.copyWith(
        name: name,
        barcode: barcode,
        priceUsd: priceUsd,
        price: sypPrice,
        quantity: roundQty(qty < 0 ? 0 : qty),
        minStock: roundQty(minStock < 0 ? 0 : minStock),
        unit: unit,
        category: category,
        priceCurrency: currency,
        costPrice: costPrice,
        costPriceUsd: costPriceUsd,
        costCurrency: 'syp',
        expiryDate: expiryDate,
        updatedAt: now,
      );
      final idx = workingList.indexWhere((p) => p.id == existing.id);
      if (idx >= 0) workingList[idx] = updated;
      toSave.add(updated);
      updatedCount += 1;
    } else {
      final created = Product(
        id: _uuid.v4(),
        name: name,
        barcode: barcode,
        priceUsd: priceUsd,
        price: sypPrice,
        quantity: roundQty(qty < 0 ? 0 : qty),
        minStock: roundQty(minStock < 0 ? 0 : minStock),
        unit: unit,
        category: category,
        priceCurrency: currency,
        costPrice: costPrice,
        costPriceUsd: costPriceUsd,
        costCurrency: 'syp',
        expiryDate: expiryDate,
        createdAt: now,
        updatedAt: now,
      );
      workingList.add(created);
      toSave.add(created);
      createdCount += 1;
    }
  }

  return ImportResult(
    toSave: toSave,
    createdCount: createdCount,
    updatedCount: updatedCount,
    skippedCount: skippedCount,
    errors: errors,
  );
}
