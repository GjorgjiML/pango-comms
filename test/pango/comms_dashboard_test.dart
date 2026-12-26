// Icarus Pango addition — Apache-2.0

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_dashboard.dart';
import 'package:pango/pango/comms/comms_pdf.dart';
import 'package:pango/pango/comms/comms_report.dart';
import 'package:pango/pango/match_review/match_review_screen.dart';
import 'package:pango/pango/match_review/match_review_session.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'fakes.dart';

Analysis v2() => Analysis.parse(
    File('sidecar/tests/fixtures/analysis_v2.json').readAsStringSync());

void main() {
  test('the markdown report quotes the issue and the score', () {
    final a = v2();
    final text = commsMarkdown(
        mapName: a.map, rounds: a.rounds, comms: a.comms);
    expect(text, contains('Score 45'));
    expect(text, contains("they're there"));
    expect(text, contains('Better: two A Long'));
    expect(text, contains('Nobody spoke this round.'));
  });

  test('json and pdf exports keep the score', () async {
    final a = v2();
    final json = commsJson(mapName: a.map, rounds: a.rounds, comms: a.comms);
    expect(json['averageScore'], 45);
    final pdf = await commsPdf(mapName: a.map, rounds: a.rounds, comms: a.comms);
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });

  test('the pdf is the comms dashboard on a page', () async {
    final a = v2();
    final content = commsPdfContent(
      mapName: a.map,
      rounds: a.rounds,
      comms: a.comms,
      segments: a.segments,
      vodName: 'scrim.mp4',
    );
    expect(content.mapLabel, 'Haven');
    expect(content.vodName, 'scrim.mp4');
    expect(content.callScore, 21);
    expect(
      content.stats.firstWhere((s) => s.label == PangoStrings.positions).count,
      2,
    );
    expect(
      content.stats.firstWhere((s) => s.label == PangoStrings.whereToPlay).count,
      1,
    );
    expect(content.average, 21);
    expect(content.rounds.first.title, 'Round 1 | Attack | Lost');
    expect(content.rounds.first.score, 28);
    expect(
      content.rounds.first.notes.map((note) => note.quote),
      contains("they're there"),
    );
    expect(
      content.rounds.first.notes.map((note) => note.better),
      contains('two A Long'),
    );
    expect(content.rounds[2].summary, 'Nobody spoke this round.');
    expect(content.coach.first.practice, contains('place and a number'));

    final pdf = await commsPdf(
      mapName: a.map,
      rounds: a.rounds,
      comms: a.comms,
      segments: a.segments,
      vodName: 'scrim.mp4',
    );
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    expect(pdf.length, greaterThan(2000));
  });

  testWidgets('the comms view shows the average and a weak round in red',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = MatchReviewSession.fromAnalysis('C:/v/scrim.mp4', v2());
    await tester.pumpWidget(ProviderScope(
      child: ShadApp(
        themeMode: ThemeMode.dark,
        darkTheme: ShadThemeData(
          brightness: Brightness.dark,
          colorScheme: Settings.tacticalVioletTheme,
        ),
        home: MatchReviewScreen(session: session, playerFactory: FakeVodPlayer.new),
      ),
    ));
    await tester.pump();

    final row = tester.widget<Text>(find.descendant(
      of: find.byType(RoundRow).first,
      matching: find.text('28'),
    ));
    expect(row.style?.color, Settings.enemyInk);

    await tester.tap(find.byKey(const ValueKey('pango-show-comms')));
    await tester.pump();
    expect(find.text('21'), findsWidgets);
    expect(find.text(PangoStrings.callScoreNote), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pango-focus-position'))).data,
      '2',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('pango-focus-play'))).data,
      '1',
    );

    Future<void> openTab(String key) async {
      await tester.tap(find.byKey(ValueKey('pango-comms-tab-$key')));
      await tester.pumpAndSettle();
    }

    Finder scrollOf(String key) => find.descendant(
          of: find.byKey(ValueKey('pango-comms-scroll-$key')),
          matching: find.byType(Scrollable),
        );
    Future<void> show(String tab, Finder finder) => tester.scrollUntilVisible(
          finder,
          250,
          scrollable: scrollOf(tab),
        );

    // Default tab: Dashboard.
    expect(find.text('Team Calling Scorecard'), findsOneWidget);
    expect(find.text('Focus & Call Timestamps'), findsOneWidget);

    await show('dashboard', find.text(PangoStrings.round(1)));
    final round1 = find.descendant(of: find.byType(CommsDashboard), matching: find.text(PangoStrings.round(1)));
    await tester.tap(round1.first);
    await tester.pump();
    expect(find.text("they're there"), findsOneWidget);

    await openTab('speakers');
    await show('speakers', find.text(PangoStrings.coach));
    expect(find.text(PangoStrings.coach), findsOneWidget);
    await show('speakers', find.textContaining('Vague call').first);
    expect(find.textContaining('Vague call'), findsWidgets);
    await show('speakers', find.text('Speaker 1 · 2.9s · 2 lines · 0 issues'));
    expect(find.text('Speaker 1 · 2.9s · 2 lines · 0 issues'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> pumpReview(WidgetTester tester, {Size size = const Size(1400, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = MatchReviewSession.fromAnalysis('C:/v/scrim.mp4', v2());
    await tester.pumpWidget(ProviderScope(
      child: ShadApp(
        themeMode: ThemeMode.dark,
        darkTheme: ShadThemeData(
          brightness: Brightness.dark,
          colorScheme: Settings.tacticalVioletTheme,
        ),
        home: MatchReviewScreen(session: session, playerFactory: FakeVodPlayer.new),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pango-show-comms')));
    await tester.pumpAndSettle();
  }

  testWidgets('comms tabs switch cleanly with no overflow at desktop sizes',
      (tester) async {
    for (final size in const [Size(1280, 720), Size(1920, 1080), Size(1024, 600)]) {
      await pumpReview(tester, size: size);
      for (final tab in ['dashboard', 'timeline', 'rounds', 'speakers']) {
        expect(find.byKey(ValueKey('pango-comms-tab-$tab')), findsOneWidget);
      }
      // Dashboard is the default tab and keeps the focus counts.
      expect(find.text('Team Calling Scorecard'), findsOneWidget);
      expect(find.text('Focus & Call Timestamps'), findsOneWidget);
      expect(find.byKey(const ValueKey('pango-focus-position')), findsOneWidget);
      expect(find.byKey(const ValueKey('pango-focus-play')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'dashboard at $size');

      await tester.tap(find.byKey(const ValueKey('pango-comms-tab-timeline')));
      await tester.pumpAndSettle();
      expect(find.text('Interactive Comms Timeline & Mid-Round Strats'),
          findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'timeline at $size');

      await tester.tap(find.byKey(const ValueKey('pango-comms-tab-rounds')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pango-round-calls')), findsOneWidget);
      expect(find.byKey(const ValueKey('pango-round-calls-rounds')), findsOneWidget);
      expect(find.text(PangoStrings.round(1)), findsWidgets);
      expect(tester.takeException(), isNull, reason: 'rounds at $size');

      await tester.tap(find.byKey(const ValueKey('pango-comms-tab-speakers')));
      await tester.pumpAndSettle();
      expect(find.text('IGL & Speaker Balance'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'speakers at $size');

      // The tab bar stays pinned while a tab is scrolled.
      final barTop = tester.getTopLeft(find.byKey(const ValueKey('pango-comms-tabs'))).dy;
      await tester.drag(
          find.byKey(const ValueKey('pango-comms-scroll-speakers')), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const ValueKey('pango-comms-tabs'))).dy, barTop);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('round calls tab lists tagged lines per round and scrolls',
      (tester) async {
    await pumpReview(tester, size: const Size(1280, 720));
    await tester.tap(find.byKey(const ValueKey('pango-comms-tab-rounds')));
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('pango-round-calls-list'));
    expect(list, findsOneWidget);
    expect(find.text("they're there"), findsWidgets);

    // Jump to round 1 only.
    await tester.tap(find.byKey(const ValueKey('pango-round-calls-r0')));
    await tester.pumpAndSettle();
    expect(find.text(PangoStrings.round(1)), findsWidgets);
    expect(find.text(PangoStrings.round(2)), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pango-round-calls-all')));
    await tester.pumpAndSettle();

    // Scroll down to the end and back without errors.
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(list, const Offset(0, 4000));
    await tester.pumpAndSettle();
    await tester.tap(find.text("they're there").first);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

}
