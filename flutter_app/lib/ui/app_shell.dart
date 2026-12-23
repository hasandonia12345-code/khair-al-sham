import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../domain/pricing.dart';
import 'screens/products_screen.dart';
import 'screens/sales_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  bool _rateExpanded = false;

  Future<void> _showShiftDialog(BuildContext context, AppState state) async {
    final active = state.activeShift;
    final summary = state.getActiveShiftSummary();
    final controller = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text(active == null ? 'فتح وردية جديدة' : 'ملخص الوردية الحالية'),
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
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الموظف: ${active.workerName}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text('عدد الفواتير: ${summary.invoiceCount}'),
                    Text('إجمالي المبيعات: ${formatSyp(summary.totalSyp)}'),
                    Text('نقدي: ${formatSyp(summary.cashSyp)}'),
                    Text('آجل (دين): ${formatSyp(summary.creditSyp)}'),
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق النافذة'),
            ),
            if (active == null)
              FilledButton(
                onPressed: () async {
                  final name = controller.text.trim();
                  if (name.isEmpty) return;
                  await state.openShift(name);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('فتح الوردية'),
              )
            else
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                onPressed: () async {
                  await state.closeActiveShift();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: const Text('إنهاء الوردية'),
              ),
          ],
        );
      },
    );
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

  Widget _buildPlaceholderTab(
    BuildContext context,
    AppState state, {
    required IconData icon,
    required String title,
    required String desc,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 12),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(desc, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    Chip(label: Text('المواد: ${state.products.length}')),
                    Chip(label: Text('الفواتير: ${state.sales.length}')),
                    Chip(label: Text('الزبائن: ${state.customers.length}')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final activeShift = state.activeShift;
    final badgeCount = state.shortagesBadgeCount;
    final isDark = state.themeMode == ThemeMode.dark;

    Widget bodyContent;
    switch (_selectedIndex) {
      case 0:
        bodyContent = const SalesScreen();
        break;
      case 1:
        bodyContent = const ProductsScreen();
        break;
      case 2:
        bodyContent = _buildPlaceholderTab(
          context,
          state,
          icon: Icons.warning_amber_outlined,
          title: 'النواقص والجرد',
          desc: 'المرحلة 3: تنبيهات النواقص التلقائية والجرد السريع',
        );
        break;
      case 3:
        bodyContent = _buildPlaceholderTab(
          context,
          state,
          icon: Icons.menu_book_outlined,
          title: 'دفتر الديون',
          desc: 'المرحلة 3: حسابات الزبائن والدفعات',
        );
        break;
      default:
        bodyContent = _buildPlaceholderTab(
          context,
          state,
          icon: Icons.bar_chart_outlined,
          title: 'البيانات والتقارير',
          desc: 'المرحلة 3: تقارير الأرباح، Excel، والنسخ الاحتياطي JSON',
        );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('خير الشام', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('نسخة أندرويد — بدون إنترنت', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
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
              label: Text(
                activeShift == null ? 'فتح وردية' : 'الوردية: ${activeShift.workerName} ▾',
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
          Expanded(child: bodyContent),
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
