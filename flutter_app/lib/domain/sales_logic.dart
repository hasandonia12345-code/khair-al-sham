import 'package:uuid/uuid.dart';

import '../models/models.dart';
import 'pricing.dart';

const _uuid = Uuid();

class CartTotals {
  const CartTotals({
    required this.totalSyp,
    required this.paidSyp,
    required this.changeSyp,
    required this.shortfallSyp,
    required this.debtAmountSyp,
  });

  final int totalSyp;
  final int paidSyp;
  final int changeSyp;
  final int shortfallSyp;
  final int debtAmountSyp;
}

List<SaleItem> addItemToCart(
  List<SaleItem> cart,
  Product product, {
  double exchangeRate = 15000.0,
  double qty = 1.0,
}) {
  final unitPriceSyp = getProductSypPrice(product, exchangeRate);
  final unitPriceUsd = getProductUsdPrice(product, exchangeRate);
  final unitCostSyp = getProductSypCost(product, exchangeRate);
  final index = cart.indexWhere((item) => item.productId == product.id);

  if (index >= 0) {
    final next = List<SaleItem>.from(cart);
    final current = next[index];
    final newQty = roundQty(current.qty + qty);
    next[index] = current.copyWith(
      qty: newQty,
      unitPriceUsd: unitPriceUsd,
      unitPriceSyp: unitPriceSyp,
      lineTotalSyp: (newQty * unitPriceSyp).round(),
      unitCostSyp: unitCostSyp ?? current.unitCostSyp,
    );
    return next;
  }

  final safeQty = roundQty(qty > 0 ? qty : 1.0);
  return [
    ...cart,
    SaleItem(
      productId: product.id,
      name: product.name,
      unit: product.unit,
      qty: safeQty,
      unitPriceUsd: unitPriceUsd,
      unitPriceSyp: unitPriceSyp,
      lineTotalSyp: (safeQty * unitPriceSyp).round(),
      unitCostSyp: unitCostSyp,
    ),
  ];
}

List<SaleItem> updateCartItemQty(List<SaleItem> cart, String productId, double rawQty) {
  if (rawQty <= 0) {
    return cart.where((item) => item.productId != productId).toList();
  }
  final safeQty = roundQty(rawQty);
  return cart.map((item) {
    if (item.productId != productId) return item;
    return item.copyWith(
      qty: safeQty,
      lineTotalSyp: (safeQty * item.unitPriceSyp).round(),
    );
  }).toList();
}

List<SaleItem> updateCartItemPrice(
  List<SaleItem> cart,
  String productId,
  int newUnitPriceSyp, {
  double exchangeRate = 15000.0,
}) {
  final safePrice = newUnitPriceSyp < 0 ? 0 : newUnitPriceSyp;
  final rate = exchangeRate > 0 ? exchangeRate : 15000.0;
  return cart.map((item) {
    if (item.productId != productId) return item;
    return item.copyWith(
      unitPriceSyp: safePrice,
      unitPriceUsd: roundUsd(safePrice / rate),
      lineTotalSyp: (item.qty * safePrice).round(),
    );
  }).toList();
}

class CartProfitSummary {
  const CartProfitSummary({
    required this.totalCostSyp,
    required this.estimatedProfitSyp,
    required this.coveredItems,
    required this.totalItems,
  });

  final int totalCostSyp;
  final int estimatedProfitSyp;
  final int coveredItems;
  final int totalItems;
}

CartProfitSummary calculateCartCostAndProfit(
  List<SaleItem> cart, {
  required int finalAmountSyp,
}) {
  var totalCostSyp = 0;
  var coveredRevenueSyp = 0;
  var coveredItems = 0;
  final itemsSumSyp = cart.fold<int>(0, (sum, item) => sum + item.lineTotalSyp);

  for (final item in cart) {
    final cost = item.unitCostSyp;
    if (cost != null && cost >= 0) {
      coveredItems += 1;
      totalCostSyp += (cost * item.qty).round();
      coveredRevenueSyp += item.lineTotalSyp;
    }
  }

  if (coveredItems == 0) {
    return CartProfitSummary(
      totalCostSyp: 0,
      estimatedProfitSyp: 0,
      coveredItems: 0,
      totalItems: cart.length,
    );
  }

  final adjustment = finalAmountSyp - itemsSumSyp;
  final profit = (coveredRevenueSyp - totalCostSyp) + adjustment;
  return CartProfitSummary(
    totalCostSyp: totalCostSyp,
    estimatedProfitSyp: profit,
    coveredItems: coveredItems,
    totalItems: cart.length,
  );
}

CartTotals calculateCartTotals(
  List<SaleItem> cart, {
  String? rawPaidSyp,
  String paymentMethod = 'cash',
  int? customTotalSyp,
}) {
  final itemsSumSyp = cart.fold<int>(0, (sum, item) => sum + item.lineTotalSyp);
  final totalSyp = (customTotalSyp != null && customTotalSyp >= 0)
      ? customTotalSyp
      : itemsSumSyp;
  final parsedPaid = (rawPaidSyp == null || rawPaidSyp.trim().isEmpty)
      ? null
      : parseNumber(rawPaidSyp);
  final hasPaidInput = parsedPaid != null && parsedPaid >= 0;

  if (paymentMethod == 'credit') {
    final paidSyp = hasPaidInput ? parsedPaid.round() : 0;
    final debtAmountSyp = (totalSyp - paidSyp) > 0 ? (totalSyp - paidSyp) : 0;
    final changeSyp = (paidSyp - totalSyp) > 0 ? (paidSyp - totalSyp) : 0;
    return CartTotals(
      totalSyp: totalSyp,
      paidSyp: paidSyp,
      changeSyp: changeSyp,
      shortfallSyp: 0,
      debtAmountSyp: debtAmountSyp,
    );
  }

  final paidSyp = hasPaidInput ? parsedPaid.round() : totalSyp;
  final changeSyp = (paidSyp - totalSyp) > 0 ? (paidSyp - totalSyp) : 0;
  final shortfallSyp =
      hasPaidInput && (totalSyp - paidSyp) > 0 ? (totalSyp - paidSyp) : 0;
  return CartTotals(
    totalSyp: totalSyp,
    paidSyp: paidSyp,
    changeSyp: changeSyp,
    shortfallSyp: shortfallSyp,
    debtAmountSyp: 0,
  );
}

Sale createSaleRecord({
  required List<SaleItem> cart,
  required Shift? shift,
  String? paidSyp,
  double exchangeRate = 15000.0,
  String paymentMethod = 'cash',
  String? customerId,
  String customerName = '',
  int? customTotalSyp,
}) {
  if (shift == null || !shift.isOpen) {
    throw ArgumentError('يجب فتح وردية باسم الموظف قبل إتمام البيع');
  }
  if (cart.isEmpty) {
    throw ArgumentError('السلة فارغة — أضف مادة واحدة على الأقل');
  }

  final safeMethod = paymentMethod == 'credit' ? 'credit' : 'cash';
  final totals = calculateCartTotals(
    cart,
    rawPaidSyp: paidSyp,
    paymentMethod: safeMethod,
    customTotalSyp: customTotalSyp,
  );

  if (safeMethod == 'credit') {
    if (customerId == null || customerId.trim().isEmpty) {
      throw ArgumentError('يجب اختيار زبون لتسجيل الفاتورة على الحساب');
    }
    if (totals.debtAmountSyp <= 0) {
      throw ArgumentError('المبلغ المدفوع يغطي كامل الفاتورة — اختر البيع نقداً بدلاً من الدين');
    }
  } else if (totals.shortfallSyp > 0) {
    throw ArgumentError(
      'المبلغ المدفوع أقل من الإجمالي بمقدار ${formatSyp(totals.shortfallSyp)}',
    );
  }

  return Sale(
    id: _uuid.v4(),
    shiftId: shift.id,
    workerName: shift.workerName,
    items: List<SaleItem>.from(cart),
    totalSyp: totals.totalSyp,
    paidSyp: totals.paidSyp,
    changeSyp: totals.changeSyp,
    debtAmountSyp: totals.debtAmountSyp,
    paymentMethod: safeMethod,
    customerId: safeMethod == 'credit' ? customerId : null,
    customerName: safeMethod == 'credit' ? customerName.trim() : '',
    exchangeRate: exchangeRate,
    status: 'completed',
    createdAt: DateTime.now().toIso8601String(),
  );
}

List<Product> applySaleStockDeduction(List<Product> products, Sale sale) {
  final qtyByProduct = <String, double>{};
  for (final item in sale.items) {
    qtyByProduct[item.productId] = (qtyByProduct[item.productId] ?? 0) + item.qty;
  }
  final now = DateTime.now().toIso8601String();
  final updated = <Product>[];
  for (final p in products) {
    final sold = qtyByProduct[p.id];
    if (sold == null) continue;
    final nextQty = roundQty((p.quantity - sold) < 0 ? 0.0 : (p.quantity - sold));
    updated.add(p.copyWith(quantity: nextQty, updatedAt: now));
  }
  return updated;
}

int calculateCustomerBalance(List<DebtEntry> entries, String customerId) {
  var balance = 0;
  for (final e in entries) {
    if (e.customerId != customerId) continue;
    if (e.type == 'payment') {
      balance -= e.amountSyp;
    } else {
      balance += e.amountSyp;
    }
  }
  return balance;
}

List<Product> getAutoLowStockProducts(List<Product> products) {
  final low = products.where((p) => p.minStock > 0 && p.quantity <= p.minStock).toList();
  low.sort((a, b) => (a.quantity - a.minStock).compareTo(b.quantity - b.minStock));
  return low;
}
