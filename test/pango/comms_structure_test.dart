// Icarus Pango addition — Apache-2.0

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_structure.dart';
import 'package:pango/pango/comms/comms_team_dashboard.dart';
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

void main() {
  test('detects mid-round strat call structure, win-rate correlation and IGL role', () {
    final rounds = [
      _round(0, winner: RoundWinner.ally, barrierMs: 30000, endMs: 115000),
      _round(1, side: RoundSide.defense, winner: RoundWinner.enemy, barrierMs: 130000, endMs: 210000),
    ];
    final segments = [
      _seg('s1', 0, 18000, 21000, 'Boaster', 'Play default and fight mid'),
      _seg('s2', 0, 42000, 44000, 'Alfajer', 'Two A main, Jett spotted heaven'),
      _seg('s3', 0, 47000, 50000, 'Boaster', 'Pivot to B, split B through market'),
      _seg('s4', 0, 51000, 53000, 'Chronicle', 'Copy, smoking heaven and CT'),
      _seg('s5', 1, 160000, 163000, 'Alfajer', "they're there bro wtf"),
      _seg('s6', 1, 161000, 164000, 'Chronicle', 'what are you doing'),
    ];

    final st = analyzeMatchCommsStructure(rounds: rounds, segments: segments);
    expect(st.allMidRoundCalls.length, 1);
    final call = st.allMidRoundCalls.first;
    expect(call.action, 'pivot');
    expect(call.targetSite, 'B');
    expect(call.trigger.hasTrigger, isTrue);
    expect(call.alignment.acknowledged, isTrue);
    expect(call.alignment.utilSynced, isTrue);
    expect(st.midRoundStats.winRateWithCall, 100);
    expect(st.midRoundStats.winRateWithoutCall, 0);
    expect(
      st.speakerBreakdown.firstWhere((s) => s.speaker == 'Boaster').role,
      'Primary IGL',
    );
  });

  testWidgets('renders TeamCallingScorecard, CommsTimelinePanel and MidRoundAnalyticsPanel',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final rounds = [_round(0, winner: RoundWinner.ally)];
    final segments = [
      _seg('s1', 0, 18000, 21000, 'IGL', 'Play default mid'),
      _seg('s2', 0, 45000, 47000, 'Sova', 'Two A main'),
      _seg('s3', 0, 49000, 52000, 'IGL', 'Pivot B now'),
      _seg('s4', 0, 53000, 55000, 'Omen', 'Copy, smoking CT'),
    ];
    final st = analyzeMatchCommsStructure(rounds: rounds, segments: segments);
    int? seekedTo;

    await tester.pumpWidget(ShadApp(
      themeMode: ThemeMode.dark,
      darkTheme: ShadThemeData(
        brightness: Brightness.dark,
        colorScheme: Settings.tacticalVioletTheme,
      ),
      home: Scaffold(
        body: ListView(
          children: [
            TeamCallingScorecard(scorecard: st.scorecard),
            CommsTimelinePanel(
              rounds: rounds,
              structure: st,
              onSelectRound: (_) {},
              onSeek: (ms) => seekedTo = ms,
            ),
            MidRoundAnalyticsPanel(stats: st.midRoundStats),
          ],
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Team Calling Scorecard'), findsOneWidget);
    expect(find.text('Interactive Comms Timeline & Mid-Round Strats'), findsOneWidget);
    expect(find.text('PIVOT B'), findsOneWidget);
    expect(find.text('Mid-Round Strat Calling Analytics'), findsOneWidget);

    await tester.tap(find.text('PIVOT B'));
    await tester.pump();
    expect(seekedTo, 49000);
  });
}
