import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/pricing.dart';
import 'package:khair_al_sham/domain/sales_logic.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('parseNumber thousands & decimal separator handling', () {
    test('parses thousands commas, decimal commas, and Arabic digits accurately', () {
      expect(parseNumber('15,000'), 15000.0);
      expect(parseNumber('1,500,000'), 1500000.0);
      expect(parseNumber('1,500.25'), 1500.25);
      expect(parseNumber('1,5'), 1.5);
      expect(parseNumber('0,25'), 0.25);
      expect(parseNumber('١٥٬٠٠٠'), 15000.0);
      expect(parseNumber('٢٫٥'), 2.5);
      expect(parseNumber('1,2,3'), isNull);
      expect(parseNumber(''), isNull);
    });
  });

  group('Atomic SQLite sale & void transactions', () {
    test('commitSaleTransaction and voidSaleTransaction keep stock, sales, and debts in sync', () async {
      final db = await AppDatabase.openInMemory(databaseFactoryFfi);
      addTearDown(db.close);

      final state = AppState(db: db);
      await state.reloadAll();
      await state.updateExchangeRate(15000);

      final prod = await state.saveProductFromInput(
        name: 'أرز بسمتي 1 كغ',
        rawPrice: 30000,
        priceInputCurrency: 'syp',
        rawCostPrice: 22000,
        costInputCurrency: 'syp',
        quantity: 10,
      );
      final customer = await state.addQuickCustomer(name: 'أبو خالد');
      await state.openShift('أحمد');

      final cart = addItemToCart(const [], prod, exchangeRate: 15000, qty: 3);
      final sale = await state.completeSale(
        cart: cart,
        paidSyp: '30000',
        paymentMethod: 'credit',
        customerId: customer.id,
        customerName: customer.name,
      );

      expect(state.products.first.quantity, 7.0);
      expect(state.sales.length, 1);
      expect(state.debtEntries.length, 1);
      expect(state.debtEntries.first.amountSyp, 60000);

      await state.voidSale(sale.id);
      expect(state.products.first.quantity, 10.0);
      expect(state.sales.first.isVoided, isTrue);
      expect(state.debtEntries, isEmpty);
    });
  });
}
