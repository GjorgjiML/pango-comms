# Icarus Pango addition — Apache-2.0
"""Live captions from Discord PCM, on the processor with Whisper small.

Non-English speech is translated to English. English is transcribed as spoken.

The GPU stays with VALORANT during a match. Each caption carries source and confidence.
"""

from __future__ import annotations

import time
from collections.abc import Callable
from typing import Any

import numpy as np

from .ingest import SAMPLE_RATE

WINDOW_S = 1.6
HOP_S = 0.8
MIN_RMS = 0.012
MAX_CAPTIONS = 4


def pcm_s16_to_mono16k(pcm: bytes, rate: int, channels: int) -> np.ndarray:
    if not pcm:
        return np.zeros(0, dtype=np.float32)
    samples = np.frombuffer(pcm, dtype=np.int16).astype(np.float32) / 32768.0
    if channels > 1:
        samples = samples.reshape(-1, channels).mean(axis=1)
    if rate == SAMPLE_RATE:
        return samples
    if samples.size == 0:
        return samples
    duration = samples.size / rate
    target = max(1, round(duration * SAMPLE_RATE))
    x_old = np.linspace(0.0, 1.0, samples.size, endpoint=False)
    x_new = np.linspace(0.0, 1.0, target, endpoint=False)
    return np.interp(x_new, x_old, samples).astype(np.float32)


class LiveTranslator:
    """Accumulates mono 16 kHz audio and emits translated captions."""

    def __init__(self, transcribe: Callable[[np.ndarray], list[dict[str, Any]]] | None = None):
        self._transcribe = transcribe
        self._buf = np.zeros(0, dtype=np.float32)
        self._heard = 0  # samples consumed from the start of the session
        self._origin = 0

    def feed(self, mono16k: np.ndarray) -> list[dict[str, Any]]:
        if mono16k.size:
            self._buf = np.concatenate([self._buf, mono16k])
        out: list[dict[str, Any]] = []
        window = int(WINDOW_S * SAMPLE_RATE)
        hop = int(HOP_S * SAMPLE_RATE)
        while self._buf.size >= window:
            chunk = self._buf[:window]
            self._buf = self._buf[hop:]
            start_ms = int(self._origin / SAMPLE_RATE * 1000)
            self._origin += hop
            rms = float(np.sqrt(np.mean(np.square(chunk)))) if chunk.size else 0.0
            if rms < MIN_RMS or self._transcribe is None:
                continue
            for cap in self._transcribe(chunk):
                text = (cap.get("text") or "").strip()
                if not text:
                    continue
                out.append({
                    "text": text,
                    "rawText": cap.get("rawText") or text,
                    "confidence": float(cap.get("confidence") or 0.0),
                    "source": cap.get("source") or "asr",
                    "startMs": start_ms + int(cap.get("startMs") or 0),
                    "endMs": start_ms + int(cap.get("endMs") or int(WINDOW_S * 1000)),
                })
        return out[-MAX_CAPTIONS:]


def whisper_captions(model: Any, language: str = "fi", translate: bool = True) -> Callable[[np.ndarray], list[dict[str, Any]]]:
    """faster-whisper captions. Non-English speech is translated to English unless translate is off."""
    from .speech_languages import wants_translate

    task = "translate" if wants_translate(language, translate) else "transcribe"

    def run(audio: np.ndarray) -> list[dict[str, Any]]:
        segs, _ = model.transcribe(
            audio, language=language, task=task, beam_size=1, vad_filter=True,
            condition_on_previous_text=False, word_timestamps=False,
        )
        out = []
        for seg in segs:
            text = (seg.text or "").strip()
            if not text:
                continue
            conf = float(min(1.0, max(0.0, np.exp(getattr(seg, "avg_logprob", -0.4)))))
            out.append({
                "text": text, "rawText": text, "confidence": round(conf, 3), "source": "asr",
                "startMs": int(seg.start * 1000), "endMs": int(seg.end * 1000),
            })
        return out

    return run


def whisper_translate(model: Any) -> Callable[[np.ndarray], list[dict[str, Any]]]:
    """Finnish-to-English captions."""
    return whisper_captions(model, "fi")


def load_live_model(allow_download: bool) -> tuple[Any | None, str | None]:
    """Whisper small on the CPU. Returns (model, warning)."""
    from . import asr

    try:
        model, _preset, warnings = asr.load_model("cpu", allow_download=allow_download)
        return model, warnings[0] if warnings else None
    except Exception as exc:  # noqa: BLE001
        return None, f"Live captions are off: {exc}"


def caption_delay_ms(speech_end: float, shown_at: float) -> int:
    return max(0, round((shown_at - speech_end) * 1000))


def now() -> float:
    return time.monotonic()
