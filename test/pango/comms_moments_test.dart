// Icarus Pango addition — Apache-2.0

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_moments.dart';
import 'package:pango/pango/comms/comms_moments_view.dart';
import 'package:pango/pango/comms/comms_structure.dart';
import 'package:pango/pango/comms/comms_timeline.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

AnalysisRound _round(
  int index, {
  RoundSide side = RoundSide.attack,
  RoundWinner winner = RoundWinner.ally,
  int barrierMs = 30000,
  int endMs = 115000,
}) =>
    AnalysisRound(
      index: index,
      number: index + 1,
      half: 1,
      side: side,
      scoreBefore: const Score(ally: 0, enemy: 0),
      winner: winner,
      vodStartMs: barrierMs - 30000,
      vodBuyEndMs: barrierMs,
      vodEndMs: endMs,
      confidence: 1.0,
      source: 'test',
    );

TranscriptSegment _seg(
  String id,
  int round,
  int start,
  int end,
  String speaker,
  String text,
) =>
    TranscriptSegment(
      id: id,
      round: round,
      vodStartMs: start,
      vodEndMs: end,
      speaker: speaker,
      text: text,
      rawText: text,
      confidence: 0.95,
    );

final _rounds = [_round(0)];
final _segments = [
  _seg('s1', 0, 12000, 15000, 'IGL', 'Play default, fight mid and take A main'),
  _seg('s2', 0, 40000, 42000, 'Sova', 'Two A main, Jett heaven'),
  _seg('s3', 0, 44000, 46000, 'Omen', 'Swing with me off my flash'),
  _seg('s4', 0, 49000, 52000, 'IGL', 'Pivot B now'),
  _seg('s5', 0, 53000, 55000, 'Omen', 'Copy, smoking CT'),
  _seg('s6', 0, 60000, 62000, 'Sova', 'Trade me, I peek first'),
];

List<CommsMoment> _moments() => extractCommsMoments(
      rounds: _rounds,
      segments: _segments,
      mapName: 'haven',
    );

Widget _app(Widget child) => ShadApp(
      themeMode: ThemeMode.dark,
      darkTheme: ShadThemeData(
        brightness: Brightness.dark,
        colorScheme: Settings.tacticalVioletTheme,
      ),
      home: Scaffold(body: ListView(children: [child])),
    );

void main() {
  test('extracts Positions, Abilities, Macro, Mid-Round and Trade Sync moments',
      () {
    final moments = _moments();
    List<CommsMoment> of(MomentCategory c) =>
        [for (final m in moments) if (m.category == c) m];

    final macro = of(MomentCategory.macro);
    expect(macro.map((m) => m.segmentId), contains('s1'));
    expect(macro.first.vodMs, 12000);
    expect(macro.first.roundNumber, 1);
    expect(macro.first.roundClockMs, -18000);

    final mid = of(MomentCategory.midRound);
    expect(mid.map((m) => m.segmentId), ['s4']);
    expect(mid.first.subtype, 'PIVOT B');
    expect(mid.first.pill, 'MID-ROUND · PIVOT B');

    final trade = of(MomentCategory.tradeSync);
    expect(trade.map((m) => m.segmentId), containsAll(['s3', 's6']));
    expect(trade.firstWhere((m) => m.segmentId == 's3').subtype, 'SWING');
    expect(trade.firstWhere((m) => m.segmentId == 's6').subtype, 'TRADE');

    final positions = of(MomentCategory.positions);
    expect(positions.map((m) => m.segmentId), contains('s2'));
    expect(positions.firstWhere((m) => m.segmentId == 's2').pill,
        startsWith('POSITION'));

    final abilities = of(MomentCategory.abilities);
    expect(abilities.map((m) => m.segmentId), contains('s3'));
    expect(abilities.firstWhere((m) => m.segmentId == 's3').pill,
        startsWith('ABILITY'));

    // Sorted by VOD time.
    for (var i = 1; i < moments.length; i++) {
      expect(moments[i].vodMs >= moments[i - 1].vodMs, isTrue);
    }
  });

  testWidgets('dashboard tiles filter the timestamp list and rows seek',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final moments = _moments();
    int? seeked;
    await tester.pumpWidget(_app(CommsMomentsPanel(
      moments: moments,
      onSeek: (ms) => seeked = ms,
    )));
    await tester.pump();

    expect(find.text('Focus & Call Timestamps'), findsOneWidget);
    for (final cat in MomentCategory.values) {
      expect(
        tester
            .widget<Text>(
                find.byKey(ValueKey('pango-moments-count-${cat.key}')))
            .data,
        '${momentCount(moments, cat)}',
      );
    }

    await tester.tap(find.byKey(const ValueKey('pango-moments-tile-trade_sync')));
    await tester.pump();
    final trade = moments
        .where((m) => m.category == MomentCategory.tradeSync)
        .toList();
    expect(find.byType(MomentRow), findsNWidgets(trade.length));

    await tester.tap(find.byKey(ValueKey('pango-moment-row-${trade.first.id}')));
    await tester.pump();
    expect(seeked, trade.first.vodMs);

    await tester.tap(find.byKey(const ValueKey('pango-moments-tile-positions')));
    await tester.pump();
    final pos =
        moments.where((m) => m.category == MomentCategory.positions).toList();
    expect(find.byType(MomentRow), findsNWidgets(pos.length));
    await tester.tap(find.byKey(ValueKey('pango-moment-row-${pos.first.id}')));
    await tester.pump();
    expect(seeked, pos.first.vodMs);
  });

  testWidgets('timeline shows moment filters, pins and timestamp chips that seek',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final st = analyzeMatchCommsStructure(rounds: _rounds, segments: _segments);
    final moments = _moments();
    int? seeked;
    await tester.pumpWidget(_app(CommsTimelinePanel(
      rounds: _rounds,
      structure: st,
      moments: moments,
      onSelectRound: (_) {},
      onSeek: (ms) => seeked = ms,
    )));
    await tester.pump();

    expect(find.byKey(const ValueKey('pango-timeline-moment-filters')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('pango-timeline-timestamp-strip')),
        findsOneWidget);
    for (final cat in MomentCategory.values) {
      expect(find.byKey(ValueKey('pango-timeline-moment-${cat.key}')),
          findsOneWidget);
    }

    final mid =
        moments.firstWhere((m) => m.category == MomentCategory.midRound);
    expect(find.byKey(ValueKey('pango-timeline-pin-${mid.id}')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('pango-timeline-chip-${mid.id}')));
    await tester.pump();
    expect(seeked, mid.vodMs);

    await tester.tap(find.byKey(const ValueKey('pango-timeline-moment-macro')));
    await tester.pump();
    final macro =
        moments.where((m) => m.category == MomentCategory.macro).toList();
    expect(macro, isNotEmpty);
    for (final m in moments) {
      final chip = find.byKey(ValueKey('pango-timeline-chip-${m.id}'));
      if (m.category == MomentCategory.macro) {
        expect(chip, findsOneWidget);
      } else {
        expect(chip, findsNothing);
      }
    }
    final pin = find.byKey(ValueKey('pango-timeline-pin-${macro.first.id}'));
    await tester.tap(pin);
    await tester.pump();
    expect(seeked, macro.first.vodMs);
  });
}
