import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/main.dart';
import 'package:khair_al_sham/services/platform_capabilities.dart';

void main() {
  tearDown(() {
    PlatformCapabilities.debugOverride = null;
  });

  testWidgets('Desktop layout (1280x800) shows NavigationRail and hides mobile bottom bar', (tester) async {
    PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(db: InMemoryAppStore());
    await state.initialize();

    await tester.pumpWidget(KhairAlShamApp(appState: state));
    await tester.pump();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byIcon(Icons.qr_code_scanner), findsNothing);
    expect(find.byIcon(Icons.mic), findsNothing);
    expect(find.byIcon(Icons.mic_none), findsNothing);
  });

  testWidgets('Mobile layout (400x800) preserves bottom NavigationBar', (tester) async {
    PlatformCapabilities.debugOverride = const PlatformCapabilities.android();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState(db: InMemoryAppStore());
    await state.initialize();

    await tester.pumpWidget(KhairAlShamApp(appState: state));
    await tester.pump();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });
}
