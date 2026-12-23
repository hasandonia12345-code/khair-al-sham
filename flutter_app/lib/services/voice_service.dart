import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

import '../domain/arabic_search.dart';

class ArabicVoiceService {
  ArabicVoiceService._();

  static final ArabicVoiceService instance = ArabicVoiceService._();

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _warmingUp = false;
  String _localeId = 'ar_SA';

  bool get isListening => _speech.isListening;

  /// Pre-warms speech recognition engine once in the background so first tap is instant.
  Future<void> warmUp() async {
    if (_initialized || _warmingUp) return;
    _warmingUp = true;
    try {
      final ok = await _speech.initialize();
      if (ok) {
        _initialized = true;
        unawaited(_resolveArabicLocale());
      }
    } catch (_) {
      // Ignore warm-up errors on unsupported devices/tests
    } finally {
      _warmingUp = false;
    }
  }

  Future<void> _resolveArabicLocale() async {
    try {
      final locales = await _speech.locales();
      for (final loc in locales) {
        final id = loc.localeId.toLowerCase();
        if (id == 'ar_sa' || id == 'ar-sa') {
          _localeId = loc.localeId;
          return;
        }
        if (id.startsWith('ar')) {
          _localeId = loc.localeId;
        }
      }
    } catch (_) {
      // Keep default ar_SA
    }
  }

  Future<bool> _ensureInitialized({
    void Function(String error)? onError,
    void Function(String status)? onStatus,
  }) async {
    if (_initialized) return true;
    final ok = await _speech.initialize(
      onError: (err) => onError?.call(err.errorMsg),
      onStatus: (status) => onStatus?.call(status),
    );
    if (!ok) return false;
    _initialized = true;
    unawaited(_resolveArabicLocale());
    return true;
  }

  Future<void> toggleListen({
    required void Function(String cleanedText) onFinalResult,
    void Function(String partialText)? onPartialResult,
    required void Function(String message) onError,
    required void Function(bool listening) onListeningChanged,
  }) async {
    if (_speech.isListening) {
      await _speech.stop();
      onListeningChanged(false);
      return;
    }

    final available = await _ensureInitialized(
      onError: (_) {
        onListeningChanged(false);
        onError('تعذّر التعرف على الصوت — تأكد من إذن الميكروفون وتحدث بوضوح.');
      },
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          onListeningChanged(false);
        }
      },
    );

    if (!available) {
      onError('الإدخال الصوتي غير متاح على هذا الجهاز أو تم رفض إذن الميكروفون.');
      onListeningChanged(false);
      return;
    }

    onListeningChanged(true);
    await _speech.listen(
      localeId: _localeId,
      listenFor: const Duration(seconds: 8),
      pauseFor: const Duration(milliseconds: 1300),
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
      ),
      onResult: (result) {
        final cleaned = cleanVoiceText(result.recognizedWords);
        if (cleaned.isEmpty) return;
        if (result.finalResult) {
          onListeningChanged(false);
          onFinalResult(cleaned);
        } else {
          onPartialResult?.call(cleaned);
        }
      },
    );
  }

  Future<void> stop() async {
    if (_speech.isListening) {
      await _speech.stop();
    }
  }
}
