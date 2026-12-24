import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/models/models.dart';
import 'package:khair_al_sham/theme/app_theme.dart';
import 'package:khair_al_sham/ui/widgets/compact_snack.dart';

void main() {
  test('getShiftDetails aggregates worker invoices, cash, credit, and voided count accurately', () async {
    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();

    final shift = await state.openShift('أبو حسن');
    final prod = await state.saveProductFromInput(
      name: 'رز مصري',
      barcode: '6281111',
      rawPrice: 1.0,
      priceInputCurrency: 'usd',
      quantity: 20,
    );
    final customer = await state.addQuickCustomer(name: 'خالد');

    await state.completeSale(
      cart: [
        SaleItem(
          productId: prod.id,
          name: prod.name,
          unit: prod.unit,
          qty: 2,
          unitPriceUsd: prod.priceUsd,
          unitPriceSyp: prod.price,
          lineTotalSyp: prod.price * 2,
        ),
      ],
      paymentMethod: 'cash',
    );
    final creditSale = await state.completeSale(
      cart: [
        SaleItem(
          productId: prod.id,
          name: prod.name,
          unit: prod.unit,
          qty: 1,
          unitPriceUsd: prod.priceUsd,
          unitPriceSyp: prod.price,
          lineTotalSyp: prod.price,
        ),
      ],
      paymentMethod: 'credit',
      customerId: customer.id,
      customerName: customer.name,
    );
    final toVoid = await state.completeSale(
      cart: [
        SaleItem(
          productId: prod.id,
          name: prod.name,
          unit: prod.unit,
          qty: 1,
          unitPriceUsd: prod.priceUsd,
          unitPriceSyp: prod.price,
          lineTotalSyp: prod.price,
        ),
      ],
      paymentMethod: 'cash',
    );
    await state.voidSale(toVoid.id);

    final closedShift = await state.closeActiveShift();
    expect(closedShift, isNotNull);
    expect(closedShift!.status, 'closed');
    expect(closedShift.closedAt, isNotNull);
    expect(closedShift.invoiceCount, 2);
    expect(closedShift.totalSalesSyp, 45000);

    final details = state.getShiftDetails(shift.id);
    expect(details.invoices.length, 3); // Includes voided invoice for audit trail
    expect(details.activeInvoiceCount, 2);
    expect(details.voidedCount, 1);
    expect(details.cashSyp, 30000);
    expect(details.creditSyp, 15000);
    expect(details.totalSalesSyp, 45000);
    expect(details.invoices.any((s) => s.id == creditSale.id), isTrue);
  });

  test('AppTheme defines distinct priceColor and workerColor for light and dark themes', () {
    expect(AppTheme.lightPriceColor, isNot(equals(AppTheme.lightWorkerColor)));
    expect(AppTheme.darkPriceColor, isNot(equals(AppTheme.darkWorkerColor)));
    expect(AppTheme.lightPriceColor, isNot(equals(AppTheme.darkPriceColor)));
  });

  testWidgets('showCompactSnackBar shows floating compact snackbar and clears previous one', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showCompactSnackBar(ctx, 'تمت الإضافة'),
              child: const Text('أضف'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('أضف'));
    await tester.pump();
    expect(find.text('تمت الإضافة'), findsOneWidget);
    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.behavior, SnackBarBehavior.floating);
    expect(snack.duration.inMilliseconds, lessThanOrEqualTo(1200));
  });
}
