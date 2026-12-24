import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/services/platform_capabilities.dart';
import 'package:khair_al_sham/ui/app_shell.dart';
import 'package:khair_al_sham/ui/screens/products_screen.dart';
import 'package:khair_al_sham/ui/screens/sales_screen.dart';
import 'package:provider/provider.dart';

Widget _wrapApp(AppState state, Widget child) {
  return ChangeNotifierProvider<AppState>.value(
    value: state,
    child: MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: child,
      ),
    ),
  );
}

void main() {
  tearDown(() {
    PlatformCapabilities.debugOverride = null;
  });

  testWidgets('Desktop AppShell removes خ badge/subtitle and supports Alt+1..5 including returning from Alt+5 to Alt+1', (tester) async {
    PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();

    await tester.pumpWidget(_wrapApp(state, const AppShell()));
    await tester.pump();

    expect(find.text('خير الشام'), findsOneWidget);
    expect(find.text('خ'), findsNothing);
    expect(find.textContaining('نسخة سطح المكتب'), findsNothing);
    expect(find.textContaining('بدون إنترنت'), findsNothing);

    Future<void> pressAltDigit(LogicalKeyboardKey digit) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(digit);
      await tester.sendKeyUpEvent(digit);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pump();
    }

    // Alt+4 -> Debts
    await pressAltDigit(LogicalKeyboardKey.digit4);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 3);

    // Alt+5 -> Data & Reports
    await pressAltDigit(LogicalKeyboardKey.digit5);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 4);

    // Alt+1 -> Back to Sales from Alt+5
    await pressAltDigit(LogicalKeyboardKey.digit1);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 0);

    // Alt+2 -> Products
    await pressAltDigit(LogicalKeyboardKey.digit2);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 1);

    // Alt+3 -> Shortages
    await pressAltDigit(LogicalKeyboardKey.digit3);
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 2);
  });

  testWidgets('SalesScreen and ProductsScreen show linked category chips and filter products', (tester) async {
    PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();
    await state.saveProductFromInput(
      name: 'عصير برتقال',
      rawPrice: 1.0,
      priceInputCurrency: 'usd',
      category: 'مشروبات',
      quantity: 10,
    );
    await state.saveProductFromInput(
      name: 'جبنة بيضاء',
      rawPrice: 2.0,
      priceInputCurrency: 'usd',
      category: 'ألبان وأجبان',
      quantity: 5,
    );

    // Check SalesScreen category chips alongside quick filters
    await tester.pumpWidget(_wrapApp(state, const Scaffold(body: SalesScreen())));
    await tester.pump();

    expect(find.text('مشروبات (1)'), findsOneWidget);
    await tester.ensureVisible(find.text('مشروبات (1)'));
    await tester.pump();

    await tester.tap(find.text('مشروبات (1)'));
    await tester.pump();

    expect(find.text('عصير برتقال'), findsOneWidget);
    expect(find.text('جبنة بيضاء'), findsNothing);

    // Check ProductsScreen category chips with counts
    await tester.pumpWidget(_wrapApp(state, const Scaffold(body: ProductsScreen())));
    await tester.pump();

    expect(find.text('الكل (2)'), findsOneWidget);
    expect(find.text('ألبان وأجبان (1)'), findsOneWidget);
    await tester.ensureVisible(find.text('ألبان وأجبان (1)'));
    await tester.pump();

    await tester.tap(find.text('ألبان وأجبان (1)'));
    await tester.pump();

    expect(find.text('جبنة بيضاء'), findsOneWidget);
    expect(find.text('عصير برتقال'), findsNothing);
  });
}
