import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

import '../domain/arabic_search.dart';

String mapVoiceErrorToArabic(String rawError) {
  final err = rawError.toLowerCase();
  if (err.contains('permission') || err.contains('audio')) {
    return 'يرجى السماح بإذن الميكروفون من إعدادات التطبيق.';
  }
  if (err.contains('network')) {
    return 'التعرف الصوتي يحتاج اتصال إنترنت أو تنزيل حزمة اللغة العربية في إعدادات Google على الهاتف.';
  }
  if (err.contains('no_match') || err.contains('speech_timeout') || err.contains('timeout')) {
    return 'لم يتم التقاط كلام واضح — اضغط وتحدث مباشرة بعد الصافرة.';
  }
  if (err.contains('busy')) {
    return 'الميكروفون مشغول حالياً — حاول مرة أخرى بعد لحظة.';
  }
  if (err.contains('language')) {
    return 'اللغة العربية غير مفعّلة في محرك التعرف الصوتي على الجهاز.';
  }
  return 'تعذّر التعرف على الصوت ($rawError) — حاول مرة أخرى.';
}

class ArabicVoiceService {
  ArabicVoiceService._();

  static final ArabicVoiceService instance = ArabicVoiceService._();

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _warmingUp = false;
  String? _localeId;

  void Function(String message)? _activeOnError;
  void Function(bool listening)? _activeOnListeningChanged;

  bool get isListening => _speech.isListening;

  void _handleStatus(String status) {
    final s = status.toLowerCase();
    if (s == 'listening') {
      _activeOnListeningChanged?.call(true);
    } else if (s == 'done' || s == 'notlistening') {
      _activeOnListeningChanged?.call(false);
    }
  }

  void _handleError(String errorMsg) {
    _activeOnListeningChanged?.call(false);
    _activeOnError?.call(mapVoiceErrorToArabic(errorMsg));
  }

  Future<bool> _initEngine() async {
    if (_initialized) return true;
    final ok = await _speech.initialize(
      onError: (err) => _handleError(err.errorMsg),
      onStatus: _handleStatus,
    );
    if (!ok) return false;
    _initialized = true;
    await _resolveArabicLocale();
    return true;
  }

  /// Pre-warms speech recognition engine once in the background so first tap is instant.
  Future<void> warmUp() async {
    if (_initialized || _warmingUp) return;
    _warmingUp = true;
    try {
      await _initEngine();
    } catch (_) {
      // Ignore warm-up errors on unsupported devices/tests
    } finally {
      _warmingUp = false;
    }
  }

  Future<void> _resolveArabicLocale() async {
    try {
      final sys = await _speech.systemLocale();
      if (sys != null && sys.localeId.toLowerCase().startsWith('ar')) {
        _localeId = sys.localeId;
        return;
      }
      final locales = await _speech.locales();
      String? fallbackAr;
      for (final loc in locales) {
        final id = loc.localeId.toLowerCase();
        if (id == 'ar_sa' || id == 'ar-sa' || id == 'ar_sy' || id == 'ar-sy') {
          _localeId = loc.localeId;
          return;
        }
        if (id.startsWith('ar') && fallbackAr == null) {
          fallbackAr = loc.localeId;
        }
      }
      _localeId = fallbackAr; // null lets Android use default recognition locale
    } catch (_) {
      _localeId = null;
    }
  }

  Future<void> toggleListen({
    required void Function(String cleanedText) onFinalResult,
    void Function(String partialText)? onPartialResult,
    required void Function(String message) onError,
    required void Function(bool listening) onListeningChanged,
  }) async {
    _activeOnError = onError;
    _activeOnListeningChanged = onListeningChanged;

    if (_speech.isListening) {
      await _speech.stop();
      onListeningChanged(false);
      return;
    }

    final available = await _initEngine();
    if (!available) {
      onError('الإدخال الصوتي غير متاح على هذا الجهاز أو تم رفض إذن الميكروفون.');
      onListeningChanged(false);
      return;
    }

    onListeningChanged(true);
    try {
      await _speech.listen(
        localeId: _localeId,
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 3),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.search,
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
    } catch (e) {
      onListeningChanged(false);
      onError(mapVoiceErrorToArabic(e.toString()));
    }
  }

  Future<void> stop() async {
    _activeOnListeningChanged?.call(false);
    if (_speech.isListening) {
      await _speech.stop();
    }
  }
}
