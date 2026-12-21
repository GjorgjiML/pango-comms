// Icarus Pango addition — Apache-2.0

import 'package:flutter_test/flutter_test.dart';
import 'package:pango/pango/match_review/vod_week_pdf.dart';
import 'package:pango/pango/model/vod_history.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';

void main() {
  test('the weekly review keeps every score, name, and issue', () {
    final day = DateTime(2026, 12, 8, 12);
    final review = weekReviewFor('Aether', [
      _video(
        'a',
        day,
        score: 40,
        positions: 2,
        positionNames: const {'Heaven': 2},
        issues: const {'vague_call': 1},
      ),
      _video(
        'b',
        day.add(const Duration(hours: 2)),
        score: 60,
        agents: 3,
        agentNames: const {'Jett at Heaven': 3},
        issues: const {'vague_call': 2, 'no_plan': 1},
      ),
    ]);

    expect(review.score, 50);
    expect(review.stats.map((stat) => stat.label), [
      PangoStrings.positions,
      PangoStrings.abilities,
      PangoStrings.whereToPlay,
      PangoStrings.agentAndPlace,
    ]);
    expect(review.stats[0].count, 2);
    expect(review.stats[0].top, 'Heaven 2');
    expect(review.stats[3].count, 3);
    expect(review.stats[3].top, 'Jett at Heaven 3');
    expect(review.issues.map((issue) => issue.key), ['vague_call', 'no_plan']);
    expect(review.issues.first.value, 3);

    expect(review.weeks, hasLength(1));
    expect(review.weeks.single.label, 'Week of 7 Dec 2026');
    expect(review.weeks.single.score, 50);
    expect(review.weeks.single.videos.map((video) => video.fileName),
        ['b.mp4', 'a.mp4']);
    expect(review.weeks.single.videos.first.mapLabel, 'Haven');
    expect(review.weeks.single.videos.first.issues.first.key, 'vague_call');
    expect(
        weeklyReviewPdfName('Aether: Night'), 'Aether Night weekly review.pdf');
    expect(weeklyReviewPdfName('   '), 'Folder weekly review.pdf');
  });

  test('the weekly review PDF is a PDF', () async {
    final bytes = await buildVodWeekPdf(
      folderName: 'Aether',
      videos: [_video('a', DateTime(2026, 12, 8, 12), score: 40)],
      weakRoundScore: 50,
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}

VodRollup _video(
  String id,
  DateTime at, {
  int? score,
  int positions = 0,
  int agents = 0,
  Map<String, int> positionNames = const {},
  Map<String, int> agentNames = const {},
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
    abilities: 0,
    plays: 0,
    agents: agents,
    issues: issues,
    positionNames: positionNames,
    agentNames: agentNames,
  );
}
