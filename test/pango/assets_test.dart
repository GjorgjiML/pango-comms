// Icarus Pango addition — Apache-2.0

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/pango/assets/asset_status.dart';
import 'package:pango/pango/assets/assets_controller.dart';
import 'package:pango/pango/assets/downloads_pill.dart';
import 'package:pango/pango/assets/env_setup.dart';
import 'package:pango/pango/assets/pango_settings.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/sidecar/sidecar_client.dart';
import 'package:pango/pango/sidecar/sidecar_provider.dart';
import 'package:path/path.dart' as p;
import 'package:shadcn_ui/shadcn_ui.dart';

Map<String, dynamic> row(String id,
        {String state = 'idle',
        String kind = 'whisper',
        bool recommended = true,
        int bytes = 1000,
        int done = 0}) =>
    {
      'id': id,
      'title': 'Asset $id',
      'kind': kind,
      'state': state,
      'bytes': bytes,
      'doneBytes': done,
      'recommended': recommended,
      'downloadable': true,
      'licence': 'MIT',
    };

Map<String, dynamic> status(List<Map<String, dynamic>> rows, {bool active = false}) => {
      'assets': rows,
      'active': active,
      'storageBytes': 10,
      'hardware': {
        'tier': 'high',
        'storage': 'C:/x',
        'freeDiskBytes': 1 << 30,
        'gpu': {'name': 'RTX 3070', 'total_mb': 8192, 'free_mb': 6000},
      },
    };

Map<String, dynamic> radeon(String speech,
        {String reason = '', bool active = false, bool working = false}) =>
    {
      ...status([], active: active),
      'working': working,
      'hardware': {
        'tier': 'high',
        'speechTier': 'high',
        'backend': 'vulkan',
        'gpu': {'name': 'AMD Radeon RX 7900 XTX', 'total_mb': 24560, 'free_mb': null},
        'speech': {'state': speech, 'reason': reason},
      },
    };

class ScriptedClient extends SidecarClient {
  ScriptedClient(this.handler) : super(null);

  final FutureOr<Map<String, dynamic>> Function(String method, Map<String, dynamic> params) handler;
  final calls = <String>[];

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<Map<String, dynamic>> call(String method,
      [Map<String, dynamic> params = const {}]) async {
    calls.add(method);
    return handler(method, params);
  }
}

class FakeEnv implements PangoEnv {
  FakeEnv({this.hasUv = true});

  bool hasUv;
  final synced = <List<String>>[];

  @override
  Future<String?> uv() async => hasUv ? 'uv' : null;

  @override
  Future<String> installUv(void Function(int done, int total) onProgress) async {
    onProgress(1, 2);
    hasUv = true;
    return 'uv';
  }

  @override
  Future<List<String>> wantedExtras() async => ['asr', 'gpu', 'llm'];

  @override
  Future<void> sync(String uv, List<String> extras, void Function(String line) onLine) async {
    onLine('Installed 3 packages');
    synced.add(extras);
  }
}

void main() {
  group('status', () {
    test('missing, busy and progress follow the rows', () {
      final s = AssetsStatus.fromJson(status([
        row('a', state: 'installed'),
        row('b', state: 'downloading', bytes: 1000, done: 250),
        row('c', state: 'queued', bytes: 1000),
        row('d', recommended: false),
        row('e', state: 'unavailable'),
      ], active: true));
      expect(s.missing.map((a) => a.id), ['b', 'c']);
      expect(s.busy.map((a) => a.id), ['b', 'c']);
      expect(s.progress, 0.125);
      expect(s.remainingBytes, 1750);
      expect(s.wantedBytes, 2000);
      expect(s.missingBytes, 1750);
      expect(s.gpuName, 'RTX 3070');
      expect(AssetState.parse('needs_token'), AssetState.needsToken);
    });

    test('a Radeon card says what speech does there', () {
      final s = AssetsStatus.fromJson(radeon('failed', reason: 'No kernel.'));
      expect(s.radeonSpeech, 'failed');
      expect(s.radeonReason, 'No kernel.');
      expect(AssetsStatus.fromJson(status([])).radeonSpeech, isNull);
      String line(String state) =>
          PangoStrings.radeonLine('AMD Radeon RX 7900 XTX', 24, state, s.radeonReason);
      expect(line('failed'), startsWith('AMD Radeon RX 7900 XTX, 24 GB. No kernel. Speech runs on the processor.'));
      expect(line('ready'), contains('Speech and the comms model run on this card.'));
      expect(line('missing'), contains('downloaded'));
      expect(PangoStrings.noGpu('Restart Pango.'), startsWith('Restart Pango. Comms will be'));
      expect(PangoStrings.noGpu(null), startsWith('No graphics card'));
    });

    test('extras follow the GPU and the token, and only missing ones sync', () {
      expect(extrasFor(nvidia: true, vulkan: true, token: false), ['asr', 'gpu', 'llm']);
      expect(extrasFor(nvidia: false, vulkan: true, token: true),
          ['asr', 'llm-vulkan', 'diarize']);
      expect(extrasFor(nvidia: false, vulkan: false, token: false), ['asr', 'llm-cpu']);
      expect(missingExtras(['asr', 'llm-cpu'], {'asr': true, 'llm': false}), ['llm-cpu']);
      expect(missingExtras(['asr', 'llm-vulkan'], {'asr': true, 'llm': true, 'llmBackend': 'cpu'}),
          ['llm-vulkan']);
      expect(missingExtras(['asr', 'llm-vulkan'], {'asr': true, 'llm': true, 'llmBackend': 'vulkan'}),
          isEmpty);
      expect(missingExtras(['asr', 'gpu'], {'asr': true, 'gpu': true}), isEmpty);
    });
  });

  group('settings', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('pango-settings'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('defaults to no automatic downloads and keeps unknown keys', () async {
      expect(PangoSettings.load(root: dir.path).autoDownload, isFalse);
      File(p.join(dir.path, 'settings.json'))
          .writeAsStringSync(jsonEncode({'futureKey': 1, 'llmFamily': 'nope'}));
      final loaded = PangoSettings.load(root: dir.path);
      expect(loaded.llmFamily, 'qwen');
      await loaded.copyWith(autoDownload: true, llmFamily: 'llama').save(root: dir.path);
      final raw = jsonDecode(File(p.join(dir.path, 'settings.json')).readAsStringSync());
      expect(raw['futureKey'], 1);
      expect(raw['autoDownload'], true);
      expect(PangoSettings.load(root: dir.path).llmFamily, 'llama');
    });
  });

  group('controller', () {
    late Directory settingsDir;
    setUp(() => settingsDir = Directory.systemTemp.createTempSync('pango-ctl'));
    tearDown(() => settingsDir.deleteSync(recursive: true));

    ProviderContainer container(ScriptedClient client, FakeEnv env) {
      final c = ProviderContainer(overrides: [
        sidecarClientProvider.overrideWithValue(client),
        pangoEnvProvider.overrideWithValue(env),
        pangoSettingsRootProvider.overrideWithValue(settingsDir.path),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('without a yes, a missing uv only marks setup as needed', () async {
      final client = ScriptedClient((m, _) => status([]));
      final env = FakeEnv(hasUv: false);
      final c = container(client, env);
      await c.read(assetsControllerProvider.notifier).startOnLaunch(delay: Duration.zero);
      expect(c.read(assetsControllerProvider).phase, AssetsPhase.needsSetup);
      expect(client.calls, isEmpty);
    });

    test('ready packages and no yes: status is read, nothing is queued', () async {
      final client = ScriptedClient((m, _) => switch (m) {
            'engine_status' => {'asr': true, 'gpu': true, 'llm': true},
            _ => status([row('w')]),
          });
      final c = container(client, FakeEnv());
      await c.read(assetsControllerProvider.notifier).startOnLaunch(delay: Duration.zero);
      final state = c.read(assetsControllerProvider);
      expect(state.phase, AssetsPhase.ready);
      expect(state.somethingMissing, isTrue);
      expect(client.calls, ['engine_status', 'assets_status']);
    });

    test('a finished download is reported once for a toast', () async {
      var installed = false;
      final client = ScriptedClient((m, _) => switch (m) {
            'engine_status' => {'asr': true, 'gpu': true, 'llm': true},
            _ => status([row('w', state: installed ? 'installed' : 'downloading', done: 500)],
                active: !installed),
          });
      final c = container(client, FakeEnv());
      final ctl = c.read(assetsControllerProvider.notifier);
      await ctl.startOnLaunch(delay: Duration.zero);
      expect(c.read(assetsControllerProvider).downloading, isTrue);
      installed = true;
      await ctl.refresh();
      expect(c.read(assetsControllerProvider).justReady, ['Asset w']);
      await ctl.refresh();
      expect(c.read(assetsControllerProvider).justReady, isEmpty);
      ctl.panelClosed();
    });
  });

  group('AMD speech engine', () {
    Future<List<String>> callsFor(Map<String, dynamic> json) async {
      final dir = Directory.systemTemp.createTempSync('pango-amd');
      addTearDown(() => dir.deleteSync(recursive: true));
      final client = ScriptedClient((m, _) => m == 'engine_status'
          ? {'asr': true, 'gpu': true, 'llm': true}
          : json);
      final c = ProviderContainer(overrides: [
        sidecarClientProvider.overrideWithValue(client),
        pangoEnvProvider.overrideWithValue(FakeEnv()),
        pangoSettingsRootProvider.overrideWithValue(dir.path),
      ]);
      addTearDown(c.dispose);
      final ctl = c.read(assetsControllerProvider.notifier);
      await ctl.startOnLaunch(delay: Duration.zero);
      await ctl.refresh();
      await ctl.refresh();
      ctl.panelClosed();
      return client.calls;
    }

    test('the sidecar restarts to pick it up, but never during work', () async {
      final once = await callsFor(radeon('restart'));
      expect(once.where((c) => c == 'stop'), hasLength(1));
      expect(await callsFor(radeon('restart', active: true)), isNot(contains('stop')));
      expect(await callsFor(radeon('restart', working: true)), isNot(contains('stop')));
      expect(await callsFor(radeon('ready')), isNot(contains('stop')));
    });
  });

  group('pill', () {
    late Directory settingsDir;
    setUp(() => settingsDir = Directory.systemTemp.createTempSync('pango-pill'));
    tearDown(() => settingsDir.deleteSync(recursive: true));

    Future<void> pump(WidgetTester tester, Map<String, dynamic> json) async {
      final client = ScriptedClient((m, _) => switch (m) {
            'engine_status' => {'asr': true, 'gpu': true, 'llm': true},
            _ => json,
          });
      final c = ProviderContainer(overrides: [
        sidecarClientProvider.overrideWithValue(client),
        pangoEnvProvider.overrideWithValue(FakeEnv()),
        pangoSettingsRootProvider.overrideWithValue(settingsDir.path),
      ]);
      addTearDown(c.dispose);
      await tester.runAsync(() =>
          c.read(assetsControllerProvider.notifier).startOnLaunch(delay: Duration.zero));
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const ShadApp(home: Scaffold(body: Center(child: DownloadsPill()))),
      ));
      c.read(assetsControllerProvider.notifier).panelClosed();
    }

    testWidgets('offers the download when something recommended is missing', (tester) async {
      await pump(tester, status([row('w', bytes: 2000000000)]));
      expect(find.text(PangoStrings.pillDownloadSize('2.0 GB')), findsOneWidget);
    });

    testWidgets('shows how much is left while downloading', (tester) async {
      await pump(
          tester,
          status([
            row('w',
                state: 'downloading', bytes: 2000000000, done: 800000000)
          ]));
      expect(find.text(PangoStrings.pillLeft('1.2 GB')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('hides once everything recommended is installed', (tester) async {
      await pump(tester, status([row('w', state: 'installed'), row('x', recommended: false)]));
      expect(find.byKey(const ValueKey('pango-downloads-pill')), findsNothing);
    });

    testWidgets('a failed download asks for attention', (tester) async {
      await pump(tester, status([row('w', state: 'failed')]));
      expect(find.text(PangoStrings.pillAttention), findsOneWidget);
    });
  });

  group('banner', () {
    late Directory settingsDir;
    setUp(() => settingsDir = Directory.systemTemp.createTempSync('pango-banner'));
    tearDown(() => settingsDir.deleteSync(recursive: true));

    testWidgets('shows remaining size and a progress bar while downloading',
        (tester) async {
      final client = ScriptedClient((m, _) => switch (m) {
            'engine_status' => {'asr': true, 'gpu': true, 'llm': true},
            _ => status([
                row('w',
                    state: 'downloading', bytes: 2000000000, done: 800000000)
              ], active: true),
          });
      final c = ProviderContainer(overrides: [
        sidecarClientProvider.overrideWithValue(client),
        pangoEnvProvider.overrideWithValue(FakeEnv()),
        pangoSettingsRootProvider.overrideWithValue(settingsDir.path),
      ]);
      addTearDown(c.dispose);
      await tester.runAsync(() => c
          .read(assetsControllerProvider.notifier)
          .startOnLaunch(delay: Duration.zero));
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const ShadApp(home: Scaffold(body: DownloadsBanner())),
      ));
      expect(find.byKey(const ValueKey('pango-downloads-banner')), findsOneWidget);
      expect(find.textContaining('1.2 GB left'), findsWidgets);
      expect(find.byType(ShadProgress), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
