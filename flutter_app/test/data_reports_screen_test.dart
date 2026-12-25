import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/models/models.dart';
import 'package:khair_al_sham/theme/app_theme.dart';
import 'package:khair_al_sham/ui/screens/data_reports_screen.dart';

void main() {
  testWidgets(
    'DataReportsScreen shows organized sales/profit KPIs and hides technical clutter',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();

      final prod = await state.saveProductFromInput(
        name: 'سكر 1 كغ',
        barcode: '111',
        rawPrice: 1.0,
        priceInputCurrency: 'usd',
        quantity: 20,
        minStock: 5,
        category: 'مواد غذائية',
        costPrice: 11000,
      );
      await state.openShift('أحمد');
      await state.completeSale(
        cart: [
          SaleItem(
            productId: prod.id,
            name: prod.name,
            qty: 2,
            unitPriceUsd: prod.priceUsd,
            unitPriceSyp: prod.price,
            lineTotalSyp: prod.price * 2,
          ),
        ],
        paymentMethod: 'cash',
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(body: DataReportsScreen()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Reports & Profits tab KPIs and organized cards
      expect(find.text('إجمالي المبيعات'), findsOneWidget);
      expect(find.text('الربح التقديري'), findsOneWidget);
      expect(find.text('المبيعات النقدية'), findsOneWidget);
      expect(find.text('المبيعات الآجلة'), findsOneWidget);
      expect(find.text('أكثر 10 مواد مبيعاً'), findsOneWidget);
      expect(find.text('المبيعات حسب الموظف'), findsOneWidget);
      expect(find.text('سجل الورديات وتفاصيل الفواتير'), findsOneWidget);

      // Switch to Backups & Updates tab
      await tester.tap(find.text('النسخ والتحديثات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Clean owner-facing cards are visible
      expect(find.text('النسخ الاحتياطي اليدوي والاستعادة'), findsOneWidget);
      expect(find.text('حفظ نسخة احتياطية'), findsOneWidget);
      expect(find.text('استعادة نسخة احتياطية'), findsOneWidget);
      expect(find.text('أدوات متقدمة (استيراد ودمج المواد)'), findsOneWidget);

      // Technical developer clutter is removed
      expect(find.textContaining('SQLite'), findsNothing);
      expect(find.textContaining('JSON'), findsNothing);
      expect(find.textContaining('نسخة الويب'), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
