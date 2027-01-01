// Icarus Pango addition — Apache-2.0
//
// Pro Team Calling Dashboards & Data Views:
// - Team Calling Scorecard (Grade S..F + 5 pro sub-score meters)
// - Mid-Round Calling Analytics (KPIs, Win-Rate Correlation, Caller Leaderboard)
// - Speaker Role & Balance (Airtime share, IGL/Info/Util role badges, call-type mix)
// - Round Phase Breakdown & Prioritized Top Team Fixes with Jump-to-VOD links

import 'package:flutter/material.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_structure.dart';
import 'package:pango/pango/match_review/match_review_screen.dart';

class TeamCallingScorecard extends StatelessWidget {
  const TeamCallingScorecard({super.key, required this.scorecard});

  final TeamScorecard scorecard;

  Color _color(int score) {
    if (score >= 75) return Settings.allyInk;
    if (score >= 55) return const Color(0xFFFFB020);
    return Settings.enemyInk;
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final gradeCol = _color(scorecard.overall);
    return Container(
      key: const ValueKey('pango-team-scorecard'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              color: gradeCol.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: gradeCol.withValues(alpha: 0.6), width: 1.5),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  scorecard.grade,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: gradeCol,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${scorecard.overall}/100',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: theme.mutedForeground,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Team Calling Scorecard',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.foreground,
                  ),
                ),
                const SizedBox(height: 8),
                _SubMeter('Macro Structure', scorecard.macroStructure, _color(scorecard.macroStructure)),
                _SubMeter('Mid-Round Adaptation', scorecard.midRoundAdaptation, _color(scorecard.midRoundAdaptation)),
                _SubMeter('Clarity & Conciseness', scorecard.clarityConciseness, _color(scorecard.clarityConciseness)),
                _SubMeter('Util & Trade Sync', scorecard.utilTradeSync, _color(scorecard.utilTradeSync)),
                _SubMeter('Clutch & Dead-Comms', scorecard.clutchDiscipline, _color(scorecard.clutchDiscipline)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubMeter extends StatelessWidget {
  const _SubMeter(this.label, this.score, this.color);

  final String label;
  final int score;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          SizedBox(
            width: 145,
            child: Text(label, style: TextStyle(fontSize: 12, color: theme.mutedForeground)),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: score / 100.0,
                minHeight: 7,
                backgroundColor: theme.secondary,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 28,
            child: Text(
              '$score',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class MidRoundAnalyticsPanel extends StatelessWidget {
  const MidRoundAnalyticsPanel({
    super.key,
    required this.stats,
  });

  final MidRoundStats stats;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Container(
      key: const ValueKey('pango-midround-analytics'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bolt_rounded, size: 16, color: Color(0xFFFFB020)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Mid-Round Strat Calling Analytics',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: theme.foreground,
                ),
              ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _KpiTile('Mid-Round Calls', '${stats.totalCalls}', const Color(0xFFFFB020)),
              _KpiTile('Calls / Round', stats.callsPerRound.toStringAsFixed(2), theme.foreground),
              _KpiTile(
                'Team Ack Rate',
                stats.ackRate == null ? '—' : '${stats.ackRate}%',
                (stats.ackRate ?? 0) >= 70 ? Settings.allyInk : const Color(0xFFFFB020),
              ),
              _KpiTile(
                'Util Sync Rate',
                stats.utilSyncRate == null ? '—' : '${stats.utilSyncRate}%',
                const Color(0xFF2DD4BF),
              ),
              _KpiTile(
                'Info-Triggered',
                stats.triggerRate == null ? '—' : '${stats.triggerRate}%',
                const Color(0xFF38BDF8),
              ),
              _KpiTile(
                'Conflicts / Late',
                '${stats.conflictCount} / ${stats.lateCallCount}',
                (stats.conflictCount + stats.lateCallCount) > 0
                    ? Settings.enemyInk
                    : Settings.allyInk,
              ),
            ],
          ),
          if (stats.roundsTotalWithCall > 0 || stats.roundsTotalWithoutCall > 0) ...[
            const SizedBox(height: 12),
            Text(
              'Round Win-Rate Correlation',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.mutedForeground,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _WinRateCard(
                    label: 'With Mid-Round Call',
                    pct: stats.winRateWithCall,
                    record: '${stats.roundsWonWithCall}W-${stats.roundsTotalWithCall - stats.roundsWonWithCall}L',
                    accent: Settings.allyInk,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _WinRateCard(
                    label: 'Without Mid-Round Call',
                    pct: stats.winRateWithoutCall,
                    record: '${stats.roundsWonWithoutCall}W-${stats.roundsTotalWithoutCall - stats.roundsWonWithoutCall}L',
                    accent: theme.mutedForeground,
                  ),
                ),
              ],
            ),
          ],
          if (stats.callers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Mid-Round Callers (IGL vs Secondary)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.mutedForeground,
              ),
            ),
            const SizedBox(height: 6),
            for (final c in stats.callers)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: speakerColor(c.speaker),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        c.speaker,
                        style: TextStyle(fontSize: 13, color: theme.foreground),
                      ),
                    ),
                    Text(
                      '${c.calls} calls · ${c.ackRate}% ack · structure ${c.avgStructure}',
                      style: TextStyle(fontSize: 12, color: theme.mutedForeground),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Container(
      width: 118,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: theme.secondary.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: theme.mutedForeground)),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _WinRateCard extends StatelessWidget {
  const _WinRateCard({
    required this.label,
    required this.pct,
    required this.record,
    required this.accent,
  });

  final String label;
  final int? pct;
  final String record;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.secondary.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 11, color: theme.mutedForeground)),
                const SizedBox(height: 2),
                Text(record, style: TextStyle(fontSize: 12, color: theme.foreground)),
              ],
            ),
          ),
          Text(
            pct == null ? '—' : '$pct%',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }
}

class SpeakerBalancePanel extends StatelessWidget {
  const SpeakerBalancePanel({super.key, required this.speakers});

  final List<SpeakerStructureStat> speakers;

  @override
  Widget build(BuildContext context) {
    if (speakers.isEmpty) return const SizedBox.shrink();
    const theme = Settings.tacticalVioletTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'IGL & Speaker Balance',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: theme.foreground,
            ),
          ),
          const SizedBox(height: 10),
          for (final s in speakers)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        s.speaker,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: speakerColor(s.speaker),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.secondary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          s.role,
                          style: TextStyle(fontSize: 10, color: theme.foreground),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                        '${s.sharePct}% airtime · ${s.talkSeconds}s · ${s.midRoundCalls} strats · ${s.overlaps} overlaps',
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: theme.mutedForeground),
                      ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // Stacked call-type composition bar
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: SizedBox(
                      height: 8,
                      child: Row(
                        children: [
                          for (final ct in CallType.values)
                            if ((s.callTypes[ct] ?? 0) > 0)
                              Expanded(
                                flex: s.callTypes[ct]!,
                                child: Tooltip(
                                  message: '${ct.label}: ${s.callTypes[ct]}',
                                  child: Container(color: ct.color),
                                ),
                              ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class PhaseBreakdownAndFixesPanel extends StatelessWidget {
  const PhaseBreakdownAndFixesPanel({
    super.key,
    required this.phases,
    required this.fixes,
    this.onSeek,
  });

  final List<PhaseStat> phases;
  final List<CoachingFix> fixes;
  final ValueChanged<int>? onSeek;

  @override
  Widget build(BuildContext context) {
    if (phases.isEmpty && fixes.isEmpty) return const SizedBox.shrink();
    const theme = Settings.tacticalVioletTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (phases.isNotEmpty) ...[
            Text(
              'Comms Breakdown by Round Phase',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: theme.foreground,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in phases)
                  Container(
                    width: 148,
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: theme.secondary.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(8),
                      border: Border(
                        left: BorderSide(color: p.phase.color, width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.phase.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: theme.foreground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${p.utterances} calls · ${p.talkSeconds}s',
                          style: TextStyle(fontSize: 11, color: theme.mutedForeground),
                        ),
                        if (p.midRoundCalls > 0 || p.clutterCount > 0 || p.overlaps > 0)
                          Text(
                            '${p.midRoundCalls} strats · ${p.overlaps} ov · ${p.clutterCount} clutter',
                            style: TextStyle(fontSize: 10, color: theme.mutedForeground),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (fixes.isNotEmpty) ...[
            if (phases.isNotEmpty) const SizedBox(height: 14),
            Text(
              'Top Team Calling Fixes',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: theme.foreground,
              ),
            ),
            const SizedBox(height: 8),
            for (final f in fixes)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.secondary.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Settings.enemyInk.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '${f.count}x',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Settings.enemyInk,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.title,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: theme.foreground,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            f.action,
                            style: TextStyle(fontSize: 12, color: theme.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    if (f.exampleVodMs != null && onSeek != null)
                      TextButton(
                        onPressed: () => onSeek!(f.exampleVodMs!),
                        child: Text(
                          f.exampleRound != null ? 'Clip R${f.exampleRound}' : 'Jump',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
