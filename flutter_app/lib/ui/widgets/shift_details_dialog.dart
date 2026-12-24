import 'package:flutter/material.dart';

import '../../data/app_state.dart';
import '../../domain/pricing.dart';
import '../../theme/app_theme.dart';

String _fmtDateTime(String? iso) {
  if (iso == null || iso.isEmpty) return '—';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return iso;
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final h = dt.hour.toString().padLeft(2, '0');
  final min = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $h:$min';
}

Future<void> showShiftDetailsDialog(
  BuildContext context, {
  required ShiftDetailsReport details,
  required String currency,
  String? title,
  String? autoBackupNotice,
  bool autoBackupIsError = false,
}) async {
  final shift = details.shift;
  final workerClr = AppTheme.workerColor(context);
  final priceClr = AppTheme.priceColor(context);

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.receipt_long_outlined),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title ?? (shift.isOpen ? 'تفاصيل الوردية المفتوحة' : 'تقرير إغلاق الوردية'),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('الموظف: ', style: TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          shift.workerName,
                          style: TextStyle(fontWeight: FontWeight.bold, color: workerClr, fontSize: 15),
                        ),
                      ],
                    ),
                    Chip(
                      label: Text(shift.isOpen ? 'مفتوحة' : 'مغلقة', style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('الفتح: ${_fmtDateTime(shift.openedAt)}', style: Theme.of(ctx).textTheme.bodySmall),
                if (shift.closedAt != null)
                  Text('الإغلاق: ${_fmtDateTime(shift.closedAt)}', style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      _row('عدد الفواتير الفعالة', '${details.activeInvoiceCount}'),
                      if (details.voidedCount > 0)
                        _row('فواتير ملغاة', '${details.voidedCount}', valueColor: Colors.red.shade600),
                      _row('مبيعات نقدية', formatSyp(details.cashSyp, currency: currency)),
                      _row('مبيعات آجلة (دين)', formatSyp(details.creditSyp, currency: currency)),
                      const Divider(height: 12),
                      _row(
                        'الإجمالي الكلي',
                        formatSyp(details.totalSalesSyp, currency: currency),
                        valueColor: priceClr,
                        bold: true,
                      ),
                      if (shift.countedCashSyp != null) ...[
                        const Divider(height: 14),
                        _row(
                          'النقدي المتوقع في الصندوق',
                          formatSyp(shift.expectedCashSyp ?? details.cashSyp, currency: currency),
                        ),
                        _row(
                          'المبلغ الفعلي في الدرج',
                          formatSyp(shift.countedCashSyp!, currency: currency),
                        ),
                        Builder(
                          builder: (_) {
                            final diff = shift.cashDiffSyp ??
                                (shift.countedCashSyp! - (shift.expectedCashSyp ?? details.cashSyp));
                            final diffLabel = diff == 0
                                ? 'مطابق تماماً ✓'
                                : diff > 0
                                    ? 'زيادة +${formatSyp(diff, currency: currency)}'
                                    : 'عجز -${formatSyp(diff.abs(), currency: currency)}';
                            final diffColor = diff == 0
                                ? Colors.green.shade700
                                : diff > 0
                                    ? Colors.teal.shade700
                                    : Colors.red.shade700;
                            return _row(
                              'جرد الصندوق',
                              diffLabel,
                              valueColor: diffColor,
                              bold: true,
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                if (autoBackupNotice != null && autoBackupNotice.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: (autoBackupIsError ? Colors.orange : Colors.green).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      autoBackupNotice,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: autoBackupIsError ? Colors.orange.shade800 : Colors.green.shade800,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'تفاصيل الفواتير (${details.invoices.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 6),
                if (details.invoices.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('لا توجد فواتير مسجلة في هذه الوردية.', textAlign: TextAlign.center),
                  )
                else
                  ...details.invoices.map((sale) {
                    final isVoided = sale.isVoided;
                    final methodLabel = sale.paymentMethod == 'credit'
                        ? (sale.customerName.isNotEmpty ? 'آجل (${sale.customerName})' : 'آجل')
                        : 'نقدي';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  _fmtDateTime(sale.createdAt),
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isVoided ? 'ملغاة' : methodLabel,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: isVoided
                                        ? Colors.red.shade600
                                        : (sale.paymentMethod == 'credit' ? Colors.orange.shade700 : null),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  formatSyp(sale.totalSyp, currency: currency),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isVoided ? Colors.grey : priceClr,
                                    decoration: isVoided ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ...sale.items.map(
                              (item) => Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '• ${item.name} × ${item.qty}  (${formatSyp(item.lineTotalSyp, currency: currency)})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    decoration: isVoided ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      );
    },
  );
}

Widget _row(String label, String value, {Color? valueColor, bool bold = false}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}
