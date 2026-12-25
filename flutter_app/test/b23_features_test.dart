import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/expiry_logic.dart';
import 'package:khair_al_sham/models/models.dart';
import 'package:khair_al_sham/services/owner_pin_service.dart';

void main() {
  group('Hold / Park Cart', () {
    test('holds, lists, resumes, and removes parked carts cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(db: InMemoryAppStore());
      await state.reloadAll();

      const item = SaleItem(
        productId: 'p1',
        name: 'حليب طازج',
        qty: 2,
        unitPriceUsd: 1.0,
        unitPriceSyp: 15000,
        lineTotalSyp: 30000,
      );

      final held1 = state.holdCart(const [item]);
      expect(state.heldCarts.length, 1);
      expect(held1.totalSyp, 30000);

      final held2 = state.holdCart(const [item], label: 'زبون المعجنات');
      expect(state.heldCarts.length, 2);
      expect(held2.label, 'زبون المعجنات');

      final resumed = state.resumeHeldCart(held1.id);
      expect(resumed, isNotNull);
      expect(resumed!.items.length, 1);
      expect(state.heldCarts.length, 1);

      state.removeHeldCart(held2.id);
      expect(state.heldCarts, isEmpty);
    });
  });

  group('Expiry date parsing & alerts', () {
    test('parses YYYY-MM-DD, DD/MM/YYYY, YYYY-MM, and Arabic digits', () {
      expect(parseProductExpiryDate('2026-12-31'), DateTime(2026, 12, 31));
      expect(parseProductExpiryDate('15/01/2027'), DateTime(2027, 1, 15));
      expect(parseProductExpiryDate('٢٠٢٧-٠٢'), DateTime(2027, 2, 28));
      expect(parseProductExpiryDate('invalid'), isNull);
    });

    test('detects expired and expiring-soon products sorted by urgency', () {
      final now = DateTime(2026, 12, 25);
      const expired = Product(
        id: 'e1',
        name: 'لبن زبادي',
        priceUsd: 1.0,
        price: 15000,
        quantity: 5,
        expiryDate: '2026-12-20',
        createdAt: '2026-01-01T00:00:00.000Z',
        updatedAt: '2026-01-01T00:00:00.000Z',
      );
      const soon = Product(
        id: 'e2',
        name: 'جبنة شلل',
        priceUsd: 2.0,
        price: 30000,
        quantity: 8,
        expiryDate: '2027-01-10',
        createdAt: '2026-01-01T00:00:00.000Z',
        updatedAt: '2026-01-01T00:00:00.000Z',
      );
      const safe = Product(
        id: 'e3',
        name: 'رز بسمتي',
        priceUsd: 2.0,
        price: 30000,
        quantity: 20,
        expiryDate: '2027-08-01',
        createdAt: '2026-01-01T00:00:00.000Z',
        updatedAt: '2026-01-01T00:00:00.000Z',
      );

      final alerts = getExpiringProducts([safe, soon, expired], now: now);
      expect(alerts.map((a) => a.product.id).toList(), ['e1', 'e2']);
      expect(alerts[0].isExpired, isTrue);
      expect(alerts[0].daysRemaining, -5);
      expect(alerts[1].isExpired, isFalse);
      expect(alerts[1].daysRemaining, 16);
    });
  });

  group('Auto-backup 7-file rotation', () {
    test('keeps only the 7 newest khair-al-sham-auto-*.json files', () async {
      SharedPreferences.setMockInitialValues({});
      final tempDir = await Directory.systemTemp.createTemp('khair_backup_rot_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      // Seed 9 older auto-backup files
      for (var day = 1; day <= 9; day++) {
        final d = day.toString().padLeft(2, '0');
        final f = File(p.join(tempDir.path, 'khair-al-sham-auto-2026-12-$d.json'));
        await f.writeAsString('{}');
      }

      final state = AppState(db: InMemoryAppStore());
      await state.reloadAll();
      await state.configureAutoBackup(enabled: true, directoryPath: tempDir.path);
      final res = await state.runDailyAutoBackup(
        force: true,
        now: DateTime(2026, 12, 25),
      );
      expect(res.isSuccess, isTrue);

      final remaining = (await tempDir.list().toList())
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .toList()
        ..sort();
      expect(remaining.length, 7);
      expect(remaining.contains('khair-al-sham-auto-2026-12-25.json'), isTrue);
      expect(remaining.contains('khair-al-sham-auto-2026-12-01.json'), isFalse);
      expect(remaining.contains('khair-al-sham-auto-2026-12-02.json'), isFalse);
      expect(remaining.contains('khair-al-sham-auto-2026-12-03.json'), isFalse);
    });
  });

  group('Owner PIN protection', () {
    test('validates 4-6 digits, hashes securely, locks, unlocks, and removes PIN', () async {
      SharedPreferences.setMockInitialValues({});
      expect(OwnerPinService.isValidPinFormat('123'), isFalse);
      expect(OwnerPinService.isValidPinFormat('1234'), isTrue);
      expect(OwnerPinService.isValidPinFormat('١٢٣٤٥٦'), isTrue);
      expect(OwnerPinService.isValidPinFormat('12ab'), isFalse);

      final state = AppState(db: InMemoryAppStore());
      await state.reloadAll();
      expect(state.hasOwnerPin, isFalse);
      expect(state.isOwnerLocked, isFalse);

      await state.setOwnerPin('2580');
      expect(state.hasOwnerPin, isTrue);
      expect(state.isOwnerLocked, isFalse);

      state.lockOwnerSession();
      expect(state.isOwnerLocked, isTrue);

      expect(await state.verifyAndUnlockOwnerPin('0000'), isFalse);
      expect(state.isOwnerLocked, isTrue);

      expect(await state.verifyAndUnlockOwnerPin('٢٥٨٠'), isTrue);
      expect(state.isOwnerLocked, isFalse);

      expect(await state.removeOwnerPin('1111'), isFalse);
      expect(state.hasOwnerPin, isTrue);

      expect(await state.removeOwnerPin('2580'), isTrue);
      expect(state.hasOwnerPin, isFalse);
      expect(state.isOwnerLocked, isFalse);
    });
  });
}
