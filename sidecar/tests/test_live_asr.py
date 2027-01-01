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
