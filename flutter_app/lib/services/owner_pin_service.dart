import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../domain/pricing.dart';

/// Salted SHA-256 hashing for optional Owner PIN lock (never stores plaintext PIN).
class OwnerPinService {
  static const String _salt = 'khair-al-sham-owner-pin-v1:';
  static final Sha256 _sha256 = Sha256();

  static String normalizePin(String raw) {
    return normalizeDigits(raw).trim();
  }

  static bool isValidPinFormat(String raw) {
    final clean = normalizePin(raw);
    return RegExp(r'^\d{4,6}$').hasMatch(clean);
  }

  static Future<String> hashPin(String raw) async {
    final clean = normalizePin(raw);
    final digest = await _sha256.hash(utf8.encode('$_salt$clean'));
    final sb = StringBuffer();
    for (final b in digest.bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static Future<bool> verifyPin(String raw, String storedHash) async {
    if (storedHash.trim().isEmpty) return false;
    final candidate = await hashPin(raw);
    return candidate == storedHash.trim();
  }
}
