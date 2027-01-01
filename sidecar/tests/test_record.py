# Icarus Pango addition — Apache-2.0
"""Capture source listing helpers, record argv builders, and a two-track MKV mux."""

from __future__ import annotations

import io
import json
import subprocess
from pathlib import Path

from pango_sidecar.pipeline import capture_sources, ingest, record
from pango_sidecar.protocol import serve


def test_prefer_roots_keeps_parent_discord():
    found = [
        {"pid": 10, "name": "Discord.exe", "parent": 1},
        {"pid": 11, "name": "Discord.exe", "parent": 10},
    ]
    assert capture_sources._prefer_roots(found) == [{"pid": 10, "name": "Discord.exe"}]


def test_recording_filename_strips_windows_illegal_characters():
    assert record.recording_filename('Haven scrim: A/B', "20270101-150000", "haven") == "Haven scrim AB.mkv"
    assert record.recording_filename("  ", "20270101-150000", "haven") == "haven-20270101-150000.mkv"
    assert record.recording_filename("CON", "20270101-150000", "bind") == "bind-20270101-150000.mkv"


def test_pad_pcm_fills_idle_loopback_gaps():
    pcm = bytearray(b"\x01\x00\x01\x00")  # one stereo frame
    record.pad_pcm(pcm, rate=10, channels=2, elapsed_s=1.0, slack_s=0.0)
    assert len(pcm) == 10 * 2 * 2
    assert pcm[:4] == b"\x01\x00\x01\x00"
    assert pcm[4:] == b"\x00" * (len(pcm) - 4)


def test_video_args_capture_the_valorant_hwnd_only():
    hwnd = record.video_args({"hwnd": 1234, "title": "VALORANT"})
    assert "gfxcapture=hwnd=1234" in hwnd[3]
    assert "capture_cursor=0" in hwnd[3]
    assert "ddagrab" not in hwnd[3]
    try:
        record.video_args(None)
    except Exception as exc:
        assert getattr(exc, "code", "") == "VALORANT_NOT_FOUND" or "VALORANT" in str(exc)
    else:
        raise AssertionError("missing window must not fall back to the desktop")


def test_choose_valorant_window_prefers_shipping_unreal_window():
    chosen = capture_sources.choose_valorant_window([
        {"hwnd": 1, "exe": "VALORANT.exe", "className": "Chrome_WidgetWin_0", "title": "VALORANT",
         "visible": True, "owned": False, "width": 800, "height": 600},
        {"hwnd": 2, "exe": "VALORANT-Win64-Shipping.exe", "className": "VALORANTUnrealWindow",
         "title": "VALORANT", "visible": True, "owned": False, "width": 1920, "height": 1080},
        {"hwnd": 3, "exe": "VALORANT-Win64-Shipping.exe", "className": "VALORANTUnrealWindow",
         "title": "VALORANT", "visible": True, "owned": True, "width": 1920, "height": 1080},
    ])
    assert chosen is not None and chosen["hwnd"] == 2
    assert capture_sources.choose_valorant_window([]) is None


def test_mux_args_label_game_and_comms(tmp_path: Path):
    args = record.mux_args(tmp_path / "v.mkv", tmp_path / "g.wav", tmp_path / "c.wav", tmp_path / "out.mkv")
    assert "title=game" in args and "title=comms" in args
    assert args[args.index("-map") + 1] == "0:v:0"


def test_list_capture_sources_protocol():
    inp = io.StringIO(json.dumps({"id": "1", "method": "list_capture_sources"}) + "\n")
    out = io.StringIO()
    serve(inp, out)
    resp = json.loads(out.getvalue().splitlines()[0])
    assert "playbackDevices" in resp["result"]
    assert "discord" in resp["result"]


def test_mux_writes_two_labelled_audio_tracks(tmp_path: Path):
    if not ingest.ffmpeg_available():
        return
    video = tmp_path / "v.mkv"
    game = tmp_path / "g.wav"
    comms = tmp_path / "c.wav"
    out = tmp_path / "match.mkv"
    subprocess.run(
        [ingest.ffmpeg_bin("ffmpeg"), "-v", "error", "-y", "-f", "lavfi", "-i", "color=c=black:s=320x240:d=0.4",
         "-c:v", "mpeg4", str(video)],
        check=True, stdin=subprocess.DEVNULL,
    )
    for path, freq in ((game, 440), (comms, 880)):
        subprocess.run(
            [ingest.ffmpeg_bin("ffmpeg"), "-v", "error", "-y", "-f", "lavfi", "-i", f"sine=f={freq}:d=0.4",
             "-ac", "2", "-ar", "48000", str(path)],
            check=True, stdin=subprocess.DEVNULL,
        )
    ingest.run_ffmpeg(record.mux_args(video, game, comms, out))
    info = ingest.probe(str(out))
    labels = [t.get("label") for t in info["audioTracks"]]
    assert labels == ["game", "comms"]
    assert len(info["audioTracks"]) == 2


def test_record_translate_flag_defaults_on_and_can_be_disabled():
    from pango_sidecar.pipeline.speech_languages import wants_translate

    assert record.translate_requested({}) is True
    assert record.translate_requested({"translate": None}) is True
    assert record.translate_requested({"translate": False}) is False
    assert record.translate_requested({"translate": True}) is True
    assert wants_translate("fi", record.translate_requested({})) is True
    assert wants_translate("fi", record.translate_requested({"translate": False})) is False
    assert wants_translate("en", record.translate_requested({"translate": True})) is False
