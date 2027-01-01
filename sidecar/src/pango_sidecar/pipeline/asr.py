# Icarus Pango addition — Apache-2.0
"""Stage 6: comms transcription with faster-whisper.

Presets: `accurate` = large-v3 fp16 on CUDA, `fast` = large-v3-turbo fp16 on CUDA, `cpu` = small int8 (used
automatically, with a warning, when no GPU is usable). A Radeon RX card runs the same two GPU presets through
AMD's build of CTranslate2 (`assets/rocm.py`), which also calls its device "cuda". Settings: language "en" unless the caller asks for Finnish, Silero VAD, no conditioning
on previous text (anti-hallucination), word timestamps, and an initial prompt + hotwords from the vocab for the map.

Each round is transcribed as its own window so results stream to the UI round by round. A round owns the audio
from its buy start to the next round's buy start (so post-round talk stays with the round that just ended); the
window is padded by 2 s each side and segments are kept by the round whose span holds their midpoint.

Models are downloaded only when the user agrees (`allowDownload`), from a pinned Hugging Face commit, with the
weights checked against a pinned SHA-256. Loading never touches the network.
"""

from __future__ import annotations

import hashlib
import math
import os
import sys
import time
import urllib.request
from collections.abc import Callable
from dataclasses import dataclass, replace
from pathlib import Path
from typing import TYPE_CHECKING, Any

import numpy as np

from .. import settings
from ..protocol import SidecarError
from . import vocab as V
from .ingest import SAMPLE_RATE, analyses_root
from .vocab_correct import Corrector

if TYPE_CHECKING:
    from ..protocol import Context

# faster-whisper imports huggingface_hub; models load from local folders only, so keep the hub offline and quiet.
os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"

PAD_MS = 2000
POST_ROUND_MS = 7000
NO_SPEECH_DROP = 0.6  # with avg_logprob below LOGPROB_DROP: Whisper's own "this was silence" signal
LOGPROB_DROP = -1.0
# Phrases Whisper invents over noise. Kept only when it is confident (people do say "thank you").
STOCK_PHRASES = {"thank you", "thanks for watching", "thank you for watching", "bye", "you", "subtitles by",
                 "please subscribe"}
STOCK_MIN_CONFIDENCE = 0.75
REPEAT_MS = 1000  # the same text again within this gap is one utterance decoded twice
MODELS_DIR_ENV = "PANGO_MODELS_DIR"


@dataclass(frozen=True)
class ModelFile:
    name: str
    size: int
    sha256: str | None = None  # weights are hash-checked; the small text files are pinned by the commit


@dataclass(frozen=True)
class ModelSpec:
    name: str
    repo: str
    revision: str
    files: tuple[ModelFile, ...]
    licence: str = "MIT"

    @property
    def size(self) -> int:
        return sum(f.size for f in self.files)


MODELS = {
    "large-v3": ModelSpec("large-v3", "Systran/faster-whisper-large-v3", "edaa852ec7e145841d8ffdb056a99866b5f0a478", (
        ModelFile("config.json", 2394), ModelFile("preprocessor_config.json", 340),
        ModelFile("tokenizer.json", 2480617), ModelFile("vocabulary.json", 1068114),
        ModelFile("model.bin", 3087284237, "69f74147e3334731bc3a76048724833325d2ec74642fb52620eda87352e3d4f1"),
    )),
    "large-v3-turbo": ModelSpec(
        "large-v3-turbo", "mobiuslabsgmbh/faster-whisper-large-v3-turbo", "0a363e9161cbc7ed1431c9597a8ceaf0c4f78fcf", (
            ModelFile("config.json", 2263), ModelFile("preprocessor_config.json", 340),
            ModelFile("tokenizer.json", 2710337), ModelFile("vocabulary.json", 1068114),
            ModelFile("model.bin", 1617884929, "e76620f83d5f5b69efd3d87e3dc180c1bd21df9fbebacfd4335e5e1efcc018da"),
        )),
    "medium": ModelSpec("medium", "Systran/faster-whisper-medium", "08e178d48790749d25932bbc082711ddcfdfbc4f", (
        ModelFile("config.json", 2257), ModelFile("tokenizer.json", 2203239), ModelFile("vocabulary.txt", 459861),
        ModelFile("model.bin", 1527906378, "9b45e1009dcc4ab601eff815b61d80e60ce3fd8c74c1a14f4a282258286b51ae"),
    )),
    "small": ModelSpec("small", "Systran/faster-whisper-small", "536b0662742c02347bc0e980a01041f333bce120", (
        ModelFile("config.json", 2370), ModelFile("tokenizer.json", 2203239), ModelFile("vocabulary.txt", 459861),
        ModelFile("model.bin", 483546902, "3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671"),
    )),
}


@dataclass(frozen=True)
class Preset:
    model: str
    device: str
    compute_type: str
    beam_size: int = 5
    device_index: int = 0
    radeon: bool = False


PRESETS = {
    "accurate": Preset("large-v3", "cuda", "float16"),
    "fast": Preset("large-v3-turbo", "cuda", "float16"),
    "live_gpu": Preset("medium", "cuda", "float16", beam_size=2),
    "cpu": Preset("small", "cpu", "int8"),
}


def models_root() -> Path:
    """`PANGO_MODELS_DIR`, else the storage folder chosen in settings, else beside the analyses."""
    env = os.environ.get(MODELS_DIR_ENV)
    if env:
        return Path(env)
    chosen = settings.load().get("storageDir")
    return Path(chosen) / "models" if chosen else analyses_root().parent / "models"


def model_dir(spec: ModelSpec, root: Path | None = None) -> Path:
    return (root or models_root()) / f"faster-whisper-{spec.name}"


def model_present(spec: ModelSpec, root: Path | None = None) -> bool:
    d = model_dir(spec, root)
    return (d / ".verified").is_file() and all((d / f.name).is_file() and (d / f.name).stat().st_size == f.size
                                                for f in spec.files)


def preset_for(name: str) -> Preset:
    if name not in PRESETS:
        raise SidecarError("BAD_PARAMS", f"unknown asr preset {name!r}", "Pick accurate, fast or cpu for comms.")
    return PRESETS[name]


def model_status(preset: str) -> dict[str, Any]:
    """What this preset would use here. Without a usable GPU that is the small model, whatever was asked for."""
    from ..assets import rocm

    usable = cuda_available()
    p = preset_for(preset if usable else "cpu")
    spec = MODELS[p.model]
    radeon = None if usable else rocm.card()
    return {"preset": preset, "model": spec.name, "present": model_present(spec), "bytes": spec.size,
            "licence": spec.licence, "cuda": usable,
            "gpuNote": rocm.check(radeon).reason if radeon else None}


def download_model(spec: ModelSpec, ctx: Context | None = None, root: Path | None = None,
                   base_url: str = "https://huggingface.co") -> Path:
    """Fetch the pinned files, checking sizes and the weights' SHA-256. A failed check deletes the file."""
    d = model_dir(spec, root)
    d.mkdir(parents=True, exist_ok=True)
    (d / ".verified").unlink(missing_ok=True)
    done = 0
    for f in spec.files:
        target = d / f.name
        if target.is_file() and target.stat().st_size == f.size and f.sha256 is None:
            done += f.size
            continue
        part = target.with_suffix(target.suffix + ".partial")
        url = f"{base_url}/{spec.repo}/resolve/{spec.revision}/{f.name}"
        digest = hashlib.sha256()
        try:
            with urllib.request.urlopen(url, timeout=60) as r, open(part, "wb") as out:
                last = 0.0
                while chunk := r.read(1 << 20):
                    if ctx is not None:
                        ctx.check_cancelled()
                    out.write(chunk)
                    digest.update(chunk)
                    done += len(chunk)
                    if ctx is not None and time.monotonic() - last > 0.5:
                        last = time.monotonic()
                        ctx.progress("model", done / spec.size, f"Downloading the {spec.name} speech model")
        except SidecarError:
            part.unlink(missing_ok=True)
            raise
        except OSError as exc:
            part.unlink(missing_ok=True)
            raise SidecarError("MODEL_DOWNLOAD_FAILED", f"{url}: {exc}",
                               "The speech model couldn't be downloaded. Check the connection and retry.") from exc
        if part.stat().st_size != f.size or (f.sha256 and digest.hexdigest() != f.sha256):
            part.unlink(missing_ok=True)
            raise SidecarError("MODEL_CHECK_FAILED", f"{f.name}: size or SHA-256 mismatch",
                               "The downloaded speech model didn't match its checksum, so it was deleted.")
        part.replace(target)
    (d / ".verified").write_text(spec.revision, encoding="utf-8")
    return d


def register_cuda_dlls() -> list[str]:
    """Make cuBLAS/cuDNN from the nvidia-* wheels loadable on Windows (CTranslate2 loads them by name)."""
    if sys.platform != "win32":
        return []
    added = []
    for base in map(Path, sys.path):
        nvidia = base / "nvidia"
        if not nvidia.is_dir():
            continue
        for bin_dir in sorted(nvidia.glob("*/bin")):
            os.add_dll_directory(str(bin_dir))
            added.append(str(bin_dir))
    if added:
        os.environ["PATH"] = os.pathsep.join([*added, os.environ.get("PATH", "")])
    return added


def cuda_available() -> bool:
    """A GPU can transcribe here. For a Radeon card this must not import ctranslate2: that would load the
    installed build, and AMD's could then not be used until a restart."""
    from ..assets import rocm

    radeon = rocm.card()
    if radeon is not None:
        return rocm.check(radeon).ok
    register_cuda_dlls()
    try:
        import ctranslate2
    except ImportError:
        return False
    try:
        return ctranslate2.get_cuda_device_count() > 0
    except RuntimeError:
        return False


ON_PROCESSOR = "Comms were transcribed on the processor with the small model."


def _gpu_problem(radeon: Any | None, ctx: Context | None) -> str | None:
    """Why the GPU presets can't run here, as a warning for the match, or None when they can."""
    from ..assets import hardware, rocm

    if radeon is not None:
        tried = rocm.check(radeon, ctx=ctx)
        return None if tried.ok else f"{tried.reason} {ON_PROCESSOR}"
    register_cuda_dlls()
    if cuda_available():
        return None
    card = hardware.gpu()
    if card is not None and card.kind != "nvidia":
        return (f"{card.name} can't run the speech model, so comms were transcribed on the processor "
                "with the small model.")
    return "No NVIDIA GPU was usable, so comms were transcribed on the processor with the small model."


def _need_model(spec: ModelSpec, ctx: Context | None, allow_download: bool, root: Path | None) -> None:
    if model_present(spec, root):
        return
    if not allow_download:
        raise SidecarError("MODEL_MISSING", f"{spec.name} is not downloaded",
                           f"The {spec.name} speech model ({spec.size / 1e9:.1f} GB) needs a one-time download.")
    download_model(spec, ctx, root)



FLOAT16_MIN_FREE_MB = 4200


def _free_vram_mb() -> int | None:
    from ..assets import hardware

    card = hardware.gpu()
    if card is None or card.kind != "nvidia":
        return None
    return card.free_mb


def device_label(preset: Preset) -> str:
    """Human label for progress and analysis notes."""
    from ..assets import hardware

    if preset.device != "cuda":
        return f"Transcribing on CPU · {preset.model}"
    card = hardware.gpu()
    name = card.name if card is not None else "GPU"
    return f"Transcribing on GPU ({name}) · {preset.model} {preset.compute_type}"


def _build_nvidia(preset: Preset, ctx: Context | None, allow_download: bool,
                  root: Path | None) -> tuple[Any, Preset, list[str]]:
    """Load the CUDA preset. Prefer float16; use int8_float16 when free VRAM is low; fall back to CPU small."""
    free_mb = _free_vram_mb()
    chosen = preset
    if preset.compute_type == "float16" and free_mb is not None and free_mb < FLOAT16_MIN_FREE_MB:
        try:
            import ctranslate2

            if "int8_float16" in ctranslate2.get_supported_compute_types("cuda"):
                chosen = replace(preset, compute_type="int8_float16")
        except Exception:  # noqa: BLE001
            pass
    try:
        return _build(chosen, ctx, allow_download, root), chosen, []
    except Exception as exc:  # noqa: BLE001
        if chosen.compute_type != "int8_float16":
            try:
                retry = replace(preset, compute_type="int8_float16")
                return _build(retry, ctx, allow_download, root), retry, [
                    f"GPU float16 could not start ({exc}); using int8_float16."
                ]
            except Exception as exc2:  # noqa: BLE001
                exc = exc2
        cpu = PRESETS["cpu"]
        model = _build(cpu, ctx, allow_download, root)
        return model, cpu, [
            f"GPU transcription could not start ({exc}). {ON_PROCESSOR}"
        ]


def load_model(preset_name: str, ctx: Context | None = None, allow_download: bool = False,
               root: Path | None = None) -> tuple[Any, Preset, list[str]]:
    """The WhisperModel for a preset, falling back to the CPU preset without a GPU. Returns (model, preset, warnings)."""
    from ..assets import rocm

    preset = preset_for(preset_name)
    if preset.device == "cpu":
        return _build(preset, ctx, allow_download, root), preset, []
    radeon = rocm.card()
    problem = _gpu_problem(radeon, ctx)
    if problem is None and radeon is None:
        return _build_nvidia(preset, ctx, allow_download, root)
    if problem is None:
        _need_model(MODELS[preset.model], ctx, allow_download, root)
        tried = rocm.check(radeon, model_dir(MODELS[preset.model], root), ctx)
        where = rocm.folder(rocm.SPEECH, radeon.gfx)
        problem = f"{tried.reason} {ON_PROCESSOR}"
        if tried.ok and where is not None:
            rocm.activate(where)
            preset = replace(preset, device_index=tried.device, radeon=True)
            try:
                return _build(preset, ctx, allow_download, root), preset, []
            except (RuntimeError, OSError, ImportError) as exc:
                problem = f"{radeon_failure(exc)} {ON_PROCESSOR}"
                if not rocm.loaded():
                    rocm.deactivate(where)
    preset = PRESETS["cpu"]
    return _build(preset, ctx, allow_download, root), preset, [problem]


def radeon_driver() -> str | None:
    """The driver of the Radeon card speech would use, or None on every other PC."""
    from ..assets import rocm

    card = rocm.card()
    return card.driver if card else None


def radeon_failure(exc: Exception) -> str:
    if "out of memory" in str(exc).lower():
        return "The graphics card ran out of memory for the speech model."
    return f"The AMD speech engine stopped ({str(exc)[:160]})."


def _build(preset: Preset, ctx: Context | None, allow_download: bool, root: Path | None) -> Any:
    spec = MODELS[preset.model]
    _need_model(spec, ctx, allow_download, root)
    try:
        from faster_whisper import WhisperModel
    except ImportError as exc:
        if preset.radeon and not isinstance(exc, ModuleNotFoundError):
            raise  # AMD's libraries didn't load here; load_model goes on with the processor
        raise SidecarError("ASR_MISSING", "faster-whisper is not installed",
                           "Transcription isn't installed. Run uv sync --extra asr in the sidecar folder.") from exc
    threads = os.cpu_count() or 4
    return WhisperModel(str(model_dir(spec, root)), device=preset.device, device_index=preset.device_index,
                        compute_type=preset.compute_type, cpu_threads=threads if preset.device == "cpu" else 0)


@dataclass(frozen=True)
class Window:
    round: int
    own_start: int
    own_end: int
    start: int
    end: int


def windows_for(rounds: list[dict], duration_ms: int, pad_ms: int = PAD_MS) -> list[Window]:
    out = []
    for i, r in enumerate(rounds):
        own_start = r["vodStartMs"] if i else max(0, r["vodStartMs"] - pad_ms)
        own_end = rounds[i + 1]["vodStartMs"] if i + 1 < len(rounds) else min(duration_ms, r["vodEndMs"] +
                                                                                 POST_ROUND_MS)
        out.append(Window(r["index"], own_start, own_end, max(0, own_start - pad_ms), min(duration_ms, own_end + pad_ms)))
    return out


def _confidence(words: list[dict], avg_logprob: float) -> float:
    if words:
        return round(sum(w["p"] for w in words) / len(words), 3)
    return round(min(1.0, math.exp(avg_logprob)), 3)


def to_segment(seg: Any, offset_ms: int, round_index: int, k: int) -> dict | None:
    """One faster-whisper segment as an analysis.json transcript segment (before vocab correction)."""
    text = (seg.text or "").strip()
    if not text or (seg.no_speech_prob > NO_SPEECH_DROP and seg.avg_logprob < LOGPROB_DROP):
        return None
    words = [{"w": w.word.strip(), "s": offset_ms + round(w.start * 1000), "e": offset_ms + round(w.end * 1000),
              "p": round(float(w.probability), 3)} for w in (seg.words or []) if w.word.strip()]
    return {
        "id": f"r{round_index}s{k}", "round": round_index,
        "vodStartMs": offset_ms + round(seg.start * 1000), "vodEndMs": offset_ms + round(seg.end * 1000),
        "text": text, "rawText": text, "words": words, "corrections": [],
        "confidence": _confidence(words, seg.avg_logprob), "source": "asr",
    }


def _plain(text: str) -> str:
    return " ".join("".join(c for c in text.lower() if c.isalnum() or c.isspace()).split())


def keep_segment(s: dict, previous: dict | None) -> bool:
    """False for stock phrases Whisper hallucinates over noise and for a repeat of the previous segment."""
    plain = _plain(s["rawText"])
    if plain in STOCK_PHRASES and s["confidence"] < STOCK_MIN_CONFIDENCE:
        return False
    return not (previous is not None and _plain(previous["rawText"]) == plain
                and s["vodStartMs"] - previous["vodStartMs"] <= REPEAT_MS)


def apply_corrections(segments: list[dict], corrector: Corrector) -> list[dict]:
    out = []
    for s in segments:
        basis = s["text"] if s.get("rawText") and s["text"] != s["rawText"] else s["rawText"]
        fixed = corrector.correct(basis)
        out.append({**s, "text": fixed.text, "corrections": [c.to_json() for c in fixed.corrections]})
    return out


def detect_language(model: Any, samples: np.ndarray, *, max_s: float = 30.0) -> str:
    """Detect the dominant spoken language in mono 16 kHz audio, defaulting to 'en'."""
    if samples.size == 0:
        return "en"
    window = int(max_s * SAMPLE_RATE)
    # Pick the loudest 30 s window so intro silence doesn't fool language detection.
    if samples.size <= window:
        snippet = samples
    else:
        step = max(1, window // 2)
        best_i, best_rms = 0, -1.0
        for i in range(0, samples.size - window + 1, step):
            seg = samples[i:i + window]
            rms = float(np.sqrt(np.mean(np.square(seg))))
            if rms > best_rms:
                best_rms, best_i = rms, i
        snippet = samples[best_i:best_i + window]
    try:
        _segs, info = model.transcribe(
            snippet, language=None, task="transcribe", beam_size=1, vad_filter=True,
            condition_on_previous_text=False, word_timestamps=False,
        )
        lang = getattr(info, "language", None)
        prob = float(getattr(info, "language_probability", 0.0) or 0.0)
        if isinstance(lang, str) and lang and prob >= 0.35:
            return lang.strip().lower()
    except Exception:  # noqa: BLE001
        pass
    return "en"


def translate_prompt(prompt: str) -> str | None:
    """Ask Whisper to write English, while keeping the map's VALORANT vocabulary."""
    body = (prompt or "").strip()
    lead = "Translate the team comms into natural English."
    return f"{lead} {body}".strip() if body else lead


def transcribe(model: Any, preset: Preset, samples: np.ndarray, windows: list[Window], prompt: str, hotwords: str,
               ctx: Context | None = None,
               on_round: Callable[[int, list[dict]], None] | None = None,
               language: str = "en", task: str = "transcribe") -> list[dict]:
    """Raw segments for every window, in order. on_round(round_index, segments) fires after each window."""
    total = sum(w.end - w.start for w in windows) or 1
    done = 0
    out: list[dict] = []
    for w in windows:
        if ctx is not None:
            ctx.check_cancelled()
            ctx.progress("asr", done / total, f"{device_label(preset)} · round {w.round + 1}")
        audio = samples[w.start * SAMPLE_RATE // 1000:w.end * SAMPLE_RATE // 1000]
        kept: list[dict] = []
        if audio.size:
            # English hotwords bias a translation toward copied callouts ("A on A").
            # Keep the VALORANT prompt, VAD and beam search, but drop hotwords while translating.
            segs, _ = model.transcribe(
                audio, language=language, task=task, beam_size=max(preset.beam_size, 5), vad_filter=True,
                condition_on_previous_text=False, word_timestamps=True,
                initial_prompt=(translate_prompt(prompt) if task == "translate" else (prompt or None)),
                hotwords=None if task == "translate" else (hotwords or None),
            )
            for seg in segs:
                if ctx is not None:
                    ctx.check_cancelled()
                s = to_segment(seg, w.start, w.round, len(kept))
                if s is not None and w.own_start <= (s["vodStartMs"] + s["vodEndMs"]) // 2 < w.own_end \
                        and keep_segment(s, kept[-1] if kept else None):
                    kept.append(s)
        out += kept
        done += w.end - w.start
        if on_round is not None:
            on_round(w.round, kept)
    return out


def prompt_for(map_name: str, agents: list[str] | None = None) -> tuple[str, str]:
    vocab = V.load()
    return V.build_prompt(vocab, map_name, agents), V.build_hotwords(vocab, map_name, agents)
