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
import '../../services/pos_sound_service.dart';
import '../../services/usb_barcode_listener.dart';
import '../../services/voice_service.dart';
import '../widgets/barcode_scanner_sheet.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/owner_pin_dialog.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key});

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _paidController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ArabicVoiceService _voice = ArabicVoiceService.instance;

  int _subTab = 0; // 0 = POS, 1 = Today's invoices
  String _searchQuery = '';
  String _desktopFilter = 'all'; // all, top, in_stock
  String? _selectedCategory;
  List<SaleItem> _cart = const [];
  String _paymentMethod = 'cash';
  String? _selectedCustomerId;
  bool _isListening = false;
  bool _customSaleAmountMode = false;

  int? _resolveCustomTotalSyp() {
    if (_paymentMethod != 'cash' || !_customSaleAmountMode) return null;
    final parsed = parseNumber(_paidController.text);
    if (parsed == null || parsed < 0) return null;
    return parsed.round();
  }

  Future<void> _openEditCartItemPriceDialog(AppState state, SaleItem item) async {
    final ctrl = TextEditingController(text: '${item.unitPriceSyp}');
    final updated = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تعديل سعر: ${item.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'سعر البيع (${state.settings.currency})',
            helperText: item.unitCostSyp != null
                ? 'سعر التكلفة: ${formatSyp(item.unitCostSyp!, currency: state.settings.currency)}'
                : null,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              final v = parseNumber(ctrl.text);
              if (v == null || v < 0) return;
              Navigator.of(ctx).pop(v.round());
            },
            child: const Text('تطبيق'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (updated == null || !mounted) return;
    setState(() {
      _cart = updateCartItemPrice(
        _cart,
        item.productId,
        updated,
        exchangeRate: state.settings.exchangeRate,
      );
    });
  }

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
    _searchFocusNode.dispose();
    _searchController.dispose();
    _paidController.dispose();
    super.dispose();
  }

  void _triggerPosFeedback(
    AppState state, {
    PosSoundKind kind = PosSoundKind.addItem,
  }) {
    if (state.isPosMuted) return;
    HapticFeedback.lightImpact();
    unawaited(PosSoundService.play(kind));
  }

  Future<void> _handleTogglePosMute(AppState state) async {
    await state.togglePosMute();
    if (!state.isPosMuted) {
      unawaited(PosSoundService.play(PosSoundKind.addItem));
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showCompactSnackBar(context, msg, isError: isError);
  }

  void _holdCurrentCart(AppState state) {
    if (_cart.isEmpty) return;
    final held = state.holdCart(_cart);
    setState(() {
      _cart = const [];
      _paidController.clear();
      _customSaleAmountMode = false;
    });
    _showSnack('تم تعليق ${held.label} (${held.items.length} مواد)');
  }

  Future<void> _openHeldCartsSheet(AppState state) async {
    if (state.heldCarts.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        final liveState = sheetCtx.watch<AppState>();
        final heldList = liveState.heldCarts;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'الفواتير المعلّقة (${heldList.length})',
                  style: Theme.of(sheetCtx)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                if (heldList.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('لا توجد فواتير معلّقة حالياً', textAlign: TextAlign.center),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: heldList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (ctx, idx) {
                        final held = heldList[idx];
                        final hh = held.createdAt.hour.toString().padLeft(2, '0');
                        final mm = held.createdAt.minute.toString().padLeft(2, '0');
                        return Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            title: Text(
                              held.label,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              '${held.items.length} مواد • ${formatSyp(held.totalSyp, currency: liveState.settings.currency)} • $hh:$mm',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FilledButton.tonal(
                                  onPressed: () {
                                    if (_cart.isNotEmpty) {
                                      liveState.holdCart(_cart);
                                    }
                                    final resumed = liveState.resumeHeldCart(held.id);
                                    if (resumed != null) {
                                      setState(() {
                                        _cart = List<SaleItem>.from(resumed.items);
                                        _paidController.clear();
                                        _customSaleAmountMode = false;
                                      });
                                    }
                                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                                    _showSnack('تم استرجاع ${held.label}');
                                  },
                                  child: const Text('استرجاع'),
                                ),
                                IconButton(
                                  tooltip: 'حذف',
                                  icon: Icon(Icons.delete_outline, color: Colors.red.shade600),
                                  onPressed: () => liveState.removeHeldCart(held.id),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _addProductToCart(AppState state, Product product) {
    setState(() {
      _cart = addItemToCart(
        _cart,
        product,
        exchangeRate: state.settings.exchangeRate,
      );
      _searchController.clear();
      _searchQuery = '';
    });
    _triggerPosFeedback(state);
  }

  Future<void> _handleSearchSubmit(AppState state, String rawInput) async {
    final text = rawInput.trim();
    if (text.isEmpty) return;
    final normCode = normalizeBarcodeInput(text);

    final byBarcode = findProductByBarcode(state.products, normCode);
    if (byBarcode != null) {
      _addProductToCart(state, byBarcode);
      return;
    }

    final matches = searchProducts(state.products, text);
    if (matches.length == 1) {
      _addProductToCart(state, matches.first);
      return;
    }

    if (matches.isEmpty) {
      await _openQuickAddProduct(state, rawInput: text);
    }
  }

  Future<void> _scanCameraBarcode(AppState state) async {
    final code = await openBarcodeScanner(context);
    if (code == null || !mounted) return;
    final found = findProductByBarcode(state.products, code);
    if (found != null) {
      _addProductToCart(state, found);
    } else {
      await _openQuickAddProduct(state, rawInput: code);
    }
  }

  Future<void> _listenArabicVoice(AppState state) async {
    await _voice.toggleListen(
      onPartialResult: (partial) {
        if (!mounted) return;
        _searchController.text = partial;
        setState(() => _searchQuery = partial);
      },
      onFinalResult: (spoken) {
        if (!mounted) return;
        _searchController.text = spoken;
        setState(() => _searchQuery = spoken);
        final matches = searchProducts(state.products, spoken);
        if (matches.length == 1) {
          _addProductToCart(state, matches.first);
        }
      },
      onError: (msg) => _showSnack(msg, isError: true),
      onListeningChanged: (val) {
        if (mounted) setState(() => _isListening = val);
      },
    );
  }

  Future<void> _openQuickAddProduct(AppState state, {String rawInput = ''}) async {
    final isCode = isLikelyBarcode(rawInput);
    final parsedSpoken = isCode ? null : parseSpokenProductEntry(rawInput);

    final nameCtrl = TextEditingController(
      text: isCode ? '' : (parsedSpoken?.name ?? rawInput),
    );
    final barcodeCtrl = TextEditingController(text: isCode ? rawInput : '');
    final priceCtrl = TextEditingController(text: parsedSpoken?.price ?? '');
    final costCtrl = TextEditingController();
    final categoryCtrl = TextEditingController(text: _selectedCategory ?? 'عام');
    var currency = parsedSpoken?.currency ?? 'syp';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDState) => AlertDialog(
          title: const Text('إضافة سريعة للمادة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: nameCtrl.text.isEmpty,
                  decoration: const InputDecoration(
                    labelText: 'اسم المادة *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: barcodeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الباركود (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: currency == 'usd' ? 'سعر البيع (دولار \$) *' : 'سعر البيع (ل.س) *',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: costCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: currency == 'usd'
                        ? 'سعر المادة / التكلفة (دولار \$)'
                        : 'سعر المادة / التكلفة (ل.س)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'syp', label: Text('ليرة ل.س')),
                    ButtonSegment(value: 'usd', label: Text('دولار \$')),
                  ],
                  selected: {currency},
                  onSelectionChanged: (sel) => setDState(() => currency = sel.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: categoryCtrl,
                  onChanged: (_) => setDState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'التصنيف',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: state.suggestedCategories.map((cat) {
                    return ChoiceChip(
                      label: Text(cat, style: const TextStyle(fontSize: 11)),
                      selected: categoryCtrl.text.trim() == cat,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setDState(() => categoryCtrl.text = cat),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final price = parseNumber(priceCtrl.text);
                if (price == null || price < 0) {
                  _showSnack('أدخل سعراً صالحاً', isError: true);
                  return;
                }
                try {
                  final parsedCost = costCtrl.text.trim().isEmpty
                      ? null
                      : parseNumber(costCtrl.text);
                  final created = await state.saveProductFromInput(
                    name: nameCtrl.text,
                    barcode: barcodeCtrl.text,
                    rawPrice: price,
                    priceInputCurrency: currency,
                    rawCostPrice: parsedCost,
                    costInputCurrency: currency,
                    category: categoryCtrl.text,
                    quantity: 1,
                  );
                  if (dCtx.mounted) Navigator.of(dCtx).pop();
                  _addProductToCart(state, created);
                  _showSnack('تمت إضافة «${created.name}» للسلة');
                } on ArgumentError catch (e) {
                  _showSnack(e.message.toString(), isError: true);
                }
              },
              child: const Text('حفظ وإضافة للسلة'),
            ),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      barcodeCtrl.dispose();
      priceCtrl.dispose();
      costCtrl.dispose();
      categoryCtrl.dispose();
    });
  }

  Future<void> _openQuickCustomerDialog(AppState state) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إضافة زبون جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'اسم الزبون *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'رقم الهاتف (اختياري)',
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
                final created = await state.addQuickCustomer(
                  name: nameCtrl.text,
                  phone: phoneCtrl.text,
                );
                if (ctx.mounted) Navigator.of(ctx).pop();
                setState(() => _selectedCustomerId = created.id);
              } on ArgumentError catch (e) {
                _showSnack(e.message.toString(), isError: true);
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
    });
  }

  void _applyCashChip(int? addAmount, {bool exact = false, bool clear = false, required int totalSyp}) {
    if (clear) {
      _paidController.clear();
      setState(() {});
      return;
    }
    if (exact) {
      _paidController.text = totalSyp.toString();
      setState(() {});
      return;
    }
    final current = parseNumber(_paidController.text)?.round() ?? 0;
    _paidController.text = (current + (addAmount ?? 0)).toString();
    setState(() {});
  }

  Future<void> _checkout(AppState state) async {
    if (state.activeShift == null) {
      _showSnack('افتح وردية من الزر العلوي (فتح وردية) قبل إتمام البيع', isError: true);
      return;
    }
    String customerName = '';
    if (_paymentMethod == 'credit' && _selectedCustomerId != null) {
      for (final c in state.customers) {
        if (c.id == _selectedCustomerId) {
          customerName = c.name;
          break;
        }
      }
    }
    final customTotal = _resolveCustomTotalSyp();
    final previewTotals = calculateCartTotals(
      _cart,
      rawPaidSyp: _paidController.text,
      paymentMethod: _paymentMethod,
      customTotalSyp: customTotal,
    );
    final profitSummary = calculateCartCostAndProfit(
      _cart,
      finalAmountSyp: previewTotals.totalSyp,
    );
    try {
      await state.completeSale(
        cart: _cart,
        paidSyp: _paidController.text,
        paymentMethod: _paymentMethod,
        customerId: _selectedCustomerId,
        customerName: customerName,
        customTotalSyp: customTotal,
      );
      _triggerPosFeedback(state, kind: PosSoundKind.checkout);
      setState(() {
        _cart = const [];
        _paidController.clear();
        _paymentMethod = 'cash';
        _customSaleAmountMode = false;
      });
      if (profitSummary.coveredItems > 0) {
        final sign = profitSummary.estimatedProfitSyp >= 0 ? '+' : '';
        _showSnack(
          'تم إتمام الفاتورة ✓ — الربح: $sign${formatSyp(profitSummary.estimatedProfitSyp, currency: state.settings.currency)}',
        );
      } else {
        _showSnack('تم إتمام الفاتورة بنجاح ✓');
      }
    } on ArgumentError catch (e) {
      _showSnack(e.message.toString(), isError: true);
    }
  }

  String _todayPrefix() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _handleEscKey() async {
    if (_searchQuery.isNotEmpty) {
      _searchController.clear();
      setState(() => _searchQuery = '');
      return;
    }
    if (_cart.isNotEmpty) {
      final ok = await showArabicConfirmDialog(
        context,
        title: 'تفريغ السلة؟',
        message: 'سيتم حذف جميع المواد من الفاتورة الحالية.',
        confirmLabel: 'تفريغ',
        isDestructive: true,
      );
      if (ok && mounted) {
        setState(() {
          _cart = const [];
          _paidController.clear();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final todayPrefix = _todayPrefix();
    final todaySales = state.sales
        .where((s) => s.createdAt.startsWith(todayPrefix))
        .toList();

    return UsbBarcodeScope(
      enabled: _subTab == 0,
      onBarcodeScanned: (code) => _handleSearchSubmit(state, code),
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.f2): () {
            if (_subTab != 0) setState(() => _subTab = 0);
            _searchFocusNode.requestFocus();
          },
          const SingleActivator(LogicalKeyboardKey.f4): () {
            if (_subTab == 0) {
              setState(() {
                _paymentMethod = _paymentMethod == 'cash' ? 'credit' : 'cash';
              });
            }
          },
          const SingleActivator(LogicalKeyboardKey.f9): () {
            if (_subTab == 0 && _cart.isNotEmpty) {
              unawaited(_checkout(state));
            }
          },
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
            if (_subTab == 0 && _cart.isNotEmpty) {
              unawaited(_checkout(state));
            }
          },
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_subTab == 0) {
              unawaited(_handleEscKey());
            }
          },
        },
        child: Focus(
          autofocus: true,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop = isDesktopLayout(constraints.maxWidth);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: SegmentedButton<int>(
                            segments: [
                              const ButtonSegment(value: 0, label: Text('شاشة البيع')),
                              ButtonSegment(value: 1, label: Text('فواتير اليوم (${todaySales.length})')),
                            ],
                            selected: {_subTab},
                            onSelectionChanged: (sel) => setState(() => _subTab = sel.first),
                          ),
                        ),
                        if (isDesktop && _subTab == 0) ...[
                          const SizedBox(width: 12),
                          const Chip(
                            avatar: Icon(Icons.qr_code_2, size: 16),
                            label: Text(
                              'جاهز لقارئ الباركود USB • F2 بحث • F9 بيع',
                              style: TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: _subTab == 0
                        ? (isDesktop
                            ? _buildDesktopPosView(context, state)
                            : _buildPosView(context, state))
                        : _buildTodayInvoicesView(context, state, todaySales),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopPosView(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    final customTotal = _resolveCustomTotalSyp();
    final totals = calculateCartTotals(
      _cart,
      rawPaidSyp: _paidController.text,
      paymentMethod: _paymentMethod,
      customTotalSyp: customTotal,
    );
    final profitSummary = calculateCartCostAndProfit(
      _cart,
      finalAmountSyp: totals.totalSyp,
    );

    final categories = state.productCategories;
    if (_selectedCategory != null && !categories.contains(_selectedCategory)) {
      _selectedCategory = null;
    }
    final categoryCounts = <String, int>{};
    for (final p in state.products) {
      final c = p.category.trim();
      if (c.isNotEmpty) {
        categoryCounts[c] = (categoryCounts[c] ?? 0) + 1;
      }
    }

    List<Product> catalog;
    if (_searchQuery.trim().isNotEmpty) {
      catalog = searchProducts(state.products, _searchQuery);
    } else if (_desktopFilter == 'top') {
      catalog = state.getTopSellingProducts(limit: 24);
    } else if (_desktopFilter == 'in_stock') {
      catalog = state.products.where((p) => p.quantity > 0).toList();
    } else {
      catalog = state.products;
    }
    if (_selectedCategory != null) {
      catalog = catalog.where((p) => p.category == _selectedCategory).toList();
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Right Pane (~58% in RTL): Search + Quick Filters + Dense Product Grid
        Expanded(
          flex: 66,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            onChanged: (v) => setState(() => _searchQuery = v),
                            onSubmitted: (v) => _handleSearchSubmit(state, v),
                            decoration: InputDecoration(
                              hintText: 'امسح الباركود USB أو ابحث باسم المادة (F2)...',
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
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: () => _openQuickAddProduct(state, rawInput: _searchQuery),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('مادة سريعة'),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: state.isPosMuted ? 'تشغيل صوت الكاشير' : 'كتم صوت الكاشير',
                          onPressed: () => _handleTogglePosMute(state),
                          icon: Icon(state.isPosMuted ? Icons.volume_off : Icons.volume_up),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: Text('الكل (${state.products.length})'),
                      selected: _desktopFilter == 'all' && _selectedCategory == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() {
                        _desktopFilter = 'all';
                        _selectedCategory = null;
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('الأكثر مبيعاً'),
                      selected: _desktopFilter == 'top',
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _desktopFilter = 'top'),
                    ),
                    ChoiceChip(
                      label: const Text('المتوفر فقط'),
                      selected: _desktopFilter == 'in_stock',
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _desktopFilter = 'in_stock'),
                    ),
                    if (categories.isNotEmpty) ...[
                      Container(
                        width: 1,
                        height: 22,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        color: theme.dividerColor,
                      ),
                      ...categories.map((cat) {
                        final selected = _selectedCategory == cat;
                        final count = categoryCounts[cat] ?? 0;
                        return ChoiceChip(
                          label: Text('$cat ($count)'),
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() {
                            _selectedCategory = selected ? null : cat;
                          }),
                        );
                      }),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: catalog.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text('لا توجد مواد مطابقة'),
                              if (_searchQuery.trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () => _openQuickAddProduct(state, rawInput: _searchQuery),
                                  icon: const Icon(Icons.add_circle_outline),
                                  label: Text('إضافة «${_searchQuery.trim()}» كمادة جديدة'),
                                ),
                              ],
                            ],
                          ),
                        )
                      : GridView.builder(
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 215,
                            mainAxisExtent: 118,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                          itemCount: catalog.length,
                          itemBuilder: (ctx, i) {
                            final prod = catalog[i];
                            final syp = getProductSypPrice(prod, state.settings.exchangeRate);
                            final isLow = prod.quantity <= prod.minStock;
                            return Card(
                              margin: EdgeInsets.zero,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _addProductToCart(state, prod),
                                child: Padding(
                                  padding: const EdgeInsets.all(11),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (prod.category.trim().isNotEmpty) ...[
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.categoryPillBg(context),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            prod.category,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.categoryPillText(context),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 5),
                                      ],
                                      Text(
                                        prod.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                      ),
                                      const Spacer(),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              formatSyp(syp, currency: state.settings.currency),
                                              style: TextStyle(
                                                color: AppTheme.priceColor(context),
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Text(
                                            '${prod.quantity}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: isLow ? Colors.red.shade700 : theme.colorScheme.outline,
                                              fontWeight: isLow ? FontWeight.bold : FontWeight.normal,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
        const VerticalDivider(width: 1, thickness: 1),
        // Left Pane (~42% in RTL): Live Invoice Cart & Checkout
        Expanded(
          flex: 34,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 12),
            child: Card(
              margin: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'سلة الفاتورة (${_cart.length})',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (state.heldCarts.isNotEmpty)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.amber.shade800,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _openHeldCartsSheet(state),
                            icon: const Icon(Icons.pause_circle_filled_outlined, size: 17),
                            label: Text('معلّقة (${state.heldCarts.length})'),
                          ),
                        if (_cart.isNotEmpty)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => _holdCurrentCart(state),
                            icon: const Icon(Icons.pause_circle_outline, size: 17),
                            label: const Text('تعليق'),
                          ),
                        if (_cart.isNotEmpty)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: _handleEscKey,
                            icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                            label: const Text('تفريغ'),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: _cart.isEmpty
                        ? const Center(
                            child: Text(
                              'السلة فارغة — امسح باركود أو اختر مادة من اليمين',
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            itemCount: _cart.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (ctx, i) {
                              final item = _cart[i];
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.name,
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          InkWell(
                                            onTap: () => _openEditCartItemPriceDialog(state, item),
                                            borderRadius: BorderRadius.circular(6),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  formatSyp(item.unitPriceSyp, currency: state.settings.currency),
                                                  style: TextStyle(fontSize: 11, color: theme.colorScheme.primary, fontWeight: FontWeight.w600),
                                                ),
                                                const SizedBox(width: 3),
                                                Icon(Icons.edit_outlined, size: 11, color: theme.colorScheme.primary),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      icon: const Icon(Icons.remove_circle_outline, size: 19),
                                      onPressed: () {
                                        setState(() {
                                          _cart = updateCartItemQty(_cart, item.productId, item.qty - 1);
                                        });
                                      },
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 4),
                                      child: Text(
                                        '${item.qty}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                      ),
                                    ),
                                    IconButton(
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                      icon: const Icon(Icons.add_circle_outline, size: 19),
                                      onPressed: () {
                                        setState(() {
                                          _cart = updateCartItemQty(_cart, item.productId, item.qty + 1);
                                        });
                                      },
                                    ),
                                    SizedBox(
                                      width: 72,
                                      child: Text(
                                        formatSyp(item.lineTotalSyp, currency: state.settings.currency),
                                        textAlign: TextAlign.end,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<String>(
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                          ),
                          segments: const [
                            ButtonSegment(
                              value: 'cash',
                              label: Text('نقدي', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                            ButtonSegment(
                              value: 'credit',
                              label: Text('آجل (F4)', maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                          selected: {_paymentMethod},
                          onSelectionChanged: (sel) => setState(() => _paymentMethod = sel.first),
                        ),
                        if (_paymentMethod == 'credit') ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: state.customers.any((c) => c.id == _selectedCustomerId)
                                      ? _selectedCustomerId
                                      : null,
                                  decoration: const InputDecoration(
                                    labelText: 'اختر الزبون',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: state.customers
                                      .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                                      .toList(),
                                  onChanged: (v) => setState(() => _selectedCustomerId = v),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                tooltip: 'إضافة زبون جديد',
                                onPressed: () => _openQuickCustomerDialog(state),
                                icon: const Icon(Icons.person_add_alt_1),
                              ),
                            ],
                          ),
                        ] else ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _paidController,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: _customSaleAmountMode
                                  ? 'المبلغ المدفوع النهائي (ل.س)'
                                  : 'المبلغ المدفوع (اختياري)',
                              border: const OutlineInputBorder(),
                              isDense: true,
                              suffixText: (!_customSaleAmountMode && totals.changeSyp > 0)
                                  ? 'الباقي: ${formatSyp(totals.changeSyp)}'
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FilterChip(
                              visualDensity: VisualDensity.compact,
                              label: const Text(
                                'اعتماد المدفوع كسعر بيع نهائي',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              selected: _customSaleAmountMode,
                              onSelected: (v) => setState(() => _customSaleAmountMode = v),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          decoration: BoxDecoration(
                            color: AppTheme.totalBoxColor(context),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: theme.dividerColor),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Text('الإجمالي:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: Text(
                                        formatSyp(totals.totalSyp, currency: state.settings.currency),
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.priceColor(context),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (profitSummary.coveredItems > 0) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Text(
                                      'الربح من الفاتورة:',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: theme.colorScheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${profitSummary.estimatedProfitSyp >= 0 ? '+' : ''}${formatSyp(profitSummary.estimatedProfitSyp, currency: state.settings.currency)}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: profitSummary.estimatedProfitSyp >= 0
                                            ? AppTheme.priceColor(context)
                                            : Colors.red.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: _cart.isEmpty ? null : () => _checkout(state),
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('إتمام البيع (F9)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPosView(BuildContext context, AppState state) {
    final matches = _searchQuery.trim().isEmpty
        ? const <Product>[]
        : searchProducts(state.products, _searchQuery).take(6).toList();
    final topSellers = state.getTopSellingProducts(limit: 8);
    final customTotal = _resolveCustomTotalSyp();
    final totals = calculateCartTotals(
      _cart,
      rawPaidSyp: _paidController.text,
      paymentMethod: _paymentMethod,
      customTotalSyp: customTotal,
    );
    final profitSummary = calculateCartCostAndProfit(
      _cart,
      finalAmountSyp: totals.totalSyp,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onSubmitted: (v) => _handleSearchSubmit(state, v),
                  decoration: InputDecoration(
                    hintText: 'امسح الباركود أو ابحث باسم المادة...',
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
                          onPressed: () => _scanCameraBarcode(state),
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          label: const Text('كاميرا'),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (PlatformCapabilities.current.supportsVoiceInput) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          style: _isListening
                              ? OutlinedButton.styleFrom(foregroundColor: Colors.red)
                              : null,
                          onPressed: () => _listenArabicVoice(state),
                          icon: Icon(_isListening ? Icons.mic : Icons.mic_none, size: 18),
                          label: Text(_isListening ? 'إيقاف' : 'صوت'),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    FilledButton.tonal(
                      onPressed: () => _openQuickAddProduct(state, rawInput: _searchQuery),
                      child: const Icon(Icons.add, size: 20),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: state.isPosMuted ? 'تشغيل صوت الكاشير' : 'كتم صوت الكاشير',
                      onPressed: () => _handleTogglePosMute(state),
                      icon: Icon(state.isPosMuted ? Icons.volume_off : Icons.volume_up),
                    ),
                  ],
                ),
                if (matches.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ...matches.map((p) {
                    final syp = getProductSypPrice(p, state.settings.exchangeRate);
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('الكمية: ${p.quantity}'),
                      trailing: Text(
                        formatSyp(syp, currency: state.settings.currency),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onTap: () => _addProductToCart(state, p),
                    );
                  }),
                ] else if (_searchQuery.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _openQuickAddProduct(state, rawInput: _searchQuery),
                    icon: const Icon(Icons.add_circle_outline),
                    label: Text('إضافة «$_searchQuery» كمادة جديدة'),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (topSellers.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: topSellers.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (ctx, i) {
                final p = topSellers[i];
                final syp = getProductSypPrice(p, state.settings.exchangeRate);
                return ActionChip(
                  label: Text('${p.name} • ${formatIntWithCommas(syp)}'),
                  onPressed: () => _addProductToCart(state, p),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'سلة الفاتورة (${_cart.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    if (state.heldCarts.isNotEmpty)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.amber.shade800,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _openHeldCartsSheet(state),
                        icon: const Icon(Icons.pause_circle_filled_outlined, size: 16),
                        label: Text('معلّقة (${state.heldCarts.length})'),
                      ),
                    if (_cart.isNotEmpty)
                      TextButton(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => _holdCurrentCart(state),
                        child: const Text('تعليق'),
                      ),
                    if (_cart.isNotEmpty)
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.red.shade600,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => setState(() => _cart = const []),
                        child: const Text('تفريغ'),
                      ),
                  ],
                ),
                if (_cart.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'السلة فارغة — امسح باركود أو اختر مادة من الأعلى',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._cart.map((item) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                InkWell(
                                  onTap: () => _openEditCartItemPriceDialog(state, item),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${formatSyp(item.unitPriceSyp, currency: state.settings.currency)} × ${item.qty} = ${formatSyp(item.lineTotalSyp, currency: state.settings.currency)}',
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: Theme.of(context).colorScheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.edit_outlined,
                                        size: 13,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(
                              () => _cart = updateCartItemQty(_cart, item.productId, item.qty - 1),
                            ),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                          Text('${item.qty}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(
                              () => _cart = updateCartItemQty(_cart, item.productId, item.qty + 1),
                            ),
                            icon: const Icon(Icons.add_circle_outline),
                          ),
                        ],
                      ),
                    );
                  }),
                if (_cart.isNotEmpty) ...[
                  const Divider(height: 20),
                  Row(
                    children: [
                      const Text('الإجمالي:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      Text(
                        formatSyp(totals.totalSyp, currency: state.settings.currency),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'cash', label: Text('نقداً')),
                      ButtonSegment(value: 'credit', label: Text('على الحساب (دين)')),
                    ],
                    selected: {_paymentMethod},
                    onSelectionChanged: (sel) => setState(() => _paymentMethod = sel.first),
                  ),
                  const SizedBox(height: 12),
                  if (_paymentMethod == 'credit') ...[
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: state.customers.any((c) => c.id == _selectedCustomerId)
                                ? _selectedCustomerId
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'اختر الزبون *',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: state.customers
                                .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                                .toList(),
                            onChanged: (v) => setState(() => _selectedCustomerId = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () => _openQuickCustomerDialog(state),
                          child: const Text('+ زبون'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: _paidController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: _paymentMethod == 'credit'
                          ? 'دفعة نقدية الآن (اختياري)'
                          : 'المبلغ المدفوع (ل.س)',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (_paymentMethod == 'cash') ...[
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text(
                          'اعتماد المدفوع كسعر بيع نهائي',
                          style: TextStyle(fontSize: 12),
                        ),
                        selected: _customSaleAmountMode,
                        onSelected: (v) => setState(() => _customSaleAmountMode = v),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: const Text('بالضبط'),
                          onPressed: () => _applyCashChip(null, exact: true, totalSyp: totals.totalSyp),
                        ),
                        ActionChip(
                          label: const Text('+5,000'),
                          onPressed: () => _applyCashChip(5000, totalSyp: totals.totalSyp),
                        ),
                        ActionChip(
                          label: const Text('+10,000'),
                          onPressed: () => _applyCashChip(10000, totalSyp: totals.totalSyp),
                        ),
                        ActionChip(
                          label: const Text('+25,000'),
                          onPressed: () => _applyCashChip(25000, totalSyp: totals.totalSyp),
                        ),
                        ActionChip(
                          label: const Text('+50,000'),
                          onPressed: () => _applyCashChip(50000, totalSyp: totals.totalSyp),
                        ),
                        ActionChip(
                          label: const Text('مسح'),
                          onPressed: () => _applyCashChip(null, clear: true, totalSyp: totals.totalSyp),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (_paymentMethod == 'cash' && totals.shortfallSyp > 0)
                    Text(
                      'عجز نقدي: ينقص ${formatSyp(totals.shortfallSyp)}',
                      style: TextStyle(color: Colors.red.shade600, fontWeight: FontWeight.bold),
                    )
                  else if (_paymentMethod == 'cash' && totals.changeSyp > 0)
                    Text(
                      'الباقي للزبون: ${formatSyp(totals.changeSyp)}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  else if (_paymentMethod == 'credit')
                    Text(
                      'يُسجّل ديناً على الزبون: ${formatSyp(totals.debtAmountSyp)}',
                      style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.bold),
                    ),
                  if (profitSummary.coveredItems > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Text('الربح من هذه الفاتورة:', style: TextStyle(fontWeight: FontWeight.w600)),
                        const Spacer(),
                        Text(
                          '${profitSummary.estimatedProfitSyp >= 0 ? '+' : ''}${formatSyp(profitSummary.estimatedProfitSyp, currency: state.settings.currency)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: profitSummary.estimatedProfitSyp >= 0
                                ? AppTheme.priceColor(context)
                                : Colors.red.shade600,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    onPressed: () => _checkout(state),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('إتمام البيع', style: TextStyle(fontSize: 16)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTodayInvoicesView(BuildContext context, AppState state, List<Sale> todaySales) {
    final activeToday = todaySales.where((s) => !s.isVoided).toList();
    final total = activeToday.fold<int>(0, (sum, s) => sum + s.totalSyp);
    final credit = activeToday.fold<int>(
      0,
      (sum, s) => sum + (s.paymentMethod == 'credit' ? s.debtAmountSyp : 0),
    );
    final cash = total - credit;

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                Chip(label: Text('الإجمالي: ${formatSyp(total)}')),
                Chip(label: Text('نقدي: ${formatSyp(cash)}')),
                Chip(label: Text('آجل: ${formatSyp(credit)}')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (todaySales.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('لا توجد فواتير مسجلة اليوم بعد.', textAlign: TextAlign.center),
          )
        else
          ...todaySales.map((sale) {
            final timeStr = sale.createdAt.length >= 16 ? sale.createdAt.substring(11, 16) : '';
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ExpansionTile(
                title: Row(
                  children: [
                    Text(
                      formatSyp(sale.totalSyp),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        decoration: sale.isVoided ? TextDecoration.lineThrough : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (sale.isVoided)
                      const Chip(label: Text('ملغاة', style: TextStyle(fontSize: 11)))
                    else if (sale.paymentMethod == 'credit')
                      Chip(
                        label: Text(
                          'دين: ${sale.customerName}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
                subtitle: Text('$timeStr • الموظف: ${sale.workerName} • ${sale.items.length} مواد'),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...sale.items.map(
                          (item) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Expanded(child: Text('${item.name} (${item.qty})')),
                                Text(formatSyp(item.lineTotalSyp)),
                              ],
                            ),
                          ),
                        ),
                        if (!sale.isVoided) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
                              onPressed: () async {
                                final authorized = await ensureOwnerUnlocked(
                                  context,
                                  state,
                                  reason: 'أدخل الرمز السري لصاحب المحل لإلغاء الفاتورة',
                                );
                                if (!authorized || !context.mounted) return;
                                final ok = await showArabicConfirmDialog(
                                  context,
                                  title: 'إلغاء الفاتورة',
                                  message: 'سيتم إلغاء الفاتورة وإعادة الكميات للمخزون وحذف الدين المرتبط بها.',
                                  confirmLabel: 'إلغاء الفاتورة',
                                  isDestructive: true,
                                );
                                if (ok) {
                                  await state.voidSale(sale.id);
                                  _showSnack('تم إلغاء الفاتورة وإعادة المخزون');
                                }
                              },
                              icon: const Icon(Icons.undo, size: 18),
                              label: const Text('إلغاء الفاتورة'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}
