import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

Future<String?> openBarcodeScanner(BuildContext context) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const _BarcodeScannerScreen(),
    ),
  );
}

class _BarcodeScannerScreen extends StatefulWidget {
  const _BarcodeScannerScreen();

  @override
  State<_BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<_BarcodeScannerScreen>
    with WidgetsBindingObserver {
  late final MobileScannerController _controller;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.normal,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_startScanner());
    });
  }

  Future<void> _startScanner() async {
    if (!mounted) return;
    try {
      await _controller.stop();
    } catch (_) {
      // Ignore if not running
    }
    if (!mounted) return;
    try {
      await _controller.start();
    } catch (_) {
      // Handled by errorBuilder in MobileScanner
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_startScanner());
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        unawaited(_controller.stop());
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _handled = true;
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  String _arabicErrorText(MobileScannerException error) {
    switch (error.errorCode) {
      case MobileScannerErrorCode.permissionDenied:
        return 'تم رفض إذن الكاميرا.\nفعّل إذن الكاميرا للتطبيق من إعدادات الهاتف ثم اضغط «إعادة المحاولة».';
      case MobileScannerErrorCode.unsupported:
        return 'الكاميرا غير مدعومة على هذا الجهاز.';
      case MobileScannerErrorCode.controllerAlreadyInitialized:
        return 'الكاميرا قيد التشغيل بالفعل — اضغط «إعادة المحاولة».';
      default:
        final details = error.errorDetails?.message;
        return details != null && details.isNotEmpty
            ? 'تعذّر تشغيل الكاميرا (${error.errorCode.name}):\n$details'
            : 'تعذّر تشغيل الكاميرا (${error.errorCode.name}).';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: const Text('مسح الباركود بالكاميرا'),
          actions: [
            IconButton(
              tooltip: 'الفلاش',
              onPressed: _controller.toggleTorch,
              icon: const Icon(Icons.flash_on),
            ),
            IconButton(
              tooltip: 'تبديل الكاميرا',
              onPressed: _controller.switchCamera,
              icon: const Icon(Icons.cameraswitch),
            ),
          ],
        ),
        body: Stack(
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (ctx, error, child) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.videocam_off, size: 42, color: Colors.red),
                            const SizedBox(height: 12),
                            Text(
                              _arabicErrorText(error),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _startScanner,
                              icon: const Icon(Icons.refresh),
                              label: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            IgnorePointer(
              child: Center(
                child: Container(
                  width: 260,
                  height: 150,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.greenAccent, width: 3),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            const Positioned(
              bottom: 32,
              left: 24,
              right: 24,
              child: IgnorePointer(
                child: Card(
                  color: Colors.black87,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Text(
                      'وجّه الكاميرا نحو الباركود — سيتم التقاطه تلقائياً',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
