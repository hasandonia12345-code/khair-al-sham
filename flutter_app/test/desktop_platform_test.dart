import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/data/app_database.dart';
import 'package:khair_al_sham/services/platform_capabilities.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  tearDown(() {
    PlatformCapabilities.debugOverride = null;
  });

  group('PlatformCapabilities', () {
    test('desktop profile disables mobile-only camera, voice, and APK install', () {
      const caps = PlatformCapabilities.desktop();
      expect(caps.isDesktop, isTrue);
      expect(caps.isWindows, isTrue);
      expect(caps.supportsCameraScanner, isFalse);
      expect(caps.supportsVoiceInput, isFalse);
      expect(caps.supportsInAppApkInstall, isFalse);
    });

    test('android profile enables mobile camera, voice, and APK install', () {
      const caps = PlatformCapabilities.android();
      expect(caps.isDesktop, isFalse);
      expect(caps.isWindows, isFalse);
      expect(caps.supportsCameraScanner, isTrue);
      expect(caps.supportsVoiceInput, isTrue);
      expect(caps.supportsInAppApkInstall, isTrue);
    });

    test('debugOverride switches PlatformCapabilities.current cleanly', () {
      PlatformCapabilities.debugOverride = const PlatformCapabilities.desktop();
      expect(PlatformCapabilities.current.isDesktop, isTrue);

      PlatformCapabilities.debugOverride = const PlatformCapabilities.android();
      expect(PlatformCapabilities.current.isDesktop, isFalse);
    });

    test('isDesktopLayout triggers at 900px breakpoint', () {
      expect(isDesktopLayout(400), isFalse);
      expect(isDesktopLayout(899.9), isFalse);
      expect(isDesktopLayout(900), isTrue);
      expect(isDesktopLayout(1280), isTrue);
    });
  });

  group('Windows SQLite FFI database', () {
    test('opens in-memory FFI database and reads default settings', () async {
      final db = await AppDatabase.openInMemory(databaseFactoryFfi);
      final settings = await db.getSettings();
      expect(settings.currency, 'ل.س');
      expect(settings.exchangeRate, 15000.0);
      await db.close();
    });
  });
}
