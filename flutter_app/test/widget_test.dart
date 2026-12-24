import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/main.dart';

void main() {
  testWidgets(
    'KhairAlShamApp renders all 5 screens cleanly in Arabic RTL',
    (tester) async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();

      await tester.pumpWidget(KhairAlShamApp(appState: state));
      await tester.pump();

      expect(find.text('خير الشام'), findsOneWidget);
      expect(find.text('شاشة البيع'), findsOneWidget);

      await tester.tap(find.text('المواد'));
      await tester.pump();
      expect(find.textContaining('الكل'), findsOneWidget);

      await tester.tap(find.text('النواقص'));
      await tester.pump();
      expect(find.text('جرد سريع'), findsOneWidget);

      await tester.tap(find.text('الديون'));
      await tester.pump();
      expect(find.text('زبون'), findsOneWidget);

      await tester.tap(find.text('البيانات'));
      await tester.pump();
      expect(find.text('التقارير والأرباح'), findsOneWidget);
      expect(find.text('النسخ والتحديثات'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
