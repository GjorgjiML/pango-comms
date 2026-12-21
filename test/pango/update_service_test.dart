// Icarus Pango addition — Apache-2.0
//
// Loopback HTTP for the update feed and installer download. Checks SHA-256
// rejection and silent failures on a bad feed.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/pango/update/update_manifest.dart';
import 'package:pango/pango/update/update_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late HttpServer server;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('pango-update-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    await server.close(force: true);
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  String baseUrl() => 'http://${server.address.host}:${server.port}';

  test('checkForUpdate returns newer manifest', () async {
    final bytes = utf8.encode('installer-bytes');
    final digest = sha256.convert(bytes).toString();
    final body = jsonEncode({
      'version': '9.9.9',
      'buildNumber': 99,
      'tag': 'v9.9.9',
      'publishedAt': '2026-12-21T17:00:00Z',
      'notes': 'newer',
      'url': '${baseUrl()}/setup.exe',
      'sha256': digest,
      'size': bytes.length,
      'mandatory': false,
    });
    server.listen((request) async {
      if (request.uri.path == '/latest.json') {
        request.response
          ..statusCode = 200
          ..write(body);
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });

    final service = UpdateService(
      current: const AppVersion(version: '1.0.0', buildNumber: 1),
      feedUrl: '${baseUrl()}/latest.json',
      enabled: true,
      tempDirectory: () => temp,
    );
    final update = await service.checkForUpdate();
    expect(update, isNotNull);
    expect(update!.version, '9.9.9');
    expect(update.buildNumber, 99);
  });

  test('checkForUpdate is silent when offline or up to date', () async {
    server.listen((request) async {
      request.response.statusCode = 503;
      await request.response.close();
    });
    final offline = UpdateService(
      current: const AppVersion(version: '1.0.0', buildNumber: 1),
      feedUrl: '${baseUrl()}/latest.json',
      enabled: true,
    );
    expect(await offline.checkForUpdate(), isNull);

    await server.close(force: true);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final same = jsonEncode({
      'version': '1.0.0',
      'buildNumber': 1,
      'tag': 'v1.0.0',
      'publishedAt': '2026-12-21T17:00:00Z',
      'notes': '',
      'url': '${baseUrl()}/setup.exe',
      'sha256': 'a' * 64,
      'size': 1,
      'mandatory': false,
    });
    server.listen((request) async {
      request.response
        ..statusCode = 200
        ..write(same);
      await request.response.close();
    });
    final upToDate = UpdateService(
      current: const AppVersion(version: '1.0.0', buildNumber: 1),
      feedUrl: '${baseUrl()}/latest.json',
      enabled: true,
    );
    expect(await upToDate.checkForUpdate(), isNull);
  });

  test('downloadInstaller verifies SHA-256 and rejects a mismatch', () async {
    final good = utf8.encode('good-installer-payload');
    final bad = utf8.encode('tampered-installer');
    final goodDigest = sha256.convert(good).toString();

    server.listen((request) async {
      if (request.uri.path == '/good.exe') {
        request.response
          ..statusCode = 200
          ..add(good);
      } else if (request.uri.path == '/bad.exe') {
        request.response
          ..statusCode = 200
          ..add(bad);
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });

    final service = UpdateService(
      current: const AppVersion(version: '1.0.0', buildNumber: 1),
      enabled: true,
      tempDirectory: () => temp,
    );

    final okManifest = UpdateManifest(
      version: '1.0.1',
      buildNumber: 2,
      tag: 'v1.0.1',
      publishedAt: '2026-12-21T17:00:00Z',
      notes: '',
      url: '${baseUrl()}/good.exe',
      sha256: goodDigest,
      size: good.length,
      mandatory: false,
    );
    final progress = <int>[];
    final file = await service.downloadInstaller(
      okManifest,
      onProgress: (done, total) => progress.add(done),
    );
    expect(await file.readAsBytes(), good);
    expect(progress, isNotEmpty);
    expect(progress.last, good.length);

    final badManifest = UpdateManifest(
      version: '1.0.2',
      buildNumber: 3,
      tag: 'v1.0.2',
      publishedAt: '2026-12-21T17:00:00Z',
      notes: '',
      url: '${baseUrl()}/bad.exe',
      sha256: goodDigest,
      size: bad.length,
      mandatory: false,
    );
    await expectLater(
      service.downloadInstaller(badManifest),
      throwsA(isA<StateError>()),
    );
    final leftover = Directory(p.join(temp.path, 'pango-comms-update'));
    final parts = leftover.existsSync()
        ? leftover
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.part'))
        : const <File>[];
    expect(parts, isEmpty);
  });

  test('applyUpdate spawns installer with silent flags then exits', () async {
    final installer = File(p.join(temp.path, 'setup.exe'));
    await installer.writeAsBytes([1, 2, 3]);
    String? startedExe;
    List<String>? startedArgs;
    ProcessStartMode? startedMode;
    int? exitCode;

    final service = UpdateService(
      enabled: true,
      startProcess: (exe, args, {runInShell = false, mode = ProcessStartMode.normal}) async {
        startedExe = exe;
        startedArgs = args;
        startedMode = mode;
        return _FakeProcess();
      },
      exitApp: (code) => exitCode = code,
    );

    await service.applyUpdate(installer);
    expect(startedExe, installer.path);
    expect(startedArgs, [
      '/SILENT',
      '/CLOSEAPPLICATIONS',
      '/RESTARTAPPLICATIONS',
    ]);
    expect(startedMode, ProcessStartMode.detached);
    expect(exitCode, 0);
  });
}

class _FakeProcess implements Process {
  @override
  Future<int> get exitCode async => 0;

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  IOSink get stdin => throw UnimplementedError();

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  int get pid => 0;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
}
