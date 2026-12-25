import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../domain/arabic_search.dart';
import '../domain/backup_codec.dart';
import '../domain/expiry_logic.dart';
import '../domain/import_parser.dart';
import '../domain/pricing.dart';
import '../domain/sales_logic.dart';
import '../models/models.dart';
import '../services/license_service.dart';
import '../services/owner_pin_service.dart';
import 'app_database.dart';

const _uuid = Uuid();
const _themePrefKey = 'khair_al_sham_theme';
const _mutePrefKey = 'khair_al_sham_pos_muted';
const _autoBackupEnabledKey = 'khair_al_sham_auto_backup_enabled';
const _autoBackupDirKey = 'khair_al_sham_auto_backup_dir';
const _lastAutoBackupDateKey = 'khair_al_sham_last_auto_backup_date';
const _lastAutoBackupPathKey = 'khair_al_sham_last_auto_backup_path';
const _ownerPinHashKey = 'khair_al_sham_owner_pin_hash';

class AppState extends ChangeNotifier {
  AppState({required this.db});

  final AppStore db;

  AppSettings settings = const AppSettings();
  List<Product> products = const [];
  List<Shift> shifts = const [];
  List<Sale> sales = const [];
  List<Shortage> shortages = const [];
  List<Customer> customers = const [];
  List<DebtEntry> debtEntries = const [];

  ThemeMode themeMode = ThemeMode.light;
  bool isPosMuted = false;
  bool isReady = false;

  bool autoBackupEnabled = false;
  String? autoBackupDir;
  String? lastAutoBackupDate;
  String? lastAutoBackupPath;
  String? lastAutoBackupError;

  List<HeldCart> heldCarts = const [];

  String? _ownerPinHash;
  bool isOwnerUnlocked = true;

  bool get hasOwnerPin => _ownerPinHash != null && _ownerPinHash!.isNotEmpty;
  bool get isOwnerLocked => hasOwnerPin && !isOwnerUnlocked;

  bool licenseCheckEnabled = false;
  String deviceCode = '';
  LicenseInfo? activeLicense;
  String? licenseError;

  bool get isLicensed => !licenseCheckEnabled || activeLicense != null;

  Shift? get activeShift {
    for (final s in shifts) {
      if (s.isOpen) return s;
    }
    return null;
  }

  int get shortagesBadgeCount {
    final autoLow = getAutoLowStockProducts(products).length;
    final manualPending = shortages.where((s) => s.status != 'ordered').length;
    final expiringCount = getExpiringProducts(products).length;
    return autoLow + manualPending + expiringCount;
  }

  static const List<String> defaultProductCategories = [
    'عام',
    'مواد غذائية',
    'مشروبات',
    'ألبان وأجبان',
    'منظفات',
    'حلويات وسناك',
    'مخبوزات',
    'خضار وفواكه',
  ];

  List<String> get productCategories {
    final set = <String>{};
    for (final p in products) {
      final cat = p.category.trim();
      if (cat.isNotEmpty) set.add(cat);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<String> get suggestedCategories {
    final ordered = <String>[];
    final seen = <String>{};
    for (final c in [...productCategories, ...defaultProductCategories]) {
      final trimmed = c.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        ordered.add(trimmed);
      }
    }
    return ordered;
  }

  List<Product> getTopSellingProducts({int limit = 8}) {
    if (products.isEmpty) return const [];
    final qtyMap = <String, double>{};
    for (final s in sales) {
      if (s.isVoided) continue;
      for (final item in s.items) {
        qtyMap[item.productId] = (qtyMap[item.productId] ?? 0) + item.qty;
      }
    }
    if (qtyMap.isEmpty) {
      return products.take(limit).toList();
    }
    final activeMap = {for (final p in products) p.id: p};
    final rankedIds = qtyMap.entries
        .where((e) => activeMap.containsKey(e.key))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final result = <Product>[];
    for (final entry in rankedIds.take(limit)) {
      final prod = activeMap[entry.key];
      if (prod != null) result.add(prod);
    }
    if (result.length < limit) {
      final seen = result.map((e) => e.id).toSet();
      for (final p in products) {
        if (!seen.contains(p.id)) {
          result.add(p);
          if (result.length >= limit) break;
        }
      }
    }
    return result;
  }

  ({int totalSyp, int cashSyp, int creditSyp, int invoiceCount}) getActiveShiftSummary() {
    final active = activeShift;
    if (active == null) {
      return (totalSyp: 0, cashSyp: 0, creditSyp: 0, invoiceCount: 0);
    }
    var total = 0;
    var cash = 0;
    var credit = 0;
    var count = 0;
    for (final s in sales) {
      if (s.isVoided || s.shiftId != active.id) continue;
      final debt = s.paymentMethod == 'credit' ? s.debtAmountSyp : 0;
      total += s.totalSyp;
      credit += debt;
      cash += (s.totalSyp - debt) > 0 ? (s.totalSyp - debt) : 0;
      count += 1;
    }
    return (totalSyp: total, cashSyp: cash, creditSyp: credit, invoiceCount: count);
  }

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTheme = prefs.getString(_themePrefKey);
    themeMode = savedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light;
    isPosMuted = prefs.getBool(_mutePrefKey) ?? false;
    autoBackupEnabled = prefs.getBool(_autoBackupEnabledKey) ?? false;
    final savedDir = prefs.getString(_autoBackupDirKey)?.trim();
    autoBackupDir = (savedDir == null || savedDir.isEmpty) ? null : savedDir;
    lastAutoBackupDate = prefs.getString(_lastAutoBackupDateKey);
    lastAutoBackupPath = prefs.getString(_lastAutoBackupPathKey);
    final savedPinHash = prefs.getString(_ownerPinHashKey)?.trim();
    _ownerPinHash = (savedPinHash == null || savedPinHash.isEmpty) ? null : savedPinHash;
    isOwnerUnlocked = !hasOwnerPin;
    licenseCheckEnabled = true;
    deviceCode = await LicenseService.instance.getDeviceCode();
    final savedKey = prefs.getString(kLicensePrefKey);
    if (savedKey != null && savedKey.trim().isNotEmpty) {
      final check = await LicenseService.instance.verifyLicenseKey(
        savedKey,
        expectedDeviceCode: deviceCode,
      );
      if (check.isValid) {
        activeLicense = check.info;
        licenseError = null;
      } else {
        activeLicense = null;
        licenseError = check.errorMessage;
      }
    }
    await reloadAll();
    isReady = true;
    notifyListeners();
    if (autoBackupEnabled && autoBackupDir != null) {
      await runDailyAutoBackup();
    }
  }

  Future<LicenseCheckResult> activateLicense(
    String rawKey, {
    List<int>? publicKeyBytesOverride,
  }) async {
    if (deviceCode.isEmpty) {
      deviceCode = await LicenseService.instance.getDeviceCode();
    }
    final res = await LicenseService.instance.verifyLicenseKey(
      rawKey,
      expectedDeviceCode: deviceCode,
      publicKeyBytesOverride: publicKeyBytesOverride,
    );
    if (res.isValid && res.info != null) {
      activeLicense = res.info;
      licenseError = null;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(kLicensePrefKey, res.info!.rawKey);
      } catch (_) {
        // Ignore in headless unit tests
      }
    } else {
      licenseError = res.errorMessage;
    }
    notifyListeners();
    return res;
  }

  Future<void> reloadAll() async {
    settings = await db.getSettings();
    products = await db.listProducts();
    shifts = await db.listShifts();
    sales = await db.listSales();
    shortages = await db.listShortages();
    customers = await db.listCustomers();
    debtEntries = await db.listDebtEntries();
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    themeMode = themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themePrefKey, themeMode == ThemeMode.dark ? 'dark' : 'light');
    } catch (_) {
      // Ignore in headless unit tests
    }
  }

  Future<void> togglePosMute() async {
    isPosMuted = !isPosMuted;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_mutePrefKey, isPosMuted);
    } catch (_) {
      // Ignore in headless unit tests
    }
  }

  Future<void> updateExchangeRate(double nextRate) async {
    if (nextRate <= 0) {
      throw ArgumentError('سعر صرف الدولار يجب أن يكون أكبر من صفر');
    }
    final oldRate = settings.exchangeRate > 0 ? settings.exchangeRate : 15000.0;
    settings = settings.copyWith(exchangeRate: nextRate);
    await db.saveSettings(settings);

    // Only scale USD-priced selling prices and USD-priced costs; keep SYP-priced items fixed!
    for (final prod in products) {
      final isUsdPrice = prod.priceCurrency != 'syp';
      final isUsdCost = prod.costCurrency == 'usd';

      final usdPrice = isUsdPrice ? getProductUsdPrice(prod, oldRate) : prod.priceUsd;
      final nextSypPrice = isUsdPrice ? (usdPrice * nextRate).round() : prod.price;

      final usdCost = isUsdCost ? getProductUsdCost(prod, oldRate) : prod.costPriceUsd;
      final nextSypCost = isUsdCost
          ? (usdCost != null ? (usdCost * nextRate).round() : null)
          : prod.costPrice;

      if (prod.price != nextSypPrice ||
          prod.costPrice != nextSypCost ||
          prod.costPriceUsd != usdCost) {
        final updated = prod.copyWith(
          priceUsd: usdPrice,
          price: nextSypPrice < 0 ? 0 : nextSypPrice,
          costPriceUsd: usdCost,
          costPrice: nextSypCost != null && nextSypCost < 0 ? 0 : nextSypCost,
        );
        await db.saveProduct(updated);
      }
    }
    products = await db.listProducts();
    notifyListeners();
  }

  Future<Shift> openShift(String workerName) async {
    final clean = workerName.trim();
    if (clean.isEmpty) {
      throw ArgumentError('اسم الموظف مطلوب لفتح الوردية');
    }
    if (activeShift != null) {
      throw ArgumentError('توجد وردية مفتوحة حالياً باسم: ${activeShift!.workerName}');
    }
    final shift = Shift(
      id: _uuid.v4(),
      workerName: clean,
      status: 'open',
      openedAt: DateTime.now().toIso8601String(),
    );
    await db.saveShift(shift);
    shifts = await db.listShifts();
    notifyListeners();
    return shift;
  }

  Future<Shift?> closeActiveShift({int? countedCashSyp}) async {
    final current = activeShift;
    if (current == null) return null;
    final completed = sales.where((s) => s.shiftId == current.id && !s.isVoided).toList();
    var total = 0;
    var expectedCash = 0;
    for (final s in completed) {
      total += s.totalSyp;
      if (s.paymentMethod == 'credit') {
        expectedCash += s.paidSyp;
      } else {
        expectedCash += s.totalSyp;
      }
    }
    final cashDiff = countedCashSyp != null ? (countedCashSyp - expectedCash) : null;
    final closed = current.copyWith(
      status: 'closed',
      closedAt: DateTime.now().toIso8601String(),
      totalSalesSyp: total,
      invoiceCount: completed.length,
      expectedCashSyp: expectedCash,
      countedCashSyp: countedCashSyp,
      cashDiffSyp: cashDiff,
    );
    await db.saveShift(closed);
    shifts = await db.listShifts();
    notifyListeners();
    if (autoBackupEnabled && autoBackupDir != null) {
      await runDailyAutoBackup(force: true);
    }
    return closed;
  }

  Future<void> configureAutoBackup({
    bool? enabled,
    String? directoryPath,
    bool clearDirectory = false,
  }) async {
    if (enabled != null) autoBackupEnabled = enabled;
    if (clearDirectory) {
      autoBackupDir = null;
      autoBackupEnabled = false;
    } else if (directoryPath != null) {
      final clean = directoryPath.trim();
      autoBackupDir = clean.isEmpty ? null : clean;
    }
    lastAutoBackupError = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoBackupEnabledKey, autoBackupEnabled);
      if (autoBackupDir == null) {
        await prefs.remove(_autoBackupDirKey);
      } else {
        await prefs.setString(_autoBackupDirKey, autoBackupDir!);
      }
    } catch (_) {
      // Ignore in headless unit tests
    }
  }

  String _formatDateOnly(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<AutoBackupResult> runDailyAutoBackup({
    bool force = false,
    DateTime? now,
  }) async {
    final dirPath = autoBackupDir?.trim();
    if (dirPath == null || dirPath.isEmpty) {
      return const AutoBackupResult(
        status: AutoBackupStatus.skipped,
        message: 'لم يتم تحديد مجلد للنسخ الاحتياطي التلقائي.',
      );
    }
    if (!force && !autoBackupEnabled) {
      return const AutoBackupResult(
        status: AutoBackupStatus.skipped,
        message: 'النسخ الاحتياطي التلقائي متوقف.',
      );
    }
    final today = _formatDateOnly(now ?? DateTime.now());
    if (!force && lastAutoBackupDate == today) {
      return AutoBackupResult(
        status: AutoBackupStatus.alreadyDone,
        filePath: lastAutoBackupPath,
        message: 'تم أخذ نسخة احتياطية لهذا اليوم مسبقاً.',
      );
    }
    try {
      final dir = Directory(dirPath);
      if (!await dir.exists()) {
        const err = 'المجلد أو الفلاشة غير متصلة حالياً — تأكد من التوصيل.';
        lastAutoBackupError = err;
        notifyListeners();
        return const AutoBackupResult(
          status: AutoBackupStatus.failed,
          message: err,
        );
      }
      final filePath = p.join(dir.path, 'khair-al-sham-auto-$today.json');
      final file = File(filePath);
      await file.writeAsString(exportBackupJson(), flush: true);
      await _pruneOldAutoBackups(dir, maxKeep: 7);
      lastAutoBackupDate = today;
      lastAutoBackupPath = filePath;
      lastAutoBackupError = null;
      notifyListeners();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastAutoBackupDateKey, today);
        await prefs.setString(_lastAutoBackupPathKey, filePath);
      } catch (_) {
        // Ignore in headless unit tests
      }
      return AutoBackupResult(
        status: AutoBackupStatus.success,
        filePath: filePath,
        message: 'تم حفظ النسخة الاحتياطية اليومية بنجاح.',
      );
    } catch (e) {
      final err = 'تعذر حفظ النسخة الاحتياطية التلقائية: $e';
      lastAutoBackupError = err;
      notifyListeners();
      return AutoBackupResult(
        status: AutoBackupStatus.failed,
        message: err,
      );
    }
  }

  Future<void> _pruneOldAutoBackups(Directory dir, {int maxKeep = 7}) async {
    try {
      final entities = await dir.list().toList();
      final backupFiles = <File>[];
      for (final entity in entities) {
        if (entity is File) {
          final base = p.basename(entity.path);
          if (base.startsWith('khair-al-sham-auto-') && base.endsWith('.json')) {
            backupFiles.add(entity);
          }
        }
      }
      if (backupFiles.length <= maxKeep) return;
      backupFiles.sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
      for (final old in backupFiles.skip(maxKeep)) {
        try {
          await old.delete();
        } catch (_) {
          // Ignore locked/already deleted files
        }
      }
    } catch (_) {
      // Never fail backup on cleanup error
    }
  }

  HeldCart holdCart(List<SaleItem> items, {String? label}) {
    if (items.isEmpty) {
      throw ArgumentError('لا يمكن تعليق سلة فارغة');
    }
    final cleanLabel = (label ?? '').trim();
    final cart = HeldCart(
      id: _uuid.v4(),
      label: cleanLabel.isEmpty ? 'فاتورة معلّقة #${heldCarts.length + 1}' : cleanLabel,
      items: List<SaleItem>.from(items),
      createdAt: DateTime.now(),
    );
    heldCarts = [...heldCarts, cart];
    notifyListeners();
    return cart;
  }

  HeldCart? resumeHeldCart(String id) {
    final idx = heldCarts.indexWhere((c) => c.id == id);
    if (idx < 0) return null;
    final found = heldCarts[idx];
    final next = List<HeldCart>.from(heldCarts)..removeAt(idx);
    heldCarts = next;
    notifyListeners();
    return found;
  }

  void removeHeldCart(String id) {
    heldCarts = heldCarts.where((c) => c.id != id).toList();
    notifyListeners();
  }

  Future<void> setOwnerPin(String rawPin) async {
    if (!OwnerPinService.isValidPinFormat(rawPin)) {
      throw ArgumentError('الرمز السري يجب أن يتكون من 4 إلى 6 أرقام');
    }
    final hash = await OwnerPinService.hashPin(rawPin);
    _ownerPinHash = hash;
    isOwnerUnlocked = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_ownerPinHashKey, hash);
    } catch (_) {
      // Ignore in headless unit tests
    }
  }

  Future<bool> verifyAndUnlockOwnerPin(String rawPin) async {
    final hash = _ownerPinHash;
    if (hash == null || hash.isEmpty) {
      isOwnerUnlocked = true;
      notifyListeners();
      return true;
    }
    final ok = await OwnerPinService.verifyPin(rawPin, hash);
    if (ok) {
      isOwnerUnlocked = true;
      notifyListeners();
    }
    return ok;
  }

  void lockOwnerSession() {
    if (!hasOwnerPin) return;
    isOwnerUnlocked = false;
    notifyListeners();
  }

  Future<bool> removeOwnerPin(String currentPin) async {
    if (!hasOwnerPin) return true;
    final ok = await OwnerPinService.verifyPin(currentPin, _ownerPinHash!);
    if (!ok) return false;
    _ownerPinHash = null;
    isOwnerUnlocked = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_ownerPinHashKey);
    } catch (_) {
      // Ignore in headless unit tests
    }
    return true;
  }

  ShiftDetailsReport getShiftDetails(String shiftId) {
    final shift = shifts.firstWhere(
      (s) => s.id == shiftId,
      orElse: () => Shift(
        id: shiftId,
        workerName: 'غير معروف',
        status: 'closed',
        openedAt: DateTime.now().toIso8601String(),
      ),
    );
    final shiftInvoices = sales.where((s) => s.shiftId == shiftId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final active = shiftInvoices.where((s) => !s.isVoided).toList();
    final voidedCount = shiftInvoices.length - active.length;
    var cashSyp = 0;
    var creditSyp = 0;
    var totalSyp = 0;
    for (final s in active) {
      totalSyp += s.totalSyp;
      if (s.paymentMethod == 'credit') {
        creditSyp += s.debtAmountSyp;
        cashSyp += s.paidSyp;
      } else {
        cashSyp += s.totalSyp;
      }
    }
    return ShiftDetailsReport(
      shift: shift,
      invoices: shiftInvoices,
      activeInvoiceCount: active.length,
      voidedCount: voidedCount,
      totalSalesSyp: totalSyp,
      cashSyp: cashSyp,
      creditSyp: creditSyp,
    );
  }

  Future<Product> saveProductFromInput({
    String? id,
    required String name,
    String barcode = '',
    required double rawPrice,
    String priceInputCurrency = 'usd',
    double quantity = 0,
    double minStock = 0,
    String unit = 'piece',
    String category = 'عام',
    int? costPrice,
    double? rawCostPrice,
    String costInputCurrency = 'syp',
    String expiryDate = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('اسم المادة مطلوب');
    }
    if (rawPrice < 0) {
      throw ArgumentError('سعر البيع يجب أن يكون رقماً غير سالب');
    }
    if (quantity < 0 || minStock < 0) {
      throw ArgumentError('الكمية وحد النقص يجب أن يكونا غير سالبين');
    }
    if (costPrice != null && costPrice < 0) {
      throw ArgumentError('سعر الشراء يجب أن يكون رقماً غير سالب');
    }
    if (rawCostPrice != null && rawCostPrice < 0) {
      throw ArgumentError('سعر الشراء يجب أن يكون رقماً غير سالب');
    }

    final normBarcode = normalizeBarcode(barcode);
    if (normBarcode.isNotEmpty) {
      for (final existing in products) {
        if (normalizeBarcode(existing.barcode) == normBarcode && existing.id != id) {
          throw ArgumentError('الباركود مسجل مسبقاً للمادة: ${existing.name}');
        }
      }
    }

    final rate = settings.exchangeRate > 0 ? settings.exchangeRate : 15000.0;
    final resolvedPriceCurrency = priceInputCurrency == 'syp' ? 'syp' : 'usd';
    final priceUsd = resolvedPriceCurrency == 'syp'
        ? roundUsd(rawPrice / rate)
        : roundUsd(rawPrice);
    final sypPrice = resolvedPriceCurrency == 'syp'
        ? rawPrice.round()
        : (priceUsd * rate).round();

    final resolvedCostCurrency = costInputCurrency == 'usd' ? 'usd' : 'syp';
    final double? resolvedCostUsd;
    final int? resolvedCostPrice;
    if (rawCostPrice != null) {
      if (resolvedCostCurrency == 'usd') {
        resolvedCostUsd = roundUsd(rawCostPrice);
        resolvedCostPrice = (resolvedCostUsd * rate).round();
      } else {
        resolvedCostPrice = rawCostPrice.round();
        resolvedCostUsd = null;
      }
    } else if (costPrice != null) {
      resolvedCostPrice = costPrice;
      resolvedCostUsd =
          resolvedCostCurrency == 'usd' ? roundUsd(costPrice / rate) : null;
    } else {
      resolvedCostPrice = null;
      resolvedCostUsd = null;
    }
    final now = DateTime.now().toIso8601String();

    Product? previous;
    if (id != null) {
      for (final p in products) {
        if (p.id == id) {
          previous = p;
          break;
        }
      }
    }

    final record = Product(
      id: previous?.id ?? _uuid.v4(),
      name: cleanName,
      barcode: normBarcode,
      priceUsd: priceUsd,
      price: sypPrice,
      quantity: roundQty(quantity),
      minStock: roundQty(minStock),
      unit: unit == 'kg' ? 'kg' : 'piece',
      category: category.trim().isEmpty ? 'عام' : category.trim(),
      priceCurrency: resolvedPriceCurrency,
      costPrice: resolvedCostPrice,
      costPriceUsd: resolvedCostUsd,
      costCurrency: resolvedCostCurrency,
      expiryDate: expiryDate.trim(),
      createdAt: previous?.createdAt ?? now,
      updatedAt: now,
    );

    await db.saveProduct(record);
    products = await db.listProducts();
    notifyListeners();
    return record;
  }

  Future<void> deleteProduct(String id) async {
    await db.deleteProduct(id);
    products = await db.listProducts();
    notifyListeners();
  }

  Future<void> applyStocktake(String productId, double actualQty) async {
    if (actualQty < 0) {
      throw ArgumentError('الكمية الفعلية يجب أن تكون رقماً غير سالب');
    }
    Product? target;
    for (final p in products) {
      if (p.id == productId) {
        target = p;
        break;
      }
    }
    if (target == null) return;
    final updated = target.copyWith(
      quantity: roundQty(actualQty),
      updatedAt: DateTime.now().toIso8601String(),
    );
    await db.saveProduct(updated);
    products = await db.listProducts();
    notifyListeners();
  }

  Future<Shortage> addManualShortage({required String name, String note = ''}) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError('اسم المادة أو النقص مطلوب');
    }
    final now = DateTime.now().toIso8601String();
    final item = Shortage(
      id: _uuid.v4(),
      name: clean,
      note: note.trim(),
      status: 'pending',
      createdAt: now,
      updatedAt: now,
    );
    await db.saveShortage(item);
    shortages = await db.listShortages();
    notifyListeners();
    return item;
  }

  Future<void> toggleShortageStatus(String id) async {
    Shortage? target;
    for (final s in shortages) {
      if (s.id == id) {
        target = s;
        break;
      }
    }
    if (target == null) return;
    final nextStatus = target.status == 'ordered' ? 'pending' : 'ordered';
    await db.saveShortage(
      target.copyWith(status: nextStatus, updatedAt: DateTime.now().toIso8601String()),
    );
    shortages = await db.listShortages();
    notifyListeners();
  }

  Future<void> deleteShortage(String id) async {
    await db.deleteShortage(id);
    shortages = await db.listShortages();
    notifyListeners();
  }

  Future<Customer> addQuickCustomer({
    required String name,
    String phone = '',
    String note = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('اسم الزبون مطلوب');
    }
    final lower = cleanName.toLowerCase();
    for (final c in customers) {
      if (c.name.trim().toLowerCase() == lower) {
        throw ArgumentError('الزبون "${c.name}" مسجل مسبقاً');
      }
    }
    final now = DateTime.now().toIso8601String();
    final customer = Customer(
      id: _uuid.v4(),
      name: cleanName,
      phone: normalizeDigits(phone).replaceAll(RegExp(r'\s+'), ''),
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
    );
    await db.saveCustomer(customer);
    customers = await db.listCustomers();
    notifyListeners();
    return customer;
  }

  Future<void> deleteCustomer(String customerId) async {
    await db.deleteCustomer(customerId);
    for (final entry in debtEntries.where((e) => e.customerId == customerId).toList()) {
      await db.deleteDebtEntry(entry.id);
    }
    customers = await db.listCustomers();
    debtEntries = await db.listDebtEntries();
    notifyListeners();
  }

  Future<DebtEntry> addDebtEntry({
    required String customerId,
    required String type,
    required int amountSyp,
    String note = '',
  }) async {
    if (amountSyp <= 0) {
      throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    }
    final entry = DebtEntry(
      id: _uuid.v4(),
      customerId: customerId,
      type: type == 'payment' ? 'payment' : 'debt',
      amountSyp: amountSyp,
      note: note.trim(),
      workerName: activeShift?.workerName ?? '',
      createdAt: DateTime.now().toIso8601String(),
    );
    await db.saveDebtEntry(entry);
    debtEntries = await db.listDebtEntries();
    notifyListeners();
    return entry;
  }

  Future<void> deleteDebtEntry(String id) async {
    await db.deleteDebtEntry(id);
    debtEntries = await db.listDebtEntries();
    notifyListeners();
  }

  Future<Sale> completeSale({
    required List<SaleItem> cart,
    String? paidSyp,
    String paymentMethod = 'cash',
    String? customerId,
    String customerName = '',
    int? customTotalSyp,
  }) async {
    final sale = createSaleRecord(
      cart: cart,
      shift: activeShift,
      paidSyp: paidSyp,
      exchangeRate: settings.exchangeRate,
      paymentMethod: paymentMethod,
      customerId: customerId,
      customerName: customerName,
      customTotalSyp: customTotalSyp,
    );

    final updatedProducts = applySaleStockDeduction(products, sale);
    DebtEntry? debtEntry;
    if (sale.paymentMethod == 'credit' &&
        sale.customerId != null &&
        sale.debtAmountSyp > 0) {
      debtEntry = DebtEntry(
        id: _uuid.v4(),
        customerId: sale.customerId!,
        type: 'debt',
        amountSyp: sale.debtAmountSyp,
        note: 'فاتورة مبيعات (${sale.items.length} مواد)',
        saleId: sale.id,
        workerName: sale.workerName,
        createdAt: sale.createdAt,
      );
    }

    await db.commitSaleTransaction(
      sale: sale,
      updatedProducts: updatedProducts,
      debtEntry: debtEntry,
    );

    await reloadAll();
    return sale;
  }

  Future<void> voidSale(String saleId) async {
    Sale? target;
    for (final s in sales) {
      if (s.id == saleId) {
        target = s;
        break;
      }
    }
    if (target == null || target.isVoided) return;

    final now = DateTime.now().toIso8601String();
    final voidedSale = target.copyWith(status: 'voided', voidedAt: now);

    final qtyByProduct = <String, double>{};
    for (final item in target.items) {
      qtyByProduct[item.productId] = (qtyByProduct[item.productId] ?? 0) + item.qty;
    }
    final restoredProducts = <Product>[];
    for (final p in products) {
      final restoreQty = qtyByProduct[p.id];
      if (restoreQty != null) {
        restoredProducts.add(
          p.copyWith(quantity: roundQty(p.quantity + restoreQty), updatedAt: now),
        );
      }
    }

    final debtIdsToDelete = debtEntries
        .where((entry) => entry.saleId == saleId)
        .map((entry) => entry.id)
        .toList();

    await db.voidSaleTransaction(
      voidedSale: voidedSale,
      restoredProducts: restoredProducts,
      debtEntryIdsToDelete: debtIdsToDelete,
    );

    await reloadAll();
  }

  String exportBackupJson() {
    return encodeBackupJson(
      settings: settings,
      products: products,
      shifts: shifts,
      sales: sales,
      shortages: shortages,
      customers: customers,
      debtEntries: debtEntries,
    );
  }

  Future<BackupBundle> restoreFromBackupJson(String jsonText) async {
    final bundle = parseBackupJson(jsonText);
    await db.restoreBackup(bundle);
    await reloadAll();
    return bundle;
  }

  ProductMergePlan previewProductsMergeFromJson(
    String jsonText, {
    bool overwriteStock = false,
  }) {
    final bundle = parseBackupJson(jsonText);
    return planProductMerge(
      existing: products,
      incoming: bundle.products,
      exchangeRate: settings.exchangeRate,
      overwriteStock: overwriteStock,
    );
  }

  Future<ProductMergePlan> mergeProductsFromJson(
    String jsonText, {
    bool overwriteStock = false,
  }) async {
    final plan = previewProductsMergeFromJson(
      jsonText,
      overwriteStock: overwriteStock,
    );
    for (final p in plan.toAdd) {
      await db.saveProduct(p);
    }
    for (final p in plan.toUpdate) {
      await db.saveProduct(p);
    }
    products = await db.listProducts();
    notifyListeners();
    return plan;
  }

  Future<ImportResult> importProductsBatch(List<List<String>> rows) async {
    final result = importProductsFromRows(
      rows,
      products,
      exchangeRate: settings.exchangeRate,
    );
    for (final p in result.toSave) {
      await db.saveProduct(p);
    }
    products = await db.listProducts();
    notifyListeners();
    return result;
  }
}

class ShiftDetailsReport {
  const ShiftDetailsReport({
    required this.shift,
    required this.invoices,
    required this.activeInvoiceCount,
    required this.voidedCount,
    required this.totalSalesSyp,
    required this.cashSyp,
    required this.creditSyp,
  });

  final Shift shift;
  final List<Sale> invoices;
  final int activeInvoiceCount;
  final int voidedCount;
  final int totalSalesSyp;
  final int cashSyp;
  final int creditSyp;
}

enum AutoBackupStatus { success, alreadyDone, skipped, failed }

class AutoBackupResult {
  const AutoBackupResult({
    required this.status,
    required this.message,
    this.filePath,
  });

  final AutoBackupStatus status;
  final String message;
  final String? filePath;

  bool get isSuccess => status == AutoBackupStatus.success;
}

class HeldCart {
  const HeldCart({
    required this.id,
    required this.label,
    required this.items,
    required this.createdAt,
  });

  final String id;
  final String label;
  final List<SaleItem> items;
  final DateTime createdAt;

  int get totalSyp => items.fold<int>(0, (sum, item) => sum + item.lineTotalSyp);
}
