import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/sales_logic.dart';

void main() {
  test('AppState Phase 2: products CRUD, duplicate barcode guard, credit sale, and voidSale', () async {
    final store = InMemoryAppStore();
    final state = AppState(db: store);
    await state.reloadAll();

    await state.openShift('أحمد');
    final prod = await state.saveProductFromInput(
      name: 'متة خارطة',
      barcode: '621001',
      rawPrice: 2.0,
      priceInputCurrency: 'usd',
      quantity: 10,
      minStock: 3,
      costPrice: 22000,
    );
    expect(state.products.length, 1);
    expect(prod.price, 30000);

    // Reject duplicate barcode
    expect(
      () => state.saveProductFromInput(
        name: 'مادة أخرى',
        barcode: '621001',
        rawPrice: 1.0,
      ),
      throwsArgumentError,
    );

    final customer = await state.addQuickCustomer(name: 'حسن', phone: '٠٩١٢٣٤٥٦٧٨');
    expect(customer.phone, '0912345678');

    final cart = addItemToCart(const [], prod, exchangeRate: 15000, qty: 2);
    final sale = await state.completeSale(
      cart: cart,
      paidSyp: '20000',
      paymentMethod: 'credit',
      customerId: customer.id,
      customerName: customer.name,
    );

    expect(sale.totalSyp, 60000);
    expect(sale.debtAmountSyp, 40000);
    expect(state.products.single.quantity, 8.0);
    expect(state.debtEntries.length, 1);
    expect(state.debtEntries.single.amountSyp, 40000);
    expect(state.getActiveShiftSummary().totalSyp, 60000);
    expect(state.getTopSellingProducts().first.id, prod.id);

    // Void sale restores stock and removes linked debt
    await state.voidSale(sale.id);
    expect(state.sales.single.isVoided, isTrue);
    expect(state.products.single.quantity, 10.0);
    expect(state.debtEntries, isEmpty);
    expect(state.getActiveShiftSummary().totalSyp, 0);
  });
}
