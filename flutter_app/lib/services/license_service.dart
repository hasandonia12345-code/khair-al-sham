import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ed25519 Public Key (32 bytes, base64).
/// Safe to embed in client app: can ONLY verify signatures, never generate keys.
const String kLicensePublicKeyBase64 = 'VqzzMzUc0G3vEJ5PYo2SNda3FygRE2clEZlrSuDsiE0=';

const String _installIdPrefKey = 'khair_al_sham_install_id';
const String kLicensePrefKey = 'khair_al_sham_license_key';

class LicenseInfo {
  const LicenseInfo({
    required this.deviceCode,
    required this.shopName,
    required this.rawKey,
    this.expiresAt,
  });

  final String deviceCode;
  final String shopName;
  final String rawKey;
  final String? expiresAt; // YYYY-MM-DD or null for lifetime
}

class LicenseCheckResult {
  const LicenseCheckResult({
    required this.isValid,
    this.info,
    this.errorMessage,
    this.isExpired = false,
  });

  final bool isValid;
  final LicenseInfo? info;
  final String? errorMessage;
  final bool isExpired;
}

class LicenseService {
  LicenseService._();
  static final LicenseService instance = LicenseService._();

  final Ed25519 _ed25519 = Ed25519();
  final Sha256 _sha256 = Sha256();
  String? _cachedDeviceCode;

  /// Normalizes a device code like 'ks-4f8a-92c1-7b3e' -> 'KS-4F8A-92C1-7B3E'.
  static String normalizeDeviceCode(String raw) {
    return raw.trim().toUpperCase();
  }

  Future<String> getDeviceCode() async {
    if (_cachedDeviceCode != null) return _cachedDeviceCode!;
    final rawFingerprint = await _readHardwareFingerprint();
    final hash = await _sha256.hash(utf8.encode('khair-al-sham-device-v1:\$rawFingerprint'));
    final hex = hash.bytes
        .take(6)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    final code = 'KS-\${hex.substring(0, 4)}-\${hex.substring(4, 8)}-\${hex.substring(8, 12)}';
    _cachedDeviceCode = code;
    return code;
  }

  Future<String> _readHardwareFingerprint() async {
    if (Platform.isWindows) {
      try {
        final res = await Process.run(
          'reg',
          ['query', r'HKLM\SOFTWARE\Microsoft\Cryptography', '/v', 'MachineGuid'],
        );
        if (res.exitCode == 0) {
          final out = res.stdout.toString();
          final match = RegExp(r'MachineGuid\s+REG_SZ\s+([\w-]+)', caseSensitive: false)
              .firstMatch(out);
          if (match != null && match.group(1)!.trim().isNotEmpty) {
            return 'WIN-GUID:\${match.group(1)!.trim()}';
          }
        }
      } catch (_) {
        // Fall through to persistent fallback
      }
      final host = Platform.environment['COMPUTERNAME'] ?? Platform.localHostname;
      final fallback = await _getOrCreateInstallId();
      return 'WIN-FB:\$host:\$fallback';
    }

    if (Platform.isAndroid) {
      try {
        final res = await Process.run('settings', ['get', 'secure', 'android_id']);
        if (res.exitCode == 0) {
          final id = res.stdout.toString().trim();
          if (id.isNotEmpty && id.toLowerCase() != 'null') {
            return 'AND-ID:\$id';
          }
        }
      } catch (_) {
        // Fall through to persistent install ID
      }
      final fallback = await _getOrCreateInstallId();
      return 'AND-FB:\$fallback';
    }

    final fallback = await _getOrCreateInstallId();
    return 'GEN:\${Platform.operatingSystem}:\${Platform.localHostname}:\$fallback';
  }

  Future<String> _getOrCreateInstallId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getString(_installIdPrefKey);
      if (existing != null && existing.trim().isNotEmpty) {
        return existing.trim();
      }
      final rng = Random.secure();
      final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
      final generated = base64UrlEncode(bytes).replaceAll('=', '');
      await prefs.setString(_installIdPrefKey, generated);
      return generated;
    } catch (_) {
      return 'headless-\${Platform.localHostname}';
    }
  }

  List<int> _decodeBase64Url(String input) {
    final clean = input.trim();
    final padLen = (4 - (clean.length % 4)) % 4;
    return base64Url.decode(clean + ('=' * padLen));
  }

  Future<LicenseCheckResult> verifyLicenseKey(
    String rawKey, {
    required String expectedDeviceCode,
    DateTime? now,
    List<int>? publicKeyBytesOverride,
  }) async {
    final cleaned = rawKey.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) {
      return const LicenseCheckResult(
        isValid: false,
        errorMessage: 'أدخل كود التفعيل أولاً.',
      );
    }

    final parts = cleaned.split('.');
    if (parts.length != 3 || parts[0] != 'KS1') {
      return const LicenseCheckResult(
        isValid: false,
        errorMessage: 'صيغة كود التفعيل غير صحيحة (يجب أن يبدأ بـ KS1.).',
      );
    }

    try {
      final payloadPart = parts[1];
      final sigBytes = _decodeBase64Url(parts[2]);
      if (sigBytes.length != 64) {
        return const LicenseCheckResult(
          isValid: false,
          errorMessage: 'توقيع كود التفعيل غير صالح.',
        );
      }

      final pubBytes = publicKeyBytesOverride ?? base64.decode(kLicensePublicKeyBase64);
      final publicKey = SimplePublicKey(pubBytes, type: KeyPairType.ed25519);
      final signature = Signature(sigBytes, publicKey: publicKey);

      final verified = await _ed25519.verify(
        utf8.encode(payloadPart),
        signature: signature,
      );
      if (!verified) {
        return const LicenseCheckResult(
          isValid: false,
          errorMessage: 'كود التفعيل غير صحيح أو تم تعديله.',
        );
      }

      final payloadJson = utf8.decode(_decodeBase64Url(payloadPart));
      final map = jsonDecode(payloadJson) as Map<String, dynamic>;
      final targetDevice = normalizeDeviceCode((map['d'] ?? '').toString());
      final shopName = (map['s'] ?? '').toString().trim();
      final expiresAtRaw = map['e']?.toString().trim();
      final expiresAt = (expiresAtRaw == null || expiresAtRaw.isEmpty) ? null : expiresAtRaw;

      if (targetDevice != normalizeDeviceCode(expectedDeviceCode)) {
        return const LicenseCheckResult(
          isValid: false,
          errorMessage: 'هذا الكود مخصص لجهاز آخر ولا يعمل على هذا الجهاز.',
        );
      }

      if (expiresAt != null) {
        final parsedExpiry = DateTime.tryParse(expiresAt);
        if (parsedExpiry == null) {
          return const LicenseCheckResult(
            isValid: false,
            errorMessage: 'تاريخ صلاحية الترخيص غير صالح.',
          );
        }
        final current = now ?? DateTime.now();
        final expiryEnd = DateTime(parsedExpiry.year, parsedExpiry.month, parsedExpiry.day, 23, 59, 59);
        if (current.isAfter(expiryEnd)) {
          return LicenseCheckResult(
            isValid: false,
            isExpired: true,
            errorMessage: 'انتهت صلاحية الترخيص في \$expiresAt — تواصل مع المطوّر للتجديد.',
          );
        }
      }

      return LicenseCheckResult(
        isValid: true,
        info: LicenseInfo(
          deviceCode: targetDevice,
          shopName: shopName.isEmpty ? 'نسخة مفعّلة' : shopName,
          rawKey: cleaned,
          expiresAt: expiresAt,
        ),
      );
    } catch (_) {
      return const LicenseCheckResult(
        isValid: false,
        errorMessage: 'تعذر قراءة كود التفعيل — تأكد من نسخه كاملاً بدون نقص.',
      );
    }
  }
}
