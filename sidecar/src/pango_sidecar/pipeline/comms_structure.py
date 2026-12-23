# Icarus Pango addition — Apache-2.0
"""Deterministic pro-Valorant comms structure analyzer: round phases, call taxonomy, mid-round strat-calling
detection, 4-part call structure (Trigger -> Call -> Alignment -> Outcome), and team coaching scorecards.

Runs locally without an LLM so every analyzed VOD immediately gets structured timelines, mid-round strat
detection, IGL/speaker balance, and win-rate correlation—and enriches the local LLM prompt when enabled.
"""

from __future__ import annotations

import re
from collections import Counter, defaultdict
from statistics import mean
from typing import Any

from . import comms_prompt as P

PHASES = (
    "pre_round",
    "early_default",
    "mid_round",
    "execute",
    "post_plant",
    "retake",
    "clutch",
)

CALL_TYPES = (
    "strat_call",
    "mid_round_call",
    "info_callout",
    "util_sync",
    "trade_micro",
    "acknowledgement",
    "hype_morale",
    "clutter_tilt",
)

EARLY_DEFAULT_END_MS = 22_000
TRIGGER_WINDOW_MS = 12_000
ALIGN_WINDOW_MS = 8_000
CONFLICT_WINDOW_MS = 10_000
LATE_CALL_REMAINING_MS = 25_000
OVERLAP_MIN_MS = 250
SILENCE_MIN_MS = 15_000

_SITE_RE = re.compile(
    r"\b(a\s*site|b\s*site|c\s*site|site\s*[abc]|on\s+[abc]|go\s+[abc]|hit\s+[abc]|"
    r"split\s+[abc]|pivot\s+(?:to\s+)?[abc]|rotate\s+(?:to\s+)?[abc]|fake\s+[abc]|"
    r"stack\s+[abc]|retake\s+[abc]|push\s+[abc]|exec\s+[abc]|execute\s+[abc]|"
    r"flood\s+[abc]|rush\s+[abc]|end\s+[abc]|plant\s+[abc]|mid(?:dle)?)\b",
    re.IGNORECASE,
)

_ACTION_PATTERNS: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("pivot", re.compile(r"\b(pivot|switch\s+(?:to\s+)?[abc]|cancel|abort|back\s+off|go\s+other\s+site|flip\s+(?:to\s+)?[abc]|let'?s\s+go\s+[abc]\s+instead|actually\s+(?:go|hit)\s+[abc])\b", re.I)),
    ("fake", re.compile(r"\b(fake\s+[abc]?|make\s+noise|sell\s+the\s+fake|presence\s+[abc]|show\s+presence)\b", re.I)),
    ("split", re.compile(r"\b(split\s+[abc]?|[abc]\s+split|mid\s+to\s+[abc]|pinch\s+[abc]?|wrap\s+[abc]?)\b", re.I)),
    ("execute", re.compile(r"\b(exec(?:ute)?|hit\s+[abc]|explode|full\s+send|burst\s+(?:out|in)|flood\s+[abc]?|rush\s+[abc]|go\s+now|let'?s\s+hit|take\s+site|fast\s+[abc]|crunch\s+[abc]?)\b", re.I)),
    ("rotate", re.compile(r"\b(rotat(?:e|ing)|full\s+rotate|fast\s+rotate|leave\s+[abc]|come\s+[abc]|everyone\s+[abc]|all\s+[abc]|walk\s+(?:to\s+)?[abc]|head\s+(?:to\s+)?[abc])\b", re.I)),
    ("regroup", re.compile(r"\b(regroup|group\s+up|reset\s+(?:mid|default|up)?|wait\s+for\s+me|play\s+together|five\s+man|5\s+man|slow\s+down|chill|walk\s+it\s+back)\b", re.I)),
    ("contact", re.compile(r"\b(contact\s+[abc]?|silent\s+walk|walk\s+up|dry\s+walk|no\s+util|quiet\s+(?:walk|push)|shift\s+walk)\b", re.I)),
    ("save", re.compile(r"\b(save(?:\s+guns?|\s+it)?|exit\s+frags?|don'?t\s+peek\s+save|just\s+save|let\s+it\s+blow)\b", re.I)),
    ("lurk", re.compile(r"\b(lurk(?:ing)?|cut\s+noise|catch\s+rotat|flank(?:ing)?|hold\s+flank|backstab|timing\s+on)\b", re.I)),
    ("retake", re.compile(r"\b(play\s+retake|full\s+retake|retake\s+together|flood\s+retake|give\s+site|play\s+for\s+retake)\b", re.I)),
    ("stack", re.compile(r"\b(stack\s+[abc]|gamble\s+[abc]|four\s+stack|4\s+stack|three\s+stack|3\s+stack|heavy\s+[abc])\b", re.I)),
    ("default", re.compile(r"\b(default|play\s+default|spread\s+out|take\s+map\s+control|fight\s+mid|take\s+mid|take\s+[abc]\s+main|orb\s+play|play\s+picks)\b", re.I)),
)

_UTIL_RE = re.compile(
    r"\b(flash(?:ing|ed)?|smok(?:e|es|ed|ing)|stun(?:ning|ned)?|moll(?:y|ies)|wall(?:ing)?|ult(?:ing|imate)?|"
    r"blind(?:ing)?|dart|recon|dog(?:ging)?|drone|prowler|haunt|seize|paranoia|leer|dizzy|thrash|wingman|"
    r"cage|trap|trip|turret|alarmbot|nanoswarm|swarm|satchel|nade|paint\s+shells|boombot|tp|teleport|"
    r"one\s+way|pop\s+flash|combo|utility|util|slow\s+orb|heal|sage\s+wall|viper\s+wall|harbor\s+wall|"
    r"orbital|lockdown|showstopper|blade\s+storm|rolling\s+thunder|nightfall|hunters?\s+fury|cosmic\s+divide|"
    r"thrash|annihilation|run\s+it\s+back|seek(?:ers)?|aftershock|fault\s+line|zero\s+point)\b",
    re.I,
)

_TRADE_RE = re.compile(
    r"\b(swing(?:ing)?|peek\s+with\s+me|double\s+peek|bait(?:ing)?|crossfire|cross\s+fire|play\s+off\s+me|"
    r"refrag|trade\s+me|i'?ll\s+trade|with\s+you|i\s+got\s+your\s+trade|hold\s+(?:my\s+)?cross|"
    r"jiggle|shoulder\s+peek|peek\s+off|on\s+my\s+contact|3\s*2\s*1|three\s+two\s+one|go\s+on\s+flash|"
    r"swing\s+off|play\s+time|play\s+numbers|don'?t\s+peek|hold\s+angle|tap\s+bomb|stick(?:ing)?\s+(?:it|bomb|defuse)|half(?:ed)?)\b",
    re.I,
)

_INFO_RE = re.compile(
    r"\b(one|two|three|four|five|\d)\s+(?:[abc]|mid|main|heaven|hell|short|long|ramp|elbow|ct|spawn|site|tree|"
    r"garden|link|market|garage|window|hookah|lamps|showers|baths|screens|rafters|cat|tiles|dish|arcade|tower|"
    r"ropes|vent|sewer|boba|boathouse|logs|backsite|default|dice|gen|generator|close|deep|pushing|rushing)|"
    r"\b(lit\s+\d+|tagged\s+\d+|dinked|one\s+shot|1\s+hp|low\s+hp|half\s+hp|spotted|heard|footsteps|"
    r"noise\s+[abc]?|spike\s+(?:down|dropped|spotted)|bomb\s+(?:down|dropped|spotted)|"
    r"last\s+(?:one|player|guy)|flanking|behind\s+us|ct\s+spawn|heaven|hell|elbow|market|garden|showers|"
    r"hookah|lamps|short|long|main|site|mid|catwalk|rafters|screens|baths|garage|window|ropes|vents?|link)\b",
    re.I,
)

_ACK_RE = re.compile(
    r"^\s*(?:yeah+|yep+|yes|copy|bet|ok(?:ay)?|k|got\s+it|on\s+it|roger|sure|alright|aight|coming|"
    r"i'?m\s+(?:coming|rotating|flashing|smoking|with\s+you|ready|here)|flashing|smoking|stunning|"
    r"ready|say\s+less|for\s+sure|sounds\s+good|let'?s\s+do\s+it|agreed|down|100\s*%)\b",
    re.I,
)

_HYPE_RE = re.compile(
    r"\b(nice(?:\s+try|\s+shot|\s+job|\s+one|\s+clutch)?|nt|good\s+(?:job|shit|stuff|try|round|comms?)|"
    r"wp|well\s+played|let'?s\s+go+|huge|insane|clean|we'?re\s+good|all\s+good|winnable|shake\s+it\s+off|"
    r"next\s+round|reset\s+mental|no\s+worries|my\s+bad|mb|unlucky\s+nt)\b",
    re.I,
)

_CLUTTER_RE = re.compile(
    r"\b(what\s+are\s+you\s+doing|why\s+(?:did|didn'?t|would)\s+you|so\s+bad|uninstall|trash|dog\s*shit|"
    r"idiot|stupid|wtf|what\s+the\s+fuck|how\s+did\s+(?:he|she|they|that)|bro\s+what|oh\s+my\s+god|"
    r"omg|are\s+you\s+kidding|shut\s+up|stop\s+talking|quiet\s+please|i\s+can'?t\s+hear|"
    r"right\s+there|over\s+there|he'?s\s+there|they'?re\s+there|no\s+way\s+bro)\b",
    re.I,
)

_CLUTCH_CUE_RE = re.compile(r"\b(clutch|1\s*v\s*[1-5]|one\s+v\s+(?:one|two|three|four|five)|last\s+player\s+standing)\b", re.I)


def extract_site(text: str) -> str | None:
    m = _SITE_RE.search(text)
    if not m:
        return None
    raw = m.group(0).lower()
    if "mid" in raw:
        return "Mid"
    for letter in ("a", "b", "c"):
        if re.search(rf"\b{letter}\b", raw):
            return letter.upper()
    return None


def detect_action(text: str) -> str | None:
    for action, pat in _ACTION_PATTERNS:
        if pat.search(text):
            return action
    return None


def classify_phase(
    clock_ms: int,
    start_ms: int,
    facts: P.RoundFacts,
    text: str,
    action: str | None,
) -> str:
    if clock_ms < 0:
        return "pre_round"
    if _CLUTCH_CUE_RE.search(text):
        return "clutch"
    if facts.plant_ms is not None and start_ms >= facts.plant_ms:
        if facts.end_ms - start_ms <= 12_000 and facts.end_ms - facts.plant_ms >= 20_000:
            return "clutch"
        return "retake" if facts.side == "defense" else "post_plant"
    if action == "execute":
        return "execute"
    if clock_ms < EARLY_DEFAULT_END_MS:
        return "early_default"
    if facts.end_ms - start_ms <= 12_000 and action == "save":
        return "clutch"
    return "mid_round"


def classify_utterance(
    line: P.Line,
    facts: P.RoundFacts,
    overlap: bool,
) -> dict[str, Any]:
    text = line.text
    clock_ms = line.start - facts.barrier_ms
    action = detect_action(text)
    site = extract_site(text)
    phase = classify_phase(clock_ms, line.start, facts, text, action)
    words = len(text.split())

    # Priority order tuned to pro Valorant coaching taxonomy
    if _CLUTTER_RE.search(text):
        call_type = "clutter_tilt"
    elif action is not None:
        if clock_ms < 10_000 and action in ("default", "stack", "execute", "split", "fake", "contact", "lurk"):
            call_type = "strat_call"
        elif clock_ms >= 10_000 or action in ("pivot", "rotate", "fake", "split", "regroup", "save", "retake"):
            call_type = "mid_round_call"
        else:
            call_type = "strat_call"
    elif _UTIL_RE.search(text):
        call_type = "util_sync"
    elif _TRADE_RE.search(text):
        call_type = "trade_micro"
    elif _INFO_RE.search(text):
        call_type = "info_callout"
    elif words <= 7 and _ACK_RE.search(text):
        call_type = "acknowledgement"
    elif words <= 10 and _HYPE_RE.search(text):
        call_type = "hype_morale"
    elif words <= 3 and overlap:
        call_type = "clutter_tilt"
    else:
        call_type = "info_callout" if site else "acknowledgement" if words <= 3 else "trade_micro"

    return {
        "segmentId": line.segment,
        "line": line.n,
        "vodMs": line.start,
        "endMs": line.end,
        "roundClockMs": clock_ms,
        "speaker": line.speaker,
        "text": text,
        "phase": phase,
        "callType": call_type,
        "action": action,
        "targetSite": site,
        "overlap": overlap,
    }


def _conciseness_score(text: str) -> int:
    words = len(text.split())
    if words <= 2:
        return 60
    if words <= 12:
        return 100
    if words <= 18:
        return 82
    if words <= 25:
        return 62
    return 40


def _overlap_indices(lines: list[P.Line]) -> set[int]:
    """Line numbers where a different speaker overlaps by at least OVERLAP_MIN_MS."""
    overlapped: set[int] = set()
    for i, cur in enumerate(lines):
        for prev in reversed(lines[:i]):
            if prev.end <= cur.start + OVERLAP_MIN_MS:
                break
            if prev.speaker and cur.speaker and prev.speaker != cur.speaker:
                overlapped.add(cur.n)
                overlapped.add(prev.n)
    return overlapped


def _detect_mid_round_calls(
    utterances: list[dict[str, Any]],
    facts: P.RoundFacts,
) -> list[dict[str, Any]]:
    calls: list[dict[str, Any]] = []
    round_won = True if facts.winner == "ally" else False if facts.winner == "enemy" else None
    had_prior_plan = any(u["callType"] == "strat_call" for u in utterances)

    for idx, u in enumerate(utterances):
        if u["callType"] != "mid_round_call":
            continue
        # Deduplicate rapid repeats by the same speaker within 4s
        if calls and calls[-1]["caller"] == u["speaker"] and u["vodMs"] - calls[-1]["vodMs"] < 4000:
            continue

        # 1. Trigger info within preceding TRIGGER_WINDOW_MS
        trigger = None
        for prev in reversed(utterances[:idx]):
            dt = u["vodMs"] - prev["vodMs"]
            if dt > TRIGGER_WINDOW_MS:
                break
            if prev["callType"] == "info_callout":
                trigger = {
                    "hasTrigger": True,
                    "quote": prev["text"][:140],
                    "speaker": prev["speaker"],
                    "vodMs": prev["vodMs"],
                    "leadMs": dt,
                }
                break
        if trigger is None:
            trigger = {"hasTrigger": False, "quote": None, "speaker": None, "vodMs": None, "leadMs": None}

        # 2. Alignment / Acknowledgement / Util Sync / Conflicting Call within ALIGN_WINDOW_MS
        ack_speakers: list[str] = []
        util_synced = False
        conflicting = False
        conflict_speaker = None
        conflict_quote = None
        for nxt in utterances[idx + 1 :]:
            dt = nxt["vodMs"] - u["vodMs"]
            if dt > CONFLICT_WINDOW_MS:
                break
            same_speaker = nxt["speaker"] is not None and nxt["speaker"] == u["speaker"]
            if not same_speaker:
                if nxt["callType"] == "mid_round_call":
                    diff_site = nxt["targetSite"] and u["targetSite"] and nxt["targetSite"] != u["targetSite"]
                    diff_action = nxt["action"] and u["action"] and nxt["action"] != u["action"]
                    if diff_site or diff_action:
                        conflicting = True
                        conflict_speaker = nxt["speaker"]
                        conflict_quote = nxt["text"][:140]
                if dt <= ALIGN_WINDOW_MS:
                    if nxt["callType"] in ("acknowledgement", "util_sync", "trade_micro"):
                        if nxt["speaker"] and nxt["speaker"] not in ack_speakers:
                            ack_speakers.append(nxt["speaker"])
                    if nxt["callType"] == "util_sync":
                        util_synced = True

        acknowledged = len(ack_speakers) > 0
        remaining_ms = max(0, facts.end_ms - u["vodMs"])
        late_call = (
            remaining_ms < LATE_CALL_REMAINING_MS
            and not had_prior_plan
            and not calls
            and u["action"] not in ("save", "retake")
        )
        concise = _conciseness_score(u["text"])

        score = 32
        if trigger["hasTrigger"]:
            score += 20
        if acknowledged:
            score += 24
        if util_synced:
            score += 14
        score += round((concise - 50) * 0.2)
        if conflicting:
            score -= 25
        if late_call:
            score -= 15
        score = max(0, min(100, score))

        calls.append({
            "id": f"r{facts.index}-c{len(calls) + 1}",
            "round": facts.index,
            "roundNumber": facts.number,
            "segmentId": u["segmentId"],
            "line": u["line"],
            "vodMs": u["vodMs"],
            "roundClockMs": u["roundClockMs"],
            "phase": u["phase"],
            "caller": u["speaker"],
            "quote": u["text"][:160],
            "action": u["action"] or "mid_round",
            "targetSite": u["targetSite"],
            "trigger": trigger,
            "alignment": {
                "acknowledged": acknowledged,
                "ackSpeakers": ack_speakers,
                "utilSynced": util_synced,
                "conflictingCall": conflicting,
                "conflictSpeaker": conflict_speaker,
                "conflictQuote": conflict_quote,
            },
            "lateCall": late_call,
            "conciseness": concise,
            "structureScore": score,
            "roundWon": round_won,
        })
    return calls


def analyze_round_structure(facts: P.RoundFacts, lines: list[P.Line]) -> dict[str, Any]:
    """Deterministic per-round comms structure: phases, call types, mid-round strat calls, overlaps, silences."""
    overlapped = _overlap_indices(lines)
    utterances = [classify_utterance(line, facts, line.n in overlapped) for line in lines]
    mid_round_calls = _detect_mid_round_calls(utterances, facts)
    pre_round_plan = any(u["callType"] == "strat_call" for u in utterances)

    # Silences after barrier
    silence_rows = []
    for start_clock, end_clock in P.silences(lines, facts, min_ms=SILENCE_MIN_MS):
        start_vod = facts.barrier_ms + start_clock
        phase = classify_phase(start_clock, start_vod, facts, "", None)
        silence_rows.append({
            "startVodMs": start_vod,
            "endVodMs": facts.barrier_ms + end_clock,
            "startClockMs": start_clock,
            "endClockMs": end_clock,
            "durationMs": end_clock - start_clock,
            "phase": phase,
        })

    # Failure-mode flags
    flags: list[dict[str, Any]] = []
    for c in mid_round_calls:
        if c["alignment"]["conflictingCall"]:
            flags.append({
                "type": "dual_igl_conflict",
                "vodMs": c["vodMs"],
                "detail": f"Conflicting mid-round call between {c['caller'] or 'Player'} and {c['alignment']['conflictSpeaker'] or 'Teammate'}.",
            })
        if c["lateCall"]:
            flags.append({
                "type": "late_mid_round_call",
                "vodMs": c["vodMs"],
                "detail": f"First mid-round plan called with under 25s left ({P.clock(c['roundClockMs'])}).",
            })
        if not c["alignment"]["acknowledged"]:
            flags.append({
                "type": "unacknowledged_strat",
                "vodMs": c["vodMs"],
                "detail": f"Mid-round {c['action']} call by {c['caller'] or 'Player'} got no teammate confirmation.",
            })

    # Overlap spikes (2+ overlapping turns in 10s)
    ov_utts = [u for u in utterances if u["overlap"]]
    if len(ov_utts) >= 2:
        flags.append({
            "type": "overlap_spike",
            "vodMs": ov_utts[0]["vodMs"],
            "detail": f"{len(ov_utts)} overlapping speaker turns disrupted call clarity.",
        })

    # Mid-round silence without a plan
    for s in silence_rows:
        if s["phase"] == "mid_round" and not mid_round_calls:
            flags.append({
                "type": "mid_round_silence",
                "vodMs": s["startVodMs"],
                "detail": f"{round(s['durationMs'] / 1000)}s silent stretch in mid-round with no adaptation call.",
            })
            break

    # Clutch/post-plant clutter
    clutch_clutter = [
        u for u in utterances
        if u["phase"] in ("clutch", "post_plant", "retake") and (u["callType"] == "clutter_tilt" or u["overlap"])
    ]
    if len(clutch_clutter) >= 2:
        flags.append({
            "type": "clutch_clutter",
            "vodMs": clutch_clutter[0]["vodMs"],
            "detail": f"{len(clutch_clutter)} clutter/overlap lines during late-round / post-plant.",
        })

    # Phase summary
    phase_counts = Counter(u["phase"] for u in utterances)
    type_counts = Counter(u["callType"] for u in utterances)

    # Round structure score (0..100)
    if not utterances:
        structure_score = 0
    else:
        base = 52
        if pre_round_plan:
            base += 14
        if mid_round_calls:
            base += round((mean(c["structureScore"] for c in mid_round_calls) - 50) * 0.35) + 10
        if type_counts["util_sync"] > 0:
            base += 8
        if type_counts["trade_micro"] > 0:
            base += 6
        if type_counts["info_callout"] >= 2:
            base += 8
        base -= min(24, type_counts["clutter_tilt"] * 8)
        base -= min(18, len(ov_utts) * 4)
        base -= min(15, len(silence_rows) * 7)
        structure_score = max(0, min(100, base))

    return {
        "round": facts.index,
        "preRoundPlan": pre_round_plan,
        "structureScore": structure_score,
        "overlapCount": len(ov_utts),
        "silences": silence_rows,
        "midRoundCalls": mid_round_calls,
        "flags": flags,
        "phaseCounts": dict(phase_counts),
        "callTypeCounts": dict(type_counts),
        "utterances": utterances,
    }


def _grade(score: int) -> str:
    if score >= 90:
        return "S"
    if score >= 82:
        return "A"
    if score >= 74:
        return "B+"
    if score >= 66:
        return "B"
    if score >= 58:
        return "C+"
    if score >= 50:
        return "C"
    if score >= 40:
        return "D"
    return "F"


def _rate(num: int, den: int) -> int | None:
    return round(100 * num / den) if den > 0 else None


def _speaker_role(row: dict[str, Any], top_caller: str | None) -> str:
    if row["speaker"] == top_caller and (row["midRoundCalls"] + row["callTypes"].get("strat_call", 0)) >= 2:
        return "Primary IGL"
    if row["midRoundCalls"] >= 2:
        return "Secondary Caller"
    if row["callTypes"].get("util_sync", 0) >= 3:
        return "Util Coordinator"
    if row["callTypes"].get("info_callout", 0) >= max(3, row["lines"] * 0.45):
        return "Info Anchor"
    if row["sharePct"] < 10:
        return "Quiet"
    return "Support Comms"


def rollup_match_structure(
    rounds: list[dict[str, Any]],
    round_structures: list[dict[str, Any]],
) -> dict[str, Any]:
    """Match-wide pro comms scorecard, mid-round calling analytics, win-rate correlation, and speaker roles."""
    by_idx = {int(r["index"]): r for r in rounds}
    all_calls: list[dict[str, Any]] = []
    phase_acc: dict[str, dict[str, Any]] = {
        p: {"phase": p, "utterances": 0, "talkMs": 0, "overlaps": 0, "clutterCount": 0, "midRoundCalls": 0}
        for p in PHASES
    }
    speaker_acc: dict[str, dict[str, Any]] = {}
    total_talk_ms = 0
    total_utts = 0
    total_overlaps = 0
    total_clutter = 0
    clutch_utts = 0
    clutch_bad = 0

    won_with_call = 0
    tot_with_call = 0
    won_without_call = 0
    tot_without_call = 0
    pre_plan_rounds = 0
    util_rounds = 0
    trade_rounds = 0
    flag_counts: Counter[str] = Counter()
    flag_examples: dict[str, dict[str, Any]] = {}

    for rs in round_structures:
        rnd = by_idx.get(rs["round"], {})
        winner = rnd.get("winner")
        calls = rs.get("midRoundCalls") or []
        all_calls.extend(calls)
        if rs.get("preRoundPlan"):
            pre_plan_rounds += 1
        if (rs.get("callTypeCounts") or {}).get("util_sync", 0) > 0:
            util_rounds += 1
        if (rs.get("callTypeCounts") or {}).get("trade_micro", 0) > 0:
            trade_rounds += 1

        if winner in ("ally", "enemy"):
            if calls:
                tot_with_call += 1
                if winner == "ally":
                    won_with_call += 1
            else:
                tot_without_call += 1
                if winner == "ally":
                    won_without_call += 1

        for f in rs.get("flags") or []:
            ft = f["type"]
            flag_counts[ft] += 1
            if ft not in flag_examples:
                flag_examples[ft] = {"round": rs["round"], "vodMs": f["vodMs"], "detail": f["detail"]}

        for u in rs.get("utterances") or []:
            dur = max(0, int(u["endMs"]) - int(u["vodMs"]))
            total_talk_ms += dur
            total_utts += 1
            ph = phase_acc.get(u["phase"])
            if ph is not None:
                ph["utterances"] += 1
                ph["talkMs"] += dur
                if u["overlap"]:
                    ph["overlaps"] += 1
                if u["callType"] == "clutter_tilt":
                    ph["clutterCount"] += 1
                if u["callType"] == "mid_round_call":
                    ph["midRoundCalls"] += 1
            if u["overlap"]:
                total_overlaps += 1
            if u["callType"] == "clutter_tilt":
                total_clutter += 1
            if u["phase"] in ("clutch", "post_plant", "retake"):
                clutch_utts += 1
                if u["overlap"] or u["callType"] == "clutter_tilt":
                    clutch_bad += 1

            spk = u["speaker"] or "Unknown"
            row = speaker_acc.setdefault(spk, {
                "speaker": spk,
                "talkMs": 0,
                "lines": 0,
                "overlaps": 0,
                "midRoundCalls": 0,
                "callTypes": Counter(),
            })
            row["talkMs"] += dur
            row["lines"] += 1
            if u["overlap"]:
                row["overlaps"] += 1
            if u["callType"] == "mid_round_call":
                row["midRoundCalls"] += 1
            row["callTypes"][u["callType"]] += 1

    n_rounds = max(1, len(round_structures))
    ack_count = sum(1 for c in all_calls if c["alignment"]["acknowledged"])
    util_sync_count = sum(1 for c in all_calls if c["alignment"]["utilSynced"])
    trigger_count = sum(1 for c in all_calls if c["trigger"]["hasTrigger"])
    late_count = sum(1 for c in all_calls if c["lateCall"])
    conflict_count = sum(1 for c in all_calls if c["alignment"]["conflictingCall"])

    # Caller leaderboard
    by_caller: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for c in all_calls:
        by_caller[c["caller"] or "Unknown"].append(c)
    callers = [
        {
            "speaker": spk,
            "calls": len(cs),
            "avgStructure": round(mean(c["structureScore"] for c in cs)),
            "ackRate": _rate(sum(1 for c in cs if c["alignment"]["acknowledged"]), len(cs)) or 0,
        }
        for spk, cs in sorted(by_caller.items(), key=lambda kv: (-len(kv[1]), kv[0]))
    ]
    top_caller = callers[0]["speaker"] if callers else None

    # 5 Pro Sub-Scores (0..100)
    macro_structure = round(min(100, (pre_plan_rounds / n_rounds) * 65 + (len({c["round"] for c in all_calls}) / n_rounds) * 35))
    mid_round_adaptation = (
        round(mean(c["structureScore"] for c in all_calls))
        if all_calls
        else round(max(15, 45 - flag_counts["mid_round_silence"] * 8))
    )
    clutter_ratio = total_clutter / max(1, total_utts)
    overlap_ratio = total_overlaps / max(1, total_utts)
    clarity_conciseness = max(0, min(100, round(92 - clutter_ratio * 140 - overlap_ratio * 90)))
    util_trade_sync = round(min(100, ((util_rounds + trade_rounds) / (2 * n_rounds)) * 85 + (util_sync_count / max(1, len(all_calls))) * 25))
    clutch_discipline = (
        max(0, min(100, round(95 - (clutch_bad / max(1, clutch_utts)) * 120)))
        if clutch_utts > 0
        else 75
    )
    overall = round(
        macro_structure * 0.22
        + mid_round_adaptation * 0.26
        + clarity_conciseness * 0.20
        + util_trade_sync * 0.16
        + clutch_discipline * 0.16
    )

    # Speaker breakdown
    speaker_rows = []
    for spk, row in sorted(speaker_acc.items(), key=lambda kv: -kv[1]["talkMs"]):
        share = round(100 * row["talkMs"] / max(1, total_talk_ms))
        out_row = {
            "speaker": spk,
            "talkSeconds": round(row["talkMs"] / 1000, 1),
            "sharePct": share,
            "lines": row["lines"],
            "overlaps": row["overlaps"],
            "midRoundCalls": row["midRoundCalls"],
            "callTypes": dict(row["callTypes"]),
        }
        out_row["role"] = _speaker_role(out_row, top_caller)
        speaker_rows.append(out_row)

    # Phase breakdown
    phase_rows = [
        {
            "phase": p["phase"],
            "utterances": p["utterances"],
            "talkSeconds": round(p["talkMs"] / 1000, 1),
            "overlaps": p["overlaps"],
            "clutterCount": p["clutterCount"],
            "midRoundCalls": p["midRoundCalls"],
        }
        for p in phase_acc.values()
        if p["utterances"] > 0
    ]

    # Prioritized Coaching Fixes
    fix_copy = {
        "dual_igl_conflict": ("Resolve dual-IGL call conflicts", "Designate one macro voice in mid-round; teammates feed info, IGL makes the final call."),
        "unacknowledged_strat": ("Confirm every mid-round strat call", "Require a quick 'copy' or utility call ('flashing / smoking') within 3s of a pivot or exec call."),
        "late_mid_round_call": ("Make mid-round decisions before 0:30 left", "Trigger the pivot or execute call as soon as early default info comes in so util lands cleanly."),
        "mid_round_silence": ("Eliminate silent mid-rounds", "After 15s of default, the IGL should state the win condition or ask for a specific piece of info."),
        "overlap_spike": ("Cut overlapping comms during fights", "Keep combat calls to 3 words (count + location + damage) and avoid talking over the IGL."),
        "clutch_clutter": ("Enforce dead-comms discipline in clutches", "Dead players give one final info call, then stay silent during post-plant and clutch situations."),
    }
    top_fixes = []
    for ft, cnt in flag_counts.most_common(4):
        title, action_line = fix_copy[ft]
        top_fixes.append({
            "type": ft,
            "count": cnt,
            "title": title,
            "action": action_line,
            "example": flag_examples.get(ft),
        })

    return {
        "scorecard": {
            "grade": _grade(overall),
            "overall": overall,
            "macroStructure": macro_structure,
            "midRoundAdaptation": mid_round_adaptation,
            "clarityConciseness": clarity_conciseness,
            "utilTradeSync": util_trade_sync,
            "clutchDiscipline": clutch_discipline,
        },
        "midRoundStats": {
            "totalCalls": len(all_calls),
            "roundsWithCall": len({c["round"] for c in all_calls}),
            "callsPerRound": round(len(all_calls) / n_rounds, 2),
            "ackRate": _rate(ack_count, len(all_calls)),
            "utilSyncRate": _rate(util_sync_count, len(all_calls)),
            "triggerRate": _rate(trigger_count, len(all_calls)),
            "lateCallCount": late_count,
            "conflictCount": conflict_count,
            "winRateWithCall": _rate(won_with_call, tot_with_call),
            "winRateWithoutCall": _rate(won_without_call, tot_without_call),
            "roundsWonWithCall": won_with_call,
            "roundsTotalWithCall": tot_with_call,
            "roundsWonWithoutCall": won_without_call,
            "roundsTotalWithoutCall": tot_without_call,
            "callers": callers,
        },
        "phaseBreakdown": phase_rows,
        "speakerBreakdown": speaker_rows,
        "topFixes": top_fixes,
    }


def prompt_cues(structure: dict[str, Any]) -> str:
    """Compact summary of deterministic phase & mid-round call structure to guide the local LLM."""
    calls = structure.get("midRoundCalls") or []
    flags = structure.get("flags") or []
    parts = [
        f"Pre-round plan detected: {'yes' if structure.get('preRoundPlan') else 'no'}.",
        f"Overlapping speaker turns: {structure.get('overlapCount', 0)}.",
    ]
    if calls:
        descs = []
        for c in calls[:4]:
            site = f" {c['targetSite']}" if c.get("targetSite") else ""
            ack = "acked" if c["alignment"]["acknowledged"] else "UNACKED"
            conf = ", CONFLICT" if c["alignment"]["conflictingCall"] else ""
            descs.append(f"L{c['line']} ({P.clock(c['roundClockMs'])}) {c['caller'] or '?'}: {c['action']}{site} [{ack}{conf}]")
        parts.append("Mid-round strat calls detected: " + "; ".join(descs) + ".")
    else:
        parts.append("Mid-round strat calls detected: none.")
    if flags:
        parts.append("Structure flags: " + ", ".join(f["type"] for f in flags[:4]) + ".")
    return " ".join(parts)
