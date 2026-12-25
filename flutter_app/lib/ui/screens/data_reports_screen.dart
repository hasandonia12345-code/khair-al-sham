import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/app_state.dart';
import '../../domain/import_parser.dart';
import '../../domain/pricing.dart';
import '../../domain/reports_logic.dart';
import '../../services/update_service.dart';
import '../../theme/app_theme.dart';
import '../widgets/compact_snack.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/owner_pin_dialog.dart';
import '../widgets/shift_details_dialog.dart';

class DataReportsScreen extends StatefulWidget {
  const DataReportsScreen({super.key});

  @override
  State<DataReportsScreen> createState() => _DataReportsScreenState();
}

class _DataReportsScreenState extends State<DataReportsScreen> {
  int _subTab = 0; // 0 = Reports & Profits, 1 = Backups & Updates
  String _period = 'today';
  bool _busy = false;
  ImportResult? _lastImportResult;

  String _currentVersionLabel = 'الإصدار 1.0.0';
  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;
  double _downloadProgress = 0.0;
  AppUpdateInfo? _updateInfo;

  @override
  void initState() {
    super.initState();
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    final info = await AppUpdateService.instance.getCurrentPackageVersion();
    if (!mounted) return;
    setState(() {
      _currentVersionLabel = 'الإصدار ${info.version}';
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showCompactSnackBar(context, msg, isError: isError);
  }

  String _friendlyFolderName(String? fullPath) {
    if (fullPath == null || fullPath.trim().isEmpty) {
      return 'لم يتم اختيار مجلد أو فلاشة بعد';
    }
    final normalized = fullPath.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (normalized.isEmpty) return fullPath;
    final parts = normalized.split('/');
    final last = parts.last.trim();
    if (last.isEmpty) return fullPath;
    return 'المجلد المختار: $last';
  }

  Future<void> _checkForAppUpdate() async {
    setState(() {
      _checkingUpdate = true;
      _updateInfo = null;
    });
    try {
      final info = await AppUpdateService.instance.checkForUpdate();
      if (!mounted) return;
      setState(() => _updateInfo = info);
      if (info.hasUpdate) {
        _showSnack('يتوفر تحديث جديد للبرنامج ✓');
      } else {
        _showSnack('لديك أحدث إصدار من التطبيق حالياً ✓');
      }
    } catch (_) {
      _showSnack('تعذّر التحقق من التحديثات — تأكد من اتصال الإنترنت', isError: true);
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _downloadAndInstallUpdate(AppUpdateInfo info) async {
    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = 0.0;
    });
    try {
      final err = await AppUpdateService.instance.downloadAndInstall(
        info.downloadUrl,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
      if (err != null) {
        _showSnack(err, isError: true);
      }
    } catch (_) {
      _showSnack('تعذّر تحميل التحديث — يرجى المحاولة مرة أخرى', isError: true);
    } finally {
      if (mounted) setState(() => _downloadingUpdate = false);
    }
  }

  Future<void> _exportBackup(AppState state) async {
    setState(() => _busy = true);
    try {
      final jsonText = state.exportBackupJson();
      final bytes = Uint8List.fromList(utf8.encode(jsonText));
      final now = DateTime.now();
      final stamp =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final saved = await FilePicker.saveFile(
        dialogTitle: 'حفظ النسخة الاحتياطية',
        fileName: 'khair-al-sham-backup-$stamp.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes,
      );
      if (saved != null) {
        _showSnack('تم حفظ النسخة الاحتياطية بنجاح ✓');
      }
    } catch (_) {
      _showSnack('تعذّر حفظ النسخة الاحتياطية', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mergeProductsFromBackup(AppState state) async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);

      var overwriteStock = false;
      final preview = state.previewProductsMergeFromJson(text, overwriteStock: false);

      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: const Text('دمج المواد من نسخة سابقة'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الملف: ${picked.name}'),
                  const SizedBox(height: 8),
                  Text('• مواد جديدة ستُضاف: ${preview.toAdd.length}'),
                  Text('• مواد موجودة ستُحدّث: ${preview.toUpdate.length}'),
                  Text('• مواد بدون تغيير: ${preview.unchangedCount}'),
                  const SizedBox(height: 8),
                  const Text(
                    'لن يتم مسح أي فاتورة أو دين أو وردية على هذا الجهاز.',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: overwriteStock,
                    onChanged: (val) => setDlgState(() => overwriteStock = val ?? false),
                    title: const Text(
                      'تحديث كميات المخزون أيضاً من الملف',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      'افتراضياً تُحفظ كميات مخزون هذا الجهاز كما هي.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('تنفيذ الدمج'),
                ),
              ],
            );
          },
        ),
      );
      if (confirmed != true) return;

      final result = await state.mergeProductsFromJson(
        text,
        overwriteStock: overwriteStock,
      );
      _showSnack(
        'تم دمج المواد ✓ (أُضيف ${result.toAdd.length}، حُدّث ${result.toUpdate.length})',
      );
    } catch (_) {
      _showSnack('تعذّر قراءة ملف النسخة الاحتياطية', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreBackup(AppState state) async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);

      if (!mounted) return;
      final confirmed = await showArabicConfirmDialog(
        context,
        title: 'استعادة النسخة الاحتياطية',
        message: 'سيتم استبدال جميع البيانات الحالية ببيانات ملف «${picked.name}». هل تريد المتابعة؟',
        confirmLabel: 'استعادة البيانات',
        isDestructive: true,
      );
      if (!confirmed) return;

      final bundle = await state.restoreFromBackupJson(text);
      _showSnack(
        'تمت الاستعادة ✓ (${bundle.products.length} مادة، ${bundle.sales.length} فاتورة، ${bundle.customers.length} زبون)',
      );
    } catch (_) {
      _showSnack('ملف النسخة الاحتياطية غير صالح', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importExcelOrCsv(AppState state) async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final lowerName = picked.name.toLowerCase();
      final rows = lowerName.endsWith('.xlsx')
          ? parseXlsxRows(bytes)
          : parseCsvRows(utf8.decode(bytes, allowMalformed: true));

      final result = await state.importProductsBatch(rows);
      if (mounted) {
        setState(() => _lastImportResult = result);
      }
      _showSnack(
        'تم الاستيراد ✓ (جديد: ${result.createdCount}، محدّث: ${result.updatedCount})',
      );
    } catch (_) {
      _showSnack('تعذّر استيراد الملف — تأكد من صحة صيغة الجدول', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<int>(
                    segments: const [
                      ButtonSegment(
                        value: 0,
                        icon: Icon(Icons.bar_chart_rounded, size: 18),
                        label: Text('التقارير والأرباح'),
                      ),
                      ButtonSegment(
                        value: 1,
                        icon: Icon(Icons.backup_outlined, size: 18),
                        label: Text('النسخ والتحديثات'),
                      ),
                    ],
                    selected: {_subTab},
                    onSelectionChanged: (sel) => setState(() => _subTab = sel.first),
                  ),
                ),
              ),
            ),
            Expanded(
              child: _subTab == 0
                  ? _buildReportsView(context, state)
                  : _buildBackupUpdatesView(context, state),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportsView(BuildContext context, AppState state) {
    if (state.isOwnerLocked) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 48,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'التقارير والأرباح محمية برمز صاحب المحل',
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'أدخل الرمز السري (PIN) لعرض المبيعات والأرباح وتفاصيل الورديات.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => ensureOwnerUnlocked(
                      context,
                      state,
                      reason: 'أدخل الرمز السري لعرض التقارير والأرباح',
                    ),
                    icon: const Icon(Icons.lock_open_outlined),
                    label: const Text('فتح بالرمز السري'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final currency = state.settings.currency;
    final report = buildSalesReport(
      sales: state.sales,
      products: state.products,
      period: _period,
    );

    final totalSales = report.totalSalesSyp;
    final profitMarginPct =
        totalSales > 0 ? ((report.estimatedProfitSyp / totalSales) * 100).round() : 0;
    final cashPct = totalSales > 0 ? ((report.cashSyp / totalSales) * 100).round() : 0;
    final creditPct = totalSales > 0 ? ((report.creditSyp / totalSales) * 100).round() : 0;

    final profitSubtitle = totalSales == 0
        ? 'لا توجد مبيعات في هذه الفترة'
        : (report.totalLines > 0 && report.costCoveredLines < report.totalLines)
            ? 'هامش الربح $profitMarginPct% • ${report.costCoveredLines}/${report.totalLines} بند بسعر شراء'
            : 'هامش الربح $profitMarginPct% من المبيعات';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;

        final kpiSales = _kpiCard(
          context,
          title: 'إجمالي المبيعات',
          value: formatSyp(report.totalSalesSyp, currency: currency),
          subtitle:
              '${report.invoiceCount} فاتورة • متوسط ${formatSyp(report.avgInvoiceSyp, currency: currency)}',
          icon: Icons.point_of_sale_rounded,
          backgroundColor: AppTheme.totalBoxColor(context),
          accentColor: Theme.of(context).colorScheme.primary,
        );

        final kpiProfit = _kpiCard(
          context,
          title: 'الربح التقديري',
          value: formatSyp(report.estimatedProfitSyp, currency: currency),
          subtitle: profitSubtitle,
          icon: Icons.trending_up_rounded,
          backgroundColor: AppTheme.priceColor(context).withValues(alpha: 0.08),
          accentColor: AppTheme.priceColor(context),
        );

        final kpiCash = _kpiCard(
          context,
          title: 'المبيعات النقدية',
          value: formatSyp(report.cashSyp, currency: currency),
          subtitle: totalSales > 0 ? '$cashPct% من إجمالي المبيعات' : 'كاش مباشر',
          icon: Icons.payments_outlined,
          accentColor: AppTheme.priceColor(context),
        );

        final kpiCredit = _kpiCard(
          context,
          title: 'المبيعات الآجلة',
          value: formatSyp(report.creditSyp, currency: currency),
          subtitle: totalSales > 0 ? '$creditPct% على الحساب (دين)' : 'ذمم زبائن',
          icon: Icons.receipt_long_outlined,
          accentColor: report.creditSyp > 0
              ? AppTheme.workerColor(context)
              : Theme.of(context).colorScheme.onSurfaceVariant,
        );

        final topProductsCard = _buildTopProductsCard(context, report, currency);
        final workersCard = _buildWorkersCard(context, report, currency);
        final shiftsCard = _buildShiftsCard(context, state, currency);

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
          children: [
            Align(
              alignment: Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'today', label: Text('اليوم')),
                      ButtonSegment(value: 'week', label: Text('الأسبوع')),
                      ButtonSegment(value: 'month', label: Text('الشهر')),
                      ButtonSegment(value: 'all', label: Text('الكل')),
                    ],
                    selected: {_period},
                    onSelectionChanged: (sel) => setState(() => _period = sel.first),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (isWide)
              Row(
                children: [
                  Expanded(child: kpiSales),
                  const SizedBox(width: 10),
                  Expanded(child: kpiProfit),
                  const SizedBox(width: 10),
                  Expanded(child: kpiCash),
                  const SizedBox(width: 10),
                  Expanded(child: kpiCredit),
                ],
              )
            else ...[
              Row(
                children: [
                  Expanded(child: kpiSales),
                  const SizedBox(width: 8),
                  Expanded(child: kpiProfit),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: kpiCash),
                  const SizedBox(width: 8),
                  Expanded(child: kpiCredit),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: topProductsCard),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        workersCard,
                        const SizedBox(height: 12),
                        shiftsCard,
                      ],
                    ),
                  ),
                ],
              )
            else ...[
              topProductsCard,
              const SizedBox(height: 10),
              workersCard,
              const SizedBox(height: 10),
              shiftsCard,
            ],
          ],
        );
      },
    );
  }

  Widget _kpiCard(
    BuildContext context, {
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    Color? backgroundColor,
  }) {
    final theme = Theme.of(context);
    return Card(
      color: backgroundColor,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: accentColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopProductsCard(BuildContext context, SalesReport report, String currency) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.star_outline_rounded, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'أكثر 10 مواد مبيعاً',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (report.topProducts.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.categoryPillBg(context),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${report.topProducts.length} مادة',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.categoryPillText(context),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (report.topProducts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Text('لا توجد مبيعات في هذه الفترة.', textAlign: TextAlign.center),
              )
            else
              ...report.topProducts.asMap().entries.map((entry) {
                final rank = entry.key + 1;
                final p = entry.value;
                final isTopThree = rank <= 3;
                final qtyLabel = p.qty == p.qty.roundToDouble()
                    ? '${p.qty.round()}'
                    : p.qty.toStringAsFixed(2);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isTopThree
                                  ? theme.colorScheme.primary.withValues(alpha: 0.16)
                                  : theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$rank',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isTopThree
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              p.name,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.categoryPillBg(context),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '×$qtyLabel',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.categoryPillText(context),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatSyp(p.revenueSyp, currency: currency),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.priceColor(context),
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 36,
                            child: Text(
                              '${p.sharePct}%',
                              textAlign: TextAlign.end,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      LinearProgressIndicator(
                        value: (p.sharePct.clamp(0, 100)) / 100.0,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkersCard(BuildContext context, SalesReport report, String currency) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.people_outline_rounded, size: 20, color: AppTheme.workerColor(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'المبيعات حسب الموظف',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (report.workerBreakdown.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('لا توجد بيانات موظفين في هذه الفترة.', textAlign: TextAlign.center),
              )
            else
              ...report.workerBreakdown.map((w) {
                final sharePct = report.totalSalesSyp > 0
                    ? ((w.totalSalesSyp / report.totalSalesSyp) * 100).round()
                    : 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: AppTheme.workerColor(context).withValues(alpha: 0.14),
                        child: Text(
                          w.workerName.isNotEmpty ? w.workerName.characters.first : 'م',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.workerColor(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              w.workerName,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppTheme.workerColor(context),
                              ),
                            ),
                            Text(
                              '${w.invoiceCount} فاتورة • $sharePct%',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        formatSyp(w.totalSalesSyp, currency: currency),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.priceColor(context),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildShiftsCard(BuildContext context, AppState state, String currency) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.history_rounded, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'سجل الورديات وتفاصيل الفواتير',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            if (state.shifts.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                'اضغط على أي وردية لعرض فواتيرها وتفاصيل الصندوق',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 8),
            if (state.shifts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('لا توجد ورديات مسجلة بعد.', textAlign: TextAlign.center),
              )
            else
              ...state.shifts.take(20).map((shift) {
                final details = state.getShiftDetails(shift.id);
                final diff = shift.cashDiffSyp ?? 0;
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    shift.isOpen ? Icons.lock_open_outlined : Icons.lock_outline,
                    color: shift.isOpen ? AppTheme.priceColor(context) : null,
                  ),
                  title: Text(
                    shift.workerName,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.workerColor(context),
                    ),
                  ),
                  subtitle: Builder(
                    builder: (_) {
                      final base =
                          '${shift.isOpen ? 'مفتوحة' : 'مغلقة'} • ${details.activeInvoiceCount} فاتورة';
                      if (shift.countedCashSyp == null) return Text(base);
                      final tag = diff == 0
                          ? 'الصندوق مطابق ✓'
                          : diff > 0
                              ? 'زيادة +${formatSyp(diff, currency: currency)}'
                              : 'عجز -${formatSyp(diff.abs(), currency: currency)}';
                      return Text('$base • $tag');
                    },
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatSyp(details.totalSalesSyp, currency: currency),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.priceColor(context),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_left, size: 18),
                    ],
                  ),
                  onTap: () => showShiftDetailsDialog(
                    context,
                    details: details,
                    currency: currency,
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildBackupUpdatesView(BuildContext context, AppState state) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 860;
        final autoBackupCard = _buildAutoBackupCard(context, state);
        final manualBackupCard = _buildManualBackupCard(context, state);
        final updateCard = _buildUpdateCard(context);
        final hasLicenseCard = state.activeLicense != null || state.deviceCode.isNotEmpty;
        final licenseCard = hasLicenseCard ? _buildLicenseCard(context, state) : null;
        final ownerPinCard = _buildOwnerPinCard(context, state);
        final advancedToolsCard = _buildAdvancedToolsCard(context, state);

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
          children: [
            if (isWide) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: autoBackupCard),
                  const SizedBox(width: 12),
                  Expanded(child: manualBackupCard),
                ],
              ),
              const SizedBox(height: 12),
              if (licenseCard != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: updateCard),
                    const SizedBox(width: 12),
                    Expanded(child: licenseCard),
                  ],
                )
              else
                updateCard,
            ] else ...[
              autoBackupCard,
              const SizedBox(height: 10),
              manualBackupCard,
              const SizedBox(height: 10),
              updateCard,
              if (licenseCard != null) ...[
                const SizedBox(height: 10),
                licenseCard,
              ],
            ],
            const SizedBox(height: 12),
            ownerPinCard,
            const SizedBox(height: 12),
            advancedToolsCard,
          ],
        );
      },
    );
  }

  Widget _buildAutoBackupCard(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.usb_outlined, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'النسخ الاحتياطي التلقائي (فلاشة USB أو مجلد)',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'يحفظ نسخة احتياطية يومية تلقائياً عند فتح البرنامج وعند إغلاق كل وردية.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('تفعيل النسخ التلقائي اليومي'),
              subtitle: Text(
                _friendlyFolderName(state.autoBackupDir),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              value: state.autoBackupEnabled,
              onChanged: state.autoBackupDir == null
                  ? null
                  : (v) async {
                      await state.configureAutoBackup(enabled: v);
                      if (v) {
                        final res = await state.runDailyAutoBackup(force: true);
                        _showSnack(res.message, isError: res.status == AutoBackupStatus.failed);
                      }
                    },
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: _busy
                      ? null
                      : () async {
                          final selectedDir = await FilePicker.getDirectoryPath(
                            dialogTitle: 'اختر مجلد أو فلاشة USB للنسخ الاحتياطي التلقائي',
                          );
                          if (selectedDir == null || selectedDir.trim().isEmpty) return;
                          await state.configureAutoBackup(
                            enabled: true,
                            directoryPath: selectedDir,
                          );
                          final res = await state.runDailyAutoBackup(force: true);
                          _showSnack(res.message, isError: res.status == AutoBackupStatus.failed);
                        },
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('اختيار مجلد / فلاشة USB'),
                ),
                OutlinedButton.icon(
                  onPressed: (_busy || state.autoBackupDir == null)
                      ? null
                      : () async {
                          final res = await state.runDailyAutoBackup(force: true);
                          _showSnack(res.message, isError: res.status == AutoBackupStatus.failed);
                        },
                  icon: const Icon(Icons.backup_outlined, size: 18),
                  label: const Text('نسخ احتياطي الآن'),
                ),
              ],
            ),
            if (state.lastAutoBackupDate != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.check_circle_outline, size: 16, color: AppTheme.priceColor(context)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'آخر نسخة تلقائية محفوظة: ${state.lastAutoBackupDate}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.priceColor(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (state.lastAutoBackupError != null) ...[
              const SizedBox(height: 6),
              Text(
                state.lastAutoBackupError!,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.orange.shade800,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildManualBackupCard(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.save_alt_rounded, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'النسخ الاحتياطي اليدوي والاستعادة',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'احفظ نسخة احتياطية كاملة من مواد وفواتير وديون المحل، أو استعدها عند الحاجة.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _busy ? null : () => _exportBackup(state),
              icon: const Icon(Icons.download_outlined),
              label: const Text('حفظ نسخة احتياطية'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _restoreBackup(state),
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('استعادة نسخة احتياطية'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateCard(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.system_update_outlined, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تحديث التطبيق',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.categoryPillBg(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _currentVersionLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.categoryPillText(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'عند توفر إنترنت، يمكنك تثبيت آخر تحديث مباشرة دون حذف التطبيق أو فقدان بياناتك.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: (_checkingUpdate || _downloadingUpdate) ? null : _checkForAppUpdate,
              icon: _checkingUpdate
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(_checkingUpdate ? 'جاري التحقق...' : 'التحقق من التحديثات'),
            ),
            if (_updateInfo != null && _updateInfo!.hasUpdate) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.totalBoxColor(context),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'يتوفر تحديث جديد للبرنامج',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_downloadingUpdate) ...[
                      LinearProgressIndicator(
                        value: _downloadProgress > 0 ? _downloadProgress : null,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'جاري التحميل... ${(_downloadProgress * 100).round()}%',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ] else
                      FilledButton.icon(
                        onPressed: () => _downloadAndInstallUpdate(_updateInfo!),
                        icon: const Icon(Icons.download_for_offline_outlined),
                        label: const Text('تحميل وتثبيت التحديث الآن'),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLicenseCard(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 20, color: AppTheme.priceColor(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'حالة التفعيل والترخيص',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (state.activeLicense != null) ...[
              Text(
                'مرخّص لـ: ${state.activeLicense!.shopName}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                state.activeLicense!.expiresAt == null
                    ? 'نوع الترخيص: دائم (مفعّل على هذا الجهاز)'
                    : 'صالح حتى: ${state.activeLicense!.expiresAt}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (state.deviceCode.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'كود الجهاز: ${state.deviceCode}',
                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: state.deviceCode));
                        _showSnack('تم نسخ كود الجهاز ✓');
                      },
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('نسخ'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openSetOwnerPinDialog(AppState state) async {
    if (state.hasOwnerPin) {
      final ok = await ensureOwnerUnlocked(
        context,
        state,
        reason: 'أدخل الرمز السري الحالي أولاً لتغييره',
      );
      if (!ok || !mounted) return;
    }

    final pin1Ctrl = TextEditingController();
    final pin2Ctrl = TextEditingController();
    var errorText = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: Text(state.hasOwnerPin ? 'تغيير رمز صاحب المحل (PIN)' : 'تفعيل رمز صاحب المحل (PIN)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pin1Ctrl,
                autofocus: true,
                obscureText: true,
                maxLength: 6,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'الرمز الجديد (4 إلى 6 أرقام)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: pin2Ctrl,
                obscureText: true,
                maxLength: 6,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'تأكيد الرمز السري',
                  errorText: errorText.isEmpty ? null : errorText,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final p1 = pin1Ctrl.text.trim();
                final p2 = pin2Ctrl.text.trim();
                if (p1 != p2) {
                  setDialogState(() => errorText = 'الرمزان غير متطابقين');
                  return;
                }
                try {
                  await state.setOwnerPin(p1);
                  if (dCtx.mounted) Navigator.of(dCtx).pop();
                  _showSnack('تم حفظ رمز صاحب المحل بنجاح ✓');
                } on ArgumentError catch (e) {
                  setDialogState(() => errorText = e.message.toString());
                }
              },
              child: const Text('حفظ الرمز'),
            ),
          ],
        ),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      pin1Ctrl.dispose();
      pin2Ctrl.dispose();
    });
  }

  Future<void> _openDisableOwnerPinDialog(AppState state) async {
    final pinCtrl = TextEditingController();
    var errorText = '';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: const Text('إلغاء رمز صاحب المحل'),
          content: TextField(
            controller: pinCtrl,
            autofocus: true,
            obscureText: true,
            maxLength: 6,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'أدخل الرمز الحالي للتأكيد',
              errorText: errorText.isEmpty ? null : errorText,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () async {
                final ok = await state.removeOwnerPin(pinCtrl.text);
                if (!ok) {
                  setDialogState(() => errorText = 'الرمز السري غير صحيح');
                  return;
                }
                if (dCtx.mounted) Navigator.of(dCtx).pop();
                _showSnack('تم إلغاء قفل الرمز السري');
              },
              child: const Text('إلغاء القفل'),
            ),
          ],
        ),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      pinCtrl.dispose();
    });
  }

  Widget _buildOwnerPinCard(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  state.hasOwnerPin ? Icons.lock_outline : Icons.lock_open_outlined,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'رمز صاحب المحل (PIN)',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(state.hasOwnerPin ? 'مفعّل' : 'غير مفعّل'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'يحمي عرض صافي الأرباح والتقارير وتعديل سعر التكلفة وإلغاء الفواتير، مع بقاء البيع اليومي متاحاً للموظفين.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _openSetOwnerPinDialog(state),
                  icon: const Icon(Icons.pin_outlined, size: 18),
                  label: Text(state.hasOwnerPin ? 'تغيير الرمز' : 'تفعيل رمز سري'),
                ),
                if (state.hasOwnerPin && !state.isOwnerLocked)
                  OutlinedButton.icon(
                    onPressed: () {
                      state.lockOwnerSession();
                      _showSnack('تم قفل الأرباح والتقارير');
                    },
                    icon: const Icon(Icons.lock_outline, size: 18),
                    label: const Text('قفل الآن'),
                  ),
                if (state.hasOwnerPin)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
                    onPressed: () => _openDisableOwnerPinDialog(state),
                    icon: const Icon(Icons.no_encryption_gmailerrorred_outlined, size: 18),
                    label: const Text('إلغاء القفل'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedToolsCard(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.tune_rounded),
        title: const Text(
          'أدوات متقدمة (استيراد ودمج المواد)',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          'استيراد جدول مواد من Excel أو دمج مواد من نسخة سابقة',
          style: theme.textTheme.bodySmall,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        children: [
          const Divider(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _importExcelOrCsv(state),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: const Text('استيراد المواد من Excel أو CSV'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _mergeProductsFromBackup(state),
                icon: const Icon(Icons.merge_type_outlined, size: 18),
                label: const Text('دمج المواد من نسخة سابقة (بدون مسح الفواتير)'),
              ),
            ],
          ),
          if (_lastImportResult != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'نتيجة آخر استيراد: جديد ${_lastImportResult!.createdCount} • محدّث ${_lastImportResult!.updatedCount} • متجاوز ${_lastImportResult!.skippedCount}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (_lastImportResult!.errors.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    ..._lastImportResult!.errors.take(5).map(
                          (err) => Text(
                            '• $err',
                            style: TextStyle(color: Colors.red.shade600, fontSize: 12),
                          ),
                        ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
