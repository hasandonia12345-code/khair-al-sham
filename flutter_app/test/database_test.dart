import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/domain/backup_codec.dart';
import 'package:khair_al_sham/models/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('AppDatabase saves, reads, and restores web-compatible JSON backup', () async {
    final db = await AppDatabase.openInMemory(databaseFactoryFfi);
    addTearDown(db.close);

    const now = '2026-12-23T12:00:00.000Z';
    const product = Product(
      id: 'p1',
      name: 'زيت دوار الشمس',
      barcode: '621009',
      priceUsd: 1.5,
      price: 22500,
      quantity: 12,
      minStock: 4,
      costPrice: 18000,
      createdAt: now,
      updatedAt: now,
    );

    await db.saveSettings(const AppSettings(exchangeRate: 15200));
    await db.saveProduct(product);

    final settings = await db.getSettings();
    final products = await db.listProducts();
    expect(settings.exchangeRate, 15200);
    expect(products.length, 1);
    expect(products.first.costPrice, 18000);

    final backupJson = encodeBackupJson(
      settings: const AppSettings(exchangeRate: 16000),
      products: const [product],
      shifts: const [Shift(id: 's1', workerName: 'أحمد', openedAt: now)],
      sales: const [],
      shortages: const [
        Shortage(id: 'sh1', name: 'سكر', createdAt: now, updatedAt: now),
      ],
      customers: const [
        Customer(id: 'c1', name: 'حسن', createdAt: now, updatedAt: now),
      ],
      debtEntries: const [
        DebtEntry(id: 'd1', customerId: 'c1', amountSyp: 25000, createdAt: now),
      ],
    );

    await db.restoreBackup(parseBackupJson(backupJson));

    expect((await db.getSettings()).exchangeRate, 16000);
    expect((await db.listShifts()).single.workerName, 'أحمد');
    expect((await db.listShortages()).single.name, 'سكر');
    expect((await db.listCustomers()).single.name, 'حسن');
    expect((await db.listDebtEntries()).single.amountSyp, 25000);
  });
}
