import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

String normalizeBarcodeInput(String raw) {
  const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
  const easternArabic = '۰۱۲۳۴۵۶۷۸۹';
  final sb = StringBuffer();
  for (final codeUnit in raw.trim().runes) {
    final ch = String.fromCharCode(codeUnit);
    final idx1 = arabicIndic.indexOf(ch);
    if (idx1 >= 0) {
      sb.write(idx1);
      continue;
    }
    final idx2 = easternArabic.indexOf(ch);
    if (idx2 >= 0) {
      sb.write(idx2);
      continue;
    }
    sb.write(ch);
  }
  return sb.toString().trim();
}

class UsbBarcodeBuffer {
  UsbBarcodeBuffer({
    this.maxInterKeyMs = 65,
    this.minLength = 4,
    this.dedupeWindowMs = 150,
  });

  final int maxInterKeyMs;
  final int minLength;
  final int dedupeWindowMs;

  final StringBuffer _chars = StringBuffer();
  int? _lastKeyTs;
  String? _lastEmittedCode;
  int? _lastEmittedTs;

  void reset() {
    _chars.clear();
    _lastKeyTs = null;
  }

  String? handleKey({
    required String? character,
    required bool isEnter,
    required int timestampMs,
  }) {
    if (isEnter) {
      final withinSpeed =
          _lastKeyTs != null && (timestampMs - _lastKeyTs!) <= maxInterKeyMs * 2;
      final candidate = normalizeBarcodeInput(_chars.toString());
      reset();
      if (!withinSpeed || candidate.length < minLength) {
        return null;
      }
      if (_lastEmittedCode == candidate &&
          _lastEmittedTs != null &&
          (timestampMs - _lastEmittedTs!) <= dedupeWindowMs) {
        return null;
      }
      _lastEmittedCode = candidate;
      _lastEmittedTs = timestampMs;
      return candidate;
    }

    if (character == null || character.isEmpty) {
      return null;
    }

    final trimmed = character.trim();
    if (trimmed.isEmpty) {
      return null;
    }

    if (_lastKeyTs != null && (timestampMs - _lastKeyTs!) > maxInterKeyMs) {
      _chars.clear();
    }
    _chars.write(trimmed);
    _lastKeyTs = timestampMs;
    return null;
  }
}

class UsbBarcodeScope extends StatefulWidget {
  const UsbBarcodeScope({
    super.key,
    required this.child,
    required this.onBarcodeScanned,
    this.enabled = true,
  });

  final Widget child;
  final ValueChanged<String> onBarcodeScanned;
  final bool enabled;

  @override
  State<UsbBarcodeScope> createState() => _UsbBarcodeScopeState();
}

class _UsbBarcodeScopeState extends State<UsbBarcodeScope> {
  final UsbBarcodeBuffer _buffer = UsbBarcodeBuffer();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    super.dispose();
  }

  bool _isEditableTextFocused() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onKeyEvent(KeyEvent event) {
    if (!widget.enabled || !mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (event is! KeyDownEvent) return false;

    if (_isEditableTextFocused()) {
      _buffer.reset();
      return false;
    }

    final isEnter = event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    final scanned = _buffer.handleKey(
      character: event.character,
      isEnter: isEnter,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (scanned != null && scanned.isNotEmpty) {
      widget.onBarcodeScanned(scanned);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
