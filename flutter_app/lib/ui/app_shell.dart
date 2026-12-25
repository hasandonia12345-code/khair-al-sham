import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../domain/pricing.dart';
import '../services/platform_capabilities.dart';
import '../services/voice_service.dart';
import '../theme/app_theme.dart';
import 'widgets/shift_details_dialog.dart';
import 'screens/data_reports_screen.dart';
import 'screens/debts_screen.dart';
import 'screens/products_screen.dart';
import 'screens/sales_screen.dart';
import 'screens/shortages_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  bool _rateExpanded = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    if (PlatformCapabilities.current.supportsVoiceInput) {
      unawaited(ArabicVoiceService.instance.warmUp());
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    super.dispose();
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final kb = HardwareKeyboard.instance;
    if (!kb.isAltPressed || kb.isControlPressed || kb.isMetaPressed) {
      return false;
    }

    int? target;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      target = 0;
    } else if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) {
      target = 1;
    } else if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) {
      target = 2;
    } else if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) {
      target = 3;
    } else if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) {
      target = 4;
    }

    if (target == null) return false;
    final nextIndex = target;
    if (_selectedIndex != nextIndex) {
      setState(() => _selectedIndex = nextIndex);
    }
    return true;
  }

  Future<void> _showShiftDialog(BuildContext context, AppState state) async {
    final active = state.activeShift;
    final summary = state.getActiveShiftSummary();
    final controller = TextEditingController();
    final countedCashCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dCtx, setDState) {
            final parsedCounted = parseNumber(countedCashCtrl.text)?.round();
            final liveDiff = parsedCounted != null ? (parsedCounted - summary.cashSyp) : null;

            return AlertDialog(
              title: Text(active == null ? 'فتح وردية جديدة' : 'ملخص وجرد الوردية الحالية'),
              content: active == null
                  ? TextField(
                      controller: controller,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'اسم الموظف',
                        hintText: 'مثال: أحمد',
                        border: OutlineInputBorder(),
                      ),
                    )
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Text('الموظف: ', style: TextStyle(fontWeight: FontWeight.bold)),
                              Text(
                                active.workerName,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.workerColor(dCtx),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text('عدد الفواتير: ${summary.invoiceCount}'),
                          Text('إجمالي المبيعات: ${formatSyp(summary.totalSyp, currency: state.settings.currency)}'),
                          Text(
                            'النقدي المتوقع في الصندوق: ${formatSyp(summary.cashSyp, currency: state.settings.currency)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.priceColor(dCtx),
                            ),
                          ),
                          Text('آجل (دين): ${formatSyp(summary.creditSyp, currency: state.settings.currency)}'),
                          const Divider(height: 20),
                          const Text(
                            'جرد الصندوق عند الإغلاق (اختياري)',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: countedCashCtrl,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setDState(() {}),
                                  decoration: InputDecoration(
                                    labelText: 'المبلغ الفعلي في الدرج (${state.settings.currency})',
                                    hintText: '${summary.cashSyp}',
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                onPressed: () {
                                  countedCashCtrl.text = summary.cashSyp.toString();
                                  setDState(() {});
                                },
                                child: const Text('مطابق'),
                              ),
                            ],
                          ),
                          if (liveDiff != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: liveDiff == 0
                                    ? Colors.green.withValues(alpha: 0.14)
                                    : liveDiff > 0
                                        ? Colors.teal.withValues(alpha: 0.14)
                                        : Colors.red.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                liveDiff == 0
                                    ? 'الصندوق مطابق تماماً ✓'
                                    : liveDiff > 0
                                        ? 'زيادة في الصندوق: +${formatSyp(liveDiff, currency: state.settings.currency)}'
                                        : 'عجز في الصندوق: -${formatSyp(liveDiff.abs(), currency: state.settings.currency)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: liveDiff == 0
                                      ? Colors.green.shade700
                                      : liveDiff > 0
                                          ? Colors.teal.shade700
                                          : Colors.red.shade700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dCtx).pop(),
                  child: const Text('إغلاق النافذة'),
                ),
                if (active == null)
                  FilledButton(
                    onPressed: () async {
                      final name = controller.text.trim();
                      if (name.isEmpty) return;
                      await state.openShift(name);
                      if (dCtx.mounted) Navigator.of(dCtx).pop();
                    },
                    child: const Text('فتح الوردية'),
                  )
                else ...[
                  TextButton.icon(
                    onPressed: () async {
                      final details = state.getShiftDetails(active.id);
                      if (dCtx.mounted) Navigator.of(dCtx).pop();
                      if (context.mounted) {
                        await showShiftDetailsDialog(
                          context,
                          details: details,
                          currency: state.settings.currency,
                        );
                      }
                    },
                    icon: const Icon(Icons.receipt_long_outlined, size: 18),
                    label: const Text('الفواتير'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                    onPressed: () async {
                      final counted = parseNumber(countedCashCtrl.text)?.round();
                      final closed = await state.closeActiveShift(countedCashSyp: counted);
                      String? backupNotice;
                      var backupIsError = false;
                      if (state.autoBackupEnabled && state.autoBackupDir != null) {
                        if (state.lastAutoBackupError != null) {
                          backupNotice = 'تنبيه النسخ الاحتياطي: ${state.lastAutoBackupError}';
                          backupIsError = true;
                        } else if (state.lastAutoBackupPath != null) {
                          backupNotice = 'تم تحديث النسخة الاحتياطية اليومية تلقائياً ✓';
                        }
                      }
                      if (dCtx.mounted) Navigator.of(dCtx).pop();
                      if (closed != null && context.mounted) {
                        final details = state.getShiftDetails(closed.id);
                        await showShiftDetailsDialog(
                          context,
                          details: details,
                          currency: state.settings.currency,
                          title: 'تم إغلاق الوردية — تقرير المبيعات',
                          autoBackupNotice: backupNotice,
                          autoBackupIsError: backupIsError,
                        );
                      }
                    },
                    child: const Text('إنهاء الوردية'),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
      countedCashCtrl.dispose();
    });
  }

  Future<void> _showRateDialog(BuildContext context, AppState state) async {
    final controller = TextEditingController(
      text: state.settings.exchangeRate.round().toString(),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحديث سعر صرف الدولار'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'سعر 1 دولار بالليرة السورية',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () async {
              final parsed = parseNumber(controller.text);
              if (parsed == null || parsed <= 0) return;
              await state.updateExchangeRate(parsed);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveScreen() {
    switch (_selectedIndex) {
      case 0:
        return const SalesScreen();
      case 1:
        return const ProductsScreen();
      case 2:
        return const ShortagesScreen();
      case 3:
        return const DebtsScreen();
      default:
        return const DataReportsScreen();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final activeShift = state.activeShift;
    final badgeCount = state.shortagesBadgeCount;
    final isDark = state.themeMode == ThemeMode.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (isDesktopLayout(constraints.maxWidth)) {
          return _buildDesktopShell(
            context: context,
            state: state,
            activeShift: activeShift,
            badgeCount: badgeCount,
            isDark: isDark,
            extendedRail: constraints.maxWidth >= 1180,
          );
        }
        return _buildMobileShell(
          context: context,
          state: state,
          activeShift: activeShift,
          badgeCount: badgeCount,
          isDark: isDark,
        );
      },
    );
  }

  Widget _buildDesktopShell({
    required BuildContext context,
    required AppState state,
    required dynamic activeShift,
    required int badgeCount,
    required bool isDark,
    required bool extendedRail,
  }) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 56,
        title: const Text(
          'خير الشام',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.10),
                side: const BorderSide(color: Colors.white24),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(horizontal: 13),
              ),
              onPressed: () => _showRateDialog(context, state),
              icon: const Icon(Icons.currency_exchange, size: 16),
              label: Text(
                '1\$ = ${formatSyp(state.settings.exchangeRate.round(), currency: state.settings.currency)}',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.10),
                side: const BorderSide(color: Colors.white24),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(horizontal: 13),
              ),
              onPressed: () => _showShiftDialog(context, state),
              icon: const Icon(Icons.person_outline, size: 16),
              label: activeShift == null
                  ? const Text('فتح وردية', style: TextStyle(fontSize: 13))
                  : Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'الوردية: '),
                          TextSpan(
                            text: activeShift.workerName,
                            style: const TextStyle(
                              color: AppTheme.darkWorkerColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const TextSpan(text: ' ▾'),
                        ],
                      ),
                      style: const TextStyle(fontSize: 13),
                    ),
            ),
          ),
          IconButton(
            tooltip: isDark ? 'الوضع النهاري' : 'الوضع الليلي',
            onPressed: state.toggleTheme,
            icon: Icon(isDark ? Icons.wb_sunny_outlined : Icons.nightlight_round),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Row(
        children: [
          NavigationRail(
            extended: extendedRail,
            minExtendedWidth: 200,
            selectedIndex: _selectedIndex,
            onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
            backgroundColor: theme.colorScheme.surface,
            labelType: extendedRail ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            destinations: [
              const NavigationRailDestination(
                icon: Icon(Icons.point_of_sale_outlined),
                selectedIcon: Icon(Icons.point_of_sale),
                label: Text('البيع السريع (Alt+1)'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.inventory_2_outlined),
                selectedIcon: Icon(Icons.inventory_2),
                label: Text('المواد والمخزون (Alt+2)'),
              ),
              NavigationRailDestination(
                icon: Badge(
                  isLabelVisible: badgeCount > 0,
                  label: Text('$badgeCount'),
                  child: const Icon(Icons.warning_amber_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: badgeCount > 0,
                  label: Text('$badgeCount'),
                  child: const Icon(Icons.warning_amber),
                ),
                label: const Text('النواقص والجرد (Alt+3)'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.menu_book_outlined),
                selectedIcon: Icon(Icons.menu_book),
                label: Text('الديون (Alt+4)'),
              ),
              const NavigationRailDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart),
                label: Text('التقارير والبيانات (Alt+5)'),
              ),
            ],
          ),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(child: _buildActiveScreen()),
        ],
      ),
    );
  }

  Widget _buildMobileShell({
    required BuildContext context,
    required AppState state,
    required dynamic activeShift,
    required int badgeCount,
    required bool isDark,
  }) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('خير الشام', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white38),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => _showShiftDialog(context, state),
              icon: const Icon(Icons.person_outline, size: 16),
              label: activeShift == null
                  ? const Text('فتح وردية', style: TextStyle(fontSize: 12))
                  : Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'الوردية: '),
                          TextSpan(
                            text: activeShift.workerName,
                            style: const TextStyle(
                              color: AppTheme.darkWorkerColor,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const TextSpan(text: ' ▾'),
                        ],
                      ),
                      style: const TextStyle(fontSize: 12),
                    ),
            ),
          ),
          IconButton(
            tooltip: isDark ? 'الوضع النهاري' : 'الوضع الليلي',
            onPressed: state.toggleTheme,
            icon: Icon(isDark ? Icons.wb_sunny_outlined : Icons.nightlight_round),
          ),
        ],
      ),
      body: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _rateExpanded = !_rateExpanded),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Row(
                children: [
                  const Icon(Icons.currency_exchange, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    '1\$ = ${formatSyp(state.settings.exchangeRate.round(), currency: state.settings.currency)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  if (_rateExpanded)
                    TextButton(
                      onPressed: () => _showRateDialog(context, state),
                      child: const Text('تعديل السعر'),
                    ),
                  Icon(_rateExpanded ? Icons.expand_less : Icons.expand_more, size: 20),
                ],
              ),
            ),
          ),
          Expanded(child: _buildActiveScreen()),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'البيع'),
          const NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'المواد'),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: badgeCount > 0,
              label: Text('$badgeCount'),
              child: const Icon(Icons.warning_amber_outlined),
            ),
            label: 'النواقص',
          ),
          const NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'الديون'),
          const NavigationDestination(icon: Icon(Icons.bar_chart_outlined), label: 'البيانات'),
        ],
      ),
    );
  }
}
