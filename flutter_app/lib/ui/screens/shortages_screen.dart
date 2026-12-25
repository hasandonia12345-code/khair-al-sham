import 'package:flutter/material.dart';
import '../widgets/compact_snack.dart';
import 'package:provider/provider.dart';

import '../../data/app_state.dart';
import '../../domain/arabic_search.dart';
import '../../domain/expiry_logic.dart';
import '../../domain/pricing.dart';
import '../../domain/sales_logic.dart';
import '../../models/models.dart';
import '../../services/platform_capabilities.dart';
import '../widgets/barcode_scanner_sheet.dart';
import '../widgets/confirm_dialog.dart';

class ShortagesScreen extends StatefulWidget {
  const ShortagesScreen({super.key});

  @override
  State<ShortagesScreen> createState() => _ShortagesScreenState();
}

class _ShortagesScreenState extends State<ShortagesScreen> {
  int _subTab = 0; // 0 = Shortages list, 1 = Quick Stocktake
  final TextEditingController _stockSearchCtrl = TextEditingController();
  final TextEditingController _actualQtyCtrl = TextEditingController();
  String _stockQuery = '';
  String? _selectedProductId;

  @override
  void dispose() {
    _stockSearchCtrl.dispose();
    _actualQtyCtrl.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showCompactSnackBar(context, msg, isError: isError);
  }

  Future<void> _openQuickRestockDialog(AppState state, Product product) async {
    final qtyCtrl = TextEditingController(text: product.quantity.toString());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تحديث كمية: ${product.name}'),
        content: TextField(
          controller: qtyCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'الكمية الجديدة (${product.unit == 'kg' ? 'كغ' : 'قطعة'})',
            helperText: 'حد النقص الحالي: ${product.minStock}',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final nextQty = parseNumber(qtyCtrl.text);
              if (nextQty == null || nextQty < 0) {
                _showSnack('أدخل كمية صالحة', isError: true);
                return;
              }
              await state.applyStocktake(product.id, nextQty);
              if (ctx.mounted) Navigator.of(ctx).pop();
              _showSnack('تم تحديث كمية «${product.name}» بنجاح');
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      qtyCtrl.dispose();
    });
  }

  Future<void> _openAddManualShortageDialog(AppState state) async {
    final nameCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة نقص يدوي'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'اسم المادة أو الغرض المطلوب *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'ملاحظة (مثال: كرتونتين من المورد)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await state.addManualShortage(name: nameCtrl.text, note: noteCtrl.text);
                if (ctx.mounted) Navigator.of(ctx).pop();
                _showSnack('تمت إضافة النقص إلى القائمة');
              } on ArgumentError catch (e) {
                _showSnack(e.message.toString(), isError: true);
              }
            },
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      noteCtrl.dispose();
    });
  }

  Future<void> _scanForStocktake(AppState state) async {
    final code = await openBarcodeScanner(context);
    if (code == null || !mounted) return;
    final found = findProductByBarcode(state.products, code);
    if (found != null) {
      setState(() {
        _selectedProductId = found.id;
        _stockSearchCtrl.text = found.name;
        _stockQuery = found.name;
        _actualQtyCtrl.text = found.quantity.toString();
      });
    } else {
      _stockSearchCtrl.text = code;
      setState(() {
        _stockQuery = code;
        _selectedProductId = null;
      });
      _showSnack('لم يتم العثور على مادة بهذا الباركود', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final autoLow = getAutoLowStockProducts(state.products);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (isDesktopLayout(constraints.maxWidth)) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 55,
                child: _buildShortagesListView(context, state, autoLow),
              ),
              const VerticalDivider(width: 1, thickness: 1),
              Expanded(
                flex: 45,
                child: _buildQuickStocktakeView(context, state),
              ),
            ],
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment(
                      value: 0,
                      label: Text('قائمة النواقص (${state.shortagesBadgeCount})'),
                    ),
                    const ButtonSegment(value: 1, label: Text('جرد سريع')),
                  ],
                  selected: {_subTab},
                  onSelectionChanged: (sel) => setState(() => _subTab = sel.first),
                ),
              ),
            ),
            Expanded(
              child: _subTab == 0
                  ? _buildShortagesListView(context, state, autoLow)
                  : _buildQuickStocktakeView(context, state),
            ),
          ],
        );
      },
    );
  }

  Widget _buildShortagesListView(BuildContext context, AppState state, List<Product> autoLow) {
    final expiryAlerts = getExpiringProducts(state.products);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        if (expiryAlerts.isNotEmpty) ...[
          Row(
            children: [
              Icon(Icons.event_busy_outlined, size: 20, color: Colors.red.shade700),
              const SizedBox(width: 6),
              Text(
                'تنبيهات الصلاحية (${expiryAlerts.length})',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade700,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...expiryAlerts.map((alert) {
            final p = alert.product;
            final isExpired = alert.isExpired;
            final badgeColor = isExpired ? Colors.red.shade700 : Colors.amber.shade800;
            final statusText = isExpired
                ? 'منتهي الصلاحية منذ ${alert.daysRemaining.abs()} يوم'
                : (alert.daysRemaining == 0
                    ? 'ينتهي اليوم!'
                    : 'ينتهي خلال ${alert.daysRemaining} يوم');
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(
                  isExpired ? Icons.error_outline : Icons.schedule_outlined,
                  color: badgeColor,
                ),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                  '$statusText • التاريخ: ${formatExpiryDate(alert.expiryDate)} • الكمية: ${p.quantity}',
                  style: TextStyle(color: badgeColor, fontWeight: FontWeight.w600),
                ),
                trailing: FilledButton.tonal(
                  onPressed: () => _openQuickRestockDialog(state, p),
                  child: const Text('تحديث'),
                ),
              ),
            );
          }),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Text(
              'نواقص المخزون التلقائية (${autoLow.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (autoLow.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('جميع المواد فوق حد النقص حالياً ✓', textAlign: TextAlign.center),
            ),
          )
        else
          ...autoLow.map((p) {
            final unitLabel = p.unit == 'kg' ? 'كغ' : 'قطعة';
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(Icons.warning_amber_rounded, color: Colors.orange.shade700),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('الكمية: ${p.quantity} $unitLabel • حد النقص: ${p.minStock}'),
                trailing: FilledButton.tonal(
                  onPressed: () => _openQuickRestockDialog(state, p),
                  child: const Text('تحديث'),
                ),
              ),
            );
          }),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              'قائمة النواقص اليدوية (${state.shortages.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: () => _openAddManualShortageDialog(state),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('إضافة نقص'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (state.shortages.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'لا توجد نواقص يدوية — أضف أي غرض ناقص أو طلب من الزبائن.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          ...state.shortages.map((item) {
            final isOrdered = item.status == 'ordered';
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: IconButton(
                  tooltip: isOrdered ? 'إعادة إلى مطلوب' : 'تحديد كـ تم الطلب',
                  onPressed: () => state.toggleShortageStatus(item.id),
                  icon: Icon(
                    isOrdered ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: isOrdered ? Theme.of(context).colorScheme.primary : Colors.orange.shade700,
                  ),
                ),
                title: Text(
                  item.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    decoration: isOrdered ? TextDecoration.lineThrough : null,
                  ),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (item.note.isNotEmpty) Text(item.note),
                    Text(
                      isOrdered ? 'تم الطلب' : 'مطلوب للتأمين',
                      style: TextStyle(
                        fontSize: 12,
                        color: isOrdered ? Theme.of(context).colorScheme.primary : Colors.orange.shade800,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                trailing: IconButton(
                  tooltip: 'حذف',
                  onPressed: () async {
                    final ok = await showArabicConfirmDialog(
                      context,
                      title: 'حذف النقص',
                      message: 'هل تريد حذف «${item.name}» من قائمة النواقص؟',
                      confirmLabel: 'حذف',
                      isDestructive: true,
                    );
                    if (ok) {
                      await state.deleteShortage(item.id);
                      _showSnack('تم حذف العنصر');
                    }
                  },
                  icon: Icon(Icons.delete_outline, color: Colors.red.shade600),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildQuickStocktakeView(BuildContext context, AppState state) {
    Product? selected;
    if (_selectedProductId != null) {
      for (final p in state.products) {
        if (p.id == _selectedProductId) {
          selected = p;
          break;
        }
      }
    }

    final matches = _stockQuery.trim().isEmpty
        ? state.products.take(8).toList()
        : searchProducts(state.products, _stockQuery).take(8).toList();

    final parsedActual = parseNumber(_actualQtyCtrl.text);
    final diff = (selected != null && parsedActual != null)
        ? roundQty(parsedActual - selected.quantity)
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _stockSearchCtrl,
                        onChanged: (v) => setState(() => _stockQuery = v),
                        decoration: InputDecoration(
                          hintText: 'ابحث عن مادة للجرد أو امسح باركود...',
                          prefixIcon: const Icon(Icons.search),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                    ),
                    if (PlatformCapabilities.current.supportsCameraScanner) ...[
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: () => _scanForStocktake(state),
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: const Text('كاميرا'),
                      ),
                    ],
                  ],
                ),
                if (selected != null) ...[
                  const Divider(height: 24),
                  Text(
                    selected.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'الكمية المسجلة في البرنامج: ${selected.quantity} ${selected.unit == 'kg' ? 'كغ' : 'قطعة'}',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _actualQtyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'الكمية الفعلية على الرف',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (diff != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: diff == 0
                            ? Colors.green.withValues(alpha: 0.12)
                            : diff < 0
                                ? Colors.red.withValues(alpha: 0.12)
                                : Colors.blue.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        diff == 0
                            ? 'مطابق تماماً ✓'
                            : diff < 0
                                ? 'عجز في المخزون: $diff'
                                : 'فائض في المخزون: +$diff',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: diff == 0
                              ? Colors.green.shade700
                              : diff < 0
                                  ? Colors.red.shade700
                                  : Colors.blue.shade700,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      if (parsedActual == null || parsedActual < 0) {
                        _showSnack('أدخل كمية فعلية صالحة', isError: true);
                        return;
                      }
                      await state.applyStocktake(selected!.id, parsedActual);
                      _showSnack('تم حفظ جرد «${selected!.name}» بنجاح ✓');
                    },
                    icon: const Icon(Icons.fact_check_outlined),
                    label: const Text('حفظ الكمية الفعلية'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'اختر مادة للجرد:',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        if (matches.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('لا توجد مواد مطابقة', textAlign: TextAlign.center),
          )
        else
          ...matches.map((p) {
            final isSelected = p.id == _selectedProductId;
            return Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                selected: isSelected,
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('المسجل: ${p.quantity} ${p.unit == 'kg' ? 'كغ' : 'قطعة'}'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () {
                  setState(() {
                    _selectedProductId = p.id;
                    _actualQtyCtrl.text = p.quantity.toString();
                  });
                },
              ),
            );
          }),
      ],
    );
  }
}
