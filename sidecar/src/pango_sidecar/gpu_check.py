# Icarus Pango addition — Apache-2.0
"""`pango-sidecar gpu-check`: does this PC's graphics card run speech, comms and speaker labels?

Every test runs fresh, so it also clears an old failed result. With `--clip`, a minute from the middle of the
video is transcribed by the same model on the card and on the processor, and the report says how many words
agree. The report is printed and kept in `<local>/gpu_check.json`. Nothing leaves the PC.
"""

from __future__ import annotations

import argparse
import difflib
import json
import sys
import tempfile
import wave
from dataclasses import asdict
from pathlib import Path
from typing import Any

from . import settings
from .assets import hardware, manager, pack, rocm
from .pipeline import asr, comms, diarize, ingest

REPORT = "gpu_check.json"


def _say(text: str) -> None:
    print(text, file=sys.stderr, flush=True)


def _clip(source: Path, seconds: int, folder: Path) -> Path:
    """`seconds` of 16 kHz mono from the middle of a video or a WAV that already has that format."""
    wav = source if source.suffix.lower() == ".wav" else ingest.extract_audio(str(source), 0, folder / "full.wav")
    out = folder / "clip.wav"
    with wave.open(str(wav), "rb") as src, wave.open(str(out), "wb") as dst:
        rate, total = src.getframerate(), src.getnframes()
        want = min(total, rate * seconds)
        src.setpos((total - want) // 2)
        dst.setparams(src.getparams())
        dst.writeframes(src.readframes(want))
    return out


def word_agreement(a: str, b: str) -> float | None:
    """Share of words two transcripts have in common, in order. None when both are empty."""
    left, right = (("".join(c for c in t.lower() if c.isalnum() or c.isspace())).split() for t in (a, b))
    if not left and not right:
        return None
    return round(difflib.SequenceMatcher(None, left, right, autojunk=False).ratio(), 3)


def _speech(card: hardware.Gpu, clip: Path | None) -> dict[str, Any]:
    where = rocm.folder(rocm.SPEECH, card.gfx)
    if where is None:
        return {"state": "missing", "next": "Download the AMD graphics speech engine in Downloads, then run this again."}
    rocm.forget_test()
    _say("Speech: asking the driver for the card")
    out: dict[str, Any] = {"packPins": pack.read_stamp(where).get("pins"), "card": asdict(rocm.check(card, fresh=True)),
                           "models": {}}
    if not out["card"]["ok"]:
        return out
    for name in ("large-v3", "large-v3-turbo"):
        spec = asr.MODELS[name]
        if not asr.model_present(spec):
            continue
        folder = asr.model_dir(spec)
        _say(f"Speech: testing {name} on the card")
        row: dict[str, Any] = asdict(rocm.check(card, folder))
        if row["ok"] and clip is not None:
            _say(f"Speech: transcribing the clip with {name} on the card")
            fast = rocm.run_test(where, card, folder, extra=[str(clip), "float16", "cuda"])
            _say(f"Speech: the same clip with {name} on the processor. This is the slow part.")
            slow = rocm.run_test(where, card, folder, extra=[str(clip), "int8", "cpu"])
            row["clip"] = {"audioSeconds": fast.get("audioSeconds"), "cardSeconds": fast.get("seconds"),
                           "processorSeconds": slow.get("seconds"), "error": fast.get("error") or slow.get("error"),
                           "wordAgreement": word_agreement(fast.get("text", ""), slow.get("text", ""))}
        out["models"][name] = row
    return out


def _comms(card: hardware.Gpu | None) -> dict[str, Any]:
    family = settings.load()["llmFamily"]
    mgr = manager.shared()
    found = [(a, mgr.path(a)) for a in mgr.assets if a.kind == "llm" and a.family == family and mgr.installed(a)]
    if not found or not comms.engine_ready():
        return {"state": "missing", "next": "Download the comms model in Downloads, then run this again."}
    plan = comms.plans_for(card, found)[0]
    _say(f"Comms: loading {plan.title} ({plan.backend})")
    worker = comms.Worker(plan, None)
    try:
        ready = worker.start()
        return {"ok": True, "model": plan.describe(), "loadSeconds": ready.get("seconds"),
                "gpuOffload": ready.get("gpuOffload"), "peakVramMb": worker.peak_mb}
    except comms.LoadFailed as exc:
        return {"ok": False, "model": plan.describe(), "error": str(exc)}
    finally:
        worker.close()


def _speakers(card: hardware.Gpu | None, clip: Path | None) -> dict[str, Any]:
    if card is None or not card.gfx:
        return {"state": "unsupported", "next": "AMD's PyTorch isn't used on this PC."}
    env = rocm.torch_env(card)
    if env is None:
        return {"state": "off", "next": "Speaker labels run on the processor: AMD's PyTorch isn't downloaded, or the "
                                        "speech test above didn't pass."}
    if clip is None or not diarize.model_present():
        return {"state": "skipped", "next": "Needs --clip and the speaker model."}
    _say("Speakers: labelling the clip on the card")
    try:
        data = diarize._run_once(clip, None, env)
    except Exception as exc:  # noqa: BLE001  # the report has to say what went wrong
        return {"ok": False, "error": str(exc)}
    return {"ok": data.get("device") == "cuda", "device": data.get("device"), "turns": len(data.get("turns") or []),
            "speakers": len(data.get("speakers") or [])}


def main(args: argparse.Namespace) -> int:
    card = hardware.gpu()
    report: dict[str, Any] = {
        "card": asdict(card) if card else None,
        "adapters": [asdict(a) for a in hardware.adapters()],
        "commsTier": hardware.tier_for(card), "speechTier": hardware.speech_tier(card),
    }
    with tempfile.TemporaryDirectory(prefix="pango-gpu-check-") as tmp:
        clip = _clip(Path(args.clip), args.seconds, Path(tmp)) if args.clip else None
        if card is not None and card.gfx:
            report["speech"] = _speech(card, clip)
        elif card is not None and card.kind == "nvidia":
            report["speech"] = {"state": "nvidia", "next": "This check is for Radeon cards. NVIDIA doesn't need it."}
        else:
            report["speech"] = {"state": "unsupported", "next": "AMD's speech engine has no code for this card, so "
                                                               "speech runs on the processor."}
        report["comms"] = _comms(card)
        report["speakers"] = _speakers(card, clip)
    text = json.dumps(report, indent=1)
    path = settings.local_root() / REPORT
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    print(text)
    _say(f"Saved to {path}")
    speech = report["speech"]
    return 0 if speech.get("card", {}).get("ok") and all(m["ok"] for m in speech["models"].values()) else 1
