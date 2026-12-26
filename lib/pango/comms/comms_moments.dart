// Icarus Pango addition — Apache-2.0
//
// Timestamped comms moments in five coach categories: Positions, Abilities,
// Macro, Mid-Round and Trade Sync. Positions and abilities come from the
// same word scan as the "What we said" counts (comms_focus.dart); macro,
// mid-round and trade sync come from the structured call types
// (comms_structure.dart). One moment per transcript line per category, so
// saved VODs get the same timestamps without re-analysis.

import 'package:flutter/material.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/comms/comms_focus.dart';
import 'package:pango/pango/comms/comms_structure.dart';
import 'package:pango/pango/model/analysis.dart';

enum MomentCategory {
  positions('positions', 'Positions'),
  abilities('abilities', 'Abilities'),
  macro('macro', 'Macro'),
  midRound('mid_round', 'Mid-Round'),
  tradeSync('trade_sync', 'Trade Sync');

  const MomentCategory(this.key, this.label);
  final String key;
  final String label;

  Color get color => switch (this) {
        MomentCategory.positions => Settings.allyInk,
        MomentCategory.abilities => const Color(0xFFFFB020),
        MomentCategory.macro => const Color(0xFFA78BFA),
        MomentCategory.midRound => const Color(0xFFF97316),
        MomentCategory.tradeSync => const Color(0xFF2DD4BF),
      };

  IconData get icon => switch (this) {
        MomentCategory.positions => Icons.place_outlined,
        MomentCategory.abilities => Icons.bolt_outlined,
        MomentCategory.macro => Icons.route_outlined,
        MomentCategory.midRound => Icons.alt_route_rounded,
        MomentCategory.tradeSync => Icons.swap_horiz_rounded,
      };
}

class CommsMoment {
  const CommsMoment({
    required this.category,
    required this.subtype,
    required this.labels,
    required this.roundIndex,
    required this.roundNumber,
    required this.vodMs,
    required this.roundClockMs,
    required this.speaker,
    required this.quote,
    required this.segmentId,
  });

  final MomentCategory category;

  /// Short uppercase tag, e.g. "PLAN", "PIVOT B", "SWING".
  final String subtype;
  final List<String> labels;
  final int? roundIndex;
  final int? roundNumber;
  final int vodMs;
  final int? roundClockMs;
  final String? speaker;
  final String quote;
  final String segmentId;

  /// "MACRO · PLAN", "POSITION · HEAVEN".
  String get pill {
    final cat = switch (category) {
      MomentCategory.positions => 'POSITION',
      MomentCategory.abilities => 'ABILITY',
      _ => category.label.toUpperCase(),
    };
    if (category == MomentCategory.positions) {
      return labels.isEmpty ? cat : '$cat · ${labels.join(', ').toUpperCase()}';
    }
    return subtype.isEmpty ? cat : '$cat · $subtype';
  }

  String get id => '${category.key}:$segmentId';
}

String formatVodClock(int ms) {
  final total = ms ~/ 1000;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

final _macroTempoRe = RegExp(
  r"\b(eco(?:\s+round)?|force(?:\s+buy)?|full\s+buy|half\s+buy|save\s+round|"
  r"buy\s+(?:up|round|rifles|ops?)|slow\s+round|play\s+slow|fast\s+round|"
  r"play\s+fast|play\s+for\s+picks?|play\s+time|anti[-\s]?eco|bonus\s+round|"
  r"default|spread\s+out|map\s+control|let'?s\s+go\s+[abc]|we\s+go\s+[abc]|"
  r"plan\s+is|this\s+round\s+we|setup|set\s+up)\b",
  caseSensitive: false,
);

final _tradeWordRe = RegExp(
  r"\b(swing(?:ing)?|peek(?:ing)?\s+(?:with|off)\s+me|double\s+peek|bait(?:ing)?|"
  r"cross\s*fire|play\s+off\s+me|refrag|trade(?:\s+me|\s+him|\s+her|\s+them)?|"
  r"i'?ll\s+trade|with\s+you|hold\s+(?:my\s+)?cross|on\s+my\s+contact|"
  r"go\s+on\s+(?:my\s+)?flash|swing\s+off|off\s+my\s+(?:flash|contact|peek)|"
  r"3\s*2\s*1|three\s+two\s+one|play\s+together|play\s+numbers)\b",
  caseSensitive: false,
);

String _tradeSubtype(String text) {
  final t = text.toLowerCase();
  if (t.contains('refrag')) return 'REFRAG';
  if (t.contains('trade')) return 'TRADE';
  if (t.contains('swing')) return 'SWING';
  if (t.contains('crossfire') || t.contains('cross fire') || t.contains('cross')) {
    return 'CROSSFIRE';
  }
  if (t.contains('bait')) return 'BAIT';
  if (t.contains('peek')) return 'PEEK';
  if (t.contains('flash')) return 'OFF FLASH';
  return 'SYNC';
}

String _macroSubtype(StructuredUtterance u) {
  final t = u.text.toLowerCase();
  if (RegExp(r'\b(eco|force|full\s+buy|half\s+buy|buy)\b').hasMatch(t)) {
    return 'BUY';
  }
  if (u.action != null) {
    final base = u.action!.replaceAll('_', ' ').toUpperCase();
    return u.targetSite == null ? base : '$base ${u.targetSite}';
  }
  if (u.phase == CommsPhase.preRound) return 'PLAN';
  return 'TEMPO';
}

String _midSubtype(StructuredUtterance u, MidRoundCall? call) {
  if (call != null) return call.actionLabel;
  if (u.action == null) return 'CALL';
  final base = u.action!.replaceAll('_', ' ').toUpperCase();
  return u.targetSite == null ? base : '$base ${u.targetSite}';
}

/// All timestamped moments of a match, sorted by VOD time.
List<CommsMoment> extractCommsMoments({
  required List<AnalysisRound> rounds,
  required List<TranscriptSegment> segments,
  required String mapName,
  MatchCommsStructure? structure,
}) {
  final st = structure ??
      analyzeMatchCommsStructure(rounds: rounds, segments: segments);
  final roundByIndex = {for (final r in rounds) r.index: r};
  final segById = {for (final s in segments) s.id: s};

  final hits = countFocus(
    [for (final s in segments) FocusLineIn.fromSegment(s)],
    FocusLexicon.forMap(mapName),
  );
  final focusBySegment = <String, Map<FocusKind, List<String>>>{};
  for (final h in hits) {
    final byKind = focusBySegment.putIfAbsent(h.segmentId, () => {});
    final list = byKind.putIfAbsent(h.kind, () => []);
    if (!list.contains(h.label)) list.add(h.label);
  }

  int? clockOf(TranscriptSegment s) {
    final r = s.round == null ? null : roundByIndex[s.round];
    if (r == null) return null;
    final barrier = r.vodBuyEndMs ?? (r.vodStartMs + 30000);
    return s.vodStartMs - barrier;
  }

  int? numberOf(int? roundIndex) {
    if (roundIndex == null) return null;
    return roundByIndex[roundIndex]?.number ?? roundIndex + 1;
  }

  final out = <CommsMoment>[];
  final seen = <String>{};

  void add(
    MomentCategory category,
    TranscriptSegment s,
    String subtype,
    List<String> labels,
  ) {
    final key = '${category.key}:${s.id}';
    if (!seen.add(key)) return;
    out.add(CommsMoment(
      category: category,
      subtype: subtype,
      labels: labels,
      roundIndex: s.round,
      roundNumber: numberOf(s.round),
      vodMs: s.vodStartMs,
      roundClockMs: clockOf(s),
      speaker: s.speaker,
      quote: s.text,
      segmentId: s.id,
    ));
  }

  // Positions & abilities: the same hits the focus counts use.
  for (final s in segments) {
    final byKind = focusBySegment[s.id];
    if (byKind == null) continue;
    final pos = byKind[FocusKind.position];
    if (pos != null && pos.isNotEmpty) {
      add(MomentCategory.positions, s, pos.first.toUpperCase(), pos);
    }
    final ab = byKind[FocusKind.ability];
    if (ab != null && ab.isNotEmpty) {
      add(MomentCategory.abilities, s, ab.join(' / ').toUpperCase(), ab);
    }
  }

  final midBySegment = {for (final c in st.allMidRoundCalls) c.segmentId: c};

  // Structured lines: macro, mid-round, trade sync.
  final structured = <StructuredUtterance>[
    for (final r in st.rounds) ...r.utterances,
  ];
  final structuredIds = {for (final u in structured) u.segmentId};
  for (final u in structured) {
    final s = segById[u.segmentId];
    if (s == null) continue;
    final play = focusBySegment[s.id]?[FocusKind.play] ?? const <String>[];
    final text = u.text;

    final isMid =
        u.callType == CallType.midRoundCall || midBySegment.containsKey(s.id);
    if (isMid) {
      add(MomentCategory.midRound, s, _midSubtype(u, midBySegment[s.id]),
          const []);
    }

    final isMacro = u.callType == CallType.stratCall ||
        (u.phase == CommsPhase.preRound &&
            u.callType != CallType.clutterTilt &&
            u.callType != CallType.acknowledgement &&
            u.callType != CallType.hypeMorale &&
            (play.isNotEmpty ||
                u.action != null ||
                _macroTempoRe.hasMatch(text)));
    if (isMacro && !isMid) {
      add(MomentCategory.macro, s, _macroSubtype(u), play);
    }

    // trade_micro is also the classifier's fallback bucket, so a trade sync
    // moment needs an actual trade / swing / peek-together cue.
    final isTrade = u.callType != CallType.clutterTilt &&
        u.callType != CallType.hypeMorale &&
        _tradeWordRe.hasMatch(text);
    if (isTrade && !isMid) {
      add(MomentCategory.tradeSync, s, _tradeSubtype(text), const []);
    }
  }

  // Lines outside any round (between rounds) can still be plays.
  for (final s in segments) {
    if (structuredIds.contains(s.id)) continue;
    final play = focusBySegment[s.id]?[FocusKind.play];
    if (play != null && play.isNotEmpty) {
      add(MomentCategory.macro, s, 'PLAN', play);
    }
  }

  out.sort((a, b) {
    final byTime = a.vodMs.compareTo(b.vodMs);
    if (byTime != 0) return byTime;
    return a.category.index.compareTo(b.category.index);
  });
  return out;
}

int momentCount(List<CommsMoment> moments, MomentCategory category) =>
    moments.where((m) => m.category == category).length;
