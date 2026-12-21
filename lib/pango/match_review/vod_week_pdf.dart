// Icarus Pango addition — Apache-2.0
//
// The folder's weekly review on a page: the folder totals, each week, and
// each video's call score, focus cards, and issues.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:pango/const/maps.dart';
import 'package:pango/pango/comms/comms_focus.dart';
import 'package:pango/pango/model/vod_library.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const _bg = PdfColor.fromInt(0xff09090b);
const _card = PdfColor.fromInt(0xff18181b);
const _raised = PdfColor.fromInt(0xff27272a);
const _fg = PdfColor.fromInt(0xfffafafa);
const _muted = PdfColor.fromInt(0xffa1a1aa);
const _ally = PdfColor.fromInt(0xff69f0af);
const _enemy = PdfColor.fromInt(0xffff5252);
const _amber = PdfColor.fromInt(0xffffb020);
const _play = PdfColor.fromInt(0xff7c3aed);

class WeekReviewStat {
  const WeekReviewStat({
    required this.label,
    required this.count,
    required this.top,
    required this.kind,
  });

  final String label;
  final int count;
  final String top;
  final FocusKind kind;
}

class WeekReviewVideo {
  const WeekReviewVideo({
    required this.fileName,
    required this.mapLabel,
    required this.score,
    required this.stats,
    required this.issues,
  });

  final String fileName;
  final String mapLabel;
  final int? score;
  final List<WeekReviewStat> stats;
  final List<MapEntry<String, int>> issues;
}

class WeekReviewWeek {
  const WeekReviewWeek({
    required this.label,
    required this.score,
    required this.stats,
    required this.issues,
    required this.videos,
  });

  final String label;
  final int? score;
  final List<WeekReviewStat> stats;
  final List<MapEntry<String, int>> issues;
  final List<WeekReviewVideo> videos;
}

class WeekReview {
  const WeekReview({
    required this.folderName,
    required this.score,
    required this.stats,
    required this.issues,
    required this.weeks,
    required this.videos,
  });

  final String folderName;
  final int? score;
  final List<WeekReviewStat> stats;
  final List<MapEntry<String, int>> issues;
  final List<WeekReviewWeek> weeks;
  final List<WeekReviewVideo> videos;
}

/// A file name Windows will accept. The folder name is the stem.
String weeklyReviewPdfName(String folderName) {
  final cleaned = folderName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '').trim();
  final stem = cleaned.isEmpty ? 'Folder' : cleaned;
  return '$stem weekly review.pdf';
}

WeekReview weekReviewFor(String folderName, List<VodRollup> videos) {
  return WeekReview(
    folderName: folderName,
    score: _mean(videos),
    stats: _stats(videos),
    issues: _issues(videos),
    weeks: [
      for (final week in vodWeeks(videos))
        WeekReviewWeek(
          label: PangoStrings.weekOf(formatVodWeek(week.start)),
          score: week.averageScore,
          stats: _stats(week.videos),
          issues: week.issues,
          videos: [for (final video in week.videos) _video(video)],
        ),
    ],
    videos: [for (final video in videos) _video(video)],
  );
}

Future<Uint8List> buildVodWeekPdf({
  required String folderName,
  required List<VodRollup> videos,
  required int weakRoundScore,
}) async {
  final review = weekReviewFor(folderName, videos);
  final theme = await _theme();
  final doc = pw.Document(theme: theme);
  doc.addPage(pw.MultiPage(
    maxPages: 200,
    pageTheme: pw.PageTheme(
      margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 40),
      theme: theme,
      buildBackground: (context) => pw.FullPage(
        ignoreMargins: true,
        child: pw.Container(color: _bg),
      ),
    ),
    header: (context) => context.pageNumber == 1
        ? pw.SizedBox()
        : pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 10),
            child: pw.Row(
              children: [
                pw.Text(PangoStrings.weeklyReview,
                    style: _style(color: _muted)),
                pw.Spacer(),
                pw.Text(review.folderName, style: _style(color: _muted)),
              ],
            ),
          ),
    footer: (context) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10),
      child: pw.Row(
        children: [
          pw.Text(review.folderName, style: _style(size: 8, color: _muted)),
          pw.Spacer(),
          pw.Text('${context.pageNumber}',
              style: _style(size: 8, color: _muted)),
        ],
      ),
    ),
    build: (context) => _body(review, weakRoundScore),
  ));
  return doc.save();
}

List<pw.Widget> _body(WeekReview review, int weak) => [
      pw.Text(PangoStrings.weeklyReview,
          style: _style(size: 11, color: _muted, bold: true)),
      pw.SizedBox(height: 2),
      pw.Text(review.folderName, style: _style(size: 22, bold: true)),
      pw.SizedBox(height: 4),
      pw.Text(PangoStrings.reviewedNote, style: _style(size: 9, color: _muted)),
      pw.SizedBox(height: 14),
      pw.Text(
        '${PangoStrings.weekVideos(review.videos.length)} · '
        '${PangoStrings.callScore} ${review.score ?? '-'}',
        style: _style(
            size: 16, bold: true, color: _scoreColor(review.score, weak)),
      ),
      pw.SizedBox(height: 4),
      pw.Text(PangoStrings.callScoreNote,
          style: _style(size: 9, color: _muted)),
      pw.SizedBox(height: 12),
      ..._statGrid(review.stats),
      ..._issueLine(review.issues),
      for (final week in review.weeks) ..._week(week, weak),
    ];

List<pw.Widget> _week(WeekReviewWeek week, int weak) => [
      pw.SizedBox(height: 18),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: pw.BoxDecoration(
          color: _card,
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(week.label, style: _style(size: 14, bold: true)),
            pw.SizedBox(height: 2),
            pw.Text(
              '${PangoStrings.weekVideos(week.videos.length)} · '
              '${PangoStrings.callScore} ${week.score ?? '-'}',
              style: _style(
                  size: 11, bold: true, color: _scoreColor(week.score, weak)),
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 8),
      ..._statGrid(week.stats),
      ..._issueLine(week.issues),
      for (final video in week.videos) ..._videoBlock(video, weak),
    ];

List<pw.Widget> _videoBlock(WeekReviewVideo video, int weak) => [
      pw.SizedBox(height: 10),
      pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(video.fileName, style: _style(size: 12, bold: true)),
          ),
          if (video.mapLabel.isNotEmpty)
            pw.Text(video.mapLabel, style: _style(size: 9, color: _muted)),
          pw.SizedBox(width: 8),
          pw.Text(
            '${video.score ?? '-'}',
            style: _style(
                size: 12, bold: true, color: _scoreColor(video.score, weak)),
          ),
        ],
      ),
      pw.SizedBox(height: 6),
      ..._statGrid(video.stats),
      ..._issueLine(video.issues),
    ];

List<pw.Widget> _statGrid(List<WeekReviewStat> stats) => [
      _statRow(stats[0], stats[1]),
      pw.SizedBox(height: 8),
      _statRow(stats[2], stats[3]),
    ];

pw.Widget _statRow(WeekReviewStat left, WeekReviewStat right) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: _statCard(left)),
        pw.SizedBox(width: 8),
        pw.Expanded(child: _statCard(right)),
      ],
    );

pw.Widget _statCard(WeekReviewStat stat) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: pw.BoxDecoration(
        color: _raised,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(stat.label, style: _style(size: 8, color: _muted)),
          pw.Text('${stat.count}',
              style:
                  _style(size: 16, bold: true, color: _kindColor(stat.kind))),
          if (stat.top.isNotEmpty)
            pw.Text(stat.top, style: _style(size: 8, color: _muted)),
        ],
      ),
    );

List<pw.Widget> _issueLine(List<MapEntry<String, int>> issues) {
  if (issues.isEmpty) return const [];
  return [
    pw.SizedBox(height: 6),
    pw.Wrap(
      spacing: 8,
      runSpacing: 2,
      children: [
        for (final issue in issues)
          pw.Text(
            '${PangoStrings.issueType(issue.key)} ${issue.value}',
            style: _style(size: 9, color: _muted),
          ),
      ],
    ),
  ];
}

WeekReviewVideo _video(VodRollup video) => WeekReviewVideo(
      fileName: video.entry.fileName,
      mapLabel: _mapLabel(video.entry.map),
      score: video.score,
      stats: _stats([video]),
      issues: _issues([video]),
    );

List<WeekReviewStat> _stats(List<VodRollup> videos) {
  int sum(int Function(VodRollup video) pick) =>
      videos.fold(0, (total, video) => total + pick(video));
  String top(Map<String, int> Function(VodRollup video) pick) =>
      formatFocusCounts(mergeFocusCounts(videos.map(pick)));
  return [
    WeekReviewStat(
      label: PangoStrings.positions,
      count: sum((video) => video.positions),
      top: top((video) => video.positionNames),
      kind: FocusKind.position,
    ),
    WeekReviewStat(
      label: PangoStrings.abilities,
      count: sum((video) => video.abilities),
      top: top((video) => video.abilityNames),
      kind: FocusKind.ability,
    ),
    WeekReviewStat(
      label: PangoStrings.whereToPlay,
      count: sum((video) => video.plays),
      top: top((video) => video.playNames),
      kind: FocusKind.play,
    ),
    WeekReviewStat(
      label: PangoStrings.agentAndPlace,
      count: sum((video) => video.agents),
      top: top((video) => video.agentNames),
      kind: FocusKind.agent,
    ),
  ];
}

int? _mean(List<VodRollup> videos) {
  final scores =
      [for (final video in videos) video.score].whereType<int>().toList();
  if (scores.isEmpty) return null;
  return (scores.reduce((a, b) => a + b) / scores.length).round();
}

List<MapEntry<String, int>> _issues(List<VodRollup> videos) {
  final issues = <String, int>{};
  for (final video in videos) {
    for (final issue in video.issues.entries) {
      issues[issue.key] = (issues[issue.key] ?? 0) + issue.value;
    }
  }
  final ranked = issues.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      return byCount != 0 ? byCount : a.key.compareTo(b.key);
    });
  return ranked;
}

String _mapLabel(String map) {
  for (final value in MapValue.values) {
    if (value.name == map) return Maps.displayName(value);
  }
  return map;
}

pw.TextStyle _style({double size = 11, PdfColor? color, bool bold = false}) =>
    pw.TextStyle(
      fontSize: size,
      color: color ?? _fg,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );

PdfColor _scoreColor(int? score, int weak) {
  if (score == null) return _muted;
  if (score < weak) return _enemy;
  if (score < weak + 15) return _amber;
  return _ally;
}

PdfColor _kindColor(FocusKind kind) => switch (kind) {
      FocusKind.position => _ally,
      FocusKind.ability => _amber,
      FocusKind.play => _play,
      FocusKind.agent => _fg,
    };

Future<pw.ThemeData> _theme() async {
  final data = await _onest();
  final font = pw.Font.ttf(data);
  return pw.ThemeData.withFont(
    base: font,
    bold: font,
    italic: font,
    boldItalic: font,
  );
}

Future<ByteData> _onest() async {
  try {
    return await rootBundle.load('assets/fonts/Onest.ttf');
  } catch (_) {
    final bytes = await File('assets/fonts/Onest.ttf').readAsBytes();
    return ByteData.sublistView(bytes);
  }
}
