import 'package:flutter_test/flutter_test.dart';
import 'package:khair_al_sham/services/usb_barcode_listener.dart';

void main() {
  group('normalizeBarcodeInput', () {
    test('trims whitespace and converts Arabic-Indic digits to ASCII', () {
      expect(normalizeBarcodeInput('  ٦٢٨١٠٠٧٠٤٣٢١٩  '), '6281007043219');
      expect(normalizeBarcodeInput('۰۱۲۳۴۵۶۷۸۹'), '0123456789');
      expect(normalizeBarcodeInput('ABC-123'), 'ABC-123');
    });
  });

  group('UsbBarcodeBuffer', () {
    test('captures rapid USB HID barcode burst terminated by Enter', () {
      final buffer = UsbBarcodeBuffer();
      const digits = '6281007043219';
      var ts = 1000;
      for (var i = 0; i < digits.length; i++) {
        final out = buffer.handleKey(
          character: digits[i],
          isEnter: false,
          timestampMs: ts,
        );
        expect(out, isNull);
        ts += 15;
      }
      final scanned = buffer.handleKey(
        character: null,
        isEnter: true,
        timestampMs: ts,
      );
      expect(scanned, '6281007043219');
    });

    test('ignores slow human typing', () {
      final buffer = UsbBarcodeBuffer();
      const digits = '62810070';
      var ts = 1000;
      for (var i = 0; i < digits.length; i++) {
        buffer.handleKey(character: digits[i], isEnter: false, timestampMs: ts);
        ts += 140;
      }
      final scanned = buffer.handleKey(
        character: null,
        isEnter: true,
        timestampMs: ts,
      );
      expect(scanned, isNull);
    });

    test('ignores bursts shorter than minLength', () {
      final buffer = UsbBarcodeBuffer(minLength: 4);
      buffer.handleKey(character: '1', isEnter: false, timestampMs: 1000);
      buffer.handleKey(character: '2', isEnter: false, timestampMs: 1010);
      buffer.handleKey(character: '3', isEnter: false, timestampMs: 1020);
      final scanned = buffer.handleKey(
        character: null,
        isEnter: true,
        timestampMs: 1030,
      );
      expect(scanned, isNull);
    });

    test('normalizes Arabic-Indic digits from scanner', () {
      final buffer = UsbBarcodeBuffer();
      const digits = '٦٢٨١٠٠٧٠';
      var ts = 2000;
      for (var i = 0; i < digits.length; i++) {
        buffer.handleKey(character: digits[i], isEnter: false, timestampMs: ts);
        ts += 12;
      }
      final scanned = buffer.handleKey(
        character: null,
        isEnter: true,
        timestampMs: ts,
      );
      expect(scanned, '62810070');
    });

    test('deduplicates identical scan within dedupeWindowMs', () {
      final buffer = UsbBarcodeBuffer(dedupeWindowMs: 150);
      String? scanAt(int startTs) {
        var ts = startTs;
        for (final ch in ['6', '2', '8', '1', '0']) {
          buffer.handleKey(character: ch, isEnter: false, timestampMs: ts);
          ts += 10;
        }
        return buffer.handleKey(character: null, isEnter: true, timestampMs: ts);
      }

      expect(scanAt(1000), '62810');
      expect(scanAt(1080), isNull);
      expect(scanAt(1350), '62810');
    });
  });
}
