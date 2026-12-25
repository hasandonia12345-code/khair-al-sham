import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/services/update_service.dart';
import 'package:khair_al_sham/services/voice_service.dart';

void main() {
  group('AppUpdateService version parsing & comparison', () {
    test('parseBuildNumberFromTag extracts build numbers from -b and + formats', () {
      expect(parseBuildNumberFromTag('v1.0.0-b5'), 5);
      expect(parseBuildNumberFromTag('v1.2.3+14'), 14);
      expect(parseBuildNumberFromTag('v1.0.0'), 0);
      expect(parseBuildNumberFromTag(''), 0);
    });

    test('isNewerRelease detects strictly newer builds only', () {
      expect(isNewerRelease(currentBuild: 5, latestBuild: 6), isTrue);
      expect(isNewerRelease(currentBuild: 5, latestBuild: 5), isFalse);
      expect(isNewerRelease(currentBuild: 5, latestBuild: 4), isFalse);
      expect(isNewerRelease(currentBuild: 0, latestBuild: 0), isFalse);
    });

    test('selects Windows zip mirror & asset on Windows vs APK on Android', () {
      const assets = [
        {
          'name': 'khair-al-sham-android.apk',
          'browser_download_url': 'https://example.com/app.apk',
        },
        {
          'name': 'khair-al-sham-windows.zip',
          'browser_download_url': 'https://example.com/win.zip',
        },
      ];

      expect(resolvePlatformMirrorUrl(isWindows: true), directWindowsMirrorUrl);
      expect(resolvePlatformMirrorUrl(isWindows: false), directApkMirrorUrl);
      expect(githubReleasesLatestUrl, contains('hasandonia12345-code/update-KH'));
      expect(directWindowsMirrorUrl, contains('hasandonia12345-code/update-KH'));
      expect(directApkMirrorUrl, contains('hasandonia12345-code/update-KH'));

      expect(selectPlatformAssetUrl(assets, isWindows: true), 'https://example.com/win.zip');
      expect(selectPlatformAssetUrl(assets, isWindows: false), 'https://example.com/app.apk');
    });
  });

  group('ArabicVoiceService error mapping', () {
    test('maps common Android speech error codes to helpful Arabic messages', () {
      expect(mapVoiceErrorToArabic('error_network'), contains('إنترنت'));
      expect(mapVoiceErrorToArabic('error_no_match'), contains('كلام واضح'));
      expect(mapVoiceErrorToArabic('error_permission'), contains('الميكروفون'));
      expect(mapVoiceErrorToArabic('error_busy'), contains('مشغول'));
    });
  });
}
