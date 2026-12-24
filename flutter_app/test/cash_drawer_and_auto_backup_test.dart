import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/models/models.dart';
import 'package:path/path.dart' as p;

void main() {
  test('closeActiveShift records expected cash, counted cash, and surplus/shortage diff', () async {
    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();
    await state.updateExchangeRate(10000);
    await state.openShift('أحمد');

    final prod = await state.saveProductFromInput(
      name: 'زيت نباتي',
      rawPrice: 2.0, // 20,000 SYP
      priceInputCurrency: 'usd',
      quantity: 10,
    );

    await state.completeSale(
      cart: [
        SaleItem(
          productId: prod.id,
          name: prod.name,
          unit: prod.unit,
          qty: 2,
          unitPriceUsd: 2.0,
          unitPriceSyp: 20000,
          lineTotalSyp: 40000,
        ),
      ],
      paidSyp: '40000',
      paymentMethod: 'cash',
    );

    // Shortage case: expected 40,000, counted 38,500 -> diff = -1,500
    final closed = await state.closeActiveShift(countedCashSyp: 38500);
    expect(closed, isNotNull);
    expect(closed!.expectedCashSyp, 40000);
    expect(closed.countedCashSyp, 38500);
    expect(closed.cashDiffSyp, -1500);

    // JSON round-trip preserves cash drawer reconciliation
    final jsonText = state.exportBackupJson();
    final restoredState = AppState(db: InMemoryAppStore());
    await restoredState.restoreFromBackupJson(jsonText);
    expect(restoredState.shifts.first.expectedCashSyp, 40000);
    expect(restoredState.shifts.first.countedCashSyp, 38500);
    expect(restoredState.shifts.first.cashDiffSyp, -1500);
  });

  test('runDailyAutoBackup writes daily JSON to target folder, skips duplicate same-day run, and handles missing USB gracefully', () async {
    final tmpDir = await Directory.systemTemp.createTemp('khair_usb_backup_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });

    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();
    await state.saveProductFromInput(
      name: 'سكر أبيض',
      rawPrice: 1.0,
      priceInputCurrency: 'usd',
      quantity: 20,
    );

    await state.configureAutoBackup(enabled: true, directoryPath: tmpDir.path);
    final day = DateTime(2026, 12, 24);

    // First run writes daily JSON file
    final r1 = await state.runDailyAutoBackup(now: day);
    expect(r1.status, AutoBackupStatus.success);
    final expectedFile = File(p.join(tmpDir.path, 'khair-al-sham-auto-2026-12-24.json'));
    expect(await expectedFile.exists(), isTrue);
    expect(await expectedFile.readAsString(), contains('سكر أبيض'));

    // Second non-forced run on same day returns alreadyDone
    final r2 = await state.runDailyAutoBackup(now: day);
    expect(r2.status, AutoBackupStatus.alreadyDone);

    // Unplugged USB / non-existent folder fails gracefully without throwing
    await state.configureAutoBackup(
      enabled: true,
      directoryPath: p.join(tmpDir.path, 'missing_usb_drive'),
    );
    final r3 = await state.runDailyAutoBackup(force: true, now: day);
    expect(r3.status, AutoBackupStatus.failed);
    expect(state.lastAutoBackupError, isNotNull);
  });
}
