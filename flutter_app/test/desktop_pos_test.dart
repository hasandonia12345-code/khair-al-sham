import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/services/platform_capabilities.dart';
import 'package:khair_al_sham/ui/screens/products_screen.dart';
import 'package:khair_al_sham/ui/screens/sales_screen.dart';
import 'package:provider/provider.dart';

Widget _wrapScreen(AppState state, Widget child) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  tearDown(() {
    PlatformCapabilities.debugOverride = null;
  });

  testWidgets('Desktop SalesScreen shows split POS, hides camera/voice, and completes sale on F9', (tester) async {
    PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();
    await state.openShift('حسن');
    await state.saveProductFromInput(
      name: 'شاي أخضر',
      barcode: '62812345',
      rawPrice: 1.0,
      priceInputCurrency: 'usd',
      quantity: 10,
    );

    await tester.pumpWidget(_wrapScreen(state, const SalesScreen()));
    await tester.pump();

    expect(find.textContaining('جاهز لقارئ الباركود USB'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner), findsNothing);
    expect(find.byIcon(Icons.mic), findsNothing);
    expect(find.byIcon(Icons.mic_none), findsNothing);

    // Tap product card in catalog to add to cart
    await tester.tap(find.text('شاي أخضر').first);
    await tester.pump();

    expect(find.textContaining('سلة الفاتورة (1)'), findsOneWidget);

    // Complete sale with F9 shortcut
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(state.sales.length, 1);
    expect(find.textContaining('سلة الفاتورة (0)'), findsOneWidget);
  });

  testWidgets('Desktop ProductsScreen renders DataTable and hides camera/voice buttons', (tester) async {
    PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();
    await state.saveProductFromInput(
      name: 'قهوة شامية',
      barcode: '62899999',
      rawPrice: 2.0,
      priceInputCurrency: 'usd',
      quantity: 15,
    );

    await tester.pumpWidget(_wrapScreen(state, const ProductsScreen()));
    await tester.pump();

    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('قهوة شامية'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner), findsNothing);
    expect(find.byIcon(Icons.mic_none), findsNothing);
  });
}
