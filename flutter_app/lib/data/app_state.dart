import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../domain/sales_logic.dart';
import '../models/models.dart';
import 'app_database.dart';

const _uuid = Uuid();
const _themePrefKey = 'khair_al_sham_theme';

class AppState extends ChangeNotifier {
  AppState({required this.db});

  final AppDatabase db;

  AppSettings settings = const AppSettings();
  List<Product> products = const [];
  List<Shift> shifts = const [];
  List<Sale> sales = const [];
  List<Shortage> shortages = const [];
  List<Customer> customers = const [];
  List<DebtEntry> debtEntries = const [];

  ThemeMode themeMode = ThemeMode.light;
  bool isReady = false;

  Shift? get activeShift {
    for (final s in shifts) {
      if (s.isOpen) return s;
    }
    return null;
  }

  int get shortagesBadgeCount {
    final autoLow = getAutoLowStockProducts(products).length;
    final manualPending = shortages.where((s) => s.status != 'ordered').length;
    return autoLow + manualPending;
  }

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTheme = prefs.getString(_themePrefKey);
    themeMode = savedTheme == 'dark' ? ThemeMode.dark : ThemeMode.light;
    await reloadAll();
    isReady = true;
    notifyListeners();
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themePrefKey, themeMode == ThemeMode.dark ? 'dark' : 'light');
  }

  Future<void> updateExchangeRate(double nextRate) async {
    if (nextRate <= 0) {
      throw ArgumentError('سعر صرف الدولار يجب أن يكون أكبر من صفر');
    }
    settings = settings.copyWith(exchangeRate: nextRate);
    await db.saveSettings(settings);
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

  Future<void> closeActiveShift() async {
    final current = activeShift;
    if (current == null) return;
    final completed = sales.where((s) => s.shiftId == current.id && !s.isVoided).toList();
    final total = completed.fold<int>(0, (sum, s) => sum + s.totalSyp);
    final closed = current.copyWith(
      status: 'closed',
      closedAt: DateTime.now().toIso8601String(),
      totalSalesSyp: total,
      invoiceCount: completed.length,
    );
    await db.saveShift(closed);
    shifts = await db.listShifts();
    notifyListeners();
  }
}
