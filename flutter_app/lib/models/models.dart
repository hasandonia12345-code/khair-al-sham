import 'dart:convert';

double _toDouble(dynamic value, [double fallback = 0.0]) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? fallback;
  return fallback;
}

int _toInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    return parsed?.round() ?? fallback;
  }
  return fallback;
}

int? _toNullableInt(dynamic value) {
  if (value == null || value == '') return null;
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    return parsed?.round();
  }
  return null;
}

double? _toNullableDouble(dynamic value) {
  if (value == null || value == '') return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

class AppSettings {
  const AppSettings({
    this.currency = 'ل.س',
    this.exchangeRate = 15000.0,
  });

  final String currency;
  final double exchangeRate;

  AppSettings copyWith({String? currency, double? exchangeRate}) {
    return AppSettings(
      currency: currency ?? this.currency,
      exchangeRate: exchangeRate ?? this.exchangeRate,
    );
  }

  Map<String, dynamic> toJson() => {
        'currency': currency,
        'exchangeRate': exchangeRate,
      };

  factory AppSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppSettings();
    final rate = _toDouble(json['exchangeRate'], 15000.0);
    return AppSettings(
      currency: (json['currency'] as String?)?.trim().isNotEmpty == true
          ? (json['currency'] as String).trim()
          : 'ل.س',
      exchangeRate: rate > 0 ? rate : 15000.0,
    );
  }
}

class Product {
  const Product({
    required this.id,
    required this.name,
    this.barcode = '',
    required this.priceUsd,
    required this.price,
    this.quantity = 0.0,
    this.minStock = 0.0,
    this.unit = 'piece',
    this.category = 'عام',
    this.priceCurrency = 'usd',
    this.costPrice,
    this.costPriceUsd,
    this.costCurrency = 'syp',
    this.expiryDate = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String barcode;
  final double priceUsd;
  final int price;
  final double quantity;
  final double minStock;
  final String unit;
  final String category;
  final String priceCurrency;
  final int? costPrice;
  final double? costPriceUsd;
  final String costCurrency;
  final String expiryDate;
  final String createdAt;
  final String updatedAt;

  Product copyWith({
    String? id,
    String? name,
    String? barcode,
    double? priceUsd,
    int? price,
    double? quantity,
    double? minStock,
    String? unit,
    String? category,
    String? priceCurrency,
    int? costPrice,
    double? costPriceUsd,
    String? costCurrency,
    bool clearCostPrice = false,
    String? expiryDate,
    String? createdAt,
    String? updatedAt,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      barcode: barcode ?? this.barcode,
      priceUsd: priceUsd ?? this.priceUsd,
      price: price ?? this.price,
      quantity: quantity ?? this.quantity,
      minStock: minStock ?? this.minStock,
      unit: unit ?? this.unit,
      category: category ?? this.category,
      priceCurrency: priceCurrency ?? this.priceCurrency,
      costPrice: clearCostPrice ? null : (costPrice ?? this.costPrice),
      costPriceUsd: clearCostPrice ? null : (costPriceUsd ?? this.costPriceUsd),
      costCurrency: costCurrency ?? this.costCurrency,
      expiryDate: expiryDate ?? this.expiryDate,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'barcode': barcode,
        'priceUsd': priceUsd,
        'price': price,
        'quantity': quantity,
        'minStock': minStock,
        'unit': unit,
        'category': category,
        'priceCurrency': priceCurrency,
        'costPrice': costPrice,
        'costPriceUsd': costPriceUsd,
        'costCurrency': costCurrency,
        'expiryDate': expiryDate,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory Product.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toIso8601String();
    return Product(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      barcode: (json['barcode'] ?? '').toString(),
      priceUsd: _toDouble(json['priceUsd']),
      price: _toInt(json['price']),
      quantity: _toDouble(json['quantity']),
      minStock: _toDouble(json['minStock']),
      unit: json['unit'] == 'kg' ? 'kg' : 'piece',
      category: (json['category'] ?? 'عام').toString().trim().isEmpty
          ? 'عام'
          : (json['category'] ?? 'عام').toString().trim(),
      priceCurrency: json['priceCurrency'] == 'syp' ? 'syp' : 'usd',
      costPrice: _toNullableInt(json['costPrice']),
      costPriceUsd: _toNullableDouble(json['costPriceUsd']),
      costCurrency: json['costCurrency'] == 'usd'
          ? 'usd'
          : (json['costCurrency'] == 'syp'
              ? 'syp'
              : (_toNullableDouble(json['costPriceUsd']) != null ? 'usd' : 'syp')),
      expiryDate: (json['expiryDate'] ?? '').toString(),
      createdAt: (json['createdAt'] ?? now).toString(),
      updatedAt: (json['updatedAt'] ?? now).toString(),
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'name': name,
        'barcode': barcode,
        'price_usd': priceUsd,
        'price': price,
        'quantity': quantity,
        'min_stock': minStock,
        'unit': unit,
        'category': category,
        'price_currency': priceCurrency,
        'cost_price': costPrice,
        'cost_price_usd': costPriceUsd,
        'cost_currency': costCurrency,
        'expiry_date': expiryDate,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Product.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now().toIso8601String();
    return Product(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      barcode: (map['barcode'] ?? '').toString(),
      priceUsd: _toDouble(map['price_usd']),
      price: _toInt(map['price']),
      quantity: _toDouble(map['quantity']),
      minStock: _toDouble(map['min_stock']),
      unit: map['unit'] == 'kg' ? 'kg' : 'piece',
      category: (map['category'] ?? 'عام').toString(),
      priceCurrency: map['price_currency'] == 'syp' ? 'syp' : 'usd',
      costPrice: _toNullableInt(map['cost_price']),
      costPriceUsd: _toNullableDouble(map['cost_price_usd']),
      costCurrency: map['cost_currency'] == 'usd'
          ? 'usd'
          : (map['cost_currency'] == 'syp'
              ? 'syp'
              : (_toNullableDouble(map['cost_price_usd']) != null ? 'usd' : 'syp')),
      expiryDate: (map['expiry_date'] ?? '').toString(),
      createdAt: (map['created_at'] ?? now).toString(),
      updatedAt: (map['updated_at'] ?? now).toString(),
    );
  }
}

class Shift {
  const Shift({
    required this.id,
    required this.workerName,
    this.status = 'open',
    required this.openedAt,
    this.closedAt,
    this.totalSalesSyp = 0,
    this.invoiceCount = 0,
    this.expectedCashSyp,
    this.countedCashSyp,
    this.cashDiffSyp,
  });

  final String id;
  final String workerName;
  final String status;
  final String openedAt;
  final String? closedAt;
  final int totalSalesSyp;
  final int invoiceCount;
  final int? expectedCashSyp;
  final int? countedCashSyp;
  final int? cashDiffSyp;

  bool get isOpen => status == 'open';

  Shift copyWith({
    String? id,
    String? workerName,
    String? status,
    String? openedAt,
    String? closedAt,
    int? totalSalesSyp,
    int? invoiceCount,
    int? expectedCashSyp,
    int? countedCashSyp,
    int? cashDiffSyp,
  }) {
    return Shift(
      id: id ?? this.id,
      workerName: workerName ?? this.workerName,
      status: status ?? this.status,
      openedAt: openedAt ?? this.openedAt,
      closedAt: closedAt ?? this.closedAt,
      totalSalesSyp: totalSalesSyp ?? this.totalSalesSyp,
      invoiceCount: invoiceCount ?? this.invoiceCount,
      expectedCashSyp: expectedCashSyp ?? this.expectedCashSyp,
      countedCashSyp: countedCashSyp ?? this.countedCashSyp,
      cashDiffSyp: cashDiffSyp ?? this.cashDiffSyp,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'workerName': workerName,
        'status': status,
        'openedAt': openedAt,
        'closedAt': closedAt,
        'totalSalesSyp': totalSalesSyp,
        'invoiceCount': invoiceCount,
        if (expectedCashSyp != null) 'expectedCashSyp': expectedCashSyp,
        if (countedCashSyp != null) 'countedCashSyp': countedCashSyp,
        if (cashDiffSyp != null) 'cashDiffSyp': cashDiffSyp,
      };

  factory Shift.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toIso8601String();
    return Shift(
      id: (json['id'] ?? '').toString(),
      workerName: (json['workerName'] ?? '').toString(),
      status: json['status'] == 'closed' ? 'closed' : 'open',
      openedAt: (json['openedAt'] ?? now).toString(),
      closedAt: json['closedAt']?.toString(),
      totalSalesSyp: _toInt(json['totalSalesSyp']),
      invoiceCount: _toInt(json['invoiceCount']),
      expectedCashSyp: _toNullableInt(json['expectedCashSyp']),
      countedCashSyp: _toNullableInt(json['countedCashSyp']),
      cashDiffSyp: _toNullableInt(json['cashDiffSyp']),
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'worker_name': workerName,
        'status': status,
        'opened_at': openedAt,
        'closed_at': closedAt,
        'total_sales_syp': totalSalesSyp,
        'invoice_count': invoiceCount,
        'expected_cash_syp': expectedCashSyp,
        'counted_cash_syp': countedCashSyp,
        'cash_diff_syp': cashDiffSyp,
      };

  factory Shift.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now().toIso8601String();
    return Shift(
      id: (map['id'] ?? '').toString(),
      workerName: (map['worker_name'] ?? '').toString(),
      status: map['status'] == 'closed' ? 'closed' : 'open',
      openedAt: (map['opened_at'] ?? now).toString(),
      closedAt: map['closed_at']?.toString(),
      totalSalesSyp: _toInt(map['total_sales_syp']),
      invoiceCount: _toInt(map['invoice_count']),
      expectedCashSyp: _toNullableInt(map['expected_cash_syp']),
      countedCashSyp: _toNullableInt(map['counted_cash_syp']),
      cashDiffSyp: _toNullableInt(map['cash_diff_syp']),
    );
  }
}

class SaleItem {
  const SaleItem({
    required this.productId,
    required this.name,
    this.unit = 'piece',
    required this.qty,
    required this.unitPriceUsd,
    required this.unitPriceSyp,
    required this.lineTotalSyp,
    this.unitCostSyp,
  });

  final String productId;
  final String name;
  final String unit;
  final double qty;
  final double unitPriceUsd;
  final int unitPriceSyp;
  final int lineTotalSyp;
  final int? unitCostSyp;

  SaleItem copyWith({
    double? qty,
    double? unitPriceUsd,
    int? unitPriceSyp,
    int? lineTotalSyp,
    int? unitCostSyp,
  }) {
    return SaleItem(
      productId: productId,
      name: name,
      unit: unit,
      qty: qty ?? this.qty,
      unitPriceUsd: unitPriceUsd ?? this.unitPriceUsd,
      unitPriceSyp: unitPriceSyp ?? this.unitPriceSyp,
      lineTotalSyp: lineTotalSyp ?? this.lineTotalSyp,
      unitCostSyp: unitCostSyp ?? this.unitCostSyp,
    );
  }

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'name': name,
        'unit': unit,
        'qty': qty,
        'unitPriceUsd': unitPriceUsd,
        'unitPriceSyp': unitPriceSyp,
        'lineTotalSyp': lineTotalSyp,
        if (unitCostSyp != null) 'unitCostSyp': unitCostSyp,
      };

  factory SaleItem.fromJson(Map<String, dynamic> json) {
    return SaleItem(
      productId: (json['productId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      unit: json['unit'] == 'kg' ? 'kg' : 'piece',
      qty: _toDouble(json['qty'], 1.0),
      unitPriceUsd: _toDouble(json['unitPriceUsd']),
      unitPriceSyp: _toInt(json['unitPriceSyp']),
      lineTotalSyp: _toInt(json['lineTotalSyp']),
      unitCostSyp: _toNullableInt(json['unitCostSyp']),
    );
  }
}

class Sale {
  const Sale({
    required this.id,
    required this.shiftId,
    required this.workerName,
    required this.items,
    required this.totalSyp,
    required this.paidSyp,
    this.changeSyp = 0,
    this.debtAmountSyp = 0,
    this.paymentMethod = 'cash',
    this.customerId,
    this.customerName = '',
    this.exchangeRate = 15000.0,
    this.status = 'completed',
    required this.createdAt,
    this.voidedAt,
  });

  final String id;
  final String shiftId;
  final String workerName;
  final List<SaleItem> items;
  final int totalSyp;
  final int paidSyp;
  final int changeSyp;
  final int debtAmountSyp;
  final String paymentMethod;
  final String? customerId;
  final String customerName;
  final double exchangeRate;
  final String status;
  final String createdAt;
  final String? voidedAt;

  bool get isVoided => status == 'voided';

  Sale copyWith({String? status, String? voidedAt}) {
    return Sale(
      id: id,
      shiftId: shiftId,
      workerName: workerName,
      items: items,
      totalSyp: totalSyp,
      paidSyp: paidSyp,
      changeSyp: changeSyp,
      debtAmountSyp: debtAmountSyp,
      paymentMethod: paymentMethod,
      customerId: customerId,
      customerName: customerName,
      exchangeRate: exchangeRate,
      status: status ?? this.status,
      createdAt: createdAt,
      voidedAt: voidedAt ?? this.voidedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'shiftId': shiftId,
        'workerName': workerName,
        'items': items.map((e) => e.toJson()).toList(),
        'totalSyp': totalSyp,
        'paidSyp': paidSyp,
        'changeSyp': changeSyp,
        'debtAmountSyp': debtAmountSyp,
        'paymentMethod': paymentMethod,
        'customerId': customerId,
        'customerName': customerName,
        'exchangeRate': exchangeRate,
        'status': status,
        'createdAt': createdAt,
        'voidedAt': voidedAt,
      };

  factory Sale.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toIso8601String();
    final rawItems = (json['items'] as List?) ?? const [];
    return Sale(
      id: (json['id'] ?? '').toString(),
      shiftId: (json['shiftId'] ?? '').toString(),
      workerName: (json['workerName'] ?? '').toString(),
      items: rawItems
          .whereType<Map>()
          .map((e) => SaleItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      totalSyp: _toInt(json['totalSyp']),
      paidSyp: _toInt(json['paidSyp']),
      changeSyp: _toInt(json['changeSyp']),
      debtAmountSyp: _toInt(json['debtAmountSyp']),
      paymentMethod: json['paymentMethod'] == 'credit' ? 'credit' : 'cash',
      customerId: json['customerId']?.toString(),
      customerName: (json['customerName'] ?? '').toString(),
      exchangeRate: _toDouble(json['exchangeRate'], 15000.0),
      status: json['status'] == 'voided' ? 'voided' : 'completed',
      createdAt: (json['createdAt'] ?? now).toString(),
      voidedAt: json['voidedAt']?.toString(),
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'shift_id': shiftId,
        'worker_name': workerName,
        'items_json': jsonEncode(items.map((e) => e.toJson()).toList()),
        'total_syp': totalSyp,
        'paid_syp': paidSyp,
        'change_syp': changeSyp,
        'debt_amount_syp': debtAmountSyp,
        'payment_method': paymentMethod,
        'customer_id': customerId,
        'customer_name': customerName,
        'exchange_rate': exchangeRate,
        'status': status,
        'created_at': createdAt,
        'voided_at': voidedAt,
      };

  factory Sale.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now().toIso8601String();
    final decoded = jsonDecode((map['items_json'] ?? '[]').toString());
    final rawItems = decoded is List ? decoded : const [];
    return Sale(
      id: (map['id'] ?? '').toString(),
      shiftId: (map['shift_id'] ?? '').toString(),
      workerName: (map['worker_name'] ?? '').toString(),
      items: rawItems
          .whereType<Map>()
          .map((e) => SaleItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      totalSyp: _toInt(map['total_syp']),
      paidSyp: _toInt(map['paid_syp']),
      changeSyp: _toInt(map['change_syp']),
      debtAmountSyp: _toInt(map['debt_amount_syp']),
      paymentMethod: map['payment_method'] == 'credit' ? 'credit' : 'cash',
      customerId: map['customer_id']?.toString(),
      customerName: (map['customer_name'] ?? '').toString(),
      exchangeRate: _toDouble(map['exchange_rate'], 15000.0),
      status: map['status'] == 'voided' ? 'voided' : 'completed',
      createdAt: (map['created_at'] ?? now).toString(),
      voidedAt: map['voided_at']?.toString(),
    );
  }
}

class Shortage {
  const Shortage({
    required this.id,
    required this.name,
    this.note = '',
    this.status = 'pending',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String note;
  final String status;
  final String createdAt;
  final String updatedAt;

  Shortage copyWith({String? status, String? updatedAt}) {
    return Shortage(
      id: id,
      name: name,
      note: note,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'note': note,
        'status': status,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory Shortage.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toIso8601String();
    return Shortage(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      status: json['status'] == 'ordered' ? 'ordered' : 'pending',
      createdAt: (json['createdAt'] ?? now).toString(),
      updatedAt: (json['updatedAt'] ?? now).toString(),
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'name': name,
        'note': note,
        'status': status,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Shortage.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now().toIso8601String();
    return Shortage(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      note: (map['note'] ?? '').toString(),
      status: map['status'] == 'ordered' ? 'ordered' : 'pending',
      createdAt: (map['created_at'] ?? now).toString(),
      updatedAt: (map['updated_at'] ?? now).toString(),
    );
  }
}

class Customer {
  const Customer({
    required this.id,
    required this.name,
    this.phone = '',
    this.note = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String phone;
  final String note;
  final String createdAt;
  final String updatedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'note': note,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory Customer.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toIso8601String();
    return Customer(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      createdAt: (json['createdAt'] ?? now).toString(),
      updatedAt: (json['updatedAt'] ?? now).toString(),
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'name': name,
        'phone': phone,
        'note': note,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Customer.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now().toIso8601String();
    return Customer(
      id: (map['id'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      phone: (map['phone'] ?? '').toString(),
      note: (map['note'] ?? '').toString(),
      createdAt: (map['created_at'] ?? now).toString(),
      updatedAt: (map['updated_at'] ?? now).toString(),
    );
  }
}

class DebtEntry {
  const DebtEntry({
    required this.id,
    required this.customerId,
    this.type = 'debt',
    required this.amountSyp,
    this.note = '',
    this.saleId,
    this.workerName = '',
    required this.createdAt,
  });

  final String id;
  final String customerId;
  final String type;
  final int amountSyp;
  final String note;
  final String? saleId;
  final String workerName;
  final String createdAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'customerId': customerId,
        'type': type,
        'amountSyp': amountSyp,
        'note': note,
        'saleId': saleId,
        'workerName': workerName,
        'createdAt': createdAt,
      };

  factory DebtEntry.fromJson(Map<String, dynamic> json) {
    final now = DateTime.now().toIso8601String();
    return DebtEntry(
      id: (json['id'] ?? '').toString(),
      customerId: (json['customerId'] ?? '').toString(),
      type: json['type'] == 'payment' ? 'payment' : 'debt',
      amountSyp: _toInt(json['amountSyp']),
      note: (json['note'] ?? '').toString(),
      saleId: json['saleId']?.toString(),
      workerName: (json['workerName'] ?? '').toString(),
      createdAt: (json['createdAt'] ?? now).toString(),
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'customer_id': customerId,
        'type': type,
        'amount_syp': amountSyp,
        'note': note,
        'sale_id': saleId,
        'worker_name': workerName,
        'created_at': createdAt,
      };

  factory DebtEntry.fromDbMap(Map<String, Object?> map) {
    final now = DateTime.now().toIso8601String();
    return DebtEntry(
      id: (map['id'] ?? '').toString(),
      customerId: (map['customer_id'] ?? '').toString(),
      type: map['type'] == 'payment' ? 'payment' : 'debt',
      amountSyp: _toInt(map['amount_syp']),
      note: (map['note'] ?? '').toString(),
      saleId: map['sale_id']?.toString(),
      workerName: (map['worker_name'] ?? '').toString(),
      createdAt: (map['created_at'] ?? now).toString(),
    );
  }
}
