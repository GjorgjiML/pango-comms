// Icarus Pango addition — Apache-2.0

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/match_review/vod_history_refresh.dart';
import 'package:pango/pango/match_review/vod_history_strip.dart';
import 'package:pango/pango/model/vod_history.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:path/path.dart' as p;
import 'package:shadcn_ui/shadcn_ui.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('pango_vod_history'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('lists analyzed videos newest first and skips a cache it cannot read',
      () async {
    final video = File(p.join(dir.path, 'haven.mp4'))..writeAsStringSync('x');
    final older = Directory(p.join(dir.path, 'analyses', 'old'))
      ..createSync(recursive: true);
    final newer = Directory(p.join(dir.path, 'analyses', 'new'))
      ..createSync(recursive: true);
    final broken = Directory(p.join(dir.path, 'analyses', 'bad'))
      ..createSync(recursive: true);
    Directory(p.join(dir.path, 'analyses', 'empty')).createSync();
    File(p.join(older.path, 'analysis.json'))
      ..writeAsStringSync(_analysis(video.path, lines: 2))
      ..setLastModifiedSync(DateTime(2026, 1, 1));
    File(p.join(newer.path, 'analysis.json'))
      ..writeAsStringSync(_analysis(r'D:\gone.mp4', lines: 0, map: 'sunset'))
      ..setLastModifiedSync(DateTime(2026, 6, 1));
    File(p.join(broken.path, 'analysis.json')).writeAsStringSync('{');

    final entries = await listVodHistory(root: p.join(dir.path, 'analyses'));

    expect(entries, hasLength(2));
    expect(entries.first.fileName, 'gone.mp4');
    expect(entries.first.map, 'sunset');
    expect(entries.first.transcribed, isFalse);
    expect(entries.first.videoExists, isFalse);
    expect(entries.first.rounds, 1);
    expect(entries.last.fileName, 'haven.mp4');
    expect(entries.last.lines, 2);
    expect(entries.last.videoExists, isTrue);
    expect(entries.last.cacheDir, older.path);
    expect(formatVodDuration(2617000), '43:37');
  });

  test('removing a video deletes its analysis and leaves the file', () async {
    final video = File(p.join(dir.path, 'haven.mp4'))..writeAsStringSync('keep');
    final cache = Directory(p.join(dir.path, 'analyses', 'haven'))
      ..createSync(recursive: true);
    File(p.join(cache.path, 'analysis.json')).writeAsStringSync('{}');
    File(p.join(cache.path, 'audio0.wav')).writeAsStringSync('wav');

    await deleteVodAnalysis(cache.path, root: p.join(dir.path, 'analyses'));

    expect(cache.existsSync(), isFalse);
    expect(video.readAsStringSync(), 'keep');
    expect(
      () => deleteVodAnalysis(dir.path, root: p.join(dir.path, 'analyses')),
      throwsArgumentError,
    );
  });

  testWidgets('the Replays row shows a transcribed video', (tester) async {
    final entry = VodHistoryEntry(
      videoPath: r'C:\vods\scrim haven.mp4',
      cacheDir: r'C:\analyses\haven',
      map: 'haven',
      durationMs: 90000,
      rounds: 24,
      lines: 12,
      analyzedAt: DateTime(2026, 6, 1),
      videoExists: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vodHistoryProvider.overrideWith((ref) async => [entry]),
        ],
        child: const MaterialApp(home: Scaffold(body: VodHistoryStrip())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(PangoStrings.videos), findsOneWidget);
    expect(find.text('scrim haven.mp4'), findsOneWidget);
    expect(find.textContaining('12 lines'), findsOneWidget);
    expect(find.textContaining('Haven'), findsOneWidget);
    expect(find.byIcon(LucideIcons.trash2), findsOneWidget);
  });

  testWidgets('confirming remove deletes the analysis folder', (tester) async {
    final video = File(p.join(dir.path, 'haven.mp4'))..writeAsStringSync('keep');
    final analyses = Directory(p.join(dir.path, 'analyses'))..createSync();
    final cache = Directory(p.join(analyses.path, 'haven'))..createSync();
    File(p.join(cache.path, 'analysis.json'))
        .writeAsStringSync(_analysis(video.path, lines: 1));
    final listed = await tester.runAsync(
      () => listVodHistory(root: analyses.path),
    );
    expect(listed, isNotNull);
    expect(listed!, hasLength(1));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vodHistoryProvider.overrideWith((ref) async {
            if (!cache.existsSync()) return <VodHistoryEntry>[];
            return listed;
          }),
        ],
        child: ShadApp(
          themeMode: ThemeMode.dark,
          darkTheme: ShadThemeData(
            brightness: Brightness.dark,
            colorScheme: Settings.tacticalVioletTheme,
          ),
          home: Scaffold(body: VodHistoryStrip(root: analyses.path)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('haven.mp4'), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.trash2));
    await tester.pumpAndSettle();
    expect(find.text(PangoStrings.removeVideoBody), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirm-alert-cancel')));
    await tester.pumpAndSettle();
    expect(cache.existsSync(), isTrue);
    expect(find.text('haven.mp4'), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.trash2));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-alert-confirm')));
    await _settleIo(tester);

    expect(cache.existsSync(), isFalse);
    expect(video.existsSync(), isTrue);
    expect(video.readAsStringSync(), 'keep');
    expect(find.text('haven.mp4'), findsNothing);
  });

  testWidgets('leaving a review reloads the video row', (tester) async {
    var loads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vodHistoryProvider.overrideWith((ref) async {
            loads += 1;
            return const <VodHistoryEntry>[];
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                VodHistoryStrip(),
                _OpenReview(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(loads, 1);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('close'), findsOneWidget);
    expect(loads, 1);

    await tester.tap(find.text('close'));
    await tester.pumpAndSettle();
    expect(loads, 2);
  });
}

/// A file delete started from a button has several awaits. Each one needs the
/// real event loop, then a frame, before the next step runs.
Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

String _analysis(String path, {required int lines, String map = 'haven'}) {
  final segments = [
    for (var i = 0; i < lines; i++)
      '{"id":"s$i","round":0,"vodStartMs":1,"vodEndMs":2,"text":"hi","rawText":"hi","confidence":0.8,"source":"asr"}',
  ].join(',');
  return '''
{
  "schemaVersion": 1,
  "vod": {"path": ${jsonString(path)}, "id": "sha256:abc", "durationMs": 2617000},
  "map": "$map",
  "rounds": [
    {"index": 0, "number": 1, "half": 1, "vodStartMs": 0, "vodEndMs": 1000,
     "scoreBefore": {"ally": 0, "enemy": 0}, "source": "cv", "confidence": 1}
  ],
  "transcript": {"asrModel": "large-v3", "segments": [$segments]}
}
''';
}

String jsonString(String value) => '"${value.replaceAll(r'\', r'\\')}"';

class _OpenReview extends StatelessWidget {
  const _OpenReview();

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => VodHistoryRefresh(
              child: Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('close'),
                ),
              ),
            ),
          ),
        );
      },
      child: const Text('open'),
    );
  }
}
