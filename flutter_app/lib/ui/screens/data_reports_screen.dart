import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/app_theme.dart';
import '../widgets/compact_snack.dart';
import '../widgets/shift_details_dialog.dart';
import 'package:provider/provider.dart';

import '../../data/app_state.dart';
import '../../domain/import_parser.dart';
import '../../domain/pricing.dart';
import '../../domain/reports_logic.dart';
import '../../services/update_service.dart';
import '../widgets/confirm_dialog.dart';

class DataReportsScreen extends StatefulWidget {
  const DataReportsScreen({super.key});

  @override
  State<DataReportsScreen> createState() => _DataReportsScreenState();
}

class _DataReportsScreenState extends State<DataReportsScreen> {
  int _subTab = 0; // 0 = Reports, 1 = Backup & Import & Updates
  String _period = 'today';
  bool _busy = false;
  ImportResult? _lastImportResult;

  String _currentVersionLabel = '1.0.0';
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
      _currentVersionLabel = info.buildNumber > 0
          ? '${info.version} (بناء ${info.buildNumber})'
          : info.version;
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showCompactSnackBar(context, msg, isError: isError);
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
        _showSnack('يتوفر تحديث جديد (${info.latestTag}) ✓');
      } else {
        _showSnack('لديك أحدث إصدار من التطبيق حالياً ✓');
      }
    } catch (e) {
      _showSnack('تعذّر التحقق من التحديثات — تأكد من اتصال الإنترنت ($e)', isError: true);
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
    } catch (e) {
      _showSnack('فشل تحميل التحديث: $e', isError: true);
    } finally {
      if (mounted) setState(() => _downloadingUpdate = false);
    }
  }

  Future<void> _exportJsonBackup(AppState state) async {
    setState(() => _busy = true);
    try {
      final jsonText = state.exportBackupJson();
      final bytes = Uint8List.fromList(utf8.encode(jsonText));
      final now = DateTime.now();
      final stamp =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final saved = await FilePicker.saveFile(
        dialogTitle: 'حفظ النسخة الاحتياطية (JSON)',
        fileName: 'khair-al-sham-backup-$stamp.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes,
      );
      if (saved != null) {
        _showSnack('تم حفظ النسخة الاحتياطية بنجاح ✓');
      }
    } catch (e) {
      _showSnack('تعذّر تصدير النسخة الاحتياطية: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  Future<void> _mergeProductsFromJson(AppState state) async {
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
              title: const Text('دمج المواد من ملف JSON'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ملف: ${picked.name}'),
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
    } catch (e) {
      _showSnack('تعذّر دمج المواد من الملف: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importJsonBackup(AppState state) async {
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
    } catch (e) {
      _showSnack('ملف النسخة الاحتياطية غير صالح: $e', isError: true);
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
    } catch (e) {
      _showSnack('تعذّر استيراد الملف: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('التقارير والأرباح')),
                ButtonSegment(value: 1, label: Text('النسخ والتحديثات')),
              ],
              selected: {_subTab},
              onSelectionChanged: (sel) => setState(() => _subTab = sel.first),
            ),
          ),
        ),
        Expanded(
          child: _subTab == 0
              ? _buildReportsView(context, state)
              : _buildBackupImportView(context, state),
        ),
      ],
    );
  }

  Widget _buildReportsView(BuildContext context, AppState state) {
    final report = buildSalesReport(
      sales: state.sales,
      products: state.products,
      period: _period,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'today', label: Text('اليوم')),
            ButtonSegment(value: 'week', label: Text('الأسبوع')),
            ButtonSegment(value: 'month', label: Text('الشهر')),
            ButtonSegment(value: 'all', label: Text('الكل')),
          ],
          selected: {_period},
          onSelectionChanged: (sel) => setState(() => _period = sel.first),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'ملخص المبيعات',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                _kpiRow(context, 'إجمالي المبيعات', formatSyp(report.totalSalesSyp), highlight: true),
                _kpiRow(context, 'المبيعات النقدية', formatSyp(report.cashSyp)),
                _kpiRow(context, 'المبيعات الآجلة (دين)', formatSyp(report.creditSyp)),
                _kpiRow(context, 'عدد الفواتير', '${report.invoiceCount}'),
                _kpiRow(context, 'متوسط الفاتورة', formatSyp(report.avgInvoiceSyp)),
                const Divider(height: 20),
                _kpiRow(
                  context,
                  'الربح التقديري',
                  formatSyp(report.estimatedProfitSyp),
                  highlight: true,
                ),
                Text(
                  'تغطية سعر الشراء: ${report.costCoveredLines} من ${report.totalLines} بند',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'أكثر 10 مواد مبيعاً',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (report.topProducts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('لا توجد مبيعات في هذه الفترة.', textAlign: TextAlign.center),
                  )
                else
                  ...report.topProducts.map((p) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${p.name} (×${p.qty})',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text('${formatSyp(p.revenueSyp)} (${p.sharePct}%)'),
                            ],
                          ),
                          const SizedBox(height: 4),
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
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'المبيعات حسب الموظف',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (report.workerBreakdown.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('لا توجد بيانات موظفين في هذه الفترة.', textAlign: TextAlign.center),
                  )
                else
                  ...report.workerBreakdown.map((w) {
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.person_outline),
                      title: Text(w.workerName, style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.workerColor(context))),
                      subtitle: Text('${w.invoiceCount} فاتورة'),
                      trailing: Text(
                        formatSyp(w.totalSalesSyp),
                        style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.priceColor(context)),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'سجل الورديات وتفاصيل الفواتير',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (state.shifts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('لا توجد ورديات مسجلة بعد.', textAlign: TextAlign.center),
                  )
                else
                  ...state.shifts.take(20).map((shift) {
                    final details = state.getShiftDetails(shift.id);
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
                          final diff = shift.cashDiffSyp ?? 0;
                          final tag = diff == 0
                              ? 'مطابق ✓'
                              : diff > 0
                                  ? 'زيادة +${formatSyp(diff, currency: state.settings.currency)}'
                                  : 'عجز -${formatSyp(diff.abs(), currency: state.settings.currency)}';
                          return Text('$base • $tag');
                        },
                      ),
                      trailing: Text(
                        formatSyp(details.totalSalesSyp, currency: state.settings.currency),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppTheme.priceColor(context),
                        ),
                      ),
                      onTap: () => showShiftDetailsDialog(
                        context,
                        details: details,
                        currency: state.settings.currency,
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _kpiRow(BuildContext context, String label, String value, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: highlight ? 16 : 14,
              color: highlight ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackupImportView(BuildContext context, AppState state) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'تحديث التطبيق',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    Chip(label: Text(_currentVersionLabel)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'عند توفر إنترنت، يمكنك جلب وتثبيت آخر تحديث مباشرة دون حذف التطبيق أو فقدان بياناتك.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: (_checkingUpdate || _downloadingUpdate) ? null : _checkForAppUpdate,
                  icon: _checkingUpdate
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.system_update_outlined),
                  label: Text(_checkingUpdate ? 'جاري التحقق...' : 'التحقق من التحديثات'),
                ),
                if (_updateInfo != null && _updateInfo!.hasUpdate) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'إصدار جديد متوفر: ${_updateInfo!.latestTag}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        if (_updateInfo!.notes.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(_updateInfo!.notes, style: Theme.of(context).textTheme.bodySmall),
                        ],
                        const SizedBox(height: 10),
                        if (_downloadingUpdate) ...[
                          LinearProgressIndicator(value: _downloadProgress > 0 ? _downloadProgress : null),
                          const SizedBox(height: 6),
                          Text(
                            'جاري التحميل... ${(_downloadProgress * 100).round()}%',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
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
        ),
        const SizedBox(height: 10),
        if (state.activeLicense != null || state.deviceCode.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.verified_user_outlined, size: 20, color: AppTheme.priceColor(context)),
                      const SizedBox(width: 8),
                      Text(
                        'حالة التفعيل والترخيص',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (state.activeLicense != null) ...[
                    Text('مرخّص لـ: ${state.activeLicense!.shopName}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      state.activeLicense!.expiresAt == null
                          ? 'نوع الترخيص: دائم (مرتبط بهذا الجهاز)'
                          : 'صالح حتى: ${state.activeLicense!.expiresAt}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (state.deviceCode.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'كود الجهاز: ${state.deviceCode}',
                            style: Theme.of(context).textTheme.bodySmall,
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
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.usb_outlined, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'النسخ الاحتياطي التلقائي اليومي (فلاشة USB أو مجلد)',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'يحفظ نسخة JSON يومية تلقائياً عند فتح البرنامج وعند إغلاق كل وردية في المجلد أو الفلاشة التي تختارها.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('تفعيل النسخ الاحتياطي التلقائي اليومي'),
                  subtitle: Text(
                    state.autoBackupDir ?? 'لم يتم اختيار مجلد أو فلاشة بعد',
                    maxLines: 2,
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
                  const SizedBox(height: 8),
                  Text(
                    'آخر نسخة تلقائية: ${state.lastAutoBackupDate}${state.lastAutoBackupPath != null ? ' — ${state.lastAutoBackupPath}' : ''}',
                    style: TextStyle(fontSize: 12, color: Colors.green.shade700, fontWeight: FontWeight.w600),
                  ),
                ],
                if (state.lastAutoBackupError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    state.lastAutoBackupError!,
                    style: TextStyle(fontSize: 12, color: Colors.orange.shade800, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'النسخ الاحتياطي والاستعادة (JSON)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'متوافق 100% مع نسخة الويب — يمكنك نقل جميع المواد والفواتير والديون بين الهاتف والكمبيوتر.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _exportJsonBackup(state),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('تصدير نسخة احتياطية (JSON)'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _mergeProductsFromJson(state),
                  icon: const Icon(Icons.merge_type_outlined),
                  label: const Text('دمج المواد فقط من ملف JSON (بدون مسح الفواتير)'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _importJsonBackup(state),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('استعادة من ملف نسخة احتياطية'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'استيراد المواد من Excel أو CSV',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'يدعم ملفات .xlsx و .csv (نفس قالب خير الشام). يتم تحديث المادة تلقائياً إذا تطابق الباركود.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _importExcelOrCsv(state),
                  icon: const Icon(Icons.table_chart_outlined),
                  label: const Text('اختيار ملف Excel (.xlsx) أو CSV'),
                ),
                if (_lastImportResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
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
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ملخص قاعدة البيانات المحلية (SQLite)',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(label: Text('المواد: ${state.products.length}')),
                    Chip(label: Text('الفواتير: ${state.sales.length}')),
                    Chip(label: Text('الورديات: ${state.shifts.length}')),
                    Chip(label: Text('النواقص اليدوية: ${state.shortages.length}')),
                    Chip(label: Text('الزبائن: ${state.customers.length}')),
                    Chip(label: Text('قيود الديون: ${state.debtEntries.length}')),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
