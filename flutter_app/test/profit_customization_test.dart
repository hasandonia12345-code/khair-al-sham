import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/reports_logic.dart';
import 'package:khair_al_sham/domain/sales_logic.dart';

void main() {
  group('Custom pricing and paid-minus-cost profit tracking', () {
    test('saveProductFromInput supports USD and SYP costPrice and snapshots unitCostSyp on sale', () async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();
      await state.updateExchangeRate(15000);

      final prod = await state.saveProductFromInput(
        name: 'قهوة 250غ',
        rawPrice: 2.0,
        priceInputCurrency: 'usd', // 30,000 SYP
        rawCostPrice: 1.5,
        costInputCurrency: 'usd', // 22,500 SYP
        quantity: 10,
      );
      expect(prod.price, 30000);
      expect(prod.costPrice, 22500);

      await state.openShift('أحمد');
      final cart = addItemToCart(const [], prod, exchangeRate: 15000, qty: 2);
      expect(cart.first.unitCostSyp, 22500);

      // Sell at custom paid amount: 55,000 SYP instead of 60,000 SYP (cost = 45,000)
      final profitPreview = calculateCartCostAndProfit(cart, finalAmountSyp: 55000);
      expect(profitPreview.totalCostSyp, 45000);
      expect(profitPreview.estimatedProfitSyp, 10000);

      await state.completeSale(
        cart: cart,
        paidSyp: '55000',
        paymentMethod: 'cash',
        customTotalSyp: 55000,
      );

      // Profit reflects immediately in sales report
      final report1 = buildSalesReport(
        sales: state.sales,
        products: state.products,
        period: 'all',
      );
      expect(report1.totalSalesSyp, 55000);
      expect(report1.estimatedProfitSyp, 10000);

      // Changing product cost later does NOT alter historical sale profit
      await state.saveProductFromInput(
        id: prod.id,
        name: prod.name,
        rawPrice: 2.5,
        priceInputCurrency: 'usd',
        rawCostPrice: 28000,
        costInputCurrency: 'syp',
        quantity: 8,
      );
      final report2 = buildSalesReport(
        sales: state.sales,
        products: state.products,
        period: 'all',
      );
      expect(report2.estimatedProfitSyp, 10000);
    });

    test('updateCartItemPrice recalculates line total and profit immediately', () async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();
      await state.updateExchangeRate(15000);

      final prod = await state.saveProductFromInput(
        name: 'شاي 500غ',
        rawPrice: 20000,
        priceInputCurrency: 'syp',
        rawCostPrice: 14000,
        costInputCurrency: 'syp',
        quantity: 5,
      );

      var cart = addItemToCart(const [], prod, exchangeRate: 15000, qty: 2);
      // Customize selling price from 20,000 to 25,000 per piece -> total 50,000, cost 28,000 -> profit 22,000
      cart = updateCartItemPrice(cart, prod.id, 25000, exchangeRate: 15000);
      expect(cart.first.lineTotalSyp, 50000);

      await state.openShift('سالم');
      await state.completeSale(cart: cart, paymentMethod: 'cash');

      final report = buildSalesReport(
        sales: state.sales,
        products: state.products,
        period: 'all',
      );
      expect(report.totalSalesSyp, 50000);
      expect(report.estimatedProfitSyp, 22000);
    });
  });
}
