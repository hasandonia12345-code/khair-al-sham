import '../models/models.dart';
import 'pricing.dart';

String _toLocalDateStr(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

List<Sale> filterSalesByPeriod(
  List<Sale> sales, {
  String period = 'today',
  DateTime? now,
}) {
  final ref = now ?? DateTime.now();
  final active = sales.where((s) => !s.isVoided).toList();
  if (period == 'all') return active;

  final todayStr = _toLocalDateStr(ref);

  if (period == 'today') {
    return active.where((s) => s.createdAt.length >= 10 && s.createdAt.substring(0, 10) == todayStr).toList();
  }

  if (period == 'week') {
    final start = ref.subtract(const Duration(days: 6));
    final startStr = _toLocalDateStr(start);
    return active.where((s) {
      if (s.createdAt.length < 10) return false;
      final day = s.createdAt.substring(0, 10);
      return day.compareTo(startStr) >= 0 && day.compareTo(todayStr) <= 0;
    }).toList();
  }

  if (period == 'month') {
    final monthPrefix = todayStr.substring(0, 7);
    return active.where((s) => s.createdAt.length >= 7 && s.createdAt.substring(0, 7) == monthPrefix).toList();
  }

  return active;
}

class TopProductStat {
  const TopProductStat({
    required this.productId,
    required this.name,
    required this.qty,
    required this.revenueSyp,
    required this.sharePct,
  });

  final String productId;
  final String name;
  final double qty;
  final int revenueSyp;
  final int sharePct;
}

class WorkerStat {
  const WorkerStat({
    required this.workerName,
    required this.invoiceCount,
    required this.totalSalesSyp,
  });

  final String workerName;
  final int invoiceCount;
  final int totalSalesSyp;
}

class SalesReport {
  const SalesReport({
    required this.period,
    required this.invoiceCount,
    required this.totalSalesSyp,
    required this.cashSyp,
    required this.creditSyp,
    required this.avgInvoiceSyp,
    required this.estimatedProfitSyp,
    required this.costCoveredLines,
    required this.totalLines,
    required this.topProducts,
    required this.workerBreakdown,
  });

  final String period;
  final int invoiceCount;
  final int totalSalesSyp;
  final int cashSyp;
  final int creditSyp;
  final int avgInvoiceSyp;
  final int estimatedProfitSyp;
  final int costCoveredLines;
  final int totalLines;
  final List<TopProductStat> topProducts;
  final List<WorkerStat> workerBreakdown;
}

SalesReport buildSalesReport({
  required List<Sale> sales,
  required List<Product> products,
  String period = 'today',
  DateTime? now,
}) {
  final filtered = filterSalesByPeriod(sales, period: period, now: now);
  final productMap = {for (final p in products) p.id: p};

  var totalSalesSyp = 0;
  var cashSyp = 0;
  var creditSyp = 0;
  var estimatedProfitSyp = 0;
  var costCoveredLines = 0;
  var totalLines = 0;

  final productAgg = <String, ({String id, String name, double qty, int revenue})>{};
  final workerAgg = <String, ({int count, int total})>{};

  for (final sale in filtered) {
    final total = sale.totalSyp;
    final debt = sale.paymentMethod == 'credit' ? (sale.debtAmountSyp > 0 ? sale.debtAmountSyp : 0) : 0;
    final cash = (total - debt) > 0 ? (total - debt) : 0;

    totalSalesSyp += total;
    cashSyp += cash;
    creditSyp += debt;

    final wName = sale.workerName.trim().isEmpty ? 'غير محدد' : sale.workerName.trim();
    final prevW = workerAgg[wName] ?? (count: 0, total: 0);
    workerAgg[wName] = (count: prevW.count + 1, total: prevW.total + total);

    var saleItemsSumSyp = 0;
    var saleCoveredLines = 0;
    for (final item in sale.items) {
      totalLines += 1;
      saleItemsSumSyp += item.lineTotalSyp;
      final prod = productMap[item.productId];
      final effectiveCost = item.unitCostSyp ?? prod?.costPrice;
      if (effectiveCost != null && effectiveCost >= 0) {
        costCoveredLines += 1;
        saleCoveredLines += 1;
        estimatedProfitSyp += item.lineTotalSyp - (effectiveCost * item.qty).round();
      }

      final key = item.productId.isNotEmpty ? item.productId : item.name;
      final prevP = productAgg[key] ?? (id: item.productId, name: item.name, qty: 0.0, revenue: 0);
      productAgg[key] = (
        id: prevP.id,
        name: prevP.name,
        qty: roundQty(prevP.qty + item.qty),
        revenue: prevP.revenue + item.lineTotalSyp,
      );
    }
    if (saleCoveredLines > 0 && sale.totalSyp != saleItemsSumSyp) {
      estimatedProfitSyp += sale.totalSyp - saleItemsSumSyp;
    }
  }

  final invoiceCount = filtered.length;
  final avgInvoiceSyp = invoiceCount > 0 ? (totalSalesSyp / invoiceCount).round() : 0;

  final sortedProducts = productAgg.values.toList()
    ..sort((a, b) {
      final revCmp = b.revenue.compareTo(a.revenue);
      if (revCmp != 0) return revCmp;
      return b.qty.compareTo(a.qty);
    });

  final topProducts = sortedProducts.take(10).map((p) {
    final pct = totalSalesSyp > 0 ? ((p.revenue / totalSalesSyp) * 100).round() : 0;
    return TopProductStat(
      productId: p.id,
      name: p.name,
      qty: p.qty,
      revenueSyp: p.revenue,
      sharePct: pct,
    );
  }).toList();

  final workerBreakdown = workerAgg.entries
      .map((e) => WorkerStat(
            workerName: e.key,
            invoiceCount: e.value.count,
            totalSalesSyp: e.value.total,
          ))
      .toList()
    ..sort((a, b) => b.totalSalesSyp.compareTo(a.totalSalesSyp));

  return SalesReport(
    period: period,
    invoiceCount: invoiceCount,
    totalSalesSyp: totalSalesSyp,
    cashSyp: cashSyp,
    creditSyp: creditSyp,
    avgInvoiceSyp: avgInvoiceSyp,
    estimatedProfitSyp: estimatedProfitSyp,
    costCoveredLines: costCoveredLines,
    totalLines: totalLines,
    topProducts: topProducts,
    workerBreakdown: workerBreakdown,
  );
}
