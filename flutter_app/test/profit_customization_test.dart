import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/reports_logic.dart';
import 'package:khair_al_sham/domain/pricing.dart';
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

    test('updateExchangeRate scales USD-priced selling price and USD-priced cost together', () async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();
      await state.updateExchangeRate(15000);

      // Both selling price and cost entered in USD
      final saved = await state.saveProductFromInput(
        name: 'زيت دوار الشمس',
        rawPrice: 2.0,
        priceInputCurrency: 'usd',
        rawCostPrice: 1.5,
        costInputCurrency: 'usd',
        quantity: 10,
      );
      expect(saved.priceCurrency, 'usd');
      expect(saved.costCurrency, 'usd');
      expect(saved.price, 30000);
      expect(saved.costPrice, 22500);
      expect(saved.costPriceUsd, closeTo(1.5, 0.0001));

      // Dollar drops from 15,000 to 10,000 SYP -> both scale proportionally
      await state.updateExchangeRate(10000);
      final afterDrop = state.products.firstWhere((p) => p.id == saved.id);
      expect(afterDrop.price, 20000);
      expect(afterDrop.costPrice, 15000);
      expect(getProductSypCost(afterDrop, 10000), 15000);

      final cart = addItemToCart(const [], afterDrop, exchangeRate: 10000, qty: 1);
      expect(cart.first.unitPriceSyp, 20000);
      expect(cart.first.unitCostSyp, 15000);
      final summary = calculateCartCostAndProfit(cart, finalAmountSyp: 20000);
      expect(summary.estimatedProfitSyp, 5000);

      // Dollar rises to 20,000 SYP -> both scale proportionally
      await state.updateExchangeRate(20000);
      final afterRise = state.products.firstWhere((p) => p.id == saved.id);
      expect(afterRise.price, 40000);
      expect(afterRise.costPrice, 30000);
    });

    test('SYP-priced selling price and SYP-priced cost stay completely fixed when exchange rate changes', () async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();
      await state.updateExchangeRate(15000);

      // Both selling price and cost entered in SYP
      final localItem = await state.saveProductFromInput(
        name: 'خبز عربي محلي',
        rawPrice: 10000,
        priceInputCurrency: 'syp',
        rawCostPrice: 8000,
        costInputCurrency: 'syp',
        quantity: 20,
      );
      expect(localItem.priceCurrency, 'syp');
      expect(localItem.costCurrency, 'syp');
      expect(localItem.price, 10000);
      expect(localItem.costPrice, 8000);

      // Dollar drops to 10,000 SYP -> neither price nor cost changes
      await state.updateExchangeRate(10000);
      final afterDrop = state.products.firstWhere((p) => p.id == localItem.id);
      expect(afterDrop.price, 10000);
      expect(afterDrop.costPrice, 8000);
      expect(getProductSypPrice(afterDrop, 10000), 10000);
      expect(getProductSypCost(afterDrop, 10000), 8000);

      // Dollar jumps to 25,000 SYP -> still fixed in SYP
      await state.updateExchangeRate(25000);
      final afterJump = state.products.firstWhere((p) => p.id == localItem.id);
      expect(afterJump.price, 10000);
      expect(afterJump.costPrice, 8000);
      expect(getProductSypPrice(afterJump, 25000), 10000);
      expect(getProductSypCost(afterJump, 25000), 8000);

      final cart = addItemToCart(const [], afterJump, exchangeRate: 25000, qty: 1);
      expect(cart.first.unitPriceSyp, 10000);
      expect(cart.first.unitCostSyp, 8000);
      final summary = calculateCartCostAndProfit(cart, finalAmountSyp: 10000);
      expect(summary.estimatedProfitSyp, 2000);
    });
  });
}
