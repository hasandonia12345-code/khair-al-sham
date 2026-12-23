import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/main.dart';

void main() {
  testWidgets(
    'KhairAlShamApp renders Sales and Products screens cleanly in Arabic RTL',
    (tester) async {
      final store = InMemoryAppStore();
      final state = AppState(db: store);
      await state.reloadAll();

      await tester.pumpWidget(KhairAlShamApp(appState: state));
      await tester.pump();

      expect(find.text('خير الشام'), findsOneWidget);
      expect(find.text('شاشة البيع'), findsOneWidget);
      expect(find.text('البيع'), findsOneWidget);
      expect(find.text('المواد'), findsOneWidget);

      await tester.tap(find.text('المواد'));
      await tester.pump();

      expect(find.text('الكل'), findsOneWidget);
      expect(find.text('إضافة'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
