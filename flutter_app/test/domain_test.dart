import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/domain/arabic_search.dart';
import 'package:khair_al_sham/domain/backup_codec.dart';
import 'package:khair_al_sham/domain/pricing.dart';
import 'package:khair_al_sham/domain/reports_logic.dart';
import 'package:khair_al_sham/domain/sales_logic.dart';
import 'package:khair_al_sham/models/models.dart';

void main() {
  const now = '2026-12-23T12:00:00.000Z';
  const sampleProduct = Product(
    id: 'p1',
    name: 'متة خارطة 250 غرام',
    barcode: '621001',
    priceUsd: 2.0,
    price: 30000,
    quantity: 10,
    minStock: 3,
    category: 'مشروبات',
    costPrice: 22000,
    createdAt: now,
    updatedAt: now,
  );

  group('pricing & formatting', () {
    test('converts USD to integer SYP and formats with commas', () {
      expect(getProductSypPrice(sampleProduct, 15000), 30000);
      expect(getProductSypPrice(sampleProduct, 14500), 29000);
      expect(formatSyp(125000), '125,000 ل.س');
      expect(normalizeDigits('١٥٠٠٠'), '15000');
    });
  });

  group('arabic phonetic search & voice entry', () {
    test('matches متي and المتة against متة خارطة', () {
      final res1 = searchProducts([sampleProduct], 'متي');
      final res2 = searchProducts([sampleProduct], 'المتة');
      expect(res1.length, 1);
      expect(res1.first.id, 'p1');
      expect(res2.length, 1);
      expect(res2.first.id, 'p1');
    });

    test('matches only product name and barcode, never category (e.g. عام)', () {
      const breadInGeneral = Product(
        id: 'p_bread',
        name: 'خبز عربي',
        barcode: '111222',
        priceUsd: 0.5,
        price: 7500,
        quantity: 20,
        minStock: 5,
        category: 'عام',
        costPrice: 5000,
        createdAt: now,
        updatedAt: now,
      );
      const oilInFood = Product(
        id: 'p_oil',
        name: 'زيت دوار الشمس',
        barcode: '333444',
        priceUsd: 2.0,
        price: 30000,
        quantity: 10,
        minStock: 2,
        category: 'مواد غذائية',
        costPrice: 25000,
        createdAt: now,
        updatedAt: now,
      );
      const sugarInGeneral = Product(
        id: 'p_sugar',
        name: 'سكر أبيض',
        barcode: '555666',
        priceUsd: 1.0,
        price: 15000,
        quantity: 15,
        minStock: 3,
        category: 'عام',
        costPrice: 12000,
        createdAt: now,
        updatedAt: now,
      );

      final resM = searchProducts(
        [breadInGeneral, oilInFood, sugarInGeneral, sampleProduct],
        'م',
      );
      // Should match متة خارطة (starts with م) and زيت دوار الشمس (contains م in الشمس),
      // NOT خبز عربي or سكر أبيض whose only م is in category 'عام'.
      expect(resM.map((p) => p.id).toList(), ['p1', 'p_oil']);

      // Searching category name 'مشروبات' or 'عام' should return nothing
      expect(searchProducts([breadInGeneral, sampleProduct], 'عام'), isEmpty);
      expect(searchProducts([breadInGeneral, sampleProduct], 'مشروبات'), isEmpty);

      // Barcode search still works
      final resBarcode = searchProducts([breadInGeneral, sampleProduct], '1112');
      expect(resBarcode.map((p) => p.id).toList(), ['p_bread']);
    });

    test('distinguishes barcodes from Arabic names', () {
      expect(isLikelyBarcode('6210012345'), isTrue);
      expect(isLikelyBarcode('متة خارطة'), isFalse);
      expect(isLikelyBarcode('متي'), isFalse);
    });

    test('parses spoken Arabic product name, price, currency, and unit', () {
      final parsed = parseSpokenProductEntry('زيت دوار الشمس سعر 1.5 دولار');
      expect(parsed.name, 'زيت دوار الشمس');
      expect(parsed.price, '1.5');
      expect(parsed.currency, 'usd');

      final kgParsed = parseSpokenProductEntry('سكر أبيض بالكيلو 12000 ليرة');
      expect(kgParsed.name, 'سكر أبيض');
      expect(kgParsed.unit, 'kg');
      expect(kgParsed.price, '12000');
      expect(kgParsed.currency, 'syp');
    });
  });

  group('sales & reports', () {
    test('blocks cash shortfall and allows partial credit checkout', () {
      const shift = Shift(id: 'sh1', workerName: 'أحمد', openedAt: now);
      final cart = addItemToCart(const [], sampleProduct, exchangeRate: 15000, qty: 2);
      expect(cart.first.lineTotalSyp, 60000);

      expect(
        () => createSaleRecord(
          cart: cart,
          shift: shift,
          paidSyp: '50000',
          paymentMethod: 'cash',
        ),
        throwsArgumentError,
      );

      final creditSale = createSaleRecord(
        cart: cart,
        shift: shift,
        paidSyp: '20000',
        paymentMethod: 'credit',
        customerId: 'c1',
        customerName: 'حسن',
      );
      expect(creditSale.totalSyp, 60000);
      expect(creditSale.paidSyp, 20000);
      expect(creditSale.debtAmountSyp, 40000);

      final report = buildSalesReport(
        sales: [creditSale],
        products: [sampleProduct],
        period: 'all',
      );
      expect(report.totalSalesSyp, 60000);
      expect(report.cashSyp, 20000);
      expect(report.creditSyp, 40000);
      expect(report.estimatedProfitSyp, 16000);
      expect(report.costCoveredLines, 1);
    });
  });

  group('backup JSON compatibility with web PWA', () {
    test('round-trips schemaVersion 4 backup payload cleanly', () {
      final jsonText = encodeBackupJson(
        settings: const AppSettings(exchangeRate: 14800),
        products: const [sampleProduct],
        shifts: const [],
        sales: const [],
        shortages: const [],
        customers: const [],
        debtEntries: const [],
      );
      final decoded = parseBackupJson(jsonText);
      expect(decoded.app, backupAppId);
      expect(decoded.schemaVersion, backupSchemaVersion);
      expect(decoded.settings.exchangeRate, 14800);
      expect(decoded.products.length, 1);
      expect(decoded.products.first.name, 'متة خارطة 250 غرام');
    });
  });
}
