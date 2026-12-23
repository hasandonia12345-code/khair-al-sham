import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/backup_codec.dart';
import '../models/models.dart';

class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static Future<AppDatabase> open({String? dbPath}) async {
    final targetPath = dbPath ?? p.join(await getDatabasesPath(), 'khair_al_sham.db');
    final db = await openDatabase(
      targetPath,
      version: 1,
      onCreate: _onCreate,
    );
    return AppDatabase._(db);
  }

  static Future<AppDatabase> openInMemory(DatabaseFactory factory) async {
    final db = await factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(version: 1, onCreate: _onCreate),
    );
    return AppDatabase._(db);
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
        cost_price INTEGER,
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
        invoice_count INTEGER NOT NULL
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

  Future<AppSettings> getSettings() async {
    final rows = await _db.query('settings', where: 'key = ?', whereArgs: ['app']);
    if (rows.isEmpty) return const AppSettings();
    final row = rows.first;
    return AppSettings(
      currency: (row['currency'] as String?) ?? 'ل.س',
      exchangeRate: (row['exchange_rate'] as num?)?.toDouble() ?? 15000.0,
    );
  }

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

  Future<List<Product>> listProducts() async {
    final rows = await _db.query('products', orderBy: 'updated_at DESC');
    return rows.map(Product.fromDbMap).toList();
  }

  Future<void> saveProduct(Product product) async {
    await _db.insert(
      'products',
      product.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteProduct(String id) async {
    await _db.delete('products', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Shift>> listShifts() async {
    final rows = await _db.query('shifts', orderBy: 'opened_at DESC');
    return rows.map(Shift.fromDbMap).toList();
  }

  Future<void> saveShift(Shift shift) async {
    await _db.insert(
      'shifts',
      shift.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Sale>> listSales() async {
    final rows = await _db.query('sales', orderBy: 'created_at DESC');
    return rows.map(Sale.fromDbMap).toList();
  }

  Future<void> saveSale(Sale sale) async {
    await _db.insert(
      'sales',
      sale.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Shortage>> listShortages() async {
    final rows = await _db.query('shortages', orderBy: 'created_at DESC');
    return rows.map(Shortage.fromDbMap).toList();
  }

  Future<void> saveShortage(Shortage item) async {
    await _db.insert(
      'shortages',
      item.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteShortage(String id) async {
    await _db.delete('shortages', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Customer>> listCustomers() async {
    final rows = await _db.query('customers', orderBy: 'name ASC');
    return rows.map(Customer.fromDbMap).toList();
  }

  Future<void> saveCustomer(Customer customer) async {
    await _db.insert(
      'customers',
      customer.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteCustomer(String id) async {
    await _db.delete('customers', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<DebtEntry>> listDebtEntries() async {
    final rows = await _db.query('debt_entries', orderBy: 'created_at DESC');
    return rows.map(DebtEntry.fromDbMap).toList();
  }

  Future<void> saveDebtEntry(DebtEntry entry) async {
    await _db.insert(
      'debt_entries',
      entry.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteDebtEntry(String id) async {
    await _db.delete('debt_entries', where: 'id = ?', whereArgs: [id]);
  }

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
