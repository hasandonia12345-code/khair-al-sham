import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../domain/backup_codec.dart';
import '../models/models.dart';

abstract class AppStore {
  Future<AppSettings> getSettings();
  Future<void> saveSettings(AppSettings settings);

  Future<List<Product>> listProducts();
  Future<void> saveProduct(Product product);
  Future<void> deleteProduct(String id);

  Future<List<Shift>> listShifts();
  Future<void> saveShift(Shift shift);

  Future<List<Sale>> listSales();
  Future<void> saveSale(Sale sale);

  Future<List<Shortage>> listShortages();
  Future<void> saveShortage(Shortage item);
  Future<void> deleteShortage(String id);

  Future<List<Customer>> listCustomers();
  Future<void> saveCustomer(Customer customer);
  Future<void> deleteCustomer(String id);

  Future<List<DebtEntry>> listDebtEntries();
  Future<void> saveDebtEntry(DebtEntry entry);
  Future<void> deleteDebtEntry(String id);

  Future<void> commitSaleTransaction({
    required Sale sale,
    required List<Product> updatedProducts,
    DebtEntry? debtEntry,
  });

  Future<void> voidSaleTransaction({
    required Sale voidedSale,
    required List<Product> restoredProducts,
    required List<String> debtEntryIdsToDelete,
  });

  Future<void> restoreBackup(BackupBundle bundle);
}

class InMemoryAppStore implements AppStore {
  AppSettings _settings = const AppSettings();
  final Map<String, Product> _products = {};
  final Map<String, Shift> _shifts = {};
  final Map<String, Sale> _sales = {};
  final Map<String, Shortage> _shortages = {};
  final Map<String, Customer> _customers = {};
  final Map<String, DebtEntry> _debtEntries = {};

  @override
  Future<AppSettings> getSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  @override
  Future<List<Product>> listProducts() async => _products.values.toList();

  @override
  Future<void> saveProduct(Product product) async {
    _products[product.id] = product;
  }

  @override
  Future<void> deleteProduct(String id) async {
    _products.remove(id);
  }

  @override
  Future<List<Shift>> listShifts() async => _shifts.values.toList();

  @override
  Future<void> saveShift(Shift shift) async {
    _shifts[shift.id] = shift;
  }

  @override
  Future<List<Sale>> listSales() async => _sales.values.toList();

  @override
  Future<void> saveSale(Sale sale) async {
    _sales[sale.id] = sale;
  }

  @override
  Future<List<Shortage>> listShortages() async => _shortages.values.toList();

  @override
  Future<void> saveShortage(Shortage item) async {
    _shortages[item.id] = item;
  }

  @override
  Future<void> deleteShortage(String id) async {
    _shortages.remove(id);
  }

  @override
  Future<List<Customer>> listCustomers() async => _customers.values.toList();

  @override
  Future<void> saveCustomer(Customer customer) async {
    _customers[customer.id] = customer;
  }

  @override
  Future<void> deleteCustomer(String id) async {
    _customers.remove(id);
  }

  @override
  Future<List<DebtEntry>> listDebtEntries() async => _debtEntries.values.toList();

  @override
  Future<void> saveDebtEntry(DebtEntry entry) async {
    _debtEntries[entry.id] = entry;
  }

  @override
  Future<void> deleteDebtEntry(String id) async {
    _debtEntries.remove(id);
  }

  @override
  Future<void> commitSaleTransaction({
    required Sale sale,
    required List<Product> updatedProducts,
    DebtEntry? debtEntry,
  }) async {
    _sales[sale.id] = sale;
    for (final p in updatedProducts) {
      _products[p.id] = p;
    }
    if (debtEntry != null) {
      _debtEntries[debtEntry.id] = debtEntry;
    }
  }

  @override
  Future<void> voidSaleTransaction({
    required Sale voidedSale,
    required List<Product> restoredProducts,
    required List<String> debtEntryIdsToDelete,
  }) async {
    _sales[voidedSale.id] = voidedSale;
    for (final p in restoredProducts) {
      _products[p.id] = p;
    }
    for (final id in debtEntryIdsToDelete) {
      _debtEntries.remove(id);
    }
  }

  @override
  Future<void> restoreBackup(BackupBundle bundle) async {
    _settings = bundle.settings;
    _products
      ..clear()
      ..addEntries(bundle.products.map((e) => MapEntry(e.id, e)));
    _shifts
      ..clear()
      ..addEntries(bundle.shifts.map((e) => MapEntry(e.id, e)));
    _sales
      ..clear()
      ..addEntries(bundle.sales.map((e) => MapEntry(e.id, e)));
    _shortages
      ..clear()
      ..addEntries(bundle.shortages.map((e) => MapEntry(e.id, e)));
    _customers
      ..clear()
      ..addEntries(bundle.customers.map((e) => MapEntry(e.id, e)));
    _debtEntries
      ..clear()
      ..addEntries(bundle.debtEntries.map((e) => MapEntry(e.id, e)));
  }
}

class AppDatabase implements AppStore {
  AppDatabase._(this._db);

  final Database _db;

  static bool _ffiInitialized = false;

  static Future<AppDatabase> open({String? dbPath}) async {
    final isDesktopOs = Platform.isWindows || Platform.isLinux;
    if (isDesktopOs && !_ffiInitialized) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      _ffiInitialized = true;
    }

    String targetPath;
    if (dbPath != null) {
      targetPath = dbPath;
    } else if (isDesktopOs) {
      final supportDir = await getApplicationSupportDirectory();
      await supportDir.create(recursive: true);
      targetPath = p.join(supportDir.path, 'khair_al_sham.db');
    } else {
      targetPath = p.join(await getDatabasesPath(), 'khair_al_sham.db');
    }

    final db = await openDatabase(
      targetPath,
      version: 4,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    return AppDatabase._(db);
  }

  static Future<AppDatabase> openInMemory(DatabaseFactory factory) async {
    final db = await factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      for (final col in ['expected_cash_syp', 'counted_cash_syp', 'cash_diff_syp']) {
        try {
          await db.execute('ALTER TABLE shifts ADD COLUMN $col INTEGER');
        } catch (_) {
          // Column may already exist on migrated databases
        }
      }
    }
    if (oldVersion < 3) {
      try {
        await db.execute('ALTER TABLE products ADD COLUMN cost_price_usd REAL');
      } catch (_) {
        // Column may already exist on migrated databases
      }
      final settingsRows = await db.query(
        'settings',
        where: 'key = ?',
        whereArgs: ['app'],
      );
      final currentRate = settingsRows.isNotEmpty
          ? ((settingsRows.first['exchange_rate'] as num?)?.toDouble() ?? 15000.0)
          : 15000.0;
      final safeRate = currentRate > 0 ? currentRate : 15000.0;
      await db.rawUpdate(
        'UPDATE products SET cost_price_usd = ROUND(CAST(cost_price AS REAL) / ?, 6) '
        'WHERE cost_price IS NOT NULL AND cost_price_usd IS NULL',
        [safeRate],
      );
    }
    if (oldVersion < 4) {
      for (final stmt in [
        "ALTER TABLE products ADD COLUMN price_currency TEXT NOT NULL DEFAULT 'usd'",
        "ALTER TABLE products ADD COLUMN cost_currency TEXT NOT NULL DEFAULT 'syp'",
      ]) {
        try {
          await db.execute(stmt);
        } catch (_) {
          // Column may already exist on migrated databases
        }
      }
      await db.rawUpdate(
        "UPDATE products SET cost_currency = 'usd' WHERE cost_price_usd IS NOT NULL",
      );
    }
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        currency TEXT NOT NULL,
        exchange_rate REAL NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE products (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        barcode TEXT NOT NULL,
        price_usd REAL NOT NULL,
        price INTEGER NOT NULL,
        quantity REAL NOT NULL,
        min_stock REAL NOT NULL,
        unit TEXT NOT NULL,
        category TEXT NOT NULL,
        price_currency TEXT NOT NULL DEFAULT 'usd',
        cost_price INTEGER,
        cost_price_usd REAL,
        cost_currency TEXT NOT NULL DEFAULT 'syp',
        expiry_date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE shifts (
        id TEXT PRIMARY KEY,
        worker_name TEXT NOT NULL,
        status TEXT NOT NULL,
        opened_at TEXT NOT NULL,
        closed_at TEXT,
        total_sales_syp INTEGER NOT NULL,
        invoice_count INTEGER NOT NULL,
        expected_cash_syp INTEGER,
        counted_cash_syp INTEGER,
        cash_diff_syp INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE sales (
        id TEXT PRIMARY KEY,
        shift_id TEXT NOT NULL,
        worker_name TEXT NOT NULL,
        items_json TEXT NOT NULL,
        total_syp INTEGER NOT NULL,
        paid_syp INTEGER NOT NULL,
        change_syp INTEGER NOT NULL,
        debt_amount_syp INTEGER NOT NULL,
        payment_method TEXT NOT NULL,
        customer_id TEXT,
        customer_name TEXT NOT NULL,
        exchange_rate REAL NOT NULL,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        voided_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE shortages (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        note TEXT NOT NULL,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE customers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        note TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE debt_entries (
        id TEXT PRIMARY KEY,
        customer_id TEXT NOT NULL,
        type TEXT NOT NULL,
        amount_syp INTEGER NOT NULL,
        note TEXT NOT NULL,
        sale_id TEXT,
        worker_name TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> close() => _db.close();

  @override
  Future<AppSettings> getSettings() async {
    final rows = await _db.query('settings', where: 'key = ?', whereArgs: ['app']);
    if (rows.isEmpty) return const AppSettings();
    final row = rows.first;
    return AppSettings(
      currency: (row['currency'] as String?) ?? 'ل.س',
      exchangeRate: (row['exchange_rate'] as num?)?.toDouble() ?? 15000.0,
    );
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    await _db.insert(
      'settings',
      {
        'key': 'app',
        'currency': settings.currency,
        'exchange_rate': settings.exchangeRate,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Product>> listProducts() async {
    final rows = await _db.query('products', orderBy: 'updated_at DESC');
    return rows.map(Product.fromDbMap).toList();
  }

  @override
  Future<void> saveProduct(Product product) async {
    await _db.insert(
      'products',
      product.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteProduct(String id) async {
    await _db.delete('products', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<List<Shift>> listShifts() async {
    final rows = await _db.query('shifts', orderBy: 'opened_at DESC');
    return rows.map(Shift.fromDbMap).toList();
  }

  @override
  Future<void> saveShift(Shift shift) async {
    await _db.insert(
      'shifts',
      shift.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Sale>> listSales() async {
    final rows = await _db.query('sales', orderBy: 'created_at DESC');
    return rows.map(Sale.fromDbMap).toList();
  }

  @override
  Future<void> saveSale(Sale sale) async {
    await _db.insert(
      'sales',
      sale.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<Shortage>> listShortages() async {
    final rows = await _db.query('shortages', orderBy: 'created_at DESC');
    return rows.map(Shortage.fromDbMap).toList();
  }

  @override
  Future<void> saveShortage(Shortage item) async {
    await _db.insert(
      'shortages',
      item.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteShortage(String id) async {
    await _db.delete('shortages', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<List<Customer>> listCustomers() async {
    final rows = await _db.query('customers', orderBy: 'name ASC');
    return rows.map(Customer.fromDbMap).toList();
  }

  @override
  Future<void> saveCustomer(Customer customer) async {
    await _db.insert(
      'customers',
      customer.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteCustomer(String id) async {
    await _db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<List<DebtEntry>> listDebtEntries() async {
    final rows = await _db.query('debt_entries', orderBy: 'created_at DESC');
    return rows.map(DebtEntry.fromDbMap).toList();
  }

  @override
  Future<void> saveDebtEntry(DebtEntry entry) async {
    await _db.insert(
      'debt_entries',
      entry.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteDebtEntry(String id) async {
    await _db.delete('debt_entries', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> commitSaleTransaction({
    required Sale sale,
    required List<Product> updatedProducts,
    DebtEntry? debtEntry,
  }) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'sales',
        sale.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      for (final p in updatedProducts) {
        await txn.insert(
          'products',
          p.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (debtEntry != null) {
        await txn.insert(
          'debt_entries',
          debtEntry.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<void> voidSaleTransaction({
    required Sale voidedSale,
    required List<Product> restoredProducts,
    required List<String> debtEntryIdsToDelete,
  }) async {
    await _db.transaction((txn) async {
      await txn.insert(
        'sales',
        voidedSale.toDbMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      for (final p in restoredProducts) {
        await txn.insert(
          'products',
          p.toDbMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final id in debtEntryIdsToDelete) {
        await txn.delete('debt_entries', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  @override
  Future<void> restoreBackup(BackupBundle bundle) async {
    await _db.transaction((txn) async {
      for (final table in const [
        'products',
        'shifts',
        'sales',
        'shortages',
        'customers',
        'debt_entries',
      ]) {
        await txn.delete(table);
      }

      await txn.insert(
        'settings',
        {
          'key': 'app',
          'currency': bundle.settings.currency,
          'exchange_rate': bundle.settings.exchangeRate,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      for (final p in bundle.products) {
        await txn.insert('products', p.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final s in bundle.shifts) {
        await txn.insert('shifts', s.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final sale in bundle.sales) {
        await txn.insert('sales', sale.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final sh in bundle.shortages) {
        await txn.insert('shortages', sh.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final c in bundle.customers) {
        await txn.insert('customers', c.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final d in bundle.debtEntries) {
        await txn.insert('debt_entries', d.toDbMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }
}
