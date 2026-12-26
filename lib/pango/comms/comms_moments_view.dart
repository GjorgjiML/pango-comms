// Icarus Pango addition — Apache-2.0
//
// "Focus & Call Timestamps": one summary tile per coach category
// (Positions, Abilities, Macro, Mid-Round, Trade Sync) with a count, and a
// clickable timestamp list under the tiles. A tap on a tile filters the
// list to that category; a tap on any timestamp row seeks the VOD.

import 'package:flutter/material.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_moments.dart';
import 'package:pango/pango/comms/comms_structure.dart';

const _collapsedRows = 8;

class CommsMomentsPanel extends StatefulWidget {
  const CommsMomentsPanel({
    super.key,
    required this.moments,
    this.onSeek,
  });

  final List<CommsMoment> moments;
  final ValueChanged<int>? onSeek;

  @override
  State<CommsMomentsPanel> createState() => _CommsMomentsPanelState();
}

class _CommsMomentsPanelState extends State<CommsMomentsPanel> {
  MomentCategory? _filter;
  var _expanded = false;
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final muted = TextStyle(fontSize: 12, color: theme.mutedForeground);
    final shown = [
      for (final m in widget.moments)
        if (_filter == null || m.category == _filter) m,
    ];
    final visible = _expanded ? shown : shown.take(_collapsedRows).toList();

    return Container(
      key: const ValueKey('pango-moments-panel'),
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
              const Icon(Icons.schedule_rounded, size: 16, color: Color(0xFFA78BFA)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Focus & Call Timestamps',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: theme.foreground,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text('${widget.moments.length} moments', style: muted),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Tap a category to list its timestamps. Tap any timestamp to jump the video there.',
            style: muted,
          ),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, c) {
            final perRow = c.maxWidth >= 720 ? 5 : (c.maxWidth >= 420 ? 3 : 2);
            const gap = 8.0;
            final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final cat in MomentCategory.values)
                  SizedBox(
                    width: w,
                    child: _MomentTile(
                      category: cat,
                      count: momentCount(widget.moments, cat),
                      selected: _filter == cat,
                      onTap: () => setState(() {
                        _filter = _filter == cat ? null : cat;
                        _expanded = false;
                      }),
                    ),
                  ),
              ],
            );
          }),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Chip(
                key: const ValueKey('pango-moments-filter-all'),
                label: 'All (${widget.moments.length})',
                color: theme.foreground,
                selected: _filter == null,
                onTap: () => setState(() {
                  _filter = null;
                  _expanded = false;
                }),
              ),
              for (final cat in MomentCategory.values)
                _Chip(
                  key: ValueKey('pango-moments-filter-${cat.key}'),
                  label: '${cat.label} (${momentCount(widget.moments, cat)})',
                  color: cat.color,
                  selected: _filter == cat,
                  onTap: () => setState(() {
                    _filter = _filter == cat ? null : cat;
                    _expanded = false;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                _filter == null
                    ? 'No timestamped comms moments detected yet.'
                    : 'No ${_filter!.label} moments detected in this match.',
                style: muted,
              ),
            )
          else ...[
            for (final m in visible)
              MomentRow(
                moment: m,
                selected: m.id == _selectedId,
                onTap: widget.onSeek == null
                    ? null
                    : () {
                        setState(() => _selectedId = m.id);
                        widget.onSeek!(m.vodMs);
                      },
              ),
            if (shown.length > _collapsedRows)
              TextButton(
                key: const ValueKey('pango-moments-more'),
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded
                    ? 'Show fewer'
                    : 'Show all ${shown.length} timestamps'),
              ),
          ],
        ],
      ),
    );
  }
}

class _MomentTile extends StatelessWidget {
  const _MomentTile({
    required this.category,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final MomentCategory category;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final color = category.color;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('pango-moments-tile-${category.key}'),
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.18)
                : theme.secondary.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? color : color.withValues(alpha: 0.25),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(category.icon, size: 14, color: color),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: theme.mutedForeground),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '$count',
                key: ValueKey('pango-moments-count-${category.key}'),
                style: TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w600, color: color),
              ),
              Text(
                count == 1 ? '1 timestamp' : '$count timestamps',
                style: TextStyle(fontSize: 11, color: theme.mutedForeground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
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
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: theme.foreground,
          ),
        ),
      ),
    );
  }
}

/// One clickable timestamp row: R#, VOD clock, round clock, speaker, pill, quote.
class MomentRow extends StatelessWidget {
  const MomentRow({
    super.key,
    required this.moment,
    this.selected = false,
    this.onTap,
  });

  final CommsMoment moment;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const theme = Settings.tacticalVioletTheme;
    final m = moment;
    final color = m.category.color;
    final clock = m.roundClockMs == null
        ? null
        : formatRoundClock(m.roundClockMs!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('pango-moment-row-${m.id}'),
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.12) : null,
              borderRadius: BorderRadius.circular(6),
              border: Border(
                left: BorderSide(color: color, width: 3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.secondary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    m.roundNumber == null ? '—' : 'R${m.roundNumber}',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: theme.foreground),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 78,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatVodClock(m.vodMs),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.foreground,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (clock != null)
                        Text('clock $clock',
                            style: TextStyle(
                                fontSize: 10, color: theme.mutedForeground)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (m.speaker != null && m.speaker!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: theme.secondary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(m.speaker!,
                                  style: TextStyle(
                                      fontSize: 11, color: theme.foreground)),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              m.pill,
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: color),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '"${m.quote}"',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: theme.foreground),
                      ),
                    ],
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.play_circle_outline_rounded,
                      size: 16, color: theme.mutedForeground),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
