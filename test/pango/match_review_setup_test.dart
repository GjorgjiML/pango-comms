// Icarus Pango addition — Apache-2.0

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/match_review/match_review_screen.dart';
import 'package:pango/pango/match_review/match_review_setup.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/sidecar/sidecar_provider.dart';
import 'package:path/path.dart' as p;
import 'package:shadcn_ui/shadcn_ui.dart';

import 'fakes.dart';

void main() {
  test('any file goes to the probe whatever its extension; folders do not', () {
    final dir = Directory.systemTemp.createTempSync('pango-accept-');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final name in ['a.mp4', 'b.WMV', 'c.m2ts', 'recording', 'odd.bin']) {
      final file = File(p.join(dir.path, name))..writeAsBytesSync([0]);
      expect(isProbeCandidate(file.path), isTrue, reason: name);
    }
    expect(isProbeCandidate(dir.path), isFalse);
    expect(isProbeCandidate(p.join(dir.path, 'missing.mp4')), isFalse);
  });

  testWidgets('a new VOD: probe, form, Analyze, stages, then the review',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('pango-setup-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final vod = File(p.join(dir.path, 'scrim sunset.mp4'))
      ..writeAsBytesSync(List.filled(4096, 7));
    final started = <FakeProcess>[];
    final client = fakeClient(started);

    // Real file and stream work finishes outside fake time; pump until it lands.
    Future<void> settle([bool Function()? until]) async {
      for (var i = 0; i < 40 && !(until?.call() ?? i > 1); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pump();
    }

    Future<void> reply(Map<String, dynamic> message) async {
      await tester.runAsync(() async => started.single.send(message));
      await settle();
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [sidecarClientProvider.overrideWithValue(client)],
      child: ShadApp(
        themeMode: ThemeMode.dark,
        darkTheme: ShadThemeData(
          brightness: Brightness.dark,
          colorScheme: Settings.tacticalVioletTheme,
        ),
        home: MatchReviewSetup(
            initialPath: vod.path, playerFactory: () => FakeVodPlayer()),
      ),
    ));
    await settle(
        () => started.isNotEmpty && started.single.requests.isNotEmpty);
    final process = started.single;
    expect(process.requests.single['method'], 'probe_vod');
    await reply({
      'id': process.requests.last['id'],
      'result': {
        'path': vod.path,
        'id': 'sha256:x',
        'durationMs': 2700000,
        'width': 1280,
        'height': 720,
        'fps': 60.0,
        'audioTracks': [
          {'index': 0, 'codec': 'aac', 'channels': 2, 'label': null}
        ],
      },
    });
    expect(process.requests.last['method'], 'model_status');
    await reply({
      'id': process.requests.last['id'],
      'result': {
        'preset': 'accurate',
        'model': 'large-v3',
        'present': true,
        'bytes': 3087284237,
        'licence': 'MIT',
        'cuda': true,
      },
    });
    expect(find.text(PangoStrings.analyze), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('pango-analyze')));
    await settle(() => process.requests.last['method'] == 'analyze');
    // Before the first progress event: the first stage is under way.
    expect(tester.takeException(), isNull);
    expect(find.text('Read the video'), findsOneWidget);
    final analyze = process.requests.last;
    expect(analyze['method'], 'analyze');
    expect(analyze['params']['map'], 'sunset');

    await reply({
      'id': analyze['id'],
      'event': 'progress',
      'stage': 'rounds',
      'pct': 0.5,
      'message': '',
    });
    expect(tester.takeException(), isNull);
    await reply({
      'id': analyze['id'],
      'event': 'round',
      'round': {
        'index': 0,
        'number': 1,
        'half': 1,
        'vodStartMs': 1000,
        'vodEndMs': 90000,
        'scoreBefore': {'ally': 0, 'enemy': 0},
        'source': 'cv',
        'confidence': 0.9,
      },
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(MatchReviewScreen), findsOneWidget);
    await reply({'id': analyze['id'], 'result': <String, dynamic>{}});
  });

  testWidgets('a folder side arrives selected, and the players stay on screen',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('pango-setup-side-');
    final home = Directory.systemTemp.createTempSync('pango-setup-home-');
    addTearDown(() => dir.deleteSync(recursive: true));
    addTearDown(() => home.deleteSync(recursive: true));
    final vod = File(p.join(dir.path, 'scrim sunset.mp4'))
      ..writeAsBytesSync(List.filled(4096, 7));
    await tester
        .runAsync(() => VodLibraryStore(home: home.path).save(const VodLibrary(
              folders: [
                VodFolder(
                  id: 'team',
                  name: 'Aether',
                  side: RoundSide.attack,
                  players: ['Ada', 'Bea'],
                ),
              ],
            )));
    final started = <FakeProcess>[];
    final client = fakeClient(started);

    Future<void> settle([bool Function()? until]) async {
      for (var i = 0; i < 40 && !(until?.call() ?? i > 1); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pump();
    }

    Future<void> reply(Map<String, dynamic> message) async {
      await tester.runAsync(() async => started.single.send(message));
      await settle();
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [sidecarClientProvider.overrideWithValue(client)],
      child: ShadApp(
        themeMode: ThemeMode.dark,
        darkTheme: ShadThemeData(
          brightness: Brightness.dark,
          colorScheme: Settings.tacticalVioletTheme,
        ),
        home: MatchReviewSetup(
          initialPath: vod.path,
          initialSide: RoundSide.attack,
          teamName: 'Aether',
          teamPlayers: const ['Ada', 'Bea'],
          folderId: 'team',
          libraryHome: home.path,
          playerFactory: () => FakeVodPlayer(),
        ),
      ),
    ));
    await settle(
        () => started.isNotEmpty && started.single.requests.isNotEmpty);
    final process = started.single;
    expect(process.requests.single['method'], 'probe_vod');

    final filed =
        (await tester.runAsync(() => VodLibraryStore(home: home.path).load()))!;
    expect(filed.membership, hasLength(1));
    expect(filed.folderOf(filed.membership.keys.single), 'team');

    await reply({
      'id': process.requests.last['id'],
      'result': {
        'path': vod.path,
        'id': 'sha256:x',
        'durationMs': 2700000,
        'width': 1280,
        'height': 720,
        'fps': 60.0,
        'audioTracks': [
          {'index': 0, 'codec': 'aac', 'channels': 2, 'label': null}
        ],
      },
    });
    expect(process.requests.last['method'], 'model_status');
    await reply({
      'id': process.requests.last['id'],
      'result': {
        'preset': 'accurate',
        'model': 'large-v3',
        'present': true,
        'bytes': 1,
        'licence': 'MIT',
        'cuda': false,
        'gpuNote': 'The AMD driver offers no compute device.',
      },
    });

    expect(
      find.textContaining('The AMD driver offers no compute device. Comms'),
      findsOneWidget,
    );
    expect(
      find.text(PangoStrings.teamOnVideo('Aether', const ['Ada', 'Bea'])),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pango-side-selected')),
        matching: find.text(PangoStrings.attack),
      ),
      findsOneWidget,
    );

    final id = filed.membership.keys.single;
    final copied = File(p.join(home.path, 'vods', id, p.basename(vod.path)));
    for (var i = 0; i < 30 && !copied.existsSync(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(copied.readAsBytesSync(), vod.readAsBytesSync());
    expect(tester.takeException(), isNull);
  });
}
