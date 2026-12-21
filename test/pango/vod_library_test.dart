// Icarus Pango addition — Apache-2.0

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/pango/match_review/vod_library_view.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/model/vod_history.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:path/path.dart' as p;
import 'package:shadcn_ui/shadcn_ui.dart';

void main() {
  test('a video is in one folder, and the folder round-trips', () async {
    final dir = Directory.systemTemp.createTempSync('pango-vod-lib');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = VodLibraryStore(home: dir.path);
    var library = const VodLibrary(folders: [
      VodFolder(
        id: 'a',
        name: 'Aether',
        side: RoundSide.attack,
        players: ['Ada', 'Bea'],
      ),
    ]);
    library = library.assign('vid', 'a');
    expect(library.folderOf('vid'), 'a');

    library = library
        .upsert(const VodFolder(id: 'b', name: 'Other'))
        .assign('vid', 'b');
    expect(library.membership, {'vid': 'b'});
    expect(library.folderOf('vid'), 'b');

    await store.save(library);
    final loaded = await store.load();
    expect(loaded.folderOf('vid'), 'b');
    expect(loaded.folders.map((folder) => folder.name), ['Aether', 'Other']);
    expect(loaded.folder('a')!.side, RoundSide.attack);
    expect(loaded.folder('a')!.players, ['Ada', 'Bea']);
    expect(loaded.folder('b')!.side, isNull);

    final removed = loaded.removeFolder('b');
    expect(removed.folderOf('vid'), isNull);
    expect(removed.folders, hasLength(1));
  });

  test('weeks start on Monday and average the scores they have', () {
    final wednesday = DateTime(2026, 12, 9, 18);
    final start = vodWeekStart(wednesday);
    expect(start.weekday, DateTime.monday);
    expect(start.hour, 0);
    expect(vodWeekStart(start), start);
    expect(
      vodWeekStart(start.add(const Duration(days: 6, hours: 23))),
      start,
    );
    final next = start.add(const Duration(days: 7));
    expect(vodWeekStart(next), next);

    final weeks = vodWeeks([
      _video('old', start.add(const Duration(hours: 1)),
          score: 40, positions: 2, issues: {'no_plan': 1}),
      _video('late', start.add(const Duration(days: 6)),
          score: null, positions: 3, issues: {'vague_call': 1}),
      _video('new', next.add(const Duration(hours: 2)),
          score: 80, plays: 1, issues: {'vague_call': 2}),
    ]);

    expect(weeks, hasLength(2));
    expect(weeks.first.start, next);
    expect(weeks.first.averageScore, 80);
    expect(weeks.first.plays, 1);
    expect(weeks.first.issues.single.key, 'vague_call');
    expect(weeks.last.averageScore, 40);
    expect(weeks.last.positions, 5);
    expect(weeks.last.videos.first.entry.fileName, 'late.mp4');
    expect(
        weeks.last.issues.map((issue) => issue.key), ['no_plan', 'vague_call']);
  });

  test('two videos in a week average to the mean call score', () {
    final day = DateTime(2026, 6, 3, 12);
    final weeks = vodWeeks([
      _video('a', day, score: 40, issues: {'vague_call': 2, 'no_plan': 1}),
      _video('b', day.add(const Duration(hours: 1)),
          score: 60, issues: {'vague_call': 1}),
    ]);
    expect(weeks.single.averageScore, 50);
    expect(weeks.single.videos, hasLength(2));
    expect(weeks.single.issues.first.key, 'vague_call');
    expect(weeks.single.issues.first.value, 3);
    expect(weeks.single.issues.last.key, 'no_plan');
  });

  test('the copy stays after the source is gone and delete leaves the source',
      () async {
    final dir = Directory.systemTemp.createTempSync('pango-vod-copy');
    addTearDown(() => dir.deleteSync(recursive: true));
    final home = Directory(p.join(dir.path, 'home'))..createSync();
    final source = File(p.join(dir.path, 'OQ Day 1 map 1.mp4'))
      ..writeAsStringSync('video-bytes');

    final copy = await ensureVodCopy('abc', source.path, home: home.path);
    expect(copy, isNotNull);
    expect(File(copy!).readAsStringSync(), 'video-bytes');
    expect(source.readAsStringSync(), 'video-bytes');
    expect(p.basename(copy), 'OQ Day 1 map 1.mp4');
    expect(await findVodCopy('abc', home: home.path), copy);

    source.deleteSync();
    final again = await ensureVodCopy('abc', source.path, home: home.path);
    expect(again, copy);
    expect(File(copy).readAsStringSync(), 'video-bytes');
    source.writeAsStringSync('video-bytes');

    expect(await ensureVodCopy('..', source.path, home: home.path), isNull);
    expect(() => deleteVodCopy('..', home: home.path), throwsArgumentError);

    final analyses = Directory(p.join(home.path, 'analyses'))..createSync();
    final cache = Directory(p.join(analyses.path, 'abc'))..createSync();
    File(p.join(cache.path, 'analysis.json')).writeAsStringSync('{}');
    final store = VodLibraryStore(home: home.path);
    await store.save(
      const VodLibrary(folders: [VodFolder(id: 'team', name: 'Aether')])
          .assign('abc', 'team'),
    );

    await removeVodFromReplays(cache.path, analyses: analyses.path);

    expect(cache.existsSync(), isFalse);
    expect(File(copy).existsSync(), isFalse);
    expect(source.readAsStringSync(), 'video-bytes');
    final loaded = await store.load();
    expect(loaded.folderOf('abc'), isNull);
    expect(loaded.folder('team'), isNotNull);
  });

  testWidgets('a folder shows its week and the mean call score',
      (tester) async {
    final day = DateTime(2026, 12, 8, 12);
    const library = VodLibrary(
      folders: [
        VodFolder(
          id: 'team',
          name: 'Aether',
          side: RoundSide.attack,
          players: ['Ada'],
        ),
      ],
      membership: {'a': 'team', 'b': 'team'},
    );
    final board = VodBoard(
      library: library,
      videos: [
        _video('a', day, score: 40),
        _video('b', day.add(const Duration(hours: 2)), score: 60),
        _video('c', day, score: 10),
      ],
    );
    final home = Directory.systemTemp.createTempSync('pango-vod-ui');
    addTearDown(() => home.deleteSync(recursive: true));

    await tester.pumpWidget(ProviderScope(
      overrides: [
        vodBoardProvider.overrideWith((ref, query) async => board),
      ],
      child: ShadApp(
        home: Scaffold(body: VodLibraryView(home: home.path)),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Aether'), findsOneWidget);
    expect(find.text('c.mp4'), findsOneWidget);
    expect(find.text('a.mp4'), findsNothing);

    await tester.tap(find.text('Aether'));
    await tester.pumpAndSettle();

    expect(find.text('a.mp4'), findsOneWidget);
    expect(find.text('b.mp4'), findsOneWidget);
    expect(find.text('c.mp4'), findsNothing);
    expect(find.textContaining('Call score 50'), findsAtLeastNWidgets(1));
    expect(find.text(PangoStrings.agentAndPlace), findsAtLeastNWidgets(1));
    expect(find.text(PangoStrings.positions), findsAtLeastNWidgets(1));
    expect(find.text(PangoStrings.whereToPlay), findsAtLeastNWidgets(1));
    expect(find.text(PangoStrings.abilities), findsAtLeastNWidgets(1));
    expect(find.text(PangoStrings.reviewedNote), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a right-click renames a folder', (tester) async {
    final day = DateTime(2026, 12, 8, 12);
    final home = Directory.systemTemp.createTempSync('pango-vod-rename');
    addTearDown(() => home.deleteSync(recursive: true));
    const folder = VodFolder(id: 'team', name: 'Aether');
    await tester.runAsync(() => VodLibraryStore(home: home.path).save(
          const VodLibrary(folders: [folder], membership: {'a': 'team'}),
        ));
    var shown = const VodLibrary(folders: [folder], membership: {'a': 'team'});
    final videos = [_video('a', day, score: 40), _video('c', day, score: 10)];

    await tester.pumpWidget(ProviderScope(
      overrides: [
        vodBoardProvider.overrideWith(
          (ref, query) async => VodBoard(library: shown, videos: videos),
        ),
      ],
      child: ShadApp(
        home: Scaffold(body: VodLibraryView(home: home.path)),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(
      find.text('Aether'),
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(PangoStrings.renameFolder));
    await tester.pumpAndSettle();

    expect(find.text(PangoStrings.renameFolderTitle), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Night');
    await tester.pump();
    expect(find.text('Night'), findsOneWidget);
    await tester
        .tap(find.widgetWithText(TextButton, PangoStrings.renameFolder));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    final saved = await tester.runAsync(
      () => VodLibraryStore(home: home.path).load(),
    );
    expect(saved!.folders.single.name, 'Night');
    expect(saved.folderOf('a'), 'team');

    shown = saved;
    final context = tester.element(find.byType(VodLibraryView));
    ProviderScope.containerOf(context).invalidate(
      vodBoardProvider(VodBoardQuery(home: home.path)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Night'), findsOneWidget);
    expect(find.text('Aether'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

VodRollup _video(
  String id,
  DateTime at, {
  int? score,
  int positions = 0,
  int abilities = 0,
  int plays = 0,
  int agents = 0,
  Map<String, int> issues = const {},
}) {
  return VodRollup(
    entry: VodHistoryEntry(
      videoPath: 'C:\\vods\\$id.mp4',
      cacheDir: 'C:\\analyses\\$id',
      map: 'haven',
      durationMs: 90000,
      rounds: 2,
      lines: 1,
      analyzedAt: at,
      videoExists: false,
    ),
    score: score,
    positions: positions,
    abilities: abilities,
    plays: plays,
    agents: agents,
    issues: issues,
  );
}
