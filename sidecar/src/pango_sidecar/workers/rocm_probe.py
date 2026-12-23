# Icarus Pango addition — Apache-2.0
"""Try AMD's speech engine on the Radeon card, in a process that is allowed to crash.

argv: pack_folder card_name [model_folder] [clip.wav compute_type device]

The last line of stdout is the answer: {"ok": true, "device", "devices", "seconds"} or {"ok": false, "error",
"outOfMemory"}. Without a model it only asks the driver for the card. With one it loads the model as the match
would and transcribes a few seconds of noise, which runs the encoder, the decoder and the word timing. With a
clip the answer also has its text, for comparing the card with the processor.
"""

from __future__ import annotations

import ctypes
import json
import os
import re
import sys
import time
from pathlib import Path
from typing import Any

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"


def devices(folder: Path) -> list[dict[str, Any]]:
    """Name and memory of every device AMD's runtime offers, in its own order."""
    libs = sorted((folder / "_rocm_sdk_core" / "bin").glob("amdhip64*.dll"))
    if not libs:
        return []
    hip = ctypes.WinDLL(str(libs[0]))
    count = ctypes.c_int(0)
    if hip.hipGetDeviceCount(ctypes.byref(count)):
        return []
    found = []
    for i in range(count.value):
        name, total = ctypes.create_string_buffer(256), ctypes.c_size_t(0)
        hip.hipDeviceGetName(name, 256, i)
        hip.hipDeviceTotalMem(ctypes.byref(total), i)
        found.append({"name": name.value.decode("utf-8", "replace"), "totalMb": total.value >> 20})
    return found


def pick_device(found: list[dict[str, Any]], card: str) -> int:
    """The runtime also lists a Ryzen processor's built-in graphics, sometimes first, so go by name."""
    def plain(name: str) -> str:
        return " ".join(re.sub(r"\((TM|R)\)|\bAMD\b", " ", name, flags=re.IGNORECASE).lower().split())

    for i, d in enumerate(found):
        if plain(d["name"]) == plain(card):
            return i
    return max(range(len(found)), key=lambda i: found[i]["totalMb"], default=0)


def run(folder: Path, card: str, model: str, clip: str = "", compute: str = "float16",
        device: str = "cuda") -> dict[str, Any]:
    sys.path.insert(0, str(folder))
    import ctranslate2

    if not Path(ctranslate2.__file__).is_relative_to(folder):
        return {"ok": False, "error": "the wrong speech engine was loaded"}
    found = devices(folder)
    index = pick_device(found, card) if device == "cuda" else 0
    if device == "cuda":
        if ctranslate2.get_cuda_device_count() == 0:
            return {"ok": False, "error": "the AMD driver offers no compute device", "devices": found}
        if "float16" not in ctranslate2.get_supported_compute_types("cuda", index):
            return {"ok": False, "error": "the card doesn't offer float16", "devices": found}
    answer: dict[str, Any] = {"ok": True, "device": index, "devices": found, "engine": ctranslate2.__version__}
    if not model:
        return answer
    import numpy as np
    from faster_whisper import WhisperModel

    started = time.monotonic()
    whisper = WhisperModel(model, device=device, device_index=index, compute_type=compute,
                           cpu_threads=0 if device == "cuda" else os.cpu_count() or 4)
    answer["loadSeconds"] = round(time.monotonic() - started, 2)
    if clip:
        from pango_sidecar.pipeline.ingest import read_wav

        audio = read_wav(Path(clip))
    else:
        audio = np.random.default_rng(7).normal(0, 0.05, 5 * 16000).astype(np.float32)
    started = time.monotonic()
    segments, _ = whisper.transcribe(audio, language="en", beam_size=5, vad_filter=bool(clip), temperature=0.0,
                                     condition_on_previous_text=False, word_timestamps=True)
    text = " ".join(s.text.strip() for s in segments)
    answer["seconds"] = round(time.monotonic() - started, 2)
    if clip:
        answer.update(text=text, audioSeconds=round(len(audio) / 16000, 1))
    return answer


def main() -> int:
    if len(sys.argv) < 3:
        print("usage: rocm_probe pack_folder card_name [model_folder] [clip.wav compute_type device]", file=sys.stderr)
        return 2
    args = [*sys.argv[3:], "", "", "", ""]
    try:
        answer = run(Path(sys.argv[1]), sys.argv[2], args[0], args[1], args[2] or "float16", args[3] or "cuda")
    except Exception as exc:  # noqa: BLE001  # the parent needs a reason for any failure
        text = f"{type(exc).__name__}: {exc}"
        answer = {"ok": False, "error": text[:300], "outOfMemory": "out of memory" in text.lower()}
    print("\n" + json.dumps(answer), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
