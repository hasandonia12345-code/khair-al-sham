import 'dart:io';

const double kDesktopBreakpoint = 900.0;

bool isDesktopLayout(double width) => width >= kDesktopBreakpoint;

class PlatformCapabilities {
  const PlatformCapabilities({
    required this.isDesktop,
    required this.isWindows,
    required this.supportsCameraScanner,
    required this.supportsVoiceInput,
    required this.supportsInAppApkInstall,
  });

  const PlatformCapabilities.desktop()
      : isDesktop = true,
        isWindows = true,
        supportsCameraScanner = false,
        supportsVoiceInput = false,
        supportsInAppApkInstall = false;

  const PlatformCapabilities.android()
      : isDesktop = false,
        isWindows = false,
        supportsCameraScanner = true,
        supportsVoiceInput = true,
        supportsInAppApkInstall = true;

  final bool isDesktop;
  final bool isWindows;
  final bool supportsCameraScanner;
  final bool supportsVoiceInput;
  final bool supportsInAppApkInstall;

  static PlatformCapabilities? debugOverride;

  static PlatformCapabilities get current {
    if (debugOverride != null) return debugOverride!;
    final windows = Platform.isWindows;
    final desktop = windows || Platform.isLinux || Platform.isMacOS;
    final android = Platform.isAndroid;
    return PlatformCapabilities(
      isDesktop: desktop,
      isWindows: windows,
      supportsCameraScanner: android,
      supportsVoiceInput: android,
      supportsInAppApkInstall: android,
    );
  }
}
