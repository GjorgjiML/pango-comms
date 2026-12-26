// Icarus Pango addition — Apache-2.0
//
// Interactive Pro Comms Timeline & Mid-Round Call Structure Inspector:
// - Round selector strip with Mid-Round Strat & Flag indicators
// - Visual multi-lane speaker timeline with round phase bands, barrier line,
//   silence spans, overlap highlights, and clickable Mid-Round Strat Call pins
// - Call-type & speaker filter chips + synced clickable call list
// - 4-part Call Structure Inspector (Trigger -> Macro Call -> Team Sync -> Outcome)

import 'package:flutter/material.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_moments.dart';
import 'package:pango/pango/comms/comms_structure.dart';
import 'package:pango/pango/model/analysis.dart';
import 'package:pango/pango/match_review/match_review_screen.dart';

class CommsTimelinePanel extends StatefulWidget {
  const CommsTimelinePanel({
    super.key,
    required this.rounds,
    required this.structure,
    this.moments,
    this.mapName,
    required this.onSelectRound,
    this.onSeek,
  });

  final List<AnalysisRound> rounds;
  final MatchCommsStructure structure;

  /// Timestamped moments (Positions, Abilities, Macro, Mid-Round, Trade Sync).
  /// When null they are computed from [structure] and [mapName].
  final List<CommsMoment>? moments;
  final String? mapName;
  final ValueChanged<int> onSelectRound;
  final ValueChanged<int>? onSeek;

  @override
  State<CommsTimelinePanel> createState() => _CommsTimelinePanelState();
}

class _CommsTimelinePanelState extends State<CommsTimelinePanel> {
  int _selectedIdx = 0;
  CallType? _typeFilter;
  String? _speakerFilter;
  bool _onlyMidRoundRounds = false;
  String? _selectedCallId;
  MomentCategory? _momentFilter;
  late List<CommsMoment> _moments;

  @override
  void didUpdateWidget(covariant CommsTimelinePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moments != widget.moments ||
        oldWidget.structure != widget.structure) {
      _moments = _resolveMoments();
    }
  }

  List<CommsMoment> _resolveMoments() {
    final given = widget.moments;
    if (given != null) return given;
    final segments = <TranscriptSegment>[
      for (final r in widget.structure.rounds)
        for (final u in r.utterances)
          TranscriptSegment(
            id: u.segmentId,
            round: u.roundIndex,
            vodStartMs: u.vodMs,
            vodEndMs: u.endMs,
            speaker: u.speaker,
            text: u.text,
            rawText: u.text,
            confidence: 1,
          ),
    ];
    return extractCommsMoments(
      rounds: widget.rounds,
      segments: segments,
      mapName: widget.mapName ?? '',
      structure: widget.structure,
    );
  }

  @override
  void initState() {
    super.initState();
    // Default to the first round that has a mid-round call, or round 0.
    final firstWithCall = widget.structure.rounds
        .indexWhere((r) => r.midRoundCalls.isNotEmpty);
    if (firstWithCall >= 0) {
      _selectedIdx = firstWithCall;
      _selectedCallId = widget.structure.rounds[firstWithCall].midRoundCalls.first.id;
    }
    _moments = _resolveMoments();
  }

  RoundStructure? get _currentRound {
    if (widget.structure.rounds.isEmpty) return null;
    final idx = _selectedIdx.clamp(0, widget.structure.rounds.length - 1);
    return widget.structure.rounds[idx];
  }

  void _selectRound(int i) {
    setState(() {
      _selectedIdx = i;
      final calls = widget.structure.rounds[i].midRoundCalls;
      _selectedCallId = calls.isNotEmpty ? calls.first.id : null;
    });
    widget.onSelectRound(i);
  }

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final rs = _currentRound;
    if (rs == null) return const SizedBox.shrink();

    final speakers = <String>{
      for (final u in rs.utterances)
        if (u.speaker != null) u.speaker!,
    }.toList()
      ..sort();

    final roundMoments = [
      for (final m in _moments)
        if (m.roundIndex == rs.roundIndex) m,
    ]..sort((a, b) => a.vodMs.compareTo(b.vodMs));
    final momentSegments = {
      for (final m in roundMoments)
        if (_momentFilter == null || m.category == _momentFilter) m.segmentId,
    };

    final filteredUtterances = [
      for (final u in rs.utterances)
        if (_typeFilter == null || u.callType == _typeFilter)
          if (_momentFilter == null || momentSegments.contains(u.segmentId))
            if (_speakerFilter == null || u.speaker == _speakerFilter) u,
    ];
    final shownMoments = [
      for (final m in roundMoments)
        if (_momentFilter == null || m.category == _momentFilter) m,
    ];

    final shownRounds = [
      for (var i = 0; i < widget.structure.rounds.length; i++)
        if (!_onlyMidRoundRounds ||
            widget.structure.rounds[i].midRoundCalls.isNotEmpty)
          i,
    ];

    return Container(
      key: const ValueKey('pango-comms-timeline'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Icon(Icons.timeline_rounded, size: 16, color: Color(0xFFFFB020)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Interactive Comms Timeline & Mid-Round Strats',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.foreground,
                  ),
                ),
              ),
              const Spacer(),
              FilterChip(
                label: Text(
                  'Mid-Round Only (${widget.structure.midRoundStats.roundsWithCall})',
                  style: const TextStyle(fontSize: 11),
                ),
                selected: _onlyMidRoundRounds,
                onSelected: (v) => setState(() => _onlyMidRoundRounds = v),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Round Selector Strip (shows all rounds at a glance with Mid-Round Strat & Flag dots)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final i in shownRounds)
                () {
                  final r = widget.structure.rounds[i];
                  final roundMeta = i < widget.rounds.length ? widget.rounds[i] : null;
                  final isSel = i == _selectedIdx;
                  final hasMid = r.midRoundCalls.isNotEmpty;
                  final hasFlag = r.flags.isNotEmpty;
                  final won = roundMeta?.winner == RoundWinner.ally;
                  final lost = roundMeta?.winner == RoundWinner.enemy;
                  final borderCol = isSel
                      ? Settings.accentInk
                      : won
                          ? Settings.allyInk.withValues(alpha: 0.45)
                          : lost
                              ? Settings.enemyInk.withValues(alpha: 0.45)
                              : theme.border;
                  return InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _selectRound(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isSel ? Settings.accentInk.withValues(alpha: 0.18) : theme.secondary,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: borderCol, width: isSel ? 1.5 : 1),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'R${r.roundNumber}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                              color: theme.foreground,
                            ),
                          ),
                          if (hasMid) ...[
                            const SizedBox(width: 4),
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: Color(0xFFFFB020),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          if (hasFlag) ...[
                            const SizedBox(width: 3),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: Settings.enemyInk,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }(),
            ],
          ),
          const SizedBox(height: 10),

          // Legend + Quick Filter Chips
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _FilterPill(
                label: 'All (${rs.utterances.length})',
                color: theme.foreground,
                selected: _typeFilter == null,
                onTap: () => setState(() => _typeFilter = null),
              ),
              for (final ct in const [
                CallType.midRoundCall,
                CallType.stratCall,
                CallType.utilSync,
                CallType.infoCallout,
                CallType.tradeMicro,
                CallType.clutterTilt,
              ])
                if ((rs.callTypeCounts[ct] ?? 0) > 0 || ct == CallType.midRoundCall)
                  _FilterPill(
                    label: '${ct.label} (${rs.callTypeCounts[ct] ?? 0})',
                    color: ct.color,
                    selected: _typeFilter == ct,
                    onTap: () => setState(
                        () => _typeFilter = _typeFilter == ct ? null : ct),
                  ),
              if (speakers.length > 1)
                for (final spk in speakers)
                  _FilterPill(
                    label: spk,
                    color: speakerColor(spk),
                    selected: _speakerFilter == spk,
                    onTap: () => setState(
                        () => _speakerFilter = _speakerFilter == spk ? null : spk),
                  ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            key: const ValueKey('pango-timeline-moment-filters'),
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Timestamps:',
                  style: TextStyle(fontSize: 11, color: theme.mutedForeground)),
              _MomentFilterPill(
                label: 'All moments (${roundMoments.length})',
                color: theme.foreground,
                selected: _momentFilter == null,
                onTap: () => setState(() => _momentFilter = null),
              ),
              for (final cat in MomentCategory.values)
                _MomentFilterPill(
                  key: ValueKey('pango-timeline-moment-${cat.key}'),
                  label:
                      '${cat.label} (${roundMoments.where((m) => m.category == cat).length})',
                  color: cat.color,
                  icon: cat.icon,
                  selected: _momentFilter == cat,
                  onTap: () => setState(() =>
                      _momentFilter = _momentFilter == cat ? null : cat),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Visual Multi-Lane Speaker Timeline
          _SpeakerLanesTimeline(
            round: rs,
            moments: shownMoments,
            onTapMoment: (m) => widget.onSeek?.call(m.vodMs),
            utterances: filteredUtterances,
            selectedCallId: _selectedCallId,
            onTapUtterance: (u) {
              widget.onSeek?.call(u.vodMs);
              final match = rs.midRoundCalls
                  .where((c) => c.segmentId == u.segmentId)
                  .firstOrNull;
              if (match != null) {
                setState(() => _selectedCallId = match.id);
              }
            },
            onTapCall: (c) {
              setState(() => _selectedCallId = c.id);
              widget.onSeek?.call(c.vodMs);
            },
          ),

          // Round Call Timestamps strip
          const SizedBox(height: 8),
          _RoundTimestampStrip(
            roundNumber: rs.roundNumber,
            moments: shownMoments,
            onTap: (m) => widget.onSeek?.call(m.vodMs),
          ),

          // Mid-Round Call Structure Inspector
          if (rs.midRoundCalls.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Mid-Round Strat Calls — Round ${rs.roundNumber} (${rs.midRoundCalls.length})',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: theme.mutedForeground,
              ),
            ),
            const SizedBox(height: 8),
            for (final call in rs.midRoundCalls)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _CallStructureCard(
                  call: call,
                  highlighted: call.id == _selectedCallId,
                  onSelect: () {
                    setState(() => _selectedCallId = call.id);
                    widget.onSeek?.call(call.vodMs);
                  },
                ),
              ),
          ] else ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: theme.secondary.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                rs.utterances.isEmpty
                    ? 'No comms recorded in Round ${rs.roundNumber}.'
                    : 'No mid-round strat adaptation call detected in Round ${rs.roundNumber}. '
                      '${rs.preRoundPlan ? 'Pre-round plan was called.' : 'No pre-round plan detected either.'}',
                style: TextStyle(fontSize: 12, color: theme.mutedForeground),
              ),
            ),
          ],

          // Round Flags
          if (rs.flags.isNotEmpty) ...[
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, flagBox) => Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in rs.flags)
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => widget.onSeek?.call(f.vodMs),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Settings.enemyInk.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: Settings.enemyInk.withValues(alpha: 0.4)),
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            maxWidth: (flagBox.maxWidth - 20).clamp(40.0, double.infinity)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.warning_amber_rounded,
                                size: 13, color: Settings.enemyInk),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                f.detail,
                                style: TextStyle(
                                    fontSize: 11, color: theme.foreground),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            )),
          ],
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.22) : theme.secondary,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : theme.border,
            width: selected ? 1.2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: theme.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeakerLanesTimeline extends StatelessWidget {
  const _SpeakerLanesTimeline({
    required this.round,
    required this.utterances,
    required this.selectedCallId,
    required this.onTapUtterance,
    required this.onTapCall,
    this.moments = const [],
    this.onTapMoment,
  });

  final RoundStructure round;
  final List<StructuredUtterance> utterances;
  final String? selectedCallId;
  final ValueChanged<StructuredUtterance> onTapUtterance;
  final ValueChanged<MidRoundCall> onTapCall;
  final List<CommsMoment> moments;
  final ValueChanged<CommsMoment>? onTapMoment;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final startMs = round.startMs;
    final endMs = round.endMs > startMs ? round.endMs : startMs + 60000;
    final spanMs = (endMs - startMs).toDouble();
    final barrierFrac = ((round.barrierMs - startMs) / spanMs).clamp(0.0, 1.0);
    final earlyEndFrac =
        ((round.barrierMs + 22000 - startMs) / spanMs).clamp(barrierFrac, 1.0);

    final lanes = <String>[
      for (final u in round.utterances) u.speaker ?? 'Unknown',
    ].toSet().toList();
    if (lanes.isEmpty) lanes.add('Team');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.background.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Phase Band Bar
          LayoutBuilder(builder: (context, constraints) {
            final w = constraints.maxWidth - 76;
            if (w <= 40) return const SizedBox.shrink();
            return Row(
              children: [
                const SizedBox(width: 76),
                SizedBox(
                  width: w,
                  height: 18,
                  child: Stack(
                    children: [
                      // Pre-round band
                      Positioned(
                        left: 0,
                        width: (barrierFrac * w).clamp(0, w),
                        top: 0,
                        bottom: 0,
                        child: Container(
                          color: CommsPhase.preRound.color.withValues(alpha: 0.22),
                          alignment: Alignment.center,
                          child: barrierFrac * w > 48
                              ? const Text('PRE-ROUND',
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600))
                              : null,
                        ),
                      ),
                      // Early default band
                      Positioned(
                        left: barrierFrac * w,
                        width: ((earlyEndFrac - barrierFrac) * w).clamp(0, w),
                        top: 0,
                        bottom: 0,
                        child: Container(
                          color: CommsPhase.earlyDefault.color.withValues(alpha: 0.20),
                          alignment: Alignment.center,
                          child: (earlyEndFrac - barrierFrac) * w > 48
                              ? const Text('DEFAULT',
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600))
                              : null,
                        ),
                      ),
                      // Mid-round / Execute / Late band
                      Positioned(
                        left: earlyEndFrac * w,
                        width: ((1.0 - earlyEndFrac) * w).clamp(0, w),
                        top: 0,
                        bottom: 0,
                        child: Container(
                          color: CommsPhase.midRound.color.withValues(alpha: 0.18),
                          alignment: Alignment.center,
                          child: (1.0 - earlyEndFrac) * w > 64
                              ? const Text('MID-ROUND / LATE',
                                  style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600))
                              : null,
                        ),
                      ),
                      // Mid-Round Strat Call Pins
                      for (final c in round.midRoundCalls)
                        Positioned(
                          left: (((c.vodMs - startMs) / spanMs).clamp(0.0, 0.98) * w) - 6,
                          top: 1,
                          child: Tooltip(
                            message: '${c.actionLabel} (${formatRoundClock(c.roundClockMs)}) — ${c.quote}',
                            child: GestureDetector(
                              onTap: () => onTapCall(c),
                              child: Icon(
                                Icons.flag_rounded,
                                size: 15,
                                color: c.id == selectedCallId
                                    ? Colors.white
                                    : const Color(0xFFFFB020),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          }),
          // Moment markers: one row per category with timestamped pins
          LayoutBuilder(builder: (context, constraints) {
            final w = constraints.maxWidth - 76;
            if (w <= 40) return const SizedBox.shrink();
            final cats = [
              for (final c in MomentCategory.values)
                if (moments.any((m) => m.category == c)) c,
            ];
            if (cats.isEmpty) return const SizedBox.shrink();
            double frac(int ms) => ((ms - startMs) / spanMs).clamp(0.0, 1.0);
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                children: [
                  for (final cat in cats)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 72,
                            child: Row(
                              children: [
                                Icon(cat.icon, size: 11, color: cat.color),
                                const SizedBox(width: 3),
                                Expanded(
                                  child: Text(
                                    cat.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 10, color: cat.color),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          SizedBox(
                            width: w,
                            height: 14,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  top: 6.5,
                                  child: Container(
                                    height: 1,
                                    color: cat.color.withValues(alpha: 0.18),
                                  ),
                                ),
                                for (final m in moments)
                                  if (m.category == cat)
                                    Positioned(
                                      left: (frac(m.vodMs) * w - 6)
                                          .clamp(0.0, w - 12),
                                      top: 1,
                                      child: Tooltip(
                                        message:
                                            '${m.pill} · VOD ${formatVodClock(m.vodMs)}'
                                            '${m.roundClockMs == null ? '' : ' · clock ${formatRoundClock(m.roundClockMs!)}'}'
                                            ' — ${m.speaker ?? 'Unknown'}: "${m.quote}"',
                                        child: GestureDetector(
                                          key: ValueKey(
                                              'pango-timeline-pin-${m.id}'),
                                          behavior: HitTestBehavior.opaque,
                                          onTap: onTapMoment == null
                                              ? null
                                              : () => onTapMoment!(m),
                                          child: _MomentPin(category: cat),
                                        ),
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            );
          }),
          const SizedBox(height: 6),

          // Speaker Lanes
          for (final lane in lanes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: LayoutBuilder(builder: (context, constraints) {
                final w = constraints.maxWidth - 76;
                if (w <= 40) return const SizedBox.shrink();
                final laneUtts = utterances
                    .where((u) => (u.speaker ?? 'Unknown') == lane)
                    .toList();
                return Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(
                        lane,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: speakerColor(lane),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: w,
                      height: 20,
                      child: Stack(
                        children: [
                          // Track
                          Positioned.fill(
                            child: Container(
                              decoration: BoxDecoration(
                                color: theme.secondary.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          // Silence spans
                          for (final s in round.silences)
                            Positioned(
                              left: ((s.startVodMs - startMs) / spanMs).clamp(0.0, 1.0) * w,
                              width: (((s.endVodMs - s.startVodMs) / spanMs) * w).clamp(2.0, w),
                              top: 0,
                              bottom: 0,
                              child: Container(
                                color: theme.mutedForeground.withValues(alpha: 0.12),
                              ),
                            ),
                          // Barrier marker
                          Positioned(
                            left: barrierFrac * w,
                            top: 0,
                            bottom: 0,
                            child: Container(
                              width: 1.2,
                              color: theme.mutedForeground.withValues(alpha: 0.55),
                            ),
                          ),
                          // Utterance blocks
                          for (final u in laneUtts)
                            Positioned(
                              left: ((u.vodMs - startMs) / spanMs).clamp(0.0, 0.99) * w,
                              width: (((u.endMs - u.vodMs) / spanMs) * w).clamp(6.0, w),
                              top: 2,
                              bottom: 2,
                              child: Tooltip(
                                message: '[${u.callType.label} · ${formatRoundClock(u.roundClockMs)}] ${u.speaker ?? 'Unknown'}: "${u.text}"',
                                child: GestureDetector(
                                  onTap: () => onTapUtterance(u),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: u.callType.color,
                                      borderRadius: BorderRadius.circular(3),
                                      border: u.overlap
                                          ? Border.all(color: Colors.white, width: 1.2)
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              }),
            ),
        ],
      ),
    );
  }
}

class _CallStructureCard extends StatelessWidget {
  const _CallStructureCard({
    required this.call,
    required this.highlighted,
    required this.onSelect,
  });

  final MidRoundCall call;
  final bool highlighted;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final scoreColor = call.structureScore >= 75
        ? Settings.allyInk
        : call.structureScore >= 50
            ? const Color(0xFFFFB020)
            : Settings.enemyInk;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onSelect,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: highlighted
              ? const Color(0xFFFFB020).withValues(alpha: 0.10)
              : theme.secondary.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: highlighted ? const Color(0xFFFFB020) : theme.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFB020).withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    call.actionLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFFFB020),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${call.caller ?? 'Unknown'} · ${formatRoundClock(call.roundClockMs)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.foreground,
                  ),
                ),
                const Spacer(),
                if (call.roundWon != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: (call.roundWon! ? Settings.allyInk : Settings.enemyInk)
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      call.roundWon! ? 'WIN' : 'LOSS',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: call.roundWon! ? Settings.allyInk : Settings.enemyInk,
                      ),
                    ),
                  ),
                Text(
                  'Structure ${call.structureScore}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scoreColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '"${call.quote}"',
              style: TextStyle(
                fontSize: 13,
                fontStyle: FontStyle.italic,
                color: theme.foreground,
              ),
            ),
            const SizedBox(height: 8),
            // 4-part structure flow strip
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _StepChip(
                  title: '1. Trigger Info',
                  ok: call.trigger.hasTrigger,
                  detail: call.trigger.hasTrigger
                      ? '${call.trigger.speaker ?? 'Teammate'}: "${call.trigger.quote}"'
                      : 'No preceding info call',
                ),
                _StepChip(
                  title: '2. Team Ack',
                  ok: call.alignment.acknowledged,
                  detail: call.alignment.acknowledged
                      ? call.alignment.ackSpeakers.join(', ')
                      : 'Unacknowledged',
                ),
                _StepChip(
                  title: '3. Util Sync',
                  ok: call.alignment.utilSynced,
                  detail: call.alignment.utilSynced ? 'Paired utility' : 'No util follow-up',
                ),
                if (call.alignment.conflictingCall)
                  _StepChip(
                    title: 'Conflict',
                    ok: false,
                    detail: 'Dual-IGL with ${call.alignment.conflictSpeaker ?? 'Teammate'}',
                  ),
                if (call.lateCall)
                  const _StepChip(
                    title: 'Timing',
                    ok: false,
                    detail: 'Late call (<25s left)',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.title,
    required this.ok,
    required this.detail,
  });

  final String title;
  final bool ok;
  final String detail;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final col = ok ? Settings.allyInk : Settings.enemyInk;
    return Container(
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: col.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: col.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$title: $detail',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: theme.foreground),
      ),
    );
  }
}

class _MomentPin extends StatelessWidget {
  const _MomentPin({required this.category});

  final MomentCategory category;

  @override
  Widget build(BuildContext context) {
    final c = category.color;
    final diamond = category == MomentCategory.midRound ||
        category == MomentCategory.macro;
    final pin = Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(
        color: c,
        shape: diamond ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: diamond ? BorderRadius.circular(2) : null,
        border: Border.all(color: Colors.black.withValues(alpha: 0.55), width: 1),
      ),
    );
    if (diamond) {
      return Transform.rotate(angle: 0.785398, child: pin);
    }
    return pin;
  }
}

class _MomentFilterPill extends StatelessWidget {
  const _MomentFilterPill({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.22) : theme.secondary,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : theme.border,
            width: selected ? 1.2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Icon(icon, size: 12, color: color)
            else
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: theme.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact clickable timestamp chips for the selected round, in time order.
class _RoundTimestampStrip extends StatelessWidget {
  const _RoundTimestampStrip({
    required this.roundNumber,
    required this.moments,
    required this.onTap,
  });

  final int roundNumber;
  final List<CommsMoment> moments;
  final ValueChanged<CommsMoment> onTap;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    return Column(
      key: const ValueKey('pango-timeline-timestamp-strip'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Round Call Timestamps — Round $roundNumber (${moments.length})',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: theme.mutedForeground,
          ),
        ),
        const SizedBox(height: 6),
        if (moments.isEmpty)
          Text('No timestamps for this filter in Round $roundNumber.',
              style: TextStyle(fontSize: 11, color: theme.mutedForeground))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in moments)
                Tooltip(
                  message:
                      '${m.speaker ?? 'Unknown'}: "${m.quote}" · VOD ${formatVodClock(m.vodMs)}',
                  child: InkWell(
                    key: ValueKey('pango-timeline-chip-${m.id}'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => onTap(m),
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: m.category.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: m.category.color.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(m.category.icon, size: 11, color: m.category.color),
                          const SizedBox(width: 4),
                          Text(
                            m.roundClockMs == null
                                ? formatVodClock(m.vodMs)
                                : formatRoundClock(m.roundClockMs!),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: theme.foreground,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            m.pill,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: m.category.color),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '@ ${formatVodClock(m.vodMs)}',
                            style: TextStyle(
                                fontSize: 10, color: theme.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
