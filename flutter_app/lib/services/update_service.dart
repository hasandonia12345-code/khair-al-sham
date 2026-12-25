import 'dart:convert';
import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'platform_capabilities.dart';

const String updateReleasesRepo = 'hasandonia12345-code/update-KH';

const String githubReleasesLatestUrl =
    'https://api.github.com/repos/$updateReleasesRepo/releases/latest';

const String directApkMirrorUrl =
    'https://raw.githubusercontent.com/$updateReleasesRepo/apk-latest/khair-al-sham-android.apk';

const String directWindowsMirrorUrl =
    'https://raw.githubusercontent.com/$updateReleasesRepo/win-latest/khair-al-sham-windows.zip';

String resolvePlatformMirrorUrl({required bool isWindows}) {
  return isWindows ? directWindowsMirrorUrl : directApkMirrorUrl;
}

String selectPlatformAssetUrl(List<dynamic> assets, {required bool isWindows}) {
  final targetExt = isWindows ? '.zip' : '.apk';
  for (final item in assets) {
    if (item is Map) {
      final name = (item['name'] ?? '').toString().toLowerCase();
      final url = (item['browser_download_url'] ?? '').toString();
      if (name.endsWith(targetExt) && url.isNotEmpty) {
        return url;
      }
    }
  }
  return '';
}

int parseBuildNumberFromTag(String tag) {
  final clean = tag.trim();
  final match = RegExp(r'(?:-b|\+)(\d+)$').firstMatch(clean);
  if (match != null) {
    return int.tryParse(match.group(1)!) ?? 0;
  }
  return 0;
}

bool isNewerRelease({required int currentBuild, required int latestBuild}) {
  return latestBuild > currentBuild && latestBuild > 0;
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.currentBuild,
    required this.latestTag,
    required this.latestBuild,
    required this.hasUpdate,
    required this.downloadUrl,
    required this.notes,
  });

  final String currentVersion;
  final int currentBuild;
  final String latestTag;
  final int latestBuild;
  final bool hasUpdate;
  final String downloadUrl;
  final String notes;
}

class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  Future<({String version, int buildNumber})> getCurrentPackageVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final build = int.tryParse(info.buildNumber) ?? 0;
      return (version: info.version, buildNumber: build);
    } catch (_) {
      return (version: '1.0.0', buildNumber: 0);
    }
  }

  Future<AppUpdateInfo> checkForUpdate() async {
    final current = await getCurrentPackageVersion();
    final isWindows = PlatformCapabilities.current.isWindows;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.parse(githubReleasesLatestUrl));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        isWindows ? 'khair-al-sham-windows' : 'khair-al-sham-android',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');

      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode == 404) {
        throw const FormatException('لم يتم نشر أي إصدار في GitHub Releases بعد.');
      }
      if (response.statusCode != 200) {
        throw HttpException('تعذّر الاتصال بخادم التحديثات (رمز ${response.statusCode})');
      }

      final raw = await response.transform(utf8.decoder).join();
      final jsonMap = jsonDecode(raw) as Map<String, dynamic>;
      final tag = (jsonMap['tag_name'] ?? '').toString();
      final notes = (jsonMap['body'] ?? '').toString().trim();
      final latestBuild = parseBuildNumberFromTag(tag);

      final assets = (jsonMap['assets'] as List?) ?? const [];
      final releaseAssetUrl = selectPlatformAssetUrl(assets, isWindows: isWindows);
      final mirrorUrl = resolvePlatformMirrorUrl(isWindows: isWindows);

      final hasUpdate = isNewerRelease(
        currentBuild: current.buildNumber,
        latestBuild: latestBuild,
      );

      return AppUpdateInfo(
        currentVersion: current.version,
        currentBuild: current.buildNumber,
        latestTag: tag,
        latestBuild: latestBuild,
        hasUpdate: hasUpdate,
        downloadUrl: releaseAssetUrl.isNotEmpty ? releaseAssetUrl : mirrorUrl,
        notes: notes,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _downloadToFile(
    String url,
    File targetFile, {
    void Function(double progress)? onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'khair-al-sham-updater');
      final response = await request.close().timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        return false;
      }

      final totalBytes = response.contentLength;
      var receivedBytes = 0;
      final sink = targetFile.openWrite();

      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (totalBytes > 0) {
          onProgress?.call((receivedBytes / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
      await sink.close();
      return receivedBytes > 100000;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> downloadAndInstall(
    String downloadUrl, {
    void Function(double progress)? onProgress,
  }) async {
    final isWindows = PlatformCapabilities.current.isWindows;
    final mirrorUrl = resolvePlatformMirrorUrl(isWindows: isWindows);

    Directory targetDir;
    if (isWindows) {
      targetDir = (await getDownloadsDirectory()) ?? await getTemporaryDirectory();
    } else {
      targetDir = await getTemporaryDirectory();
    }

    final fileName = isWindows
        ? 'khair-al-sham-windows-update.zip'
        : 'khair-al-sham-update.apk';
    final targetFile = File('${targetDir.path}${Platform.pathSeparator}$fileName');
    if (await targetFile.exists()) {
      await targetFile.delete();
    }

    // Try direct raw.githubusercontent.com mirror first (works without VPN when release-assets is blocked)
    final urlsToTry = <String>[
      mirrorUrl,
      if (downloadUrl.isNotEmpty && downloadUrl != mirrorUrl) downloadUrl,
    ];

    var downloaded = false;
    for (final url in urlsToTry) {
      onProgress?.call(0.0);
      if (await _downloadToFile(url, targetFile, onProgress: onProgress)) {
        downloaded = true;
        break;
      }
    }

    if (!downloaded) {
      return 'تعذّر تحميل ملف التحديث من الخادم — تأكد من اتصال الإنترنت أو فعّل VPN مؤقتاً.';
    }

    onProgress?.call(1.0);
    if (isWindows) {
      await OpenFilex.open(targetFile.path);
      return null;
    }

    final result = await OpenFilex.open(
      targetFile.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      return result.message.isNotEmpty
          ? result.message
          : 'تعذّر فتح مثبّت أندرويد — تأكد من تفعيل السماح بالتثبيت من هذا المصدر.';
    }
    return null;
  }
}
