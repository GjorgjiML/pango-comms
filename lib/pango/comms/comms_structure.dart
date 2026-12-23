// Icarus Pango addition — Apache-2.0
//
// Pro-Valorant comms structure analyzer in Dart: mirrors the sidecar's
// comms_structure.py so BOTH freshly analyzed (comms-3) and previously saved
// VODs immediately get structured round timelines, mid-round strat-calling
// detection, 4-part call structure (Trigger -> Call -> Alignment -> Outcome),
// speaker roles, win-rate correlation, and team coaching scorecards.

import 'package:flutter/material.dart';
import 'package:pango/const/settings.dart';
import 'package:pango/pango/model/analysis.dart';

enum CommsPhase {
  preRound('pre_round', 'Pre-Round'),
  earlyDefault('early_default', 'Early Default'),
  midRound('mid_round', 'Mid-Round'),
  execute('execute', 'Execute'),
  postPlant('post_plant', 'Post-Plant'),
  retake('retake', 'Retake'),
  clutch('clutch', 'Clutch');

  const CommsPhase(this.key, this.label);
  final String key;
  final String label;

  Color get color => switch (this) {
        CommsPhase.preRound => const Color(0xFF7C5CFF),
        CommsPhase.earlyDefault => const Color(0xFF38BDF8),
        CommsPhase.midRound => const Color(0xFFF59E0B),
        CommsPhase.execute => const Color(0xFFEF4444),
        CommsPhase.postPlant => const Color(0xFF10B981),
        CommsPhase.retake => const Color(0xFFF97316),
        CommsPhase.clutch => const Color(0xFFEC4899),
      };
}

enum CallType {
  stratCall('strat_call', 'Pre-Round Plan'),
  midRoundCall('mid_round_call', 'Mid-Round Strat'),
  infoCallout('info_callout', 'Info'),
  utilSync('util_sync', 'Util Sync'),
  tradeMicro('trade_micro', 'Trade / Micro'),
  acknowledgement('acknowledgement', 'Ack'),
  hypeMorale('hype_morale', 'Morale'),
  clutterTilt('clutter_tilt', 'Clutter / Tilt');

  const CallType(this.key, this.label);
  final String key;
  final String label;

  Color get color => switch (this) {
        CallType.stratCall => const Color(0xFFA78BFA),
        CallType.midRoundCall => const Color(0xFFFFB020),
        CallType.infoCallout => const Color(0xFF38BDF8),
        CallType.utilSync => const Color(0xFF2DD4BF),
        CallType.tradeMicro => const Color(0xFF34D399),
        CallType.acknowledgement => const Color(0xFF94A3B8),
        CallType.hypeMorale => const Color(0xFF60A5FA),
        CallType.clutterTilt => Settings.enemyInk,
      };
}

class StructuredUtterance {
  const StructuredUtterance({
    required this.segmentId,
    required this.line,
    required this.roundIndex,
    required this.vodMs,
    required this.endMs,
    required this.roundClockMs,
    required this.speaker,
    required this.text,
    required this.phase,
    required this.callType,
    required this.action,
    required this.targetSite,
    required this.overlap,
  });

  final String segmentId;
  final int line;
  final int roundIndex;
  final int vodMs;
  final int endMs;
  final int roundClockMs;
  final String? speaker;
  final String text;
  final CommsPhase phase;
  final CallType callType;
  final String? action;
  final String? targetSite;
  final bool overlap;

  int get durationMs => (endMs - vodMs).clamp(0, 600000);
}

class CallTrigger {
  const CallTrigger({
    required this.hasTrigger,
    this.quote,
    this.speaker,
    this.vodMs,
    this.leadMs,
  });

  final bool hasTrigger;
  final String? quote;
  final String? speaker;
  final int? vodMs;
  final int? leadMs;
}

class CallAlignment {
  const CallAlignment({
    required this.acknowledged,
    required this.ackSpeakers,
    required this.utilSynced,
    required this.conflictingCall,
    this.conflictSpeaker,
    this.conflictQuote,
  });

  final bool acknowledged;
  final List<String> ackSpeakers;
  final bool utilSynced;
  final bool conflictingCall;
  final String? conflictSpeaker;
  final String? conflictQuote;
}

class MidRoundCall {
  const MidRoundCall({
    required this.id,
    required this.roundIndex,
    required this.roundNumber,
    required this.segmentId,
    required this.line,
    required this.vodMs,
    required this.roundClockMs,
    required this.phase,
    required this.caller,
    required this.quote,
    required this.action,
    required this.targetSite,
    required this.trigger,
    required this.alignment,
    required this.lateCall,
    required this.conciseness,
    required this.structureScore,
    required this.roundWon,
  });

  final String id;
  final int roundIndex;
  final int roundNumber;
  final String segmentId;
  final int line;
  final int vodMs;
  final int roundClockMs;
  final CommsPhase phase;
  final String? caller;
  final String quote;
  final String action;
  final String? targetSite;
  final CallTrigger trigger;
  final CallAlignment alignment;
  final bool lateCall;
  final int conciseness;
  final int structureScore;
  final bool? roundWon;

  String get actionLabel {
    final base = action.replaceAll('_', ' ').toUpperCase();
    return targetSite == null ? base : '$base $targetSite';
  }
}

class SilenceSpan {
  const SilenceSpan({
    required this.startVodMs,
    required this.endVodMs,
    required this.startClockMs,
    required this.endClockMs,
    required this.phase,
  });

  final int startVodMs;
  final int endVodMs;
  final int startClockMs;
  final int endClockMs;
  final CommsPhase phase;

  int get durationMs => (endVodMs - startVodMs).clamp(0, 600000);
}

class StructureFlag {
  const StructureFlag({
    required this.type,
    required this.roundIndex,
    required this.roundNumber,
    required this.vodMs,
    required this.detail,
  });

  final String type;
  final int roundIndex;
  final int roundNumber;
  final int vodMs;
  final String detail;
}

class RoundStructure {
  const RoundStructure({
    required this.roundIndex,
    required this.roundNumber,
    required this.barrierMs,
    required this.startMs,
    required this.endMs,
    required this.preRoundPlan,
    required this.structureScore,
    required this.overlapCount,
    required this.silences,
    required this.midRoundCalls,
    required this.flags,
    required this.utterances,
    required this.phaseCounts,
    required this.callTypeCounts,
  });

  final int roundIndex;
  final int roundNumber;
  final int barrierMs;
  final int startMs;
  final int endMs;
  final bool preRoundPlan;
  final int structureScore;
  final int overlapCount;
  final List<SilenceSpan> silences;
  final List<MidRoundCall> midRoundCalls;
  final List<StructureFlag> flags;
  final List<StructuredUtterance> utterances;
  final Map<CommsPhase, int> phaseCounts;
  final Map<CallType, int> callTypeCounts;
}

class TeamScorecard {
  const TeamScorecard({
    required this.grade,
    required this.overall,
    required this.macroStructure,
    required this.midRoundAdaptation,
    required this.clarityConciseness,
    required this.utilTradeSync,
    required this.clutchDiscipline,
  });

  final String grade;
  final int overall;
  final int macroStructure;
  final int midRoundAdaptation;
  final int clarityConciseness;
  final int utilTradeSync;
  final int clutchDiscipline;
}

class CallerStat {
  const CallerStat({
    required this.speaker,
    required this.calls,
    required this.avgStructure,
    required this.ackRate,
  });

  final String speaker;
  final int calls;
  final int avgStructure;
  final int ackRate;
}

class MidRoundStats {
  const MidRoundStats({
    required this.totalCalls,
    required this.roundsWithCall,
    required this.callsPerRound,
    required this.ackRate,
    required this.utilSyncRate,
    required this.triggerRate,
    required this.lateCallCount,
    required this.conflictCount,
    required this.winRateWithCall,
    required this.winRateWithoutCall,
    required this.roundsWonWithCall,
    required this.roundsTotalWithCall,
    required this.roundsWonWithoutCall,
    required this.roundsTotalWithoutCall,
    required this.callers,
  });

  final int totalCalls;
  final int roundsWithCall;
  final double callsPerRound;
  final int? ackRate;
  final int? utilSyncRate;
  final int? triggerRate;
  final int lateCallCount;
  final int conflictCount;
  final int? winRateWithCall;
  final int? winRateWithoutCall;
  final int roundsWonWithCall;
  final int roundsTotalWithCall;
  final int roundsWonWithoutCall;
  final int roundsTotalWithoutCall;
  final List<CallerStat> callers;
}

class PhaseStat {
  const PhaseStat({
    required this.phase,
    required this.utterances,
    required this.talkSeconds,
    required this.overlaps,
    required this.clutterCount,
    required this.midRoundCalls,
  });

  final CommsPhase phase;
  final int utterances;
  final double talkSeconds;
  final int overlaps;
  final int clutterCount;
  final int midRoundCalls;
}

class SpeakerStructureStat {
  const SpeakerStructureStat({
    required this.speaker,
    required this.role,
    required this.talkSeconds,
    required this.sharePct,
    required this.lines,
    required this.overlaps,
    required this.midRoundCalls,
    required this.callTypes,
  });

  final String speaker;
  final String role;
  final double talkSeconds;
  final int sharePct;
  final int lines;
  final int overlaps;
  final int midRoundCalls;
  final Map<CallType, int> callTypes;
}

class CoachingFix {
  const CoachingFix({
    required this.type,
    required this.count,
    required this.title,
    required this.action,
    this.exampleRound,
    this.exampleVodMs,
    this.exampleDetail,
  });

  final String type;
  final int count;
  final String title;
  final String action;
  final int? exampleRound;
  final int? exampleVodMs;
  final String? exampleDetail;
}

class MatchCommsStructure {
  const MatchCommsStructure({
    required this.rounds,
    required this.byRoundIndex,
    required this.bySegmentId,
    required this.allMidRoundCalls,
    required this.scorecard,
    required this.midRoundStats,
    required this.phaseBreakdown,
    required this.speakerBreakdown,
    required this.topFixes,
  });

  final List<RoundStructure> rounds;
  final Map<int, RoundStructure> byRoundIndex;
  final Map<String, StructuredUtterance> bySegmentId;
  final List<MidRoundCall> allMidRoundCalls;
  final TeamScorecard scorecard;
  final MidRoundStats midRoundStats;
  final List<PhaseStat> phaseBreakdown;
  final List<SpeakerStructureStat> speakerBreakdown;
  final List<CoachingFix> topFixes;
}

// ---------------------------------------------------------------------------
// Deterministic Pro-Valorant Classifier & Rollup
// ---------------------------------------------------------------------------

const _assumedBuyMs = 30000;
const _earlyDefaultEndMs = 22000;
const _triggerWindowMs = 12000;
const _alignWindowMs = 8000;
const _conflictWindowMs = 10000;
const _lateCallRemainingMs = 25000;
const _overlapMinMs = 250;
const _silenceMinMs = 15000;

final _siteRe = RegExp(
  r'\b(a\s*site|b\s*site|c\s*site|site\s*[abc]|on\s+[abc]|go\s+[abc]|hit\s+[abc]|'
  r'split\s+[abc]|pivot\s+(?:to\s+)?[abc]|rotate\s+(?:to\s+)?[abc]|fake\s+[abc]|'
  r'stack\s+[abc]|retake\s+[abc]|push\s+[abc]|exec\s+[abc]|execute\s+[abc]|'
  r'flood\s+[abc]|rush\s+[abc]|end\s+[abc]|plant\s+[abc]|mid(?:dle)?)\b',
  caseSensitive: false,
);

final _actionPatterns = <(String, RegExp)>[
  ('pivot', RegExp(r"\b(pivot|switch\s+(?:to\s+)?[abc]|cancel|abort|back\s+off|go\s+other\s+site|flip\s+(?:to\s+)?[abc]|let'?s\s+go\s+[abc]\s+instead|actually\s+(?:go|hit)\s+[abc])\b", caseSensitive: false)),
  ('fake', RegExp(r'\b(fake\s+[abc]?|make\s+noise|sell\s+the\s+fake|presence\s+[abc]|show\s+presence)\b', caseSensitive: false)),
  ('split', RegExp(r'\b(split\s+[abc]?|[abc]\s+split|mid\s+to\s+[abc]|pinch\s+[abc]?|wrap\s+[abc]?)\b', caseSensitive: false)),
  ('execute', RegExp(r"\b(exec(?:ute)?|hit\s+[abc]|explode|full\s+send|burst\s+(?:out|in)|flood\s+[abc]?|rush\s+[abc]|go\s+now|let'?s\s+hit|take\s+site|fast\s+[abc]|crunch\s+[abc]?)\b", caseSensitive: false)),
  ('rotate', RegExp(r'\b(rotat(?:e|ing)|full\s+rotate|fast\s+rotate|leave\s+[abc]|come\s+[abc]|everyone\s+[abc]|all\s+[abc]|walk\s+(?:to\s+)?[abc]|head\s+(?:to\s+)?[abc])\b', caseSensitive: false)),
  ('regroup', RegExp(r'\b(regroup|group\s+up|reset\s+(?:mid|default|up)?|wait\s+for\s+me|play\s+together|five\s+man|5\s+man|slow\s+down|chill|walk\s+it\s+back)\b', caseSensitive: false)),
  ('contact', RegExp(r'\b(contact\s+[abc]?|silent\s+walk|walk\s+up|dry\s+walk|no\s+util|quiet\s+(?:walk|push)|shift\s+walk)\b', caseSensitive: false)),
  ('save', RegExp(r"\b(save(?:\s+guns?|\s+it)?|exit\s+frags?|don'?t\s+peek\s+save|just\s+save|let\s+it\s+blow)\b", caseSensitive: false)),
  ('lurk', RegExp(r'\b(lurk(?:ing)?|cut\s+noise|catch\s+rotat|flank(?:ing)?|hold\s+flank|backstab|timing\s+on)\b', caseSensitive: false)),
  ('retake', RegExp(r'\b(play\s+retake|full\s+retake|retake\s+together|flood\s+retake|give\s+site|play\s+for\s+retake)\b', caseSensitive: false)),
  ('stack', RegExp(r'\b(stack\s+[abc]|gamble\s+[abc]|four\s+stack|4\s+stack|three\s+stack|3\s+stack|heavy\s+[abc])\b', caseSensitive: false)),
  ('default', RegExp(r'\b(default|play\s+default|spread\s+out|take\s+map\s+control|fight\s+mid|take\s+mid|take\s+[abc]\s+main|orb\s+play|play\s+picks)\b', caseSensitive: false)),
];

final _utilRe = RegExp(
  r'\b(flash(?:ing|ed)?|smok(?:e|es|ed|ing)|stun(?:ning|ned)?|moll(?:y|ies)|wall(?:ing)?|ult(?:ing|imate)?|'
  r'blind(?:ing)?|dart|recon|dog(?:ging)?|drone|prowler|haunt|seize|paranoia|leer|dizzy|thrash|wingman|'
  r'cage|trap|trip|turret|alarmbot|nanoswarm|swarm|satchel|nade|paint\s+shells|boombot|tp|teleport|'
  r'one\s+way|pop\s+flash|combo|utility|util|slow\s+orb|heal|orbital|lockdown|showstopper|blade\s+storm|'
  r'rolling\s+thunder|nightfall|cosmic\s+divide|aftershock|fault\s+line|zero\s+point)\b',
  caseSensitive: false,
);

final _tradeRe = RegExp(
  r"\b(swing(?:ing)?|peek\s+with\s+me|double\s+peek|bait(?:ing)?|crossfire|cross\s+fire|play\s+off\s+me|"
  r"refrag|trade\s+me|i'?ll\s+trade|with\s+you|hold\s+(?:my\s+)?cross|jiggle|shoulder\s+peek|"
  r"peek\s+off|on\s+my\s+contact|3\s*2\s*1|three\s+two\s+one|go\s+on\s+flash|swing\s+off|"
  r"play\s+time|play\s+numbers|don'?t\s+peek|hold\s+angle|tap\s+bomb|stick(?:ing)?\s+(?:it|bomb|defuse)|half(?:ed)?)\b",
  caseSensitive: false,
);

final _infoRe = RegExp(
  r'\b(one|two|three|four|five|\d)\s+(?:[abc]|mid|main|heaven|hell|short|long|ramp|elbow|ct|spawn|site|tree|'
  r'garden|link|market|garage|window|hookah|lamps|showers|baths|screens|rafters|cat|tiles|dish|arcade|tower|'
  r'ropes|vent|sewer|boba|boathouse|logs|backsite|default|dice|gen|generator|close|deep|pushing|rushing)|'
  r'\b(lit\s+\d+|tagged\s+\d+|dinked|one\s+shot|1\s+hp|low\s+hp|half\s+hp|spotted|heard|footsteps|'
  r'noise\s+[abc]?|spike\s+(?:down|dropped|spotted)|bomb\s+(?:down|dropped|spotted)|'
  r'last\s+(?:one|player|guy)|flanking|behind\s+us|ct\s+spawn|heaven|hell|elbow|market|garden|showers|'
  r'hookah|lamps|short|long|main|site|mid|catwalk|rafters|screens|baths|garage|window|ropes|vents?|link)\b',
  caseSensitive: false,
);

final _ackRe = RegExp(
  r"^\s*(?:yeah+|yep+|yes|copy|bet|ok(?:ay)?|k|got\s+it|on\s+it|roger|sure|alright|aight|coming|"
  r"i'?m\s+(?:coming|rotating|flashing|smoking|with\s+you|ready|here)|flashing|smoking|stunning|"
  r"ready|say\s+less|for\s+sure|sounds\s+good|let'?s\s+do\s+it|agreed|down)\b",
  caseSensitive: false,
);

final _hypeRe = RegExp(
  r"\b(nice(?:\s+try|\s+shot|\s+job|\s+one|\s+clutch)?|nt|good\s+(?:job|shit|stuff|try|round|comms?)|"
  r"wp|well\s+played|let'?s\s+go+|huge|insane|clean|we'?re\s+good|all\s+good|winnable|shake\s+it\s+off|"
  r"next\s+round|reset\s+mental|no\s+worries|my\s+bad|mb)\b",
  caseSensitive: false,
);

final _clutterRe = RegExp(
  r"\b(what\s+are\s+you\s+doing|why\s+(?:did|didn'?t|would)\s+you|so\s+bad|uninstall|trash|dog\s*shit|"
  r"idiot|stupid|wtf|what\s+the\s+fuck|how\s+did\s+(?:he|she|they|that)|bro\s+what|oh\s+my\s+god|"
  r"omg|are\s+you\s+kidding|shut\s+up|stop\s+talking|quiet\s+please|i\s+can'?t\s+hear|"
  r"right\s+there|over\s+there|he'?s\s+there|they'?re\s+there|no\s+way\s+bro)\b",
  caseSensitive: false,
);

final _clutchCueRe = RegExp(
  r'\b(clutch|1\s*v\s*[1-5]|one\s+v\s+(?:one|two|three|four|five)|last\s+player\s+standing)\b',
  caseSensitive: false,
);

String? _extractSite(String text) {
  final m = _siteRe.firstMatch(text);
  if (m == null) return null;
  final raw = m.group(0)!.toLowerCase();
  if (raw.contains('mid')) return 'Mid';
  for (final letter in const ['a', 'b', 'c']) {
    if (RegExp('\\b$letter\\b').hasMatch(raw)) return letter.toUpperCase();
  }
  return null;
}

String? _detectAction(String text) {
  for (final (action, pat) in _actionPatterns) {
    if (pat.hasMatch(text)) return action;
  }
  return null;
}

CommsPhase _classifyPhase({
  required int clockMs,
  required int startMs,
  required AnalysisRound round,
  required String text,
  required String? action,
}) {
  if (clockMs < 0) return CommsPhase.preRound;
  if (_clutchCueRe.hasMatch(text)) return CommsPhase.clutch;
  final endMs = round.vodEndMs;
  if (action == 'execute') return CommsPhase.execute;
  if (clockMs < _earlyDefaultEndMs) return CommsPhase.earlyDefault;
  final lower = text.toLowerCase();
  final postPlantCue = lower.contains('plant') ||
      lower.contains('defus') ||
      lower.contains('stick') ||
      lower.contains('half') ||
      lower.contains('play time') ||
      lower.contains('retake');
  if (endMs - startMs <= 14000 && (postPlantCue || action == 'save')) {
    return CommsPhase.clutch;
  }
  if (postPlantCue || (endMs - startMs <= 24000 && clockMs >= 35000)) {
    return round.side == RoundSide.defense
        ? CommsPhase.retake
        : CommsPhase.postPlant;
  }
  return CommsPhase.midRound;
}

int _concisenessScore(String text) {
  final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  if (words <= 2) return 60;
  if (words <= 12) return 100;
  if (words <= 18) return 82;
  if (words <= 25) return 62;
  return 40;
}

String _gradeFor(int score) {
  if (score >= 90) return 'S';
  if (score >= 82) return 'A';
  if (score >= 74) return 'B+';
  if (score >= 66) return 'B';
  if (score >= 58) return 'C+';
  if (score >= 50) return 'C';
  if (score >= 40) return 'D';
  return 'F';
}

int? _pct(int num, int den) => den > 0 ? (100 * num / den).round() : null;

String formatRoundClock(int clockMs) {
  final sign = clockMs < 0 ? '-' : '';
  final sec = (clockMs.abs() / 1000).floor();
  final m = sec ~/ 60;
  final s = sec % 60;
  return '$sign$m:${s.toString().padLeft(2, '0')}';
}

String _speakerRole(SpeakerStructureStat row, String? topCaller) {
  final stratCount = row.callTypes[CallType.stratCall] ?? 0;
  final utilCount = row.callTypes[CallType.utilSync] ?? 0;
  final infoCount = row.callTypes[CallType.infoCallout] ?? 0;
  if (row.speaker == topCaller && (row.midRoundCalls + stratCount) >= 2) {
    return 'Primary IGL';
  }
  if (row.midRoundCalls >= 2) return 'Secondary Caller';
  if (utilCount >= 3) return 'Util Coordinator';
  if (infoCount >= 3 && infoCount >= (row.lines * 0.45)) return 'Info Anchor';
  if (row.sharePct < 10) return 'Quiet';
  return 'Support Comms';
}

/// Analyze a full match's comms structure deterministically from rounds & transcript segments.
MatchCommsStructure analyzeMatchCommsStructure({
  required List<AnalysisRound> rounds,
  required List<TranscriptSegment> segments,
}) {
  final segsByRound = <int, List<TranscriptSegment>>{};
  for (final s in segments) {
    final r = s.round;
    if (r != null) {
      segsByRound.putIfAbsent(r, () => []).add(s);
    }
  }

  final roundStructures = <RoundStructure>[];
  final byRoundIndex = <int, RoundStructure>{};
  final bySegmentId = <String, StructuredUtterance>{};
  final allCalls = <MidRoundCall>[];

  final phaseUtts = {for (final p in CommsPhase.values) p: 0};
  final phaseTalkMs = {for (final p in CommsPhase.values) p: 0};
  final phaseOverlaps = {for (final p in CommsPhase.values) p: 0};
  final phaseClutter = {for (final p in CommsPhase.values) p: 0};
  final phaseMidCalls = {for (final p in CommsPhase.values) p: 0};

  final speakerTalkMs = <String, int>{};
  final speakerLines = <String, int>{};
  final speakerOverlaps = <String, int>{};
  final speakerMidCalls = <String, int>{};
  final speakerCallTypes = <String, Map<CallType, int>>{};

  var totalTalkMs = 0;
  var totalUtts = 0;
  var totalOverlaps = 0;
  var totalClutter = 0;
  var clutchUtts = 0;
  var clutchBad = 0;

  var wonWithCall = 0;
  var totWithCall = 0;
  var wonWithoutCall = 0;
  var totWithoutCall = 0;
  var prePlanRounds = 0;
  var utilRounds = 0;
  var tradeRounds = 0;

  final flagCounts = <String, int>{};
  final flagExamples = <String, StructureFlag>{};

  for (final round in rounds) {
    final segs = List<TranscriptSegment>.from(segsByRound[round.index] ?? const [])
      ..sort((a, b) => a.vodStartMs.compareTo(b.vodStartMs));
    final barrierMs = round.vodBuyEndMs ?? (round.vodStartMs + _assumedBuyMs);

    // Overlaps
    final overlapped = <int>{};
    for (var i = 0; i < segs.length; i++) {
      final cur = segs[i];
      for (var j = i - 1; j >= 0; j--) {
        final prev = segs[j];
        if (prev.vodEndMs <= cur.vodStartMs + _overlapMinMs) break;
        if (prev.speaker != null &&
            cur.speaker != null &&
            prev.speaker != cur.speaker) {
          overlapped.add(i);
          overlapped.add(j);
        }
      }
    }

    // Utterances
    final utterances = <StructuredUtterance>[];
    final phaseCounts = <CommsPhase, int>{};
    final callTypeCounts = <CallType, int>{};
    for (var i = 0; i < segs.length; i++) {
      final seg = segs[i];
      final text = seg.text.trim();
      final clockMs = seg.vodStartMs - barrierMs;
      final action = _detectAction(text);
      final site = _extractSite(text);
      final phase = _classifyPhase(
        clockMs: clockMs,
        startMs: seg.vodStartMs,
        round: round,
        text: text,
        action: action,
      );
      final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
      final isOv = overlapped.contains(i);

      final CallType callType;
      if (_clutterRe.hasMatch(text)) {
        callType = CallType.clutterTilt;
      } else if (action != null) {
        if (clockMs < 10000 &&
            const {'default', 'stack', 'execute', 'split', 'fake', 'contact', 'lurk'}
                .contains(action)) {
          callType = CallType.stratCall;
        } else if (clockMs >= 10000 ||
            const {'pivot', 'rotate', 'fake', 'split', 'regroup', 'save', 'retake'}
                .contains(action)) {
          callType = CallType.midRoundCall;
        } else {
          callType = CallType.stratCall;
        }
      } else if (_utilRe.hasMatch(text)) {
        callType = CallType.utilSync;
      } else if (_tradeRe.hasMatch(text)) {
        callType = CallType.tradeMicro;
      } else if (_infoRe.hasMatch(text)) {
        callType = CallType.infoCallout;
      } else if (words <= 7 && _ackRe.hasMatch(text)) {
        callType = CallType.acknowledgement;
      } else if (words <= 10 && _hypeRe.hasMatch(text)) {
        callType = CallType.hypeMorale;
      } else if (words <= 3 && isOv) {
        callType = CallType.clutterTilt;
      } else {
        callType = site != null
            ? CallType.infoCallout
            : (words <= 3 ? CallType.acknowledgement : CallType.tradeMicro);
      }

      final utt = StructuredUtterance(
        segmentId: seg.id,
        line: i + 1,
        roundIndex: round.index,
        vodMs: seg.vodStartMs,
        endMs: seg.vodEndMs,
        roundClockMs: clockMs,
        speaker: seg.speaker,
        text: text,
        phase: phase,
        callType: callType,
        action: action,
        targetSite: site,
        overlap: isOv,
      );
      utterances.add(utt);
      bySegmentId[seg.id] = utt;
      phaseCounts[phase] = (phaseCounts[phase] ?? 0) + 1;
      callTypeCounts[callType] = (callTypeCounts[callType] ?? 0) + 1;

      final dur = utt.durationMs;
      totalTalkMs += dur;
      totalUtts++;
      phaseUtts[phase] = (phaseUtts[phase] ?? 0) + 1;
      phaseTalkMs[phase] = (phaseTalkMs[phase] ?? 0) + dur;
      if (isOv) {
        totalOverlaps++;
        phaseOverlaps[phase] = (phaseOverlaps[phase] ?? 0) + 1;
      }
      if (callType == CallType.clutterTilt) {
        totalClutter++;
        phaseClutter[phase] = (phaseClutter[phase] ?? 0) + 1;
      }
      if (callType == CallType.midRoundCall) {
        phaseMidCalls[phase] = (phaseMidCalls[phase] ?? 0) + 1;
      }
      if (phase == CommsPhase.clutch ||
          phase == CommsPhase.postPlant ||
          phase == CommsPhase.retake) {
        clutchUtts++;
        if (isOv || callType == CallType.clutterTilt) clutchBad++;
      }

      final spk = seg.speaker ?? 'Unknown';
      speakerTalkMs[spk] = (speakerTalkMs[spk] ?? 0) + dur;
      speakerLines[spk] = (speakerLines[spk] ?? 0) + 1;
      if (isOv) speakerOverlaps[spk] = (speakerOverlaps[spk] ?? 0) + 1;
      if (callType == CallType.midRoundCall) {
        speakerMidCalls[spk] = (speakerMidCalls[spk] ?? 0) + 1;
      }
      final spkTypes = speakerCallTypes.putIfAbsent(spk, () => {});
      spkTypes[callType] = (spkTypes[callType] ?? 0) + 1;
    }

    // Mid-round strat calls & 4-part structure
    final preRoundPlan = utterances.any((u) => u.callType == CallType.stratCall);
    final roundWon = round.winner == RoundWinner.ally
        ? true
        : round.winner == RoundWinner.enemy
            ? false
            : null;
    final midCalls = <MidRoundCall>[];
    for (var i = 0; i < utterances.length; i++) {
      final u = utterances[i];
      if (u.callType != CallType.midRoundCall) continue;
      if (midCalls.isNotEmpty &&
          midCalls.last.caller == u.speaker &&
          u.vodMs - midCalls.last.vodMs < 4000) {
        continue;
      }

      var trigger = const CallTrigger(hasTrigger: false);
      for (var j = i - 1; j >= 0; j--) {
        final prev = utterances[j];
        final dt = u.vodMs - prev.vodMs;
        if (dt > _triggerWindowMs) break;
        if (prev.callType == CallType.infoCallout) {
          trigger = CallTrigger(
            hasTrigger: true,
            quote: prev.text.length > 140 ? prev.text.substring(0, 140) : prev.text,
            speaker: prev.speaker,
            vodMs: prev.vodMs,
            leadMs: dt,
          );
          break;
        }
      }

      final ackSpeakers = <String>[];
      var utilSynced = false;
      var conflicting = false;
      String? conflictSpeaker;
      String? conflictQuote;
      for (var j = i + 1; j < utterances.length; j++) {
        final nxt = utterances[j];
        final dt = nxt.vodMs - u.vodMs;
        if (dt > _conflictWindowMs) break;
        final sameSpk = nxt.speaker != null && nxt.speaker == u.speaker;
        if (!sameSpk) {
          if (nxt.callType == CallType.midRoundCall) {
            final diffSite = nxt.targetSite != null &&
                u.targetSite != null &&
                nxt.targetSite != u.targetSite;
            final diffAct =
                nxt.action != null && u.action != null && nxt.action != u.action;
            if (diffSite || diffAct) {
              conflicting = true;
              conflictSpeaker = nxt.speaker;
              conflictQuote = nxt.text.length > 140
                  ? nxt.text.substring(0, 140)
                  : nxt.text;
            }
          }
          if (dt <= _alignWindowMs) {
            if (nxt.callType == CallType.acknowledgement ||
                nxt.callType == CallType.utilSync ||
                nxt.callType == CallType.tradeMicro) {
              if (nxt.speaker != null && !ackSpeakers.contains(nxt.speaker)) {
                ackSpeakers.add(nxt.speaker!);
              }
            }
            if (nxt.callType == CallType.utilSync) utilSynced = true;
          }
        }
      }

      final acked = ackSpeakers.isNotEmpty;
      final remainingMs = (round.vodEndMs - u.vodMs).clamp(0, 600000);
      final lateCall = remainingMs < _lateCallRemainingMs &&
          !preRoundPlan &&
          midCalls.isEmpty &&
          u.action != 'save' &&
          u.action != 'retake';
      final concise = _concisenessScore(u.text);

      var score = 32;
      if (trigger.hasTrigger) score += 20;
      if (acked) score += 24;
      if (utilSynced) score += 14;
      score += ((concise - 50) * 0.2).round();
      if (conflicting) score -= 25;
      if (lateCall) score -= 15;
      score = score.clamp(0, 100);

      midCalls.add(MidRoundCall(
        id: 'r${round.index}-c${midCalls.length + 1}',
        roundIndex: round.index,
        roundNumber: round.number,
        segmentId: u.segmentId,
        line: u.line,
        vodMs: u.vodMs,
        roundClockMs: u.roundClockMs,
        phase: u.phase,
        caller: u.speaker,
        quote: u.text.length > 160 ? u.text.substring(0, 160) : u.text,
        action: u.action ?? 'mid_round',
        targetSite: u.targetSite,
        trigger: trigger,
        alignment: CallAlignment(
          acknowledged: acked,
          ackSpeakers: ackSpeakers,
          utilSynced: utilSynced,
          conflictingCall: conflicting,
          conflictSpeaker: conflictSpeaker,
          conflictQuote: conflictQuote,
        ),
        lateCall: lateCall,
        conciseness: concise,
        structureScore: score,
        roundWon: roundWon,
      ));
    }
    allCalls.addAll(midCalls);

    // Silences after barrier
    final silences = <SilenceSpan>[];
    var cursor = barrierMs;
    for (final u in utterances) {
      if (u.endMs <= barrierMs) continue;
      if (u.vodMs - cursor >= _silenceMinMs) {
        final sClock = cursor - barrierMs;
        silences.add(SilenceSpan(
          startVodMs: cursor,
          endVodMs: u.vodMs,
          startClockMs: sClock,
          endClockMs: u.vodMs - barrierMs,
          phase: _classifyPhase(
            clockMs: sClock,
            startMs: cursor,
            round: round,
            text: '',
            action: null,
          ),
        ));
      }
      if (u.endMs > cursor) cursor = u.endMs;
    }
    if (round.vodEndMs - cursor >= _silenceMinMs) {
      final sClock = cursor - barrierMs;
      silences.add(SilenceSpan(
        startVodMs: cursor,
        endVodMs: round.vodEndMs,
        startClockMs: sClock,
        endClockMs: round.vodEndMs - barrierMs,
        phase: _classifyPhase(
          clockMs: sClock,
          startMs: cursor,
          round: round,
          text: '',
          action: null,
        ),
      ));
    }

    // Flags
    final flags = <StructureFlag>[];
    void addFlag(String type, int vodMs, String detail) {
      final f = StructureFlag(
        type: type,
        roundIndex: round.index,
        roundNumber: round.number,
        vodMs: vodMs,
        detail: detail,
      );
      flags.add(f);
      flagCounts[type] = (flagCounts[type] ?? 0) + 1;
      flagExamples.putIfAbsent(type, () => f);
    }

    for (final c in midCalls) {
      if (c.alignment.conflictingCall) {
        addFlag(
          'dual_igl_conflict',
          c.vodMs,
          'Conflicting mid-round call between ${c.caller ?? 'Player'} and ${c.alignment.conflictSpeaker ?? 'Teammate'}.',
        );
      }
      if (c.lateCall) {
        addFlag(
          'late_mid_round_call',
          c.vodMs,
          'First mid-round plan called with under 25s left (${formatRoundClock(c.roundClockMs)}).',
        );
      }
      if (!c.alignment.acknowledged) {
        addFlag(
          'unacknowledged_strat',
          c.vodMs,
          'Mid-round ${c.action} call by ${c.caller ?? 'Player'} got no teammate confirmation.',
        );
      }
    }
    final ovUtts = utterances.where((u) => u.overlap).toList();
    if (ovUtts.length >= 2) {
      addFlag(
        'overlap_spike',
        ovUtts.first.vodMs,
        '${ovUtts.length} overlapping speaker turns disrupted call clarity.',
      );
    }
    for (final s in silences) {
      if (s.phase == CommsPhase.midRound && midCalls.isEmpty) {
        addFlag(
          'mid_round_silence',
          s.startVodMs,
          '${(s.durationMs / 1000).round()}s silent stretch in mid-round with no adaptation call.',
        );
        break;
      }
    }
    final clutchBadUtts = utterances
        .where((u) =>
            (u.phase == CommsPhase.clutch ||
                u.phase == CommsPhase.postPlant ||
                u.phase == CommsPhase.retake) &&
            (u.callType == CallType.clutterTilt || u.overlap))
        .toList();
    if (clutchBadUtts.length >= 2) {
      addFlag(
        'clutch_clutter',
        clutchBadUtts.first.vodMs,
        '${clutchBadUtts.length} clutter/overlap lines during late-round / post-plant.',
      );
    }

    // Round structure score
    int roundScore;
    if (utterances.isEmpty) {
      roundScore = 0;
    } else {
      var base = 52;
      if (preRoundPlan) base += 14;
      if (midCalls.isNotEmpty) {
        final avgCall = midCalls.map((c) => c.structureScore).reduce((a, b) => a + b) /
            midCalls.length;
        base += ((avgCall - 50) * 0.35).round() + 10;
      }
      if ((callTypeCounts[CallType.utilSync] ?? 0) > 0) base += 8;
      if ((callTypeCounts[CallType.tradeMicro] ?? 0) > 0) base += 6;
      if ((callTypeCounts[CallType.infoCallout] ?? 0) >= 2) base += 8;
      base -= ((callTypeCounts[CallType.clutterTilt] ?? 0) * 8).clamp(0, 24);
      base -= (ovUtts.length * 4).clamp(0, 18);
      base -= (silences.length * 7).clamp(0, 15);
      roundScore = base.clamp(0, 100);
    }

    if (preRoundPlan) prePlanRounds++;
    if ((callTypeCounts[CallType.utilSync] ?? 0) > 0) utilRounds++;
    if ((callTypeCounts[CallType.tradeMicro] ?? 0) > 0) tradeRounds++;
    if (roundWon != null) {
      if (midCalls.isNotEmpty) {
        totWithCall++;
        if (roundWon) wonWithCall++;
      } else {
        totWithoutCall++;
        if (roundWon) wonWithoutCall++;
      }
    }

    final rs = RoundStructure(
      roundIndex: round.index,
      roundNumber: round.number,
      barrierMs: barrierMs,
      startMs: round.vodStartMs,
      endMs: round.vodEndMs,
      preRoundPlan: preRoundPlan,
      structureScore: roundScore,
      overlapCount: ovUtts.length,
      silences: silences,
      midRoundCalls: midCalls,
      flags: flags,
      utterances: utterances,
      phaseCounts: phaseCounts,
      callTypeCounts: callTypeCounts,
    );
    roundStructures.add(rs);
    byRoundIndex[round.index] = rs;
  }

  final nRounds = rounds.isEmpty ? 1 : rounds.length;
  final ackCount = allCalls.where((c) => c.alignment.acknowledged).length;
  final utilSyncCount = allCalls.where((c) => c.alignment.utilSynced).length;
  final triggerCount = allCalls.where((c) => c.trigger.hasTrigger).length;
  final lateCount = allCalls.where((c) => c.lateCall).length;
  final conflictCount = allCalls.where((c) => c.alignment.conflictingCall).length;

  final byCaller = <String, List<MidRoundCall>>{};
  for (final c in allCalls) {
    byCaller.putIfAbsent(c.caller ?? 'Unknown', () => []).add(c);
  }
  final callers = [
    for (final entry in byCaller.entries)
      CallerStat(
        speaker: entry.key,
        calls: entry.value.length,
        avgStructure: (entry.value
                    .map((c) => c.structureScore)
                    .reduce((a, b) => a + b) /
                entry.value.length)
            .round(),
        ackRate: _pct(
              entry.value.where((c) => c.alignment.acknowledged).length,
              entry.value.length,
            ) ??
            0,
      ),
  ]..sort((a, b) => b.calls != a.calls
      ? b.calls.compareTo(a.calls)
      : a.speaker.compareTo(b.speaker));

  final topCaller = callers.isNotEmpty ? callers.first.speaker : null;

  final roundsWithCall = allCalls.map((c) => c.roundIndex).toSet().length;
  final macroStructure =
      ((prePlanRounds / nRounds) * 65 + (roundsWithCall / nRounds) * 35)
          .round()
          .clamp(0, 100);
  final midRoundAdaptation = allCalls.isNotEmpty
      ? (allCalls.map((c) => c.structureScore).reduce((a, b) => a + b) /
              allCalls.length)
          .round()
      : (45 - (flagCounts['mid_round_silence'] ?? 0) * 8).clamp(15, 100);
  final clutterRatio = totalClutter / (totalUtts == 0 ? 1 : totalUtts);
  final overlapRatio = totalOverlaps / (totalUtts == 0 ? 1 : totalUtts);
  final clarityConciseness =
      (92 - clutterRatio * 140 - overlapRatio * 90).round().clamp(0, 100);
  final utilTradeSync = (((utilRounds + tradeRounds) / (2 * nRounds)) * 85 +
          (utilSyncCount / (allCalls.isEmpty ? 1 : allCalls.length)) * 25)
      .round()
      .clamp(0, 100);
  final clutchDiscipline = clutchUtts > 0
      ? (95 - (clutchBad / clutchUtts) * 120).round().clamp(0, 100)
      : 75;
  final overall = (macroStructure * 0.22 +
          midRoundAdaptation * 0.26 +
          clarityConciseness * 0.20 +
          utilTradeSync * 0.16 +
          clutchDiscipline * 0.16)
      .round()
      .clamp(0, 100);

  final speakerBreakdown = <SpeakerStructureStat>[];
  final sortedSpeakers = speakerTalkMs.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final e in sortedSpeakers) {
    final spk = e.key;
    final share =
        (100 * e.value / (totalTalkMs == 0 ? 1 : totalTalkMs)).round();
    final draft = SpeakerStructureStat(
      speaker: spk,
      role: 'Support Comms',
      talkSeconds: double.parse((e.value / 1000).toStringAsFixed(1)),
      sharePct: share,
      lines: speakerLines[spk] ?? 0,
      overlaps: speakerOverlaps[spk] ?? 0,
      midRoundCalls: speakerMidCalls[spk] ?? 0,
      callTypes: speakerCallTypes[spk] ?? const {},
    );
    speakerBreakdown.add(SpeakerStructureStat(
      speaker: draft.speaker,
      role: _speakerRole(draft, topCaller),
      talkSeconds: draft.talkSeconds,
      sharePct: draft.sharePct,
      lines: draft.lines,
      overlaps: draft.overlaps,
      midRoundCalls: draft.midRoundCalls,
      callTypes: draft.callTypes,
    ));
  }

  final phaseBreakdown = [
    for (final p in CommsPhase.values)
      if ((phaseUtts[p] ?? 0) > 0)
        PhaseStat(
          phase: p,
          utterances: phaseUtts[p]!,
          talkSeconds:
              double.parse(((phaseTalkMs[p] ?? 0) / 1000).toStringAsFixed(1)),
          overlaps: phaseOverlaps[p] ?? 0,
          clutterCount: phaseClutter[p] ?? 0,
          midRoundCalls: phaseMidCalls[p] ?? 0,
        ),
  ];

  const fixCopy = <String, (String, String)>{
    'dual_igl_conflict': (
      'Resolve dual-IGL call conflicts',
      'Designate one macro voice in mid-round; teammates feed info, IGL makes the final call.',
    ),
    'unacknowledged_strat': (
      'Confirm every mid-round strat call',
      "Require a quick 'copy' or utility call ('flashing / smoking') within 3s of a pivot or exec.",
    ),
    'late_mid_round_call': (
      'Make mid-round decisions before 0:30 left',
      'Trigger the pivot or execute as soon as early default info comes in so utility lands cleanly.',
    ),
    'mid_round_silence': (
      'Eliminate silent mid-rounds',
      'After 15s of default, the IGL should state the win condition or request a specific info read.',
    ),
    'overlap_spike': (
      'Cut overlapping comms during fights',
      'Keep combat calls to 3 words (count + location + damage) and avoid talking over the IGL.',
    ),
    'clutch_clutter': (
      'Enforce dead-comms discipline in clutches',
      'Dead players give one final info call, then stay silent during post-plant and clutches.',
    ),
  };

  final sortedFlags = flagCounts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final topFixes = [
    for (final e in sortedFlags.take(4))
      if (fixCopy.containsKey(e.key))
        CoachingFix(
          type: e.key,
          count: e.value,
          title: fixCopy[e.key]!.$1,
          action: fixCopy[e.key]!.$2,
          exampleRound: flagExamples[e.key]?.roundNumber,
          exampleVodMs: flagExamples[e.key]?.vodMs,
          exampleDetail: flagExamples[e.key]?.detail,
        ),
  ];

  return MatchCommsStructure(
    rounds: roundStructures,
    byRoundIndex: byRoundIndex,
    bySegmentId: bySegmentId,
    allMidRoundCalls: allCalls,
    scorecard: TeamScorecard(
      grade: _gradeFor(overall),
      overall: overall,
      macroStructure: macroStructure,
      midRoundAdaptation: midRoundAdaptation,
      clarityConciseness: clarityConciseness,
      utilTradeSync: utilTradeSync,
      clutchDiscipline: clutchDiscipline,
    ),
    midRoundStats: MidRoundStats(
      totalCalls: allCalls.length,
      roundsWithCall: roundsWithCall,
      callsPerRound: double.parse((allCalls.length / nRounds).toStringAsFixed(2)),
      ackRate: _pct(ackCount, allCalls.length),
      utilSyncRate: _pct(utilSyncCount, allCalls.length),
      triggerRate: _pct(triggerCount, allCalls.length),
      lateCallCount: lateCount,
      conflictCount: conflictCount,
      winRateWithCall: _pct(wonWithCall, totWithCall),
      winRateWithoutCall: _pct(wonWithoutCall, totWithoutCall),
      roundsWonWithCall: wonWithCall,
      roundsTotalWithCall: totWithCall,
      roundsWonWithoutCall: wonWithoutCall,
      roundsTotalWithoutCall: totWithoutCall,
      callers: callers,
    ),
    phaseBreakdown: phaseBreakdown,
    speakerBreakdown: speakerBreakdown,
    topFixes: topFixes,
  );
}
