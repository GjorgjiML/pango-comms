# Icarus Pango addition — Apache-2.0
"""Live caption buffering and Finnish translate kwargs, without a real Whisper model."""

from __future__ import annotations

import numpy as np

from pango_sidecar.pipeline import live_asr
from pango_sidecar.pipeline.ingest import SAMPLE_RATE


def test_pcm_stereo_to_mono_16k():
    rate = 48000
    t = np.arange(rate // 10)
    left = (np.sin(2 * np.pi * 440 * t / rate) * 10000).astype(np.int16)
    stereo = np.column_stack([left, left]).reshape(-1)
    mono = live_asr.pcm_s16_to_mono16k(stereo.tobytes(), rate, 2)
    assert mono.dtype == np.float32
    assert abs(mono.size - SAMPLE_RATE // 10) <= 2


def test_live_translator_skips_silence_and_emits_speech():
    heard = []

    def fake(chunk):
        heard.append(chunk.size)
        return [{"text": "two B", "rawText": "kaksi B", "confidence": 0.8, "source": "asr",
                 "startMs": 0, "endMs": 800}]

    live = live_asr.LiveTranslator(fake)
    silence = np.zeros(int(live_asr.WINDOW_S * SAMPLE_RATE), dtype=np.float32)
    assert live.feed(silence) == []
    speech = np.full(int(live_asr.WINDOW_S * SAMPLE_RATE), 0.2, dtype=np.float32)
    caps = live.feed(speech)
    assert caps and caps[0]["text"] == "two B" and caps[0]["source"] == "asr"
    assert caps[0]["confidence"] == 0.8
    assert heard


def test_whisper_translate_asks_for_finnish_english():
    calls = []

    class Fake:
        def transcribe(self, audio, **kw):
            calls.append(kw)
            seg = type("S", (), {"text": " rotate B", "start": 0.1, "end": 0.6, "avg_logprob": -0.2})()
            return iter([seg]), None

    run = live_asr.whisper_translate(Fake())
    out = run(np.zeros(1600, dtype=np.float32))
    assert calls[0]["language"] == "fi" and calls[0]["task"] == "translate"
    assert out[0]["text"] == "rotate B"


def test_whisper_captions_transcribe_english_and_translate_swedish():
    calls = []

    class Fake:
        def transcribe(self, audio, **kw):
            calls.append(kw)
            seg = type("S", (), {"text": " default", "start": 0.0, "end": 0.4, "avg_logprob": -0.2})()
            return iter([seg]), None

    live_asr.whisper_captions(Fake(), "en")(np.zeros(1600, dtype=np.float32))
    live_asr.whisper_captions(Fake(), "sv")(np.zeros(1600, dtype=np.float32))
    assert calls[0]["language"] == "en" and calls[0]["task"] == "transcribe"
    assert calls[1]["language"] == "sv" and calls[1]["task"] == "translate"


def test_whisper_captions_can_keep_the_spoken_language():
    calls = []

    class Fake:
        def transcribe(self, audio, **kw):
            calls.append(kw)
            seg = type("S", (), {"text": " kaanto B", "start": 0.0, "end": 0.4, "avg_logprob": -0.2})()
            return iter([seg]), None

    live_asr.whisper_captions(Fake(), "fi", translate=False)(np.zeros(1600, dtype=np.float32))
    live_asr.whisper_captions(Fake(), "sv", translate=True)(np.zeros(1600, dtype=np.float32))
    live_asr.whisper_captions(Fake(), "en", translate=False)(np.zeros(1600, dtype=np.float32))
    assert calls[0]["language"] == "fi" and calls[0]["task"] == "transcribe"
    assert calls[1]["language"] == "sv" and calls[1]["task"] == "translate"
    assert calls[2]["language"] == "en" and calls[2]["task"] == "transcribe"


def test_missing_translate_still_translates_non_english():
    calls = []

    class Fake:
        def transcribe(self, audio, **kw):
            calls.append(kw)
            return iter(()), None

    live_asr.whisper_captions(Fake(), "fi")(np.zeros(1600, dtype=np.float32))
    assert calls[0]["task"] == "translate"


def test_normalize_engine_defaults_to_auto():
    assert live_asr.normalize_engine(None) == "auto"
    assert live_asr.normalize_engine("") == "auto"
    assert live_asr.normalize_engine("unknown") == "auto"
    assert live_asr.normalize_engine("GPU") == "gpu"
    assert live_asr.normalize_engine("cpu") == "cpu"


def test_live_vocab_hints_include_map_agents_and_utility():
    prompt, hotwords = live_asr.live_vocab_hints("ascent")
    assert "Ascent" in prompt
    assert "VALORANT" in prompt
    assert hotwords
    assert any(term in prompt.lower() for term in ("smoke", "spike", "heaven", "mid", "a site"))


def test_whisper_captions_filters_stock_hallucinations_and_passes_vad_and_vocab():
    calls = []

    class Fake:
        def transcribe(self, audio, **kw):
            calls.append(kw)
            segs = [
                type("S", (), {"text": " Thank you for watching", "start": 0.0, "end": 0.5,
                                "avg_logprob": -0.9, "no_speech_prob": 0.2})(),
                type("S", (), {"text": " silence", "start": 0.5, "end": 0.9,
                                "avg_logprob": -1.5, "no_speech_prob": 0.8})(),
                type("S", (), {"text": " one heaven", "start": 0.9, "end": 1.4,
                                "avg_logprob": -0.2, "no_speech_prob": 0.05})(),
            ]
            return iter(segs), None

    run = live_asr.whisper_captions(Fake(), "en", translate=False, map_name="ascent", beam_size=2, use_vocab=True)
    out = run(np.zeros(1600, dtype=np.float32))
    assert calls[0]["beam_size"] == 2
    assert calls[0]["vad_filter"] is True
    assert "vad_parameters" in calls[0]
    assert "initial_prompt" in calls[0] and "hotwords" in calls[0]
    assert [c["text"] for c in out] == ["one heaven"]


def test_live_translator_deduplicates_overlapping_identical_captions():
    t = live_asr.LiveTranslator(
        lambda _a: [{"text": "rotate B", "confidence": 0.9, "startMs": 0, "endMs": 600}],
        window_s=2.4, hop_s=1.2,
    )
    tone = np.full(int(16000 * 3.8), 0.1, dtype=np.float32)
    caps = t.feed(tone)
    assert [c["text"] for c in caps] == ["rotate B"]


def test_auto_falls_back_to_cpu_small_when_gpu_vram_is_low(monkeypatch):
    from pango_sidecar.assets import hardware, rocm
    from pango_sidecar.pipeline import asr

    monkeypatch.setattr(asr, "register_cuda_dlls", lambda: [])
    monkeypatch.setattr(asr, "cuda_available", lambda: True)
    monkeypatch.setattr(rocm, "card", lambda: None)
    monkeypatch.setattr(hardware, "gpu", lambda: hardware.Gpu("RTX 3070", 8192, 600, "591.86", kind="nvidia"))

    status = live_asr.live_engine_status("auto")
    assert status["activeDevice"] == "cpu"
    assert status["activeModel"] == "small"
    assert "600 MB" in (status["fallbackReason"] or "")

    loaded = []
    monkeypatch.setattr(asr, "load_model", lambda preset, **kw: (loaded.append(preset) or "CPU_MODEL", asr.PRESETS["cpu"], []))
    model, warn, meta = live_asr.load_live_model_detailed(False, engine="auto")
    assert model == "CPU_MODEL"
    assert loaded == ["cpu"]
    assert meta["fallback"] is True
    assert "600 MB" in (warn or "")


def test_auto_falls_back_to_cpu_when_gpu_init_raises_and_forced_gpu_does_not(monkeypatch):
    from pango_sidecar.assets import hardware, rocm
    from pango_sidecar.pipeline import asr

    monkeypatch.setattr(asr, "register_cuda_dlls", lambda: [])
    monkeypatch.setattr(asr, "cuda_available", lambda: True)
    monkeypatch.setattr(rocm, "card", lambda: None)
    monkeypatch.setattr(hardware, "gpu", lambda: hardware.Gpu("RTX 3070", 8192, 5000, "591.86", kind="nvidia"))
    monkeypatch.setattr(live_asr, "_load_gpu_live_model", lambda *a, **kw: (_ for _ in ()).throw(RuntimeError("CUDA OOM")))
    monkeypatch.setattr(asr, "load_model", lambda preset, **kw: ("CPU_MODEL", asr.PRESETS["cpu"], []))

    model, warn, meta = live_asr.load_live_model_detailed(False, engine="auto")
    assert model == "CPU_MODEL"
    assert meta["fallback"] is True
    assert "CUDA OOM" in (warn or "")

    model_g, warn_g, meta_g = live_asr.load_live_model_detailed(False, engine="gpu")
    assert model_g is None
    assert meta_g["device"] == "none"
    assert "CUDA OOM" in (warn_g or "")
