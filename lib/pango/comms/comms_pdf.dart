// Icarus Pango addition — Apache-2.0
//
// The comms PDF is the dashboard on a page: the call score, the four
// counts, a bar per round, the practise notes, then each round's quotes.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:pango/const/maps.dart';
import 'package:pango/pango/comms/comms_focus.dart';
import 'package:pango/pango/model/analysis.dart';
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

class CommsPdfStat {
  const CommsPdfStat({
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

class CommsPdfBar {
  const CommsPdfBar({
    required this.number,
    required this.score,
    required this.winner,
    required this.positions,
    required this.abilities,
    required this.plays,
  });

  final int number;
  final int? score;
  final RoundWinner? winner;
  final int positions;
  final int abilities;
  final int plays;

  int get calls => positions + abilities + plays;
}

class CommsPdfCall {
  const CommsPdfCall({
    required this.meta,
    required this.quote,
    required this.labels,
  });

  final String meta;
  final String quote;
  final List<(String, FocusKind)> labels;
}

class CommsPdfNote {
  const CommsPdfNote({
    required this.type,
    required this.quote,
    required this.good,
    this.why,
    this.better,
  });

  final String type;
  final String quote;
  final bool good;
  final String? why;
  final String? better;
}

class CommsPdfCoach {
  const CommsPdfCoach({
    required this.title,
    required this.practice,
    this.example,
  });

  final String title;
  final String practice;
  final String? example;
}

class CommsPdfRound {
  const CommsPdfRound({
    required this.title,
    required this.score,
    required this.parts,
    required this.summary,
    required this.takeaway,
    required this.note,
    required this.calls,
    required this.notes,
  });

  final String title;
  final int? score;
  final String? parts;
  final String? summary;
  final String? takeaway;
  final String? note;
  final List<CommsPdfCall> calls;
  final List<CommsPdfNote> notes;
}

class CommsPdfContent {
  const CommsPdfContent({
    required this.mapLabel,
    required this.vodName,
    required this.callScore,
    required this.weakRoundScore,
    required this.stats,
    required this.bars,
    required this.average,
    required this.roundsScored,
    required this.issueTotal,
    required this.coach,
    required this.issueCounts,
    required this.speakers,
    required this.warnings,
    required this.between,
    required this.rounds,
  });

  final String mapLabel;
  final String? vodName;
  final int? callScore;
  final int weakRoundScore;
  final List<CommsPdfStat> stats;
  final List<CommsPdfBar> bars;
  final int? average;
  final String roundsScored;
  final int issueTotal;
  final List<CommsPdfCoach> coach;
  final List<(String, int)> issueCounts;
  final List<String> speakers;
  final List<String> warnings;
  final List<CommsPdfCall> between;
  final List<CommsPdfRound> rounds;
}

CommsPdfContent commsPdfContent({
  required String mapName,
  required List<AnalysisRound> rounds,
  required Comms? comms,
  List<TranscriptSegment> segments = const [],
  int weakRoundScore = 50,
  String? vodName,
}) {
  final lines = [
    for (final segment in segments) FocusLineIn.fromSegment(segment),
  ];
  final lexicon = FocusLexicon.forMap(mapName);
  final rating = rateTranscript(lines, lexicon);
  final focus = CommsFocus(countFocus(lines, lexicon));
  final byRound = <int?, List<List<FocusHit>>>{};
  for (final line in focus.lines()) {
    byRound.putIfAbsent(line.first.round, () => []).add(line);
  }
  final rollup = comms?.match;
  final hasTranscript = segments.isNotEmpty;
  return CommsPdfContent(
    mapLabel: _mapLabel(mapName),
    vodName: vodName,
    callScore: rating.averageRound,
    weakRoundScore: weakRoundScore,
    stats: [
      _stat(focus, FocusKind.position, PangoStrings.positions),
      _stat(focus, FocusKind.ability, PangoStrings.abilities),
      _stat(focus, FocusKind.play, PangoStrings.whereToPlay),
      _stat(focus, FocusKind.agent, PangoStrings.agentAndPlace),
    ],
    bars: [
      for (final round in rounds)
        CommsPdfBar(
          number: round.number,
          score: shownRoundScore(
            rating,
            hasTranscript: hasTranscript,
            roundIndex: round.index,
            modelScore: _scored(comms, round.index)?.score,
          ),
          winner: round.winner,
          positions: _kindCount(focus, round.index, FocusKind.position),
          abilities: _kindCount(focus, round.index, FocusKind.ability),
          plays: _kindCount(focus, round.index, FocusKind.play),
        ),
    ],
    average: shownAverage(
      rating,
      hasTranscript: hasTranscript,
      modelAverage: rollup?.averageScore,
    ),
    roundsScored: '${rollup?.roundsScored ?? 0}/${rounds.length}',
    issueTotal: rollup?.issueCounts.values.fold<int>(0, (sum, n) => sum + n) ?? 0,
    coach: [
      for (final item in rollup?.coach ?? const <CommsCoachItem>[])
        CommsPdfCoach(
          title: item.count == 0
              ? PangoStrings.issueType(item.type)
              : '${PangoStrings.issueType(item.type)} (${item.count})',
          practice: item.practice,
          example: _example(item.example),
        ),
    ],
    issueCounts: [
      for (final entry in rollup?.issueCounts.entries ?? const <MapEntry<String, int>>[])
        (PangoStrings.issueType(entry.key), entry.value),
    ],
    speakers: [
      for (final speaker in rollup?.speakers ?? const <CommsSpeaker>[])
        '${speaker.speaker ?? 'unknown'} | ${speaker.talkSeconds}s | '
            '${speaker.lines} lines | ${speaker.issues} issues',
    ],
    warnings: comms?.warnings ?? const [],
    between: [
      for (final line in byRound[null] ?? const <List<FocusHit>>[]) _call(line),
    ],
    rounds: [
      for (final round in rounds)
        _round(round, byRound[round.index] ?? const [], rating, comms),
    ],
  );
}

Future<Uint8List> buildCommsPdf({
  required String mapName,
  required List<AnalysisRound> rounds,
  required Comms? comms,
  List<TranscriptSegment> segments = const [],
  int weakRoundScore = 50,
  String? vodName,
}) async {
  final content = commsPdfContent(
    mapName: mapName,
    rounds: rounds,
    comms: comms,
    segments: segments,
    weakRoundScore: weakRoundScore,
    vodName: vodName,
  );
  final theme = await _theme();
  final doc = pw.Document(theme: theme);
  doc.addPage(pw.MultiPage(
    maxPages: 80,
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
                pw.Text(PangoStrings.commsDashboard, style: _style(color: _muted)),
                pw.Spacer(),
                pw.Text(content.mapLabel, style: _style(color: _muted)),
              ],
            ),
          ),
    footer: (context) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10),
      child: pw.Row(
        children: [
          pw.Text(content.mapLabel, style: _style(size: 8, color: _muted)),
          pw.Spacer(),
          pw.Text('${context.pageNumber}', style: _style(size: 8, color: _muted)),
        ],
      ),
    ),
    build: (context) => _body(content),
  ));
  return doc.save();
}

List<pw.Widget> _body(CommsPdfContent content) {
  final weak = content.weakRoundScore;
  return [
    pw.Text(PangoStrings.commsDashboard,
        style: _style(size: 11, color: _muted, bold: true)),
    pw.SizedBox(height: 2),
    pw.Text(content.mapLabel, style: _style(size: 22, bold: true)),
    if (content.vodName != null) ...[
      pw.SizedBox(height: 2),
      pw.Text(content.vodName!, style: _style(size: 9, color: _muted)),
    ],
    pw.SizedBox(height: 16),
    pw.Text(PangoStrings.whatWeSaid, style: _style(size: 14, bold: true)),
    pw.SizedBox(height: 4),
    pw.Text(PangoStrings.focusNote, style: _style(size: 9, color: _muted)),
    if (content.callScore != null) ...[
      pw.SizedBox(height: 8),
      pw.Text('${content.callScore}',
          style: _style(
            size: 28,
            bold: true,
            color: _scoreColor(content.callScore, weak),
          )),
      pw.SizedBox(height: 2),
      pw.Text(PangoStrings.callScoreNote, style: _style(size: 9, color: _muted)),
    ],
    pw.SizedBox(height: 12),
    _statRow(content.stats[0], content.stats[1]),
    pw.SizedBox(height: 8),
    _statRow(content.stats[2], content.stats[3]),
    if (content.bars.isNotEmpty) ...[
      pw.SizedBox(height: 14),
      _callChart(content.bars),
      pw.SizedBox(height: 6),
      _legend(),
    ],
    ..._section(PangoStrings.average),
    pw.Row(
      children: [
        pw.Expanded(
          child: _metric(
            PangoStrings.average,
            content.average?.toString() ?? '-',
            color: _scoreColor(content.average, weak),
          ),
        ),
        pw.SizedBox(width: 8),
        pw.Expanded(child: _metric(PangoStrings.rounds, content.roundsScored)),
        pw.SizedBox(width: 8),
        pw.Expanded(
            child: _metric(PangoStrings.issues, '${content.issueTotal}')),
      ],
    ),
    if (content.bars.isNotEmpty) ...[
      pw.SizedBox(height: 14),
      _scoreChart(content.bars, weak),
    ],
    if (content.warnings.isNotEmpty) ...[
      pw.SizedBox(height: 10),
      for (final warning in content.warnings)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: pw.Text(warning, style: _style(size: 9, color: _amber)),
        ),
    ],
    if (content.coach.isNotEmpty) ...[
      ..._section(PangoStrings.coach),
      for (final item in content.coach) _coach(item),
    ],
    if (content.issueCounts.isNotEmpty) ...[
      ..._section(PangoStrings.issues),
      pw.Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final chip in content.issueCounts)
            _chip('${chip.$1} ${chip.$2}'),
        ],
      ),
    ],
    if (content.speakers.isNotEmpty) ...[
      ..._section(PangoStrings.speakers),
      for (final speaker in content.speakers)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Text(speaker, style: _style(size: 10)),
        ),
    ],
    if (content.between.isNotEmpty) ...[
      ..._section(PangoStrings.betweenRounds),
      for (final call in content.between) _quote(call),
    ],
    ..._section(PangoStrings.rounds),
    for (final round in content.rounds) ..._roundBlock(round, weak),
  ];
}

List<pw.Widget> _roundBlock(CommsPdfRound round, int weak) => [
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 8),
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: pw.BoxDecoration(
          color: _raised,
          borderRadius: pw.BorderRadius.circular(8),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(child: pw.Text(round.title, style: _style(bold: true))),
            pw.Text(
              round.score?.toString() ?? '-',
              style: _style(
                size: 16,
                bold: true,
                color: _scoreColor(round.score, weak),
              ),
            ),
          ],
        ),
      ),
      if (round.parts != null)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4, left: 2),
          child: pw.Text(round.parts!, style: _style(size: 8, color: _muted)),
        ),
      if (round.summary != null)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4, left: 2),
          child: pw.Text(round.summary!, style: _style(size: 10)),
        ),
      if (round.takeaway != null)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 2, left: 2),
          child: pw.Text('Takeaway: ${round.takeaway!}',
              style: _style(size: 10, color: _muted)),
        ),
      if (round.note != null)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 2, left: 2),
          child: pw.Text(round.note!, style: _style(size: 9, color: _amber)),
        ),
      if (round.calls.isNotEmpty) pw.SizedBox(height: 6),
      for (final call in round.calls) _quote(call),
      for (final note in round.notes) _note(note),
    ];

pw.Widget _quote(CommsPdfCall call) {
  final color = call.labels.isEmpty ? _muted : _kindColor(call.labels.first.$2);
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 6),
    padding: const pw.EdgeInsets.fromLTRB(10, 8, 8, 8),
    decoration: pw.BoxDecoration(
      color: _card,
      border: pw.Border(left: pw.BorderSide(color: color, width: 3)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(call.meta, style: _style(size: 8, color: _muted)),
        pw.SizedBox(height: 2),
        pw.Text(call.quote, style: _style(size: 11)),
        if (call.labels.isNotEmpty) ...[
          pw.SizedBox(height: 4),
          pw.Wrap(
            spacing: 4,
            runSpacing: 3,
            children: [
              for (final label in call.labels)
                _chip(label.$1, color: _kindColor(label.$2)),
            ],
          ),
        ],
      ],
    ),
  );
}

pw.Widget _note(CommsPdfNote note) {
  final color = note.good ? _ally : _enemy;
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 6),
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
      color: _card,
      borderRadius: pw.BorderRadius.circular(6),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(note.type, style: _style(size: 9, bold: true, color: color)),
        pw.SizedBox(height: 2),
        pw.Text('"${note.quote}"', style: _style(size: 11)),
        if (note.why != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Text(note.why!, style: _style(size: 9, color: _muted)),
          ),
        if (note.better != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Text(PangoStrings.betterCall(note.better!),
                style: _style(size: 9, color: _ally)),
          ),
      ],
    ),
  );
}

pw.Widget _coach(CommsPdfCoach item) => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 6),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        color: _card,
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(item.title, style: _style(size: 10, bold: true)),
          pw.SizedBox(height: 2),
          pw.Text(item.practice, style: _style(size: 10)),
          if (item.example != null)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Text(item.example!, style: _style(size: 9, color: _muted)),
            ),
        ],
      ),
    );

pw.Widget _statRow(CommsPdfStat left, CommsPdfStat right) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: _statCard(left)),
        pw.SizedBox(width: 8),
        pw.Expanded(child: _statCard(right)),
      ],
    );

pw.Widget _statCard(CommsPdfStat stat) => pw.Container(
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
              style: _style(size: 18, bold: true, color: _kindColor(stat.kind))),
          if (stat.top.isNotEmpty)
            pw.Text(stat.top, style: _style(size: 8, color: _muted)),
        ],
      ),
    );

pw.Widget _metric(String label, String value, {PdfColor? color}) =>
    pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: pw.BoxDecoration(
        color: _raised,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: _style(size: 8, color: _muted)),
          pw.Text(value, style: _style(size: 16, bold: true, color: color ?? _fg)),
        ],
      ),
    );

pw.Widget _callChart(List<CommsPdfBar> bars) {
  var max = 1;
  for (final bar in bars) {
    if (bar.calls > max) max = bar.calls;
  }
  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.end,
    children: [
      for (final bar in bars)
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 1),
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                if (bar.calls == 0)
                  pw.Container(height: 2, color: _raised)
                else ...[
                  if (bar.plays > 0)
                    pw.Container(
                      height: _stack(bar.plays, bar.calls, max),
                      color: _play,
                    ),
                  if (bar.abilities > 0)
                    pw.Container(
                      height: _stack(bar.abilities, bar.calls, max),
                      color: _amber,
                    ),
                  if (bar.positions > 0)
                    pw.Container(
                      height: _stack(bar.positions, bar.calls, max),
                      color: _ally,
                    ),
                ],
                pw.SizedBox(height: 3),
                pw.Text('${bar.number}',
                    style: _style(size: 6, color: _muted),
                    textAlign: pw.TextAlign.center),
              ],
            ),
          ),
        ),
    ],
  );
}

pw.Widget _scoreChart(List<CommsPdfBar> bars, int weak) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        for (final bar in bars)
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 1),
              child: pw.Column(
                mainAxisSize: pw.MainAxisSize.min,
                children: [
                  pw.Text(
                    bar.score?.toString() ?? '-',
                    style: _style(size: 6, color: _scoreColor(bar.score, weak)),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 2),
                  pw.Container(
                    height: 6 + (bar.score ?? 0) * 0.32,
                    decoration: pw.BoxDecoration(
                      color: _resultColor(bar.winner),
                      borderRadius: pw.BorderRadius.circular(2),
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text('${bar.number}',
                      style: _style(size: 6, color: _muted),
                      textAlign: pw.TextAlign.center),
                ],
              ),
            ),
          ),
      ],
    );

pw.Widget _legend() => pw.Row(
      children: [
        _swatch(PangoStrings.positions, _ally),
        pw.SizedBox(width: 12),
        _swatch(PangoStrings.abilities, _amber),
        pw.SizedBox(width: 12),
        _swatch(PangoStrings.whereToPlay, _play),
      ],
    );

pw.Widget _swatch(String label, PdfColor color) => pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Container(
          width: 8,
          height: 8,
          decoration: pw.BoxDecoration(
            color: color,
            borderRadius: pw.BorderRadius.circular(2),
          ),
        ),
        pw.SizedBox(width: 4),
        pw.Text(label, style: _style(size: 8, color: _muted)),
      ],
    );

pw.Widget _chip(String label, {PdfColor? color}) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: pw.BoxDecoration(
        color: _raised,
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(label,
          style: _style(size: 8, bold: true, color: color ?? _fg)),
    );

List<pw.Widget> _section(String title) => [
      pw.SizedBox(height: 16),
      pw.Text(title, style: _style(size: 11, color: _muted, bold: true)),
      pw.SizedBox(height: 6),
    ];

double _stack(int part, int total, int max) {
  final bar = 8 + total / max * 52;
  return bar * part / total;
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

PdfColor _resultColor(RoundWinner? winner) {
  if (winner == RoundWinner.ally) return _ally;
  if (winner == RoundWinner.enemy) return _enemy;
  return _raised;
}

PdfColor _kindColor(FocusKind kind) => switch (kind) {
      FocusKind.position => _ally,
      FocusKind.ability => _amber,
      FocusKind.play => _play,
      FocusKind.agent => _fg,
    };

CommsPdfStat _stat(CommsFocus focus, FocusKind kind, String label) =>
    CommsPdfStat(
      label: label,
      count: focus.count(kind),
      top: focus.top(kind),
      kind: kind,
    );

int _kindCount(CommsFocus focus, int index, FocusKind kind) => focus.hits
    .where((hit) => hit.round == index && hit.kind == kind)
    .length;

CommsRound? _scored(Comms? comms, int index) {
  for (final round in comms?.rounds ?? const <CommsRound>[]) {
    if (round.round == index) return round;
  }
  return null;
}

CommsPdfRound _round(
  AnalysisRound round,
  List<List<FocusHit>> lines,
  CallRating rating,
  Comms? comms,
) {
  final scored = _scored(comms, round.index);
  final rated = rating.byRound[round.index];
  return CommsPdfRound(
    title: _title(round),
    score: shownRoundScore(
      rating,
      hasTranscript: rating.byRound.isNotEmpty || lines.isNotEmpty,
      roundIndex: round.index,
      modelScore: scored?.score,
    ),
    parts: rated?.parts,
    summary: scored?.summary,
    takeaway: scored?.takeaway,
    note: scored?.status == 'failed' ? PangoStrings.noModelScore : null,
    calls: [for (final line in lines) _call(line)],
    notes: [
      for (final issue in scored?.issues ?? const <CommsItem>[])
        CommsPdfNote(
          type: PangoStrings.issueType(issue.type),
          quote: issue.quote,
          good: false,
          why: issue.whyBad,
          better: issue.betterCall,
        ),
      for (final good in scored?.goodMoments ?? const <CommsItem>[])
        CommsPdfNote(
          type: PangoStrings.issueType(good.type),
          quote: good.quote,
          good: true,
          why: good.whyGood,
        ),
    ],
  );
}

CommsPdfCall _call(List<FocusHit> line) {
  final hit = line.first;
  final who = hit.speaker == null || hit.speaker!.isEmpty ? '' : '${hit.speaker} | ';
  return CommsPdfCall(
    meta: '$who${_clock(hit.vodStartMs)}',
    quote: hit.quote,
    labels: [
      for (final item in line) (item.label, item.kind),
    ],
  );
}

String? _example(Map<String, dynamic>? example) {
  if (example == null) return null;
  final quote = example['quote'];
  final better = example['betterCall'];
  if (quote is! String) return null;
  if (better is String && better.isNotEmpty) {
    return '"$quote"  ${PangoStrings.betterCall(better)}';
  }
  return '"$quote"';
}

String _title(AnalysisRound round) {
  final parts = <String>[PangoStrings.round(round.number)];
  if (round.side == RoundSide.attack) parts.add(PangoStrings.attack);
  if (round.side == RoundSide.defense) parts.add(PangoStrings.defense);
  if (round.winner == RoundWinner.ally) parts.add(PangoStrings.won);
  if (round.winner == RoundWinner.enemy) parts.add(PangoStrings.lost);
  return parts.join(' | ');
}

String _mapLabel(String name) {
  for (final value in MapValue.values) {
    if (value.name == name) return Maps.displayName(value);
  }
  if (name.isEmpty) return name;
  return name[0].toUpperCase() + name.substring(1);
}

String _clock(int ms) {
  final total = ms < 0 ? 0 : ms ~/ 1000;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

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
