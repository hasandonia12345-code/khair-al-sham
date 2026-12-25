import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

enum PosSoundKind {
  addItem,
  checkout,
}

typedef _GetProcessHeapNative = Pointer<Void> Function();
typedef _GetProcessHeapDart = Pointer<Void> Function();

typedef _HeapAllocNative = Pointer<Void> Function(
  Pointer<Void> hHeap,
  Uint32 dwFlags,
  IntPtr dwBytes,
);
typedef _HeapAllocDart = Pointer<Void> Function(
  Pointer<Void> hHeap,
  int dwFlags,
  int dwBytes,
);

typedef _PlaySoundWNative = Int32 Function(
  Pointer<Void> pszSound,
  Pointer<Void> hmod,
  Uint32 fdwSound,
);
typedef _PlaySoundWDart = int Function(
  Pointer<Void> pszSound,
  Pointer<Void> hmod,
  int fdwSound,
);

/// Builds a 16-bit mono 22050 Hz PCM WAV buffer for crisp offline POS tones.
Uint8List buildPosToneWav(PosSoundKind kind) {
  const sampleRate = 22050;
  final segments = switch (kind) {
    PosSoundKind.addItem => const [
        (freqHz: 1250.0, durationMs: 75, gain: 0.45),
      ],
    PosSoundKind.checkout => const [
        (freqHz: 880.0, durationMs: 70, gain: 0.45),
        (freqHz: 0.0, durationMs: 18, gain: 0.0),
        (freqHz: 1320.0, durationMs: 130, gain: 0.48),
      ],
  };

  final samples = <int>[];
  const fadeSamples = 110; // ~5 ms smooth ramp to prevent audio click/pop

  for (final seg in segments) {
    final count = (sampleRate * seg.durationMs) ~/ 1000;
    for (var i = 0; i < count; i++) {
      if (seg.freqHz <= 0 || seg.gain <= 0) {
        samples.add(0);
        continue;
      }
      var env = 1.0;
      if (i < fadeSamples) {
        env = i / fadeSamples;
      } else if (i > count - fadeSamples) {
        env = (count - i) / fadeSamples;
      }
      final t = i / sampleRate;
      final wave = math.sin(2.0 * math.pi * seg.freqHz * t);
      final value = (wave * seg.gain * env * 32767.0).round().clamp(-32768, 32767);
      samples.add(value);
    }
  }

  final dataSize = samples.length * 2;
  final buffer = ByteData(44 + dataSize);

  // RIFF header
  buffer.setUint8(0, 0x52); // R
  buffer.setUint8(1, 0x49); // I
  buffer.setUint8(2, 0x46); // F
  buffer.setUint8(3, 0x46); // F
  buffer.setUint32(4, 36 + dataSize, Endian.little);
  buffer.setUint8(8, 0x57); // W
  buffer.setUint8(9, 0x41); // A
  buffer.setUint8(10, 0x56); // V
  buffer.setUint8(11, 0x45); // E

  // fmt chunk
  buffer.setUint8(12, 0x66); // f
  buffer.setUint8(13, 0x6D); // m
  buffer.setUint8(14, 0x74); // t
  buffer.setUint8(15, 0x20); // ' '
  buffer.setUint32(16, 16, Endian.little); // PCM subchunk size
  buffer.setUint16(20, 1, Endian.little); // PCM format
  buffer.setUint16(22, 1, Endian.little); // Mono
  buffer.setUint32(24, sampleRate, Endian.little);
  buffer.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
  buffer.setUint16(32, 2, Endian.little); // Block align
  buffer.setUint16(34, 16, Endian.little); // Bits per sample

  // data chunk
  buffer.setUint8(36, 0x64); // d
  buffer.setUint8(37, 0x61); // a
  buffer.setUint8(38, 0x74); // t
  buffer.setUint8(39, 0x61); // a
  buffer.setUint32(40, dataSize, Endian.little);

  for (var i = 0; i < samples.length; i++) {
    buffer.setInt16(44 + i * 2, samples[i], Endian.little);
  }

  return buffer.buffer.asUint8List();
}

/// Cross-platform offline cashier audio feedback (Windows winmm WAV + Android ToneGenerator).
class PosSoundService {
  static const MethodChannel _androidChannel =
      MethodChannel('com.khairalsham.khair_al_sham/pos_sound');

  // SND_ASYNC (0x0001) | SND_NODEFAULT (0x0002) | SND_MEMORY (0x0004)
  static const int _winSndFlags = 0x0007;

  static bool _winInitAttempted = false;
  static _PlaySoundWDart? _playSoundW;
  static final Map<PosSoundKind, Pointer<Void>> _winBuffers = {};

  static void _ensureWindowsInitialized() {
    if (_winInitAttempted) return;
    _winInitAttempted = true;
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final winmm = DynamicLibrary.open('winmm.dll');

      final getProcessHeap = kernel32
          .lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
        'GetProcessHeap',
      );
      final heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>(
        'HeapAlloc',
      );
      _playSoundW = winmm.lookupFunction<_PlaySoundWNative, _PlaySoundWDart>(
        'PlaySoundW',
      );

      final heap = getProcessHeap();
      if (heap == nullptr) return;

      for (final kind in PosSoundKind.values) {
        final wavBytes = buildPosToneWav(kind);
        final nativePtr = heapAlloc(heap, 0, wavBytes.length);
        if (nativePtr != nullptr) {
          nativePtr.cast<Uint8>().asTypedList(wavBytes.length).setAll(0, wavBytes);
          _winBuffers[kind] = nativePtr;
        }
      }
    } catch (_) {
      _playSoundW = null;
      _winBuffers.clear();
    }
  }

  static Future<void> play(PosSoundKind kind) async {
    try {
      if (Platform.isWindows) {
        _ensureWindowsInitialized();
        final fn = _playSoundW;
        final ptr = _winBuffers[kind];
        if (fn != null && ptr != null && ptr != nullptr) {
          fn(ptr, nullptr, _winSndFlags);
          return;
        }
      } else if (Platform.isAndroid) {
        try {
          await _androidChannel.invokeMethod<void>('playTone', {
            'kind': kind.name,
          });
          return;
        } on MissingPluginException {
          // Fallback in tests or when native channel is unavailable.
        } on PlatformException {
          // Fallback to system click below.
        }
      }
      await SystemSound.play(SystemSoundType.click);
    } catch (_) {
      // Never block POS checkout on audio errors.
    }
  }
}
