# Icarus Pango addition — Apache-2.0
"""Live captions from Discord PCM, using GPU (CUDA/ROCm) Whisper medium when available, with CPU small fallback.

Non-English speech is translated to English unless translate is off. English is transcribed as spoken.
Each caption carries source and confidence.
"""

from __future__ import annotations

import logging
import time
from collections.abc import Callable
from dataclasses import replace
from typing import Any

import numpy as np

from .ingest import SAMPLE_RATE

log = logging.getLogger("pango_sidecar")

WINDOW_S = 1.6
HOP_S = 0.8
GPU_WINDOW_S = 2.4
GPU_HOP_S = 1.2
GPU_BEAM_SIZE = 2
CPU_BEAM_SIZE = 1
MIN_RMS = 0.012
MAX_CAPTIONS = 4

ENGINES = ("auto", "gpu", "cpu")
LIVE_GPU_MODEL = "medium"
LIVE_CPU_MODEL = "small"
MIN_GPU_FREE_MB = 1200
FLOAT16_MIN_FREE_MB = 2200

VAD_PARAMETERS: dict[str, Any] = {
    "min_silence_duration_ms": 300,
    "speech_pad_ms": 150,
}

UTILITY_TERMS = (
    "smoke", "flash", "molly", "dart", "wall", "ult", "spike",
    "plant", "defuse", "rotate", "flank", "trade", "eco", "save",
    "default", "heaven", "hell", "mid", "short", "long", "A site", "B site", "C site",
)


def normalize_engine(engine: str | None) -> str:
    value = (engine or "auto").strip().lower()
    return value if value in ENGINES else "auto"


def _plain(text: str) -> str:
    return " ".join("".join(c for c in text.lower() if c.isalnum() or c.isspace()).split())


def live_vocab_hints(map_name: str | None = None, agents: list[str] | None = None) -> tuple[str, str]:
    """Concise VALORANT prompt and hotwords: map sites/callouts, agents, and utility names."""
    from . import vocab as V

    try:
        vocab = V.load()
    except Exception:  # noqa: BLE001
        prompt = "VALORANT comms: " + ", ".join(UTILITY_TERMS) + "."
        return prompt, ", ".join(UTILITY_TERMS[:15])

    callouts = [c for c in vocab.callouts(map_name) if "Spawn" not in c] if map_name else []
    agent_names = list(agents) if agents else sorted(vocab.agents)
    display = (vocab.map_name(map_name) or map_name.title()) if map_name else None

    prompt_terms: list[str] = []
    for item in (*callouts[:18], *agent_names[:14], *UTILITY_TERMS):
        if item not in prompt_terms:
            prompt_terms.append(item)
    head = f"VALORANT {display} team comms: " if display else "VALORANT team comms: "
    fitted = V._fit(prompt_terms, max(40, V.PROMPT_TOKENS - V.estimate_tokens(head)))
    prompt = head + ", ".join(fitted) + "."

    hotword_terms = (V.area_words(callouts) if callouts else []) + agent_names[:12] + list(UTILITY_TERMS[:12])
    deduped: list[str] = []
    for w in hotword_terms:
        if w not in deduped:
            deduped.append(w)
    hotwords = ", ".join(V._fit(deduped, V.HOTWORD_TOKENS))
    return prompt, hotwords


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

    def __init__(self, transcribe: Callable[[np.ndarray], list[dict[str, Any]]] | None = None, *,
                 window_s: float = WINDOW_S, hop_s: float = HOP_S):
        self._transcribe = transcribe
        self._window_s = float(window_s)
        self._hop_s = float(hop_s)
        self._buf = np.zeros(0, dtype=np.float32)
        self._heard = 0  # samples consumed from the start of the session
        self._origin = 0
        self._last_plain = ""
        self._last_end_ms = -10_000

    def feed(self, mono16k: np.ndarray) -> list[dict[str, Any]]:
        if mono16k.size:
            self._buf = np.concatenate([self._buf, mono16k])
        out: list[dict[str, Any]] = []
        window = int(self._window_s * SAMPLE_RATE)
        hop = int(self._hop_s * SAMPLE_RATE)
        dedup_gap_ms = int(self._hop_s * 2000)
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
                cap_start = start_ms + int(cap.get("startMs") or 0)
                cap_end = start_ms + int(cap.get("endMs") or int(self._window_s * 1000))
                plain = _plain(text)
                if plain and plain == self._last_plain and cap_start - self._last_end_ms <= dedup_gap_ms:
                    continue
                self._last_plain = plain
                self._last_end_ms = cap_end
                out.append({
                    "text": text,
                    "rawText": cap.get("rawText") or text,
                    "confidence": float(cap.get("confidence") or 0.0),
                    "source": cap.get("source") or "asr",
                    "startMs": cap_start,
                    "endMs": cap_end,
                })
        return out[-MAX_CAPTIONS:]


def whisper_captions(model: Any, language: str = "fi", translate: bool = True, *,
                     map_name: str | None = None, beam_size: int = CPU_BEAM_SIZE,
                     use_vocab: bool = False) -> Callable[[np.ndarray], list[dict[str, Any]]]:
    """faster-whisper captions. Non-English speech is translated to English unless translate is off."""
    from . import asr
    from .speech_languages import wants_translate

    task = "translate" if wants_translate(language, translate) else "transcribe"
    prompt, hotwords = live_vocab_hints(map_name) if (use_vocab or map_name) else ("", "")

    def run(audio: np.ndarray) -> list[dict[str, Any]]:
        kwargs: dict[str, Any] = {
            "language": language,
            "task": task,
            "beam_size": beam_size,
            "vad_filter": True,
            "vad_parameters": VAD_PARAMETERS,
            "condition_on_previous_text": False,
            "word_timestamps": False,
        }
        if prompt:
            kwargs["initial_prompt"] = prompt
        if hotwords:
            kwargs["hotwords"] = hotwords
        segs, _ = model.transcribe(audio, **kwargs)
        out = []
        for seg in segs:
            text = (seg.text or "").strip()
            if not text:
                continue
            avg_logprob = float(getattr(seg, "avg_logprob", -0.4))
            no_speech_prob = float(getattr(seg, "no_speech_prob", 0.0))
            if no_speech_prob > asr.NO_SPEECH_DROP and avg_logprob < asr.LOGPROB_DROP:
                continue
            conf = float(min(1.0, max(0.0, np.exp(avg_logprob))))
            if _plain(text) in asr.STOCK_PHRASES and conf < asr.STOCK_MIN_CONFIDENCE:
                continue
            out.append({
                "text": text, "rawText": text, "confidence": round(conf, 3), "source": "asr",
                "startMs": int(seg.start * 1000), "endMs": int(seg.end * 1000),
            })
        return out

    return run


def whisper_translate(model: Any) -> Callable[[np.ndarray], list[dict[str, Any]]]:
    """Finnish-to-English captions."""
    return whisper_captions(model, "fi")


def _cuda_compute_type(free_mb: int | None, is_radeon: bool) -> str:
    if is_radeon:
        return "float16"
    if free_mb is not None and free_mb < FLOAT16_MIN_FREE_MB:
        try:
            import ctranslate2

            if "int8_float16" in ctranslate2.get_supported_compute_types("cuda"):
                return "int8_float16"
        except Exception:  # noqa: BLE001
            pass
    return "float16"


def live_engine_status(engine: str = "auto") -> dict[str, Any]:
    """What live captions will run on this PC for the requested engine, plus any Auto fallback reason."""
    from ..assets import hardware, rocm
    from . import asr

    requested = normalize_engine(engine)
    asr.register_cuda_dlls()
    card = hardware.gpu()
    radeon = rocm.card()
    usable = asr.cuda_available()
    free_mb = card.free_mb if card is not None else None
    total_mb = card.total_mb if card is not None else None
    gpu_name = card.name if card is not None else None
    gpu_kind = card.kind if card is not None else None

    fallback_reason: str | None = None
    if requested == "cpu":
        active_device, active_model, compute_type = "cpu", LIVE_CPU_MODEL, "int8"
    elif not usable:
        active_device, active_model, compute_type = "cpu", LIVE_CPU_MODEL, "int8"
        if radeon is not None:
            fallback_reason = f"{rocm.check(radeon).reason} Using CPU (Whisper small)."
        elif card is not None and card.kind != "nvidia":
            fallback_reason = f"{card.name} can't run CUDA live captions; falling back to CPU (Whisper small)."
        else:
            fallback_reason = "No usable GPU found; falling back to CPU (Whisper small)."
    elif free_mb is not None and free_mb < MIN_GPU_FREE_MB:
        active_device, active_model, compute_type = "cpu", LIVE_CPU_MODEL, "int8"
        fallback_reason = (
            f"Only {free_mb} MB free VRAM on {gpu_name or 'GPU'} (need {MIN_GPU_FREE_MB} MB); "
            "falling back to CPU (Whisper small)."
        )
    else:
        active_device = "cuda"
        active_model = LIVE_GPU_MODEL
        compute_type = _cuda_compute_type(free_mb, radeon is not None)

    return {
        "requested": requested,
        "activeDevice": active_device,
        "activeModel": active_model,
        "computeType": compute_type,
        "gpuAvailable": bool(usable and (free_mb is None or free_mb >= MIN_GPU_FREE_MB)),
        "gpuName": gpu_name,
        "gpuKind": gpu_kind,
        "freeVramMb": free_mb,
        "totalVramMb": total_mb,
        "fallbackReason": fallback_reason,
    }


def _load_gpu_live_model(allow_download: bool, compute_type: str, ctx: Any | None) -> tuple[Any, dict[str, Any]]:
    from ..assets import rocm
    from . import asr

    preset = replace(asr.preset_for("live_gpu"), compute_type=compute_type)
    radeon = rocm.card()
    if radeon is not None:
        asr._need_model(asr.MODELS[preset.model], ctx, allow_download, None)
        tried = rocm.check(radeon, asr.model_dir(asr.MODELS[preset.model], None), ctx)
        where = rocm.folder(rocm.SPEECH, radeon.gfx)
        if not tried.ok or where is None:
            raise RuntimeError(tried.reason)
        rocm.activate(where)
        preset = replace(preset, device_index=tried.device, radeon=True)
        try:
            model = asr._build(preset, ctx, allow_download, None)
        except Exception:
            if not rocm.loaded():
                rocm.deactivate(where)
            raise
    else:
        asr.register_cuda_dlls()
        model = asr._build(preset, ctx, allow_download, None)
    return model, {"device": "cuda", "model": preset.model, "computeType": preset.compute_type}


def load_live_model_detailed(allow_download: bool, engine: str = "auto",
                             ctx: Any | None = None) -> tuple[Any | None, str | None, dict[str, Any]]:
    """Load live ASR model for engine ('auto', 'gpu', 'cpu'). Returns (model, warning, meta)."""
    from . import asr

    requested = normalize_engine(engine)
    if requested == "cpu":
        try:
            model, preset, warnings = asr.load_model("cpu", ctx=ctx, allow_download=allow_download)
            meta = {"requested": "cpu", "device": preset.device, "model": preset.model,
                    "computeType": preset.compute_type, "fallback": False}
            log.info("Live captions engine: CPU (%s %s)", preset.model, preset.compute_type)
            return model, warnings[0] if warnings else None, meta
        except Exception as exc:  # noqa: BLE001
            log.warning("Live captions CPU load failed: %s", exc)
            return None, f"Live captions are off: {exc}", {
                "requested": "cpu", "device": "none", "model": None, "computeType": None, "fallback": False,
            }

    status = live_engine_status(requested)
    if status["activeDevice"] == "cuda":
        try:
            model, built = _load_gpu_live_model(allow_download, status["computeType"], ctx)
            meta = {
                "requested": requested,
                "device": built["device"],
                "model": built["model"],
                "computeType": built["computeType"],
                "gpuName": status["gpuName"],
                "fallback": False,
            }
            log.info("Live captions engine: GPU %s (%s %s)", status["gpuName"] or "cuda",
                     built["model"], built["computeType"])
            return model, None, meta
        except Exception as exc:  # noqa: BLE001
            reason = f"GPU live captions failed to start ({exc})."
            log.warning("%s", reason)
            if requested == "gpu":
                return None, f"{reason} Switch Live captions engine to Auto or CPU.", {
                    "requested": "gpu", "device": "none", "model": None, "computeType": None,
                    "gpuName": status["gpuName"], "fallback": False, "error": str(exc),
                }
            fallback_warn = f"{reason} Falling back to CPU (Whisper small)."
    else:
        reason = status["fallbackReason"] or "GPU isn't available for live captions."
        log.warning("Live captions GPU unavailable (%s): %s", requested, reason)
        if requested == "gpu":
            return None, f"GPU live captions couldn't start: {reason} Switch Live captions engine to Auto or CPU.", {
                "requested": "gpu", "device": "none", "model": None, "computeType": None,
                "gpuName": status["gpuName"], "fallback": False, "error": reason,
            }
        fallback_warn = reason

    # Auto fallback to CPU small
    try:
        model, preset, warnings = asr.load_model("cpu", ctx=ctx, allow_download=allow_download)
        warn = fallback_warn or (warnings[0] if warnings else None)
        meta = {
            "requested": requested, "device": preset.device, "model": preset.model,
            "computeType": preset.compute_type, "gpuName": status["gpuName"],
            "fallback": True, "fallbackReason": warn,
        }
        log.info("Live captions fell back to CPU (%s %s): %s", preset.model, preset.compute_type, warn)
        return model, warn, meta
    except Exception as exc:  # noqa: BLE001
        log.warning("Live captions CPU fallback also failed: %s", exc)
        return None, f"Live captions are off: {exc}", {
            "requested": requested, "device": "none", "model": None, "computeType": None,
            "fallback": True, "error": str(exc),
        }


def load_live_model(allow_download: bool, engine: str = "auto", ctx: Any | None = None) -> tuple[Any | None, str | None]:
    """Load the live captions Whisper model. Returns (model, warning)."""
    model, warn, _meta = load_live_model_detailed(allow_download, engine=engine, ctx=ctx)
    return model, warn


def caption_delay_ms(speech_end: float, shown_at: float) -> int:
    return max(0, round((shown_at - speech_end) * 1000))


def now() -> float:
    return time.monotonic()
