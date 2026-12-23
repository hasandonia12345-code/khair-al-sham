import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('KhairAlShamApp renders Arabic shell and 5 navigation tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = InMemoryAppStore();
    final state = AppState(db: store);
    await state.initialize();

    await tester.pumpWidget(KhairAlShamApp(appState: state));
    await tester.pumpAndSettle();

    expect(find.text('خير الشام'), findsOneWidget);
    expect(find.text('البيع'), findsOneWidget);
    expect(find.text('المواد'), findsOneWidget);
    expect(find.text('النواقص'), findsOneWidget);
    expect(find.text('الديون'), findsOneWidget);
    expect(find.text('البيانات'), findsOneWidget);
  });
}
