import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/data/app_state.dart';
import 'package:khair_al_sham/main.dart';
import 'package:khair_al_sham/services/license_service.dart';
import 'package:khair_al_sham/ui/app_shell.dart';
import 'package:khair_al_sham/ui/screens/activation_screen.dart';

Future<String> _signWithKeyPair(
  SimpleKeyPair keyPair, {
  required String deviceCode,
  required String shopName,
  String? expiresAt,
}) async {
  final payload = jsonEncode({'d': deviceCode, 's': shopName, 'e': expiresAt});
  final payloadB64 = base64UrlEncode(utf8.encode(payload)).replaceAll('=', '');
  final sig = await Ed25519().sign(utf8.encode(payloadB64), keyPair: keyPair);
  final sigB64 = base64UrlEncode(sig.bytes).replaceAll('=', '');
  return 'KS1.$payloadB64.$sigB64';
}

void main() {
  test('Embedded public key verifies real Node-signed Ed25519 key and rejects other devices', () async {
    const realSignedKey = 'KS1.eyJkIjoiS1MtVEVTVC0wMDAxLUFCQ0QiLCJzIjoi2LPZiNio2LHZhdin2LHZg9iqINin2YTYqtis2LHYqNipIiwiZSI6bnVsbH0.SR4fjthqpMgtq-pjNKjhSuHKHod1cPOJROVmuJkS_xzXCwcuc_mloJe2aCgMqIiWSNouTqif1y7_YhDOD-oCAg';

    // Matching device passes
    final ok = await LicenseService.instance.verifyLicenseKey(
      realSignedKey,
      expectedDeviceCode: 'KS-TEST-0001-ABCD',
    );
    expect(ok.isValid, isTrue);
    expect(ok.info?.shopName, 'سوبرماركت التجربة');

    // Copied to another device is REJECTED
    final otherDevice = await LicenseService.instance.verifyLicenseKey(
      realSignedKey,
      expectedDeviceCode: 'KS-OTHER-9999-FFFF',
    );
    expect(otherDevice.isValid, isFalse);
    expect(otherDevice.errorMessage, contains('جهاز آخر'));
  });

  test('verifyLicenseKey rejects tampered payload and expired licenses', () async {
    final kp = await Ed25519().newKeyPair();
    final pub = await kp.extractPublicKey();

    final expiredKey = await _signWithKeyPair(
      kp,
      deviceCode: 'KS-1111-2222-3333',
      shopName: 'محل الأمل',
      expiresAt: '2025-01-01',
    );
    final expiredRes = await LicenseService.instance.verifyLicenseKey(
      expiredKey,
      expectedDeviceCode: 'KS-1111-2222-3333',
      now: DateTime(2026, 12, 25),
      publicKeyBytesOverride: pub.bytes,
    );
    expect(expiredRes.isValid, isFalse);
    expect(expiredRes.isExpired, isTrue);

    // Tampered payload fails Ed25519 verification
    final parts = expiredKey.split('.');
    final fakePayload = base64UrlEncode(
      utf8.encode(jsonEncode({'d': 'KS-1111-2222-3333', 's': 'محل مزور', 'e': null})),
    ).replaceAll('=', '');
    final tampered = 'KS1.$fakePayload.${parts[2]}';
    final tamperedRes = await LicenseService.instance.verifyLicenseKey(
      tampered,
      expectedDeviceCode: 'KS-1111-2222-3333',
      publicKeyBytesOverride: pub.bytes,
    );
    expect(tamperedRes.isValid, isFalse);
  });

  testWidgets('KhairAlShamApp blocks on ActivationScreen until valid key is entered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(db: InMemoryAppStore());
    await state.reloadAll();
    state.licenseCheckEnabled = true;
    state.deviceCode = 'KS-TEST-0001-ABCD';

    await tester.pumpWidget(KhairAlShamApp(appState: state));
    await tester.pump();

    expect(find.byType(ActivationScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(find.text('KS-TEST-0001-ABCD'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'KS1.eyJkIjoiS1MtVEVTVC0wMDAxLUFCQ0QiLCJzIjoi2LPZiNio2LHZhdin2LHZg9iqINin2YTYqtis2LHYqNipIiwiZSI6bnVsbH0.SR4fjthqpMgtq-pjNKjhSuHKHod1cPOJROVmuJkS_xzXCwcuc_mloJe2aCgMqIiWSNouTqif1y7_YhDOD-oCAg');
    await tester.tap(find.text('تفعيل التطبيق الآن'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(ActivationScreen), findsNothing);
  });
}
