import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/import_parser.dart';
import 'package:khair_al_sham/domain/sales_logic.dart';

void main() {
  group('Phase 3 AppState & ImportParser', () {
    test('CSV import creates new products, updates matching barcode, and skips example rows', () async {
      final state = AppState(db: InMemoryAppStore());
      await state.reloadAll();

      await state.saveProductFromInput(
        name: 'زيت قديم',
        barcode: '621001',
        rawPrice: 1.0,
        priceInputCurrency: 'usd',
        quantity: 2,
      );

      const csv = '''
الباركود,اسم المادة,سعر البيع,العملة,الكمية,حد النقص,الوحدة,التصنيف,سعر الشراء
EX-621001,[مثال] مادة تجريبية,2,usd,5,1,piece,عام,20000
621001,زيت دوار الشمس 1 لتر,2.5,usd,10,3,piece,زيوت,30000
621002,سكر أبيض,15000,syp,20,5,kg,مواد غذائية,12000
''';

      final rows = parseCsvRows(csv);
      final result = await state.importProductsBatch(rows);

      expect(result.skippedCount, 1);
      expect(result.updatedCount, 1);
      expect(result.createdCount, 1);
      expect(result.errors, isEmpty);
      expect(state.products.length, 2);

      final oil = state.products.firstWhere((p) => p.barcode == '621001');
      expect(oil.name, 'زيت دوار الشمس 1 لتر');
      expect(oil.quantity, 10.0);
      expect(oil.costPrice, 30000);
    });

    test('Shortages CRUD and quick stocktake update badge count and inventory', () async {
      final state = AppState(db: InMemoryAppStore());
      await state.reloadAll();

      final p = await state.saveProductFromInput(
        name: 'شاي أحمر',
        rawPrice: 1.5,
        quantity: 2,
        minStock: 5,
      );
      expect(state.shortagesBadgeCount, 1);

      final s = await state.addManualShortage(name: 'أكياس نايلون', note: 'حجم وسط');
      expect(state.shortagesBadgeCount, 2);

      await state.toggleShortageStatus(s.id);
      expect(state.shortages.first.status, 'ordered');
      expect(state.shortagesBadgeCount, 1);

      await state.applyStocktake(p.id, 12);
      expect(state.products.first.quantity, 12.0);
      expect(state.shortagesBadgeCount, 0);

      await state.deleteShortage(s.id);
      expect(state.shortages, isEmpty);
    });

    test('Debts ledger tracks balance across debt/payment entries and deletes cleanly', () async {
      final state = AppState(db: InMemoryAppStore());
      await state.reloadAll();

      final customer = await state.addQuickCustomer(name: 'أبو خالد', phone: '0933123456');
      await state.addDebtEntry(customerId: customer.id, type: 'debt', amountSyp: 50000, note: 'أغراض');
      await state.addDebtEntry(customerId: customer.id, type: 'payment', amountSyp: 20000, note: 'دفعة');

      expect(calculateCustomerBalance(state.debtEntries, customer.id), 30000);

      await state.deleteCustomer(customer.id);
      expect(state.customers, isEmpty);
      expect(state.debtEntries, isEmpty);
    });

    test('JSON backup export and restore round-trips all stores', () async {
      final stateA = AppState(db: InMemoryAppStore());
      await stateA.reloadAll();
      await stateA.updateExchangeRate(16000);
      await stateA.saveProductFromInput(name: 'قهوة شامية', rawPrice: 2.0, quantity: 8);
      await stateA.addManualShortage(name: 'سكر ناعم');
      final c = await stateA.addQuickCustomer(name: 'سامر');
      await stateA.addDebtEntry(customerId: c.id, type: 'debt', amountSyp: 15000);

      final jsonText = stateA.exportBackupJson();

      final stateB = AppState(db: InMemoryAppStore());
      await stateB.reloadAll();
      final bundle = await stateB.restoreFromBackupJson(jsonText);

      expect(bundle.products.length, 1);
      expect(stateB.settings.exchangeRate, 16000);
      expect(stateB.products.first.name, 'قهوة شامية');
      expect(stateB.shortages.length, 1);
      expect(stateB.customers.length, 1);
      expect(calculateCustomerBalance(stateB.debtEntries, c.id), 15000);
    });
  });
}
