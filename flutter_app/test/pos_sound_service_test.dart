import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/services/pos_sound_service.dart';

void main() {
  group('PosSoundService WAV tone synthesis', () {
    test('generates valid RIFF/WAVE 16-bit mono 22050Hz PCM for addItem beep', () {
      final bytes = buildPosToneWav(PosSoundKind.addItem);
      expect(bytes.length, greaterThan(44));

      final header = String.fromCharCodes(bytes.sublist(0, 4));
      final wave = String.fromCharCodes(bytes.sublist(8, 12));
      final fmt = String.fromCharCodes(bytes.sublist(12, 16));
      final data = String.fromCharCodes(bytes.sublist(36, 40));

      expect(header, 'RIFF');
      expect(wave, 'WAVE');
      expect(fmt, 'fmt ');
      expect(data, 'data');

      final bd = ByteData.sublistView(bytes);
      expect(bd.getUint16(20, Endian.little), 1); // PCM
      expect(bd.getUint16(22, Endian.little), 1); // Mono
      expect(bd.getUint32(24, Endian.little), 22050); // Sample rate
      expect(bd.getUint16(34, Endian.little), 16); // Bits per sample
      expect(bd.getUint32(40, Endian.little), bytes.length - 44);

      // Verify non-zero audio amplitude
      var peak = 0;
      for (var i = 44; i + 1 < bytes.length; i += 2) {
        final sample = bd.getInt16(i, Endian.little).abs();
        if (sample > peak) peak = sample;
      }
      expect(peak, greaterThan(5000));
    });

    test('checkout chime is longer than addItem beep and has audible signal', () {
      final addBytes = buildPosToneWav(PosSoundKind.addItem);
      final checkoutBytes = buildPosToneWav(PosSoundKind.checkout);

      expect(checkoutBytes.length, greaterThan(addBytes.length));

      final bd = ByteData.sublistView(checkoutBytes);
      var peak = 0;
      for (var i = 44; i + 1 < checkoutBytes.length; i += 2) {
        final sample = bd.getInt16(i, Endian.little).abs();
        if (sample > peak) peak = sample;
      }
      expect(peak, greaterThan(5000));
    });
  });
}
