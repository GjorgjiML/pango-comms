// Icarus Pango addition — Apache-2.0
//
// Fetches latest.json, downloads the Windows installer with a progress
// callback, verifies SHA-256, then launches the installer detached and exits.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pango/pango/update/update_manifest.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef HttpClientFactory = HttpClient Function();
typedef ProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments, {
  bool runInShell,
  ProcessStartMode mode,
});

/// How the updater is wired: feed URL, current version, I/O hooks for tests.
class UpdateService {
  UpdateService({
    AppVersion? current,
    String? feedUrl,
    HttpClientFactory? httpClient,
    Directory? Function()? tempDirectory,
    ProcessStarter? startProcess,
    void Function(int code)? exitApp,
    bool? enabled,
  })  : _currentOverride = current,
        _feedUrlOverride = feedUrl,
        _httpClient = httpClient ?? HttpClient.new,
        _tempDirectory = tempDirectory,
        _startProcess = startProcess ?? _defaultStart,
        _exitApp = exitApp ?? exit,
        _enabledOverride = enabled;

  static const _feedDefine =
      String.fromEnvironment('PANGO_UPDATE_FEED_URL', defaultValue: '');

  final AppVersion? _currentOverride;
  final String? _feedUrlOverride;
  final HttpClientFactory _httpClient;
  final Directory? Function()? _tempDirectory;
  final ProcessStarter _startProcess;
  final void Function(int code) _exitApp;
  final bool? _enabledOverride;

  /// Active when the feed URL is set via dart-define, or on Windows release.
  bool get isEnabled {
    if (_enabledOverride != null) return _enabledOverride;
    if (_feedDefine.isNotEmpty) return true;
    if (_feedUrlOverride != null && _feedUrlOverride.isNotEmpty) return true;
    return !kIsWeb && Platform.isWindows && kReleaseMode;
  }

  String get feedUrl {
    if (_feedUrlOverride != null && _feedUrlOverride.isNotEmpty) {
      return _feedUrlOverride;
    }
    if (_feedDefine.isNotEmpty) return _feedDefine;
    return defaultUpdateFeedUrl;
  }

  Future<AppVersion> currentVersion() async {
    if (_currentOverride != null) return _currentOverride;
    final info = await PackageInfo.fromPlatform();
    return AppVersion(
      version: info.version,
      buildNumber: int.tryParse(info.buildNumber) ?? 0,
    );
  }

  /// Null when up to date, disabled, or the network/manifest fails.
  Future<UpdateManifest?> checkForUpdate({bool force = false}) async {
    if (!isEnabled && !force) return null;
    try {
      final body = await _getText(feedUrl);
      final manifest = UpdateManifest.parse(body);
      final current = await currentVersion();
      if (!isUpdateNewer(manifest, current)) return null;
      return manifest;
    } on Object {
      // Offline / bad JSON / refused: stay quiet on the automatic path.
      return null;
    }
  }

  /// Throws on network or checksum failure. Caller shows progress via
  /// [onProgress] (bytes done, total from the manifest).
  Future<File> downloadInstaller(
    UpdateManifest manifest, {
    void Function(int done, int total)? onProgress,
  }) async {
    final temp = _tempDirectory?.call() ?? await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, 'pango-comms-update'));
    await dir.create(recursive: true);
    final target = File(p.join(
      dir.path,
      'PangoComms-Setup-${manifest.version}.exe',
    ));
    final part = File('${target.path}.part');
    if (await target.exists()) await target.delete();
    if (await part.exists()) await part.delete();

    final client = _httpClient();
    try {
      final request = await client.getUrl(Uri.parse(manifest.url));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'pango-comms-updater/${(await currentVersion()).label}',
      );
      final response = await request.close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw HttpException(
          'Installer download failed with HTTP ${response.statusCode}',
          uri: Uri.parse(manifest.url),
        );
      }
      var done = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          done += chunk.length;
          onProgress?.call(done, manifest.size);
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }

    final size = await part.length();
    if (size != manifest.size) {
      await part.delete();
      throw StateError(
        'Installer size mismatch: expected ${manifest.size}, got $size',
      );
    }
    final digest = await sha256.bind(part.openRead()).first;
    if (!sha256Matches(manifest.sha256, digest.toString())) {
      await part.delete();
      throw StateError('Installer SHA-256 mismatch; download deleted.');
    }
    return part.rename(target.path);
  }

  /// Starts the installer silently and exits this process so files unlock.
  Future<void> applyUpdate(File installer) async {
    if (!await installer.exists()) {
      throw StateError('Installer missing: ${installer.path}');
    }
    await _startProcess(
      installer.path,
      const [
        '/SILENT',
        '/CLOSEAPPLICATIONS',
        '/RESTARTAPPLICATIONS',
      ],
      mode: ProcessStartMode.detached,
      runInShell: false,
    );
    // Give the child a moment to attach before we tear down.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _exitApp(0);
  }

  Future<String> _getText(String url) async {
    final client = _httpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.userAgentHeader, 'pango-comms-updater');
      final response = await request.close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw HttpException(
          'Update feed HTTP ${response.statusCode}',
          uri: Uri.parse(url),
        );
      }
      return await response.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  static Future<Process> _defaultStart(
    String executable,
    List<String> arguments, {
    bool runInShell = false,
    ProcessStartMode mode = ProcessStartMode.normal,
  }) =>
      Process.start(
        executable,
        arguments,
        runInShell: runInShell,
        mode: mode,
      );
}
