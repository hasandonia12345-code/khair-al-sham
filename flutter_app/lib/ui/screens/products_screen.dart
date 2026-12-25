import 'dart:async';

import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import '../widgets/compact_snack.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/app_state.dart';
import '../../domain/arabic_search.dart';
import '../../domain/pricing.dart';
import '../../domain/sales_logic.dart';
import '../../models/models.dart';
import '../../services/platform_capabilities.dart';
import '../../services/voice_service.dart';
import '../widgets/barcode_scanner_sheet.dart';
import '../widgets/confirm_dialog.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ArabicVoiceService _voice = ArabicVoiceService.instance;
  String _searchQuery = '';
  String _selectedCategory = 'الكل';
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    if (PlatformCapabilities.current.supportsVoiceInput) {
      unawaited(_voice.warmUp());
    }
  }

  @override
  void dispose() {
    if (PlatformCapabilities.current.supportsVoiceInput) {
      _voice.stop();
    }
    _searchController.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showCompactSnackBar(context, msg, isError: isError);
  }

  Future<void> _scanForSearch() async {
    final code = await openBarcodeScanner(context);
    if (code == null || !mounted) return;
    _searchController.text = code;
    setState(() => _searchQuery = code);
  }

  Future<void> _voiceForSearch() async {
    await _voice.toggleListen(
      onPartialResult: (partial) {
        if (!mounted) return;
        _searchController.text = partial;
        setState(() => _searchQuery = partial);
      },
      onFinalResult: (text) {
        if (!mounted) return;
        _searchController.text = text;
        setState(() => _searchQuery = text);
      },
      onError: (msg) => _showSnack(msg, isError: true),
      onListeningChanged: (listening) {
        if (mounted) setState(() => _isListening = listening);
      },
    );
  }

  Future<void> _openProductForm(BuildContext context, AppState state, {Product? editing}) async {
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final barcodeCtrl = TextEditingController(text: editing?.barcode ?? '');
    var currency = editing?.priceCurrency ?? 'usd';
    var costCurrency = editing?.costCurrency ?? 'syp';

    final priceCtrl = TextEditingController(
      text: editing != null
          ? (currency == 'syp' ? editing.price.toString() : editing.priceUsd.toString())
          : '',
    );
    final initialCostDisplay = editing == null
        ? ''
        : (costCurrency == 'usd'
            ? (editing.costPriceUsd?.toString() ?? '')
            : (getProductSypCost(editing, state.settings.exchangeRate)?.toString() ?? ''));
    final costCtrl = TextEditingController(text: initialCostDisplay);
    final qtyCtrl = TextEditingController(
      text: editing != null ? editing.quantity.toString() : '0',
    );
    final minStockCtrl = TextEditingController(
      text: editing != null ? editing.minStock.toString() : '0',
    );
    final categoryCtrl = TextEditingController(text: editing?.category ?? 'عام');
    final expiryCtrl = TextEditingController(text: editing?.expiryDate ?? '');
    var unit = editing?.unit ?? 'piece';
    var listeningForm = false;

    void applySpokenToForm(String spoken, void Function(VoidCallback) setSheetState) {
      final parsed = parseSpokenProductEntry(spoken);
      setSheetState(() {
        if (parsed.name.isNotEmpty) nameCtrl.text = parsed.name;
        if (parsed.price != null) priceCtrl.text = parsed.price!;
        if (parsed.currency != null) currency = parsed.currency!;
        if (parsed.unit != null) unit = parsed.unit!;
      });
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final parsedPrice = parseNumber(priceCtrl.text);
            final parsedCostRaw = costCtrl.text.trim().isEmpty ? null : parseNumber(costCtrl.text);
            final rate = state.settings.exchangeRate;
            final previewSyp = parsedPrice == null
                ? null
                : (currency == 'usd' ? (parsedPrice * rate).round() : parsedPrice.round());
            final previewCostSyp = parsedCostRaw == null
                ? null
                : (costCurrency == 'usd' ? (parsedCostRaw * rate).round() : parsedCostRaw.round());
            final previewProfitSyp = (previewSyp != null && previewCostSyp != null)
                ? (previewSyp - previewCostSyp)
                : null;

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          editing == null ? 'إضافة مادة جديدة' : 'تعديل المادة',
                          style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        if (PlatformCapabilities.current.supportsVoiceInput)
                        IconButton(
                          tooltip: 'إدخال صوتي (مثال: زيت سعر 1.5 دولار)',
                          color: listeningForm ? Colors.red : null,
                          onPressed: () async {
                            await _voice.toggleListen(
                              onPartialResult: (partial) => applySpokenToForm(partial, setSheetState),
                              onFinalResult: (spoken) => applySpokenToForm(spoken, setSheetState),
                              onError: (msg) => _showSnack(msg, isError: true),
                              onListeningChanged: (val) => setSheetState(() => listeningForm = val),
                            );
                          },
                          icon: Icon(listeningForm ? Icons.mic : Icons.mic_none),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'اسم المادة *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: barcodeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'الباركود (اختياري)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (PlatformCapabilities.current.supportsCameraScanner) ...[
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              final code = await openBarcodeScanner(ctx);
                              if (code != null) {
                                setSheetState(() => barcodeCtrl.text = code);
                              }
                            },
                            icon: const Icon(Icons.qr_code_scanner),
                            label: const Text('مسح'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setSheetState(() {}),
                            decoration: InputDecoration(
                              labelText: currency == 'usd' ? 'سعر البيع (دولار \$) *' : 'سعر البيع (ل.س) *',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'usd', label: Text('دولار')),
                            ButtonSegment(value: 'syp', label: Text('ليرة')),
                          ],
                          selected: {currency},
                          onSelectionChanged: (sel) => setSheetState(() => currency = sel.first),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: costCtrl,
                            enabled: !state.isOwnerLocked,
                            obscureText: state.isOwnerLocked,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setSheetState(() {}),
                            decoration: InputDecoration(
                              labelText: costCurrency == 'usd'
                                  ? 'سعر المادة / التكلفة (دولار \$)'
                                  : 'سعر المادة / التكلفة (ل.س)',
                              hintText: 'المبلغ الذي دفعته لشراء المادة',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'syp', label: Text('ليرة')),
                            ButtonSegment(value: 'usd', label: Text('دولار')),
                          ],
                          selected: {costCurrency},
                          onSelectionChanged: (sel) => setSheetState(() => costCurrency = sel.first),
                        ),
                      ],
                    ),
                    if (previewSyp != null || previewCostSyp != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppTheme.totalBoxColor(ctx),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            if (previewSyp != null)
                              Text(
                                'البيع: ${formatSyp(previewSyp, currency: state.settings.currency)}',
                                style: TextStyle(
                                  color: Theme.of(ctx).colorScheme.primary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                ),
                              ),
                            if (previewCostSyp != null)
                              Text(
                                'التكلفة: ${formatSyp(previewCostSyp, currency: state.settings.currency)}',
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                              ),
                            if (previewProfitSyp != null)
                              Text(
                                'الربح المتوقع: ${previewProfitSyp >= 0 ? '+' : ''}${formatSyp(previewProfitSyp, currency: state.settings.currency)}',
                                style: TextStyle(
                                  color: previewProfitSyp >= 0
                                      ? AppTheme.priceColor(ctx)
                                      : Colors.red.shade600,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'الكمية الحالية',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: minStockCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'حد النقص',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'piece', label: Text('قطعة')),
                        ButtonSegment(value: 'kg', label: Text('كغ')),
                      ],
                      selected: {unit},
                      onSelectionChanged: (sel) => setSheetState(() => unit = sel.first),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: categoryCtrl,
                            onChanged: (_) => setSheetState(() {}),
                            decoration: const InputDecoration(
                              labelText: 'التصنيف',
                              hintText: 'اختر تصنيفاً أو اكتب جديداً',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: expiryCtrl,
                            decoration: const InputDecoration(
                              labelText: 'تاريخ الانتهاء (اختياري)',
                              hintText: '2027-06-30',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: state.suggestedCategories.map((cat) {
                        final isSelected = categoryCtrl.text.trim() == cat;
                        return ChoiceChip(
                          label: Text(cat, style: const TextStyle(fontSize: 12)),
                          selected: isSelected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setSheetState(() {
                              categoryCtrl.text = cat;
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () async {
                        final rawPrice = parseNumber(priceCtrl.text);
                        if (rawPrice == null) {
                          _showSnack('أدخل سعر بيع صالحاً', isError: true);
                          return;
                        }
                        final qty = parseNumber(qtyCtrl.text) ?? 0.0;
                        final minStock = parseNumber(minStockCtrl.text) ?? 0.0;
                        final parsedCostInput = costCtrl.text.trim().isEmpty
                            ? null
                            : parseNumber(costCtrl.text);
                        try {
                          await state.saveProductFromInput(
                            id: editing?.id,
                            name: nameCtrl.text,
                            barcode: barcodeCtrl.text,
                            rawPrice: rawPrice,
                            priceInputCurrency: currency,
                            quantity: qty,
                            minStock: minStock,
                            unit: unit,
                            category: categoryCtrl.text,
                            rawCostPrice: parsedCostInput,
                            costInputCurrency: costCurrency,
                            expiryDate: expiryCtrl.text,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          _showSnack(editing == null ? 'تمت إضافة المادة بنجاح' : 'تم تحديث المادة');
                        } on ArgumentError catch (e) {
                          _showSnack(e.message.toString(), isError: true);
                        }
                      },
                      icon: const Icon(Icons.save),
                      label: Text(editing == null ? 'حفظ المادة' : 'حفظ التعديلات'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      barcodeCtrl.dispose();
      priceCtrl.dispose();
      costCtrl.dispose();
      qtyCtrl.dispose();
      minStockCtrl.dispose();
      categoryCtrl.dispose();
      expiryCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final categories = ['الكل', ...state.productCategories];
    if (!categories.contains(_selectedCategory)) {
      _selectedCategory = 'الكل';
    }

    final searched = searchProducts(state.products, _searchQuery);
    final filtered = (_selectedCategory == 'الكل'
            ? List<Product>.from(searched)
            : searched.where((p) => p.category == _selectedCategory).toList())
      ..sort((a, b) {
        final catCmp = a.category.compareTo(b.category);
        return catCmp != 0 ? catCmp : a.name.compareTo(b.name);
      });
    final categoryCounts = <String, int>{};
    for (final p in state.products) {
      final c = p.category.trim();
      if (c.isNotEmpty) {
        categoryCounts[c] = (categoryCounts[c] ?? 0) + 1;
      }
    }
    final lowCount = getAutoLowStockProducts(state.products).length;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          unawaited(_openProductForm(context, state));
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = isDesktopLayout(constraints.maxWidth);
              return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو الباركود أو التصنيف...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(Icons.clear),
                          ),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (PlatformCapabilities.current.supportsCameraScanner) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _scanForSearch,
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          label: const Text('كاميرا'),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (PlatformCapabilities.current.supportsVoiceInput) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _isListening
                              ? OutlinedButton.styleFrom(foregroundColor: Colors.red)
                              : null,
                          onPressed: _voiceForSearch,
                          icon: Icon(_isListening ? Icons.mic : Icons.mic_none, size: 18),
                          label: Text(_isListening ? 'إيقاف' : 'صوت'),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _openProductForm(context, state),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('إضافة'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              scrollDirection: Axis.horizontal,
              itemCount: categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (ctx, i) {
                final cat = categories[i];
                final selected = cat == _selectedCategory;
                final count = cat == 'الكل' ? state.products.length : (categoryCounts[cat] ?? 0);
                return ChoiceChip(
                  label: Text('$cat ($count)'),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                Text(
                  'المواد: ${filtered.length} من ${state.products.length}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Spacer(),
                if (lowCount > 0)
                  Text(
                    'نواقص المخزون: $lowCount',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.orange.shade700,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.inventory_2_outlined, size: 48),
                          const SizedBox(height: 10),
                          Text(
                            state.products.isEmpty
                                ? 'لا توجد مواد بعد — اضغط «إضافة» لإدخال أول مادة'
                                : 'لا توجد مواد مطابقة للبحث',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : (isDesktop
                    ? _buildDesktopTable(context, state, filtered)
                    : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    itemCount: filtered.length,
                    itemBuilder: (ctx, idx) {
                      final product = filtered[idx];
                      final sypPrice = getProductSypPrice(product, state.settings.exchangeRate);
                      final isLow = product.minStock > 0 && product.quantity <= product.minStock;
                      final unitLabel = product.unit == 'kg' ? 'كغ' : 'قطعة';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            product.name,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text(
                                  formatSyp(sypPrice, currency: state.settings.currency),
                                  style: TextStyle(
                                    color: AppTheme.priceColor(context),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'الكمية: ${product.quantity} $unitLabel',
                                  style: TextStyle(
                                    color: isLow ? Colors.red.shade600 : null,
                                    fontWeight: isLow ? FontWeight.bold : null,
                                  ),
                                ),
                                if (product.barcode.isNotEmpty)
                                  Text('باركود: ${product.barcode}'),
                                Text('• ${product.category}'),
                              ],
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'تعديل',
                                onPressed: () => _openProductForm(context, state, editing: product),
                                icon: const Icon(Icons.edit_outlined, size: 20),
                              ),
                              IconButton(
                                tooltip: 'حذف',
                                onPressed: () async {
                                  final confirmed = await showArabicConfirmDialog(
                                    context,
                                    title: 'حذف المادة',
                                    message: 'هل أنت متأكد من حذف «${product.name}»؟',
                                    confirmLabel: 'حذف',
                                    isDestructive: true,
                                  );
                                  if (confirmed) {
                                    await state.deleteProduct(product.id);
                                    _showSnack('تم حذف المادة');
                                  }
                                },
                                icon: Icon(Icons.delete_outline, size: 20, color: Colors.red.shade600),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  )),
          ),
        ],
      );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopTable(BuildContext context, AppState state, List<Product> filtered) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      child: SizedBox(
        width: double.infinity,
        child: Card(
          margin: EdgeInsets.zero,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 44,
              dataRowMinHeight: 44,
              dataRowMaxHeight: 54,
              columnSpacing: 20,
              columns: const [
                DataColumn(label: Text('الباركود', style: TextStyle(fontWeight: FontWeight.bold))),
                DataColumn(label: Text('اسم المادة', style: TextStyle(fontWeight: FontWeight.bold))),
                DataColumn(label: Text('التصنيف', style: TextStyle(fontWeight: FontWeight.bold))),
                DataColumn(label: Text('السعر (\$)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                DataColumn(label: Text('السعر (ل.س)', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                DataColumn(label: Text('التكلفة', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                DataColumn(label: Text('المخزون', style: TextStyle(fontWeight: FontWeight.bold)), numeric: true),
                DataColumn(label: Text('إجراءات', style: TextStyle(fontWeight: FontWeight.bold))),
              ],
              rows: filtered.map((product) {
                final sypPrice = getProductSypPrice(product, state.settings.exchangeRate);
                final isLow = product.minStock > 0 && product.quantity <= product.minStock;
                final unitLabel = product.unit == 'kg' ? 'كغ' : 'قطعة';
                return DataRow(
                  cells: [
                    DataCell(Text(product.barcode.isEmpty ? '—' : product.barcode)),
                    DataCell(
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          product.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    DataCell(
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          product.category,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Theme.of(context).colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        product.priceCurrency == 'syp'
                            ? 'ثابت (ل.س)'
                            : product.priceUsd.toStringAsFixed(2),
                      ),
                    ),
                    DataCell(
                      Text(
                        formatSyp(sypPrice, currency: state.settings.currency),
                        style: TextStyle(
                          color: AppTheme.priceColor(context),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        state.isOwnerLocked
                            ? '••••'
                            : (getProductSypCost(product, state.settings.exchangeRate) != null
                                ? formatSyp(
                                    getProductSypCost(product, state.settings.exchangeRate)!,
                                    currency: state.settings.currency,
                                  )
                                : '—'),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${product.quantity} $unitLabel',
                        style: TextStyle(
                          color: isLow ? Colors.red.shade600 : null,
                          fontWeight: isLow ? FontWeight.bold : null,
                        ),
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'تعديل',
                            onPressed: () => _openProductForm(context, state, editing: product),
                            icon: const Icon(Icons.edit_outlined, size: 19),
                          ),
                          IconButton(
                            tooltip: 'حذف',
                            onPressed: () async {
                              final confirmed = await showArabicConfirmDialog(
                                context,
                                title: 'حذف المادة',
                                message: 'هل أنت متأكد من حذف «${product.name}»؟',
                                confirmLabel: 'حذف',
                                isDestructive: true,
                              );
                              if (confirmed) {
                                await state.deleteProduct(product.id);
                                _showSnack('تم حذف المادة');
                              }
                            },
                            icon: Icon(Icons.delete_outline, size: 19, color: Colors.red.shade600),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}
