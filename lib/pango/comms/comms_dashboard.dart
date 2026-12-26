// Icarus Pango addition — Apache-2.0
//
// The comms view: the match score, a bar per round coloured by who won,
// the issues that came up most, and who talked. The left-hand round list
// uses the weak-round setting for red and amber. This view filters.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pango/const/settings.dart';
import 'package:path/path.dart' as p;
import 'package:pango/pango/assets/assets_controller.dart';
import 'package:pango/pango/comms/comms_focus.dart';
import 'package:pango/pango/comms/comms_focus_view.dart';
import 'package:pango/pango/comms/comms_moments.dart';
import 'package:pango/pango/comms/comms_moments_view.dart';
import 'package:pango/pango/comms/comms_report.dart';
import 'package:pango/pango/comms/comms_structure.dart';
import 'package:pango/pango/comms/comms_team_dashboard.dart';
import 'package:pango/pango/comms/comms_timeline.dart';
import 'package:pango/pango/match_review/match_review_session.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/model/vod_id.dart';
import 'package:pango/pango/pango_strings.dart';
import 'package:pango/pango/sidecar/sidecar_provider.dart';

/// Red under [weak], amber for the next 15 points, green above that.
Color? commsScoreColor(int? score, int weak) {
  if (score == null) return null;
  if (score < weak) return Settings.enemyInk;
  if (score < weak + 15) return const Color(0xFFFFB020);
  return Settings.allyInk;
}

class CommsDashboard extends ConsumerStatefulWidget {
  const CommsDashboard({
    super.key,
    required this.session,
    required this.onSelectRound,
    this.onSeek,
  });

  final MatchReviewSession session;

  /// Index into [MatchReviewSession.rounds], the same index the round list uses.
  final ValueChanged<int> onSelectRound;

  /// Seek the video to a transcript line, in milliseconds.
  final ValueChanged<int>? onSeek;

  @override
  ConsumerState<CommsDashboard> createState() => _CommsDashboardState();
}

class _CommsDashboardState extends ConsumerState<CommsDashboard> {
  String? _side;
  String? _issue;
  String? _speaker;
  var _worstFirst = false;
  String? _savedPath;

  MatchReviewSession get session => widget.session;

  List<AnalysisRound> get _shown {
    final rows = [
      for (final round in session.rounds)
        if (_side == null || round.side?.name == _side)
          if (_issue == null ||
              (session.commsFor(round.index)?.issues.any((i) => i.type == _issue) ??
                  false))
            if (_speaker == null ||
                session.segmentsFor(round.index).any((s) => s.speaker == _speaker))
              round,
    ];
    if (_worstFirst) {
      rows.sort((a, b) {
        final sa = _scoreOf(a.index);
        final sb = _scoreOf(b.index);
        if (sa == null && sb == null) return a.number.compareTo(b.number);
        if (sa == null) return 1;
        if (sb == null) return -1;
        final byScore = sa.compareTo(sb);
        return byScore != 0 ? byScore : a.number.compareTo(b.number);
      });
    }
    return rows;
  }

  CallRating get _rating => session.callRating();

  bool get _hasTranscript => session.segments.isNotEmpty;

  int? _scoreOf(int index) => shownRoundScore(
        _rating,
        hasTranscript: _hasTranscript,
        roundIndex: index,
        modelScore: session.commsFor(index)?.score,
      );

  int? get _average => shownAverage(
        _rating,
        hasTranscript: _hasTranscript,
        modelAverage: session.comms?.match?.averageScore,
      );

  Future<void> _export(String kind) async {
    final id = session.vodId;
    if (id == null) return;
    final weak = ref.read(
        assetsControllerProvider.select((s) => s.settings.weakRoundScore));
    try {
      if (kind == 'pdf') {
        final stem = p.basenameWithoutExtension(session.vodPath);
        final chosen = await _askPdfPath('$stem comms.pdf');
        if (chosen == null || !mounted) return;
        final bytes = await commsPdf(
          mapName: session.map,
          rounds: session.rounds,
          comms: session.comms,
          segments: session.segments,
          weakRoundScore: weak,
          vodName: p.basename(session.vodPath),
        );
        await File(chosen).writeAsBytes(bytes);
        if (!mounted) return;
        setState(() => _savedPath = chosen);
        await showReportFolder(chosen);
        return;
      }
      final dir = analysisDirFor(id);
      final name = await writeCommsReport(
        dir: dir,
        kind: kind,
        mapName: session.map,
        rounds: session.rounds,
        comms: session.comms,
        segments: session.segments,
      );
      if (!mounted) return;
      final path = p.join(dir, name);
      setState(() => _savedPath = path);
      await showReportFolder(path);
    } catch (_) {
      if (!mounted) return;
      Settings.showToast(
        message: PangoStrings.exportFailed,
        backgroundColor: Settings.tacticalVioletTheme.destructive,
      );
    }
  }

  /// Save dialog, starting in Downloads. Null when the user cancels.
  Future<String?> _askPdfPath(String name) async {
    final home = Platform.environment['USERPROFILE'];
    final downloads = home == null ? null : p.join(home, 'Downloads');
    final chosen = await FilePicker.platform.saveFile(
      dialogTitle: PangoStrings.saveCommsPdf,
      fileName: name,
      initialDirectory:
          downloads != null && Directory(downloads).existsSync() ? downloads : null,
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (chosen == null) return null;
    return chosen.toLowerCase().endsWith('.pdf') ? chosen : '$chosen.pdf';
  }

  // One scroll controller per tab so each tab keeps its own position and
  // its own visible scrollbar; none of them is the primary scroll view.
  final _scrolls = List.generate(4, (_) => ScrollController());
  var _tab = 0;

  static const _tabKeys = ['dashboard', 'timeline', 'rounds', 'speakers'];

  @override
  void dispose() {
    for (final c in _scrolls) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _scrollTab(int index, List<Widget> children) => Scrollbar(
        controller: _scrolls[index],
        thumbVisibility: true,
        // Not lazy: every section of the tab is laid out, so nothing is
        // built or dropped mid-scroll and the scrollbar extent stays stable.
        child: SingleChildScrollView(
          key: ValueKey('pango-comms-scroll-${_tabKeys[index]}'),
          controller: _scrolls[index],
          primary: false,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final weak = ref.watch(assetsControllerProvider
        .select((s) => s.settings.weakRoundScore));
    final comms = session.comms;
    final rollup = comms?.match;
    final muted = TextStyle(fontSize: 13, color: theme.mutedForeground);
    final hasSegments = session.segments.isNotEmpty;
    final structure = hasSegments
        ? analyzeMatchCommsStructure(
            rounds: session.rounds,
            segments: session.segments,
          )
        : null;
    final moments = structure == null
        ? const <CommsMoment>[]
        : extractCommsMoments(
            rounds: session.rounds,
            segments: session.segments,
            mapName: session.map,
            structure: structure,
          );
    final scored = comms != null && comms.rounds.isNotEmpty;

    final header = Row(
      children: [
        Text(PangoStrings.commsDashboard,
            style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: theme.foreground)),
        const Spacer(),
        if (scored) ...[
          _ExportButton(PangoStrings.exportMarkdown, () => _export('md')),
          _ExportButton(PangoStrings.exportJson, () => _export('json')),
          _ExportButton(PangoStrings.exportPdf, () => _export('pdf')),
        ],
      ],
    );

    final dashboardTab = <Widget>[
      header,
      if (_savedPath != null) _SavedReport(path: _savedPath!, muted: muted),
      const SizedBox(height: 12),
      if (structure != null) ...[
        TeamCallingScorecard(scorecard: structure.scorecard),
        const SizedBox(height: 12),
        CommsFocusView(
          mapName: session.map,
          segments: session.segments,
          rounds: session.rounds,
          rating: _rating,
          colorFor: (score) => commsScoreColor(score, weak),
          onSeek: widget.onSeek,
          showLines: false,
        ),
        const SizedBox(height: 14),
        CommsMomentsPanel(moments: moments, onSeek: widget.onSeek),
        const SizedBox(height: 12),
        MidRoundAnalyticsPanel(stats: structure.midRoundStats),
        const SizedBox(height: 20),
      ],
      if (!scored)
        _Empty(session: session)
      else ...[
        Row(
          children: [
            _ScoreCard(
              label: PangoStrings.average,
              value: _average?.toString() ?? '—',
              color: commsScoreColor(_average, weak),
            ),
            const SizedBox(width: 8),
            _ScoreCard(
              label: PangoStrings.rounds,
              value: '${rollup?.roundsScored ?? 0}/${session.rounds.length}',
            ),
            const SizedBox(width: 8),
            _ScoreCard(
              label: PangoStrings.issues,
              value: '${rollup?.issueCounts.values.fold<int>(0, (a, b) => a + b) ?? 0}',
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 88,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < session.rounds.length; i++)
                Expanded(
                  child: _RoundBar(
                    round: session.rounds[i],
                    score: _scoreOf(session.rounds[i].index),
                    onTap: () => widget.onSelectRound(i),
                  ),
                ),
            ],
          ),
        ),
        if (rollup != null && rollup.issueCounts.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final entry in rollup.issueCounts.entries)
                Text(
                  '${PangoStrings.issueType(entry.key)} ${entry.value}',
                  style: muted,
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Filter(
              value: _side,
              any: PangoStrings.anySide,
              choices: const ['attack', 'defense'],
              label: (v) => v == 'attack' ? PangoStrings.attack : PangoStrings.defense,
              onChanged: (v) => setState(() => _side = v),
            ),
            _Filter(
              value: _issue,
              any: PangoStrings.anyIssue,
              choices: [
                for (final type in rollup?.issueCounts.keys ?? const <String>[])
                  type,
              ],
              label: PangoStrings.issueType,
              onChanged: (v) => setState(() => _issue = v),
            ),
            _Filter(
              value: _speaker,
              any: PangoStrings.anySpeaker,
              choices: [
                for (final s in rollup?.speakers ?? const <CommsSpeaker>[])
                  if (s.speaker != null) s.speaker!,
              ],
              label: (v) => v,
              onChanged: (v) => setState(() => _speaker = v),
            ),
            TextButton(
              onPressed: () => setState(() => _worstFirst = !_worstFirst),
              child: Text(_worstFirst
                  ? PangoStrings.worstFirst
                  : PangoStrings.roundOrder),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final round in _shown)
          _FilteredRound(
            round: round,
            score: _scoreOf(round.index),
            weak: weak,
            onTap: () => widget.onSelectRound(session.rounds.indexOf(round)),
          ),
      ],
    ];

    final timelineTab = <Widget>[
      if (structure != null)
        CommsTimelinePanel(
          rounds: session.rounds,
          structure: structure,
          moments: moments,
          onSelectRound: widget.onSelectRound,
          onSeek: widget.onSeek,
        )
      else
        Text('No transcript yet, so there is no comms timeline.', style: muted),
    ];

    final speakersTab = <Widget>[
      if (structure != null) ...[
        SpeakerBalancePanel(speakers: structure.speakerBreakdown),
        const SizedBox(height: 12),
      ],
      if (rollup != null && rollup.speakers.isNotEmpty) ...[
        Text(PangoStrings.speakers,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.mutedForeground)),
        const SizedBox(height: 6),
        for (final speaker in rollup.speakers)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '${speaker.speaker ?? 'unknown'} · ${speaker.talkSeconds}s · '
              '${speaker.lines} lines · ${speaker.issues} issues',
              style: TextStyle(fontSize: 13, color: theme.foreground),
            ),
          ),
        const SizedBox(height: 12),
      ],
      if (structure != null) ...[
        PhaseBreakdownAndFixesPanel(
          phases: structure.phaseBreakdown,
          fixes: structure.topFixes,
          onSeek: widget.onSeek,
        ),
        const SizedBox(height: 12),
      ],
      if (rollup != null && rollup.coach.isNotEmpty) ...[
        Text(PangoStrings.coach,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.mutedForeground)),
        const SizedBox(height: 6),
        for (final item in rollup.coach)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${PangoStrings.issueType(item.type)}: ${item.practice}',
              style: TextStyle(fontSize: 13, color: theme.foreground),
            ),
          ),
      ],
      if (structure == null && (rollup == null || rollup.speakers.isEmpty))
        Text('No speaker or coach notes yet.', style: muted),
    ];

    final roundCount = session.rounds.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CommsTabBar(
          selected: _tab,
          onSelect: (i) => setState(() => _tab = i),
          badges: [
            null,
            structure == null ? null : structure.midRoundStats.roundsWithCall,
            hasSegments ? roundCount : null,
            structure == null ? null : structure.speakerBreakdown.length,
          ],
        ),
        Expanded(
          child: IndexedStack(
            index: _tab,
            sizing: StackFit.expand,
            children: [
              _scrollTab(0, dashboardTab),
              _scrollTab(1, timelineTab),
              if (hasSegments)
                CommsRoundCallsView(
                  mapName: session.map,
                  segments: session.segments,
                  rounds: session.rounds,
                  rating: _rating,
                  colorFor: (score) => commsScoreColor(score, weak),
                  controller: _scrolls[2],
                  onSeek: widget.onSeek,
                )
              else
                _scrollTab(2, [
                  Text('No transcript yet, so there are no round calls.',
                      style: muted),
                ]),
              _scrollTab(3, speakersTab),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pinned horizontal tab bar at the top of the Comms view.
class _CommsTabBar extends StatelessWidget {
  const _CommsTabBar({
    required this.selected,
    required this.onSelect,
    required this.badges,
  });

  final int selected;
  final ValueChanged<int> onSelect;
  final List<int?> badges;

  static const _tabs = [
    (Icons.dashboard_rounded, 'Dashboard'),
    (Icons.timeline_rounded, 'Timeline'),
    (Icons.format_list_bulleted_rounded, 'Round Calls'),
    (Icons.record_voice_over_rounded, 'Speakers & Coach'),
  ];

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Container(
      key: const ValueKey('pango-comms-tabs'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: theme.card,
        border: Border(bottom: BorderSide(color: theme.border)),
      ),
      child: Wrap(
        runSpacing: 6,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _CommsTab(
                key: ValueKey(
                    'pango-comms-tab-${_CommsDashboardState._tabKeys[i]}'),
                icon: _tabs[i].$1,
                label: _tabs[i].$2,
                badge: badges[i],
                selected: selected == i,
                onTap: () => onSelect(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _CommsTab extends StatelessWidget {
  const _CommsTab({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final ink = selected ? theme.foreground : theme.mutedForeground;
    return Material(
      color: selected
          ? Settings.accentInk.withValues(alpha: 0.18)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? Settings.accentInk.withValues(alpha: 0.7)
                  : theme.border.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: selected ? Settings.accentInk : ink),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: ink)),
              if (badge != null && badge! > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: theme.secondary,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('$badge',
                      style: TextStyle(fontSize: 10, color: theme.mutedForeground)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.session});

  final MatchReviewSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const theme = Settings.tacticalVioletTheme;
    final comms = session.comms;
    final queued = comms?.status == 'queued';
    final skipped = comms?.status == 'skipped' || !session.hasTranscript;
    final message = queued
        ? PangoStrings.commsQueued
        : skipped
            ? PangoStrings.commsSkipped
            : PangoStrings.commsNotScored;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message,
            style: TextStyle(fontSize: 14, color: theme.mutedForeground)),
        if (!queued && !skipped && session.vodId != null) ...[
          const SizedBox(height: 12),
          TextButton(
            key: const ValueKey('pango-score-comms'),
            onPressed: session.running
                ? null
                : () => session.scoreComms(ref.read(sidecarClientProvider)),
            child: const Text(PangoStrings.scoreComms),
          ),
        ],
      ],
    );
  }
}

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Expanded(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.secondary.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 12, color: theme.mutedForeground)),
              Text(value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: color ?? theme.foreground,
                  )),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundBar extends StatelessWidget {
  const _RoundBar({required this.round, required this.score, required this.onTap});

  final AnalysisRound round;
  final int? score;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final won = round.winner == RoundWinner.ally;
    final lost = round.winner == RoundWinner.enemy;
    final color = won
        ? Settings.allyInk
        : lost
            ? Settings.enemyInk
            : Settings.tacticalVioletTheme.mutedForeground;
    final height = 8.0 + (score ?? 0) * 0.7;
    return Tooltip(
      message: '${PangoStrings.round(round.number)}: ${score ?? '—'}',
      child: GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: height,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilteredRound extends StatelessWidget {
  const _FilteredRound({
    required this.round,
    required this.score,
    required this.weak,
    required this.onTap,
  });

  final AnalysisRound round;
  final int? score;
  final int weak;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final color = commsScoreColor(score, weak);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 72,
              child: Text(PangoStrings.round(round.number),
                  style: TextStyle(fontSize: 13, color: theme.foreground)),
            ),
            Text(score?.toString() ?? '—',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: color ?? theme.mutedForeground)),
          ],
        ),
      ),
    );
  }
}

class _Filter extends StatelessWidget {
  const _Filter({
    required this.value,
    required this.any,
    required this.choices,
    required this.label,
    required this.onChanged,
  });

  final String? value;
  final String any;
  final List<String> choices;
  final String Function(String) label;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButton<String?>(
      value: value,
      underline: const SizedBox.shrink(),
      style: TextStyle(
          fontSize: 13, color: Settings.tacticalVioletTheme.foreground),
      dropdownColor: Settings.tacticalVioletTheme.card,
      items: [
        DropdownMenuItem(value: null, child: Text(any)),
        for (final choice in choices)
          DropdownMenuItem(value: choice, child: Text(label(choice))),
      ],
      onChanged: onChanged,
    );
  }
}

class _SavedReport extends StatelessWidget {
  const _SavedReport({required this.path, required this.muted});

  final String path;
  final TextStyle muted;

  @override
  Widget build(BuildContext context) {
    final pdf = path.toLowerCase().endsWith('.pdf');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(PangoStrings.savedReport(p.basename(path)), style: muted),
          TextButton(
            key: const ValueKey('pango-open-report'),
            onPressed: () => openReportFile(path),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.centerLeft,
            ),
            child: Text(path, style: muted.copyWith(decoration: TextDecoration.underline)),
          ),
          Row(
            children: [
              TextButton(
                onPressed: () => openReportFile(path),
                child: Text(pdf ? PangoStrings.openReport : PangoStrings.openReportFile),
              ),
              TextButton(
                key: const ValueKey('pango-open-report-folder'),
                onPressed: () => showReportFolder(path),
                child: const Text(PangoStrings.openReportFolder),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ExportButton extends StatelessWidget {
  const _ExportButton(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: onPressed, child: Text(label));
}
