import 'package:speech_to_text/speech_to_text.dart';

import '../domain/arabic_search.dart';

class ArabicVoiceService {
  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  String _localeId = 'ar_SA';

  bool get isListening => _speech.isListening;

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

    final locales = await _speech.locales();
    for (final loc in locales) {
      final id = loc.localeId.toLowerCase();
      if (id == 'ar_sa' || id == 'ar-sa') {
        _localeId = loc.localeId;
        break;
      }
      if (id.startsWith('ar')) {
        _localeId = loc.localeId;
      }
    }
    _initialized = true;
    return true;
  }

  Future<void> toggleListen({
    required void Function(String cleanedText) onResult,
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
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(seconds: 3),
      onResult: (result) {
        if (result.finalResult) {
          final cleaned = cleanVoiceText(result.recognizedWords);
          onListeningChanged(false);
          if (cleaned.isNotEmpty) {
            onResult(cleaned);
          }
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
