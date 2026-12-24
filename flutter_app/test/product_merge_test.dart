import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/domain/backup_codec.dart';
import 'package:khair_al_sham/models/models.dart';

Product _makeProduct({
  required String id,
  required String name,
  String barcode = '',
  double priceUsd = 1.0,
  int price = 15000,
  double quantity = 10,
  double minStock = 2,
  int? costPrice,
  String unit = 'piece',
  String category = 'عام',
}) {
  return Product(
    id: id,
    name: name,
    barcode: barcode,
    priceUsd: priceUsd,
    price: price,
    quantity: quantity,
    minStock: minStock,
    unit: unit,
    category: category,
    costPrice: costPrice,
    createdAt: '2026-12-20T08:00:00.000Z',
    updatedAt: '2026-12-20T08:00:00.000Z',
  );
}

void main() {
  group('planProductMerge', () {
    test('adds new products and updates matched products while preserving laptop stock by default', () {
      final existing = [
        _makeProduct(id: 'p1', name: 'شاي أحمد', barcode: '6281001', priceUsd: 2.0, price: 30000, quantity: 7),
        _makeProduct(id: 'p2', name: 'سكر أبيض', barcode: '6281002', priceUsd: 1.0, price: 15000, quantity: 12),
      ];
      final incoming = [
        // Match by barcode with Arabic-Indic digits + updated price + different phone stock
        _makeProduct(id: 'phone-1', name: 'شاي أحمد 500غ', barcode: '٦٢٨١٠٠١', priceUsd: 2.5, price: 37500, quantity: 50, costPrice: 28000),
        // Match by normalized Arabic name without barcode
        _makeProduct(id: 'phone-2', name: 'سكر ابيض', barcode: '', priceUsd: 1.2, price: 18000, quantity: 99),
        // Brand new product
        _makeProduct(id: 'phone-3', name: 'قهوة عربية', barcode: '6281003', priceUsd: 3.0, price: 45000, quantity: 15),
      ];

      final plan = planProductMerge(
        existing: existing,
        incoming: incoming,
        exchangeRate: 15000.0,
        overwriteStock: false,
      );

      expect(plan.toAdd.length, 1);
      expect(plan.toAdd.first.name, 'قهوة عربية');
      expect(plan.toAdd.first.quantity, 15);

      expect(plan.toUpdate.length, 2);
      final updatedTea = plan.toUpdate.firstWhere((p) => p.id == 'p1');
      expect(updatedTea.name, 'شاي أحمد 500غ');
      expect(updatedTea.barcode, '6281001');
      expect(updatedTea.priceUsd, 2.5);
      expect(updatedTea.price, 37500);
      expect(updatedTea.costPrice, 28000);
      expect(updatedTea.quantity, 7); // Preserved laptop stock!

      final updatedSugar = plan.toUpdate.firstWhere((p) => p.id == 'p2');
      expect(updatedSugar.barcode, '6281002'); // Kept existing non-empty barcode
      expect(updatedSugar.priceUsd, 1.2);
      expect(updatedSugar.quantity, 12);
    });

    test('overwrites stock when overwriteStock is true', () {
      final existing = [
        _makeProduct(id: 'p1', name: 'حليب', barcode: '1111', quantity: 4),
      ];
      final incoming = [
        _makeProduct(id: 'p1', name: 'حليب', barcode: '1111', quantity: 25),
      ];

      final plan = planProductMerge(
        existing: existing,
        incoming: incoming,
        exchangeRate: 15000.0,
        overwriteStock: true,
      );

      expect(plan.toUpdate.length, 1);
      expect(plan.toUpdate.first.quantity, 25);
    });

    test('counts unchanged products when nothing differs', () {
      final p = _makeProduct(id: 'p1', name: 'ملح', barcode: '2222', priceUsd: 0.5, price: 7500, quantity: 10);
      final plan = planProductMerge(
        existing: [p],
        incoming: [p],
        exchangeRate: 15000.0,
      );
      expect(plan.toAdd, isEmpty);
      expect(plan.toUpdate, isEmpty);
      expect(plan.unchangedCount, 1);
    });
  });

  group('AppState.mergeProductsFromJson', () {
    test('merges products without touching existing sales, shifts, customers, or debts', () async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.initialize();

      await state.openShift('أبو عمر');
      final existingProd = await state.saveProductFromInput(
        name: 'زيت دوار الشمس',
        barcode: '6289001',
        rawPrice: 2.0,
        priceInputCurrency: 'usd',
        quantity: 20,
      );
      final customer = await state.addQuickCustomer(name: 'سعيد', phone: '099111222');
      await state.completeSale(
        cart: [
          SaleItem(
            productId: existingProd.id,
            name: existingProd.name,
            unit: existingProd.unit,
            qty: 2,
            unitPriceUsd: existingProd.priceUsd,
            unitPriceSyp: existingProd.price,
            lineTotalSyp: existingProd.price * 2,
          ),
        ],
        paymentMethod: 'credit',
        customerId: customer.id,
        customerName: customer.name,
      );

      expect(state.sales.length, 1);
      expect(state.debtEntries.length, 1);
      expect(state.products.first.quantity, 18);

      final phoneJson = encodeBackupJson(
        settings: const AppSettings(exchangeRate: 12000),
        products: [
          _makeProduct(id: 'phone-oil', name: 'زيت دوار الشمس 1لتر', barcode: '6289001', priceUsd: 2.2, price: 26400, quantity: 100),
          _makeProduct(id: 'phone-rice', name: 'رز بسمتي', barcode: '6289002', priceUsd: 1.5, price: 18000, quantity: 30),
        ],
        shifts: const [],
        sales: const [],
        shortages: const [],
        customers: const [],
        debtEntries: const [],
      );

      final plan = await state.mergeProductsFromJson(phoneJson, overwriteStock: false);

      expect(plan.toAdd.length, 1);
      expect(plan.toUpdate.length, 1);
      expect(state.products.length, 2);

      // Laptop sales, shifts, customers, debts, and exchange rate MUST remain untouched
      expect(state.sales.length, 1);
      expect(state.shifts.length, 1);
      expect(state.customers.length, 1);
      expect(state.debtEntries.length, 1);
      expect(state.settings.exchangeRate, 15000.0);

      // Laptop stock preserved (18, not 100), price recalculated at laptop rate (2.2 * 15000 = 33000)
      final oil = state.products.firstWhere((p) => p.barcode == '6289001');
      expect(oil.quantity, 18);
      expect(oil.price, 33000);
    });
  });
}
