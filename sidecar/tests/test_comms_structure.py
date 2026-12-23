# Icarus Pango addition — Apache-2.0
"""Tests for pro-Valorant comms structure, mid-round strat-calling detection, and v3 LLM schema."""

from __future__ import annotations

from pango_sidecar.pipeline import comms_prompt as P
from pango_sidecar.pipeline import comms_schema as S
from pango_sidecar.pipeline import comms_structure as CS


def _round(index: int = 0, *, side: str = "attack", winner: str = "ally",
           barrier_ms: int = 30_000, end_ms: int = 120_000, plant_ms: int | None = None) -> dict:
    doc = {
        "index": index,
        "number": index + 1,
        "side": side,
        "winner": winner,
        "vodStartMs": barrier_ms - 30_000,
        "vodBuyEndMs": barrier_ms,
        "vodEndMs": end_ms,
    }
    if plant_ms is not None:
        doc["plant"] = {"vodMs": plant_ms, "site": "B"}
    return doc


def _seg(n: int, start: int, end: int, speaker: str, text: str) -> dict:
    return {"id": f"s{n}", "vodStartMs": start, "vodEndMs": end, "speaker": speaker, "text": text, "confidence": 0.95}


def test_mid_round_strat_call_structure_with_trigger_ack_and_util_sync():
    rnd = _round(0, side="attack", winner="ally", barrier_ms=30_000, end_ms=115_000, plant_ms=82_000)
    facts = P.facts_for(rnd)
    segs = [
        _seg(1, 18_000, 21_000, "IGL", "Let's play default and take mid control"),
        _seg(2, 42_000, 44_000, "Sova", "Two A main, Jett spotted heaven"),
        _seg(3, 47_000, 50_000, "IGL", "Okay pivot to B, let's split B through market"),
        _seg(4, 51_000, 53_000, "Omen", "Copy, smoking heaven and CT now"),
        _seg(5, 53_500, 55_000, "KayO", "Flashing out main for you, swing with me"),
        _seg(6, 86_000, 88_000, "IGL", "Play time, don't peek"),
    ]
    lines = P.lines_for(segs)
    rs = CS.analyze_round_structure(facts, lines)

    assert rs["preRoundPlan"] is True
    assert len(rs["midRoundCalls"]) == 1
    call = rs["midRoundCalls"][0]
    assert call["action"] == "pivot"
    assert call["targetSite"] == "B"
    assert call["caller"] == "IGL"
    assert call["trigger"]["hasTrigger"] is True
    assert call["trigger"]["speaker"] == "Sova"
    assert call["alignment"]["acknowledged"] is True
    assert "Omen" in call["alignment"]["ackSpeakers"]
    assert call["alignment"]["utilSynced"] is True
    assert call["alignment"]["conflictingCall"] is False
    assert call["lateCall"] is False
    assert call["structureScore"] >= 85
    assert rs["utterances"][0]["phase"] == "pre_round"
    assert rs["utterances"][1]["phase"] == "early_default"
    assert rs["utterances"][5]["phase"] == "post_plant"


def test_detects_dual_igl_conflict_late_call_and_unacked_flags():
    rnd = _round(1, side="attack", winner="enemy", barrier_ms=30_000, end_ms=100_000)
    facts = P.facts_for(rnd)
    segs = [
        # Late first mid-round call (<25s left) + conflicting call from another player
        _seg(1, 80_000, 83_000, "P1", "Let's pivot to A now"),
        _seg(2, 83_500, 86_000, "P2", "No let's hit B instead"),
    ]
    rs = CS.analyze_round_structure(facts, P.lines_for(segs))
    flag_types = {f["type"] for f in rs["flags"]}
    assert "dual_igl_conflict" in flag_types
    assert "late_mid_round_call" in flag_types
    assert "unacknowledged_strat" in flag_types


def test_match_rollup_computes_scorecard_win_rate_correlation_and_roles():
    r1 = _round(0, side="attack", winner="ally", barrier_ms=30_000, end_ms=110_000)
    r2 = _round(1, side="defense", winner="enemy", barrier_ms=130_000, end_ms=210_000)
    s1 = CS.analyze_round_structure(
        P.facts_for(r1),
        P.lines_for([
            _seg(1, 15_000, 18_000, "Boaster", "Play default, fight mid"),
            _seg(2, 48_000, 50_000, "Alfajer", "Two B main lit 80"),
            _seg(3, 52_000, 55_000, "Boaster", "Pivot A, execute A now"),
            _seg(4, 56_000, 58_000, "Chronicle", "Copy, flashing A site"),
        ]),
    )
    s2 = CS.analyze_round_structure(
        P.facts_for(r2),
        P.lines_for([
            _seg(5, 160_000, 163_000, "Alfajer", "they're there bro wtf"),
            _seg(6, 161_000, 164_000, "Chronicle", "what are you doing"),
        ]),
    )
    rollup = CS.rollup_match_structure([r1, r2], [s1, s2])
    assert rollup["scorecard"]["grade"] in ("S", "A", "B+", "B", "C+", "C", "D", "F")
    assert rollup["midRoundStats"]["totalCalls"] == 1
    assert rollup["midRoundStats"]["winRateWithCall"] == 100
    assert rollup["midRoundStats"]["winRateWithoutCall"] == 0
    assert rollup["midRoundStats"]["ackRate"] == 100
    roles = {row["speaker"]: row["role"] for row in rollup["speakerBreakdown"]}
    assert roles["Boaster"] == "Primary IGL"
    assert "Pre-round plan detected: yes." in CS.prompt_cues(s1)


def test_schema_v3_accepts_new_pro_issue_and_good_types():
    assert S.PROMPT_VERSION == "comms-3"
    payload = {
        "summary": "Good mid-round pivot but teammate conflicted.",
        "issues": [
            {"type": "conflicting_calls", "line": 2, "quote": "hit B", "why_bad": "Dual IGL.", "better_call": "copy, rotating A"},
            {"type": "unacknowledged_call", "line": 1, "quote": "pivot A", "why_bad": "No ack.", "better_call": "copy A"},
            {"type": "late_mid_round_call", "line": 3, "quote": "go now", "why_bad": "Too late.", "better_call": "exec A at 0:35"},
        ],
        "good_moments": [
            {"type": "mid_round_adaptation", "line": 1, "quote": "pivot A", "why_good": "Fast read."},
            {"type": "util_sync", "line": 4, "quote": "flashing A", "why_good": "Paired flash."},
            {"type": "clean_trade_call", "line": 5, "quote": "swing with me", "why_good": "Clean trade."},
        ],
        "sub_scores": {"clarity": 72, "info_timing": 68, "noise": 75, "leadership": 80},
        "comms_score": 74,
        "takeaway": "Confirm every pivot call within 3 seconds.",
    }
    import json
    parsed = S.parse(json.dumps(payload))
    assert parsed.comms_score == 74
    assert len(parsed.issues) == 3
    assert len(parsed.good_moments) == 3
