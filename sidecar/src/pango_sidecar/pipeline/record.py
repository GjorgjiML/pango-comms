# Icarus Pango addition — Apache-2.0
"""Record a VALORANT session: window video, desktop/game audio, Discord comms, optional live captions.

Writes an MKV with track 0 `game` and track 1 `comms` under the local recordings folder.
"""

from __future__ import annotations

import datetime as dt
import re
import subprocess
import threading
import time
import wave
from pathlib import Path
from typing import TYPE_CHECKING, Any

from ..protocol import SidecarError
from . import capture_sources, ingest, live_asr
from .proxy import ENCODERS
from .speech_languages import normalize_language

if TYPE_CHECKING:
    from ..protocol import Context

FPS = 30
PAD_SLACK_S = 0.12
_STOP = threading.Event()
_ACTIVE = threading.Lock()
_running = False


def pad_pcm(pcm: bytearray, *, rate: int, channels: int, elapsed_s: float,
            slack_s: float = PAD_SLACK_S) -> None:
    """Append silence when loopback skipped idle time, so the WAV stays on the session clock."""
    frame = max(1, channels) * 2
    want = int(max(0.0, elapsed_s) * rate)
    have = len(pcm) // frame
    slack = int(max(0.0, slack_s) * rate)
    if have + slack < want:
        pcm.extend(b"\x00" * ((want - have) * frame))


_RESERVED_NAMES = {
    "CON", "PRN", "AUX", "NUL",
    *(f"COM{i}" for i in range(1, 10)),
    *(f"LPT{i}" for i in range(1, 10)),
}


def recordings_root() -> Path:
    return ingest.analyses_root().parent / "recordings"


def recording_filename(name: str | None, stamp: str, map_name: str | None = None) -> str:
    """A Windows-safe MKV name. Empty input becomes `{map}-{stamp}.mkv`."""
    fallback = f"{map_name or 'match'}-{stamp}"
    raw = (name or "").strip() or fallback
    cleaned = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "", raw).strip(" .")
    cleaned = re.sub(r"\s+", " ", cleaned)[:80].strip(" .")
    if not cleaned or cleaned.upper() in _RESERVED_NAMES:
        cleaned = fallback
    if cleaned.lower().endswith(".mkv"):
        cleaned = cleaned[:-4].rstrip(" .") or fallback
    return f"{cleaned}.mkv"


def request_stop() -> bool:
    """Ask the running session to finish. True when a session was active."""
    if not _running:
        return False
    _STOP.set()
    return True


def video_args(window: dict[str, Any] | None) -> list[str]:
    """Windows Graphics Capture of the VALORANT window itself.

    Captures that window's own content, so windows on top of it, including the
    caption overlay, are not recorded. There is no desktop fallback.
    """
    if not window or not window.get("hwnd"):
        raise SidecarError(
            "VALORANT_NOT_FOUND",
            "VALORANT window not found",
            "Start VALORANT first. Recording captures the VALORANT window, not the desktop.",
        )
    src = (
        f"gfxcapture=hwnd={int(window['hwnd'])}:capture_cursor=0:capture_border=0:"
        f"display_border=0:max_framerate={FPS}"
    )
    return ["-f", "lavfi", "-i", src]


def mux_args(video: Path, game_wav: Path, comms_wav: Path, out: Path, *,
             language: str | None = None, translate: bool | None = None) -> list[str]:
    meta: list[str] = []
    if language:
        meta += ["-metadata", f"pango_language={language}"]
    if translate is not None:
        meta += ["-metadata", f"pango_translate={'true' if translate else 'false'}"]
    return [
        "-i", str(video), "-i", str(game_wav), "-i", str(comms_wav),
        "-map", "0:v:0", "-map", "1:a:0", "-map", "2:a:0",
        "-c:v", "copy", "-c:a", "aac", "-b:a", "160k",
        "-metadata:s:a:0", "title=game", "-metadata:s:a:1", "title=comms",
        *meta,
        "-shortest", str(out),
    ]


def list_capture_sources(_params: dict[str, Any] | None = None) -> dict[str, Any]:
    return capture_sources.list_sources()



def translate_requested(params: dict[str, Any]) -> bool:
    """Whether live captions should be translated to English.

    A missing flag keeps the current behaviour: translate non-English speech.
    """
    if "translate" not in params or params.get("translate") is None:
        return True
    return bool(params.get("translate"))


def record_start(params: dict[str, Any], ctx: Context) -> dict[str, Any]:
    global _running
    if not params.get("map"):
        raise SidecarError("BAD_PARAMS", "map is required", "Pick the map first.")
    side = params.get("startingSide")
    if side not in ("attack", "defense"):
        raise SidecarError("BAD_PARAMS", "startingSide is required", "Pick attack or defense.")
    try:
        normalize_language(params.get("language"), default="fi")
    except ValueError:
        raise SidecarError("BAD_PARAMS", f"language {params.get('language')!r}",
                           "Pick a language Whisper can hear.") from None
    if not ingest.ffmpeg_available():
        raise SidecarError("FFMPEG_MISSING", "ffmpeg/ffprobe not found", "ffmpeg is missing. Install it and retry.")

    sources = capture_sources.list_sources()
    game_device = params.get("gameDeviceId") or sources.get("defaultPlayback")
    if not game_device and not sources.get("playbackDevices"):
        raise SidecarError("NO_DESKTOP_AUDIO", "no playback device",
                           "No playback device was found, so desktop audio from the game can't be recorded.")

    if not _ACTIVE.acquire(blocking=False):
        raise SidecarError("BUSY", "a recording is already running", "A match is already being recorded.")
    _running = True
    _STOP.clear()
    try:
        return _run_session(params, ctx, sources, game_device)
    finally:
        _running = False
        _STOP.clear()
        _ACTIVE.release()


def _run_session(params: dict[str, Any], ctx: Context, sources: dict[str, Any],
                 game_device: str | None) -> dict[str, Any]:
    stamp = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    folder = Path(params["outDir"]) if params.get("outDir") else recordings_root() / stamp
    folder.mkdir(parents=True, exist_ok=True)
    video_path = folder / "video.mkv"
    game_wav = folder / "game.wav"
    comms_wav = folder / "comms.wav"
    language = normalize_language(params.get("language"), default="fi")
    out_path = folder / recording_filename(params.get("name"), stamp, params.get("map"))
    warnings: list[str] = []

    window = sources.get("valorantWindow")
    if not window or not window.get("hwnd"):
        raise SidecarError(
            "VALORANT_NOT_FOUND",
            "VALORANT window not found",
            "Start VALORANT first. Recording captures the VALORANT window, not the desktop.",
        )
    label = window.get("title") or "VALORANT"
    ctx.progress("record", 0.0, f"Recording the VALORANT window ({label})")
    if window.get("minimized"):
        warnings.append("VALORANT was minimized when recording started. Restore it so the game is captured.")

    video_proc, encoder = _start_video(video_path, window)
    game = _AudioWriter(game_wav, device_id=game_device)
    comms, comms_warning = _open_comms(params, sources)
    if comms_warning:
        warnings.append(comms_warning)
    comms_writer = _AudioWriter(comms_wav, capture=comms)

    live = None
    live_meta: dict[str, Any] | None = None
    captions_q: list[dict[str, Any]] = []
    if params.get("liveCaptions", True):
        engine = live_asr.normalize_engine(params.get("liveAsrEngine"))
        model, warn, live_meta = live_asr.load_live_model_detailed(
            bool(params.get("allowDownload")), engine=engine, ctx=ctx,
        )
        if warn:
            warnings.append(warn)
        # Missing translate keeps the current behaviour: non-English speech becomes English.
        translate = translate_requested(params)
        on_gpu = bool(live_meta and live_meta.get("device") == "cuda")
        beam_size = live_asr.GPU_BEAM_SIZE if on_gpu else live_asr.CPU_BEAM_SIZE
        win_s = live_asr.GPU_WINDOW_S if on_gpu else live_asr.WINDOW_S
        hop_s = live_asr.GPU_HOP_S if on_gpu else live_asr.HOP_S
        translator = live_asr.LiveTranslator(
            live_asr.whisper_captions(
                model, language, translate=translate,
                map_name=params.get("map"), beam_size=beam_size, use_vocab=True,
            ) if model else None,
            window_s=win_s,
            hop_s=hop_s,
        )
        live = translator

    try:
        game.start()
    except OSError as exc:
        _stop_video(video_proc)
        raise SidecarError("NO_DESKTOP_AUDIO", str(exc),
                           "Desktop audio from the game couldn't be recorded.") from exc
    try:
        comms_writer.start()
    except OSError as exc:
        warnings.append(f"Discord audio couldn't be captured: {exc}")
        comms_writer = _AudioWriter(comms_wav, capture=_SilentCapture())
        comms_writer.start()
    started = time.monotonic()
    frames_seen = 0
    last_health = 0.0
    try:
        while not _STOP.is_set() and not ctx.cancelled:
            time.sleep(0.1)
            if video_proc.poll() is not None:
                err = getattr(video_proc, "_pango_stderr", "") or "ffmpeg exited"
                raise SidecarError("RECORD_FAILED", str(err),
                                   "The game video stopped recording.")
            now = time.monotonic()
            if live is not None:
                pcm, rate, ch = comms_writer.take_pcm()
                if pcm:
                    caps = live.feed(live_asr.pcm_s16_to_mono16k(pcm, rate, ch))
                    for cap in caps:
                        ctx.emit("caption", **cap)
                        captions_q.append(cap)
            if now - last_health >= 0.5:
                last_health = now
                elapsed = int((now - started) * 1000)
                frames_seen = max(frames_seen, int((now - started) * FPS))
                ctx.emit("health", fps=FPS, gameSilent=game.silent, commsMissing=comms_writer.silent,
                         elapsedMs=elapsed)
                ctx.progress("record", 0.0, f"Recording {_mmss(elapsed)}")
            ctx.check_cancelled()
    finally:
        _STOP.set()
        game.stop()
        comms_writer.stop()
        _stop_video(video_proc)

    if ctx.cancelled:
        ctx.check_cancelled()

    ctx.progress("record", 0.8, "Saving the recording")
    if not video_path.is_file() or video_path.stat().st_size == 0:
        raise SidecarError("RECORD_FAILED", "video file missing", "The game video wasn't written.")
    game.close_wav()
    comms_writer.close_wav()
    ingest.run_ffmpeg(mux_args(video_path, game_wav, comms_wav, out_path, language=language, translate=translate_requested(params)), ctx)
    info = ingest.probe(str(out_path))
    duration_ms = info["durationMs"] or int((time.monotonic() - started) * 1000)
    fps = info.get("fps") or FPS
    ctx.progress("record", 1.0, "Recording saved")
    return {
        "path": str(out_path),
        "durationMs": duration_ms,
        "width": info.get("width"),
        "height": info.get("height"),
        "fps": fps,
        "audioTracks": info.get("audioTracks") or [
            {"index": 0, "label": "game"}, {"index": 1, "label": "comms"},
        ],
        "commsTrack": 1,
        "encoder": encoder,
        "map": params["map"],
        "startingSide": params["startingSide"],
        "language": language,
        "translate": translate_requested(params),
        "name": out_path.stem,
        "warnings": warnings,
        "captions": len(captions_q),
        "liveAsr": live_meta,
    }


def _open_comms(params: dict[str, Any], sources: dict[str, Any]) -> tuple[Any, str | None]:
    from .wasapi import LoopbackCapture

    pid = params.get("commsPid")
    if pid is None:
        discord = sources.get("discord") or []
        pid = discord[0]["pid"] if discord else None
    if pid is not None:
        cap = LoopbackCapture(pid=int(pid))
        try:
            cap.start()
            cap.stop()
            return LoopbackCapture(pid=int(pid)), None
        except OSError:
            pass
    device = params.get("commsDeviceId") or sources.get("defaultPlayback")
    warning = ("Discord audio couldn't be captured on its own, so the comms track is the playback device. "
               "Game sound may be mixed into it.")
    return LoopbackCapture(device_id=device), warning


def _start_video(path: Path, window: dict[str, Any] | None) -> tuple[subprocess.Popen[bytes], str]:
    last_err = ""
    for encoder, extra in ENCODERS:
        args = [
            ingest.ffmpeg_bin("ffmpeg"), "-hide_banner", "-v", "error", "-y",
            *video_args(window),
            "-vf", "hwdownload,format=bgra",
            "-an", "-c:v", encoder, *extra, "-pix_fmt", "yuv420p",
            "-flush_packets", "1", str(path),
        ]
        proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        _drain_stderr(proc)
        if _video_started(proc, path):
            return proc, encoder
        _stop_video(proc)
        last_err = getattr(proc, "_pango_stderr", "") or last_err
        path.unlink(missing_ok=True)
    raise SidecarError(
        "RECORD_FAILED",
        last_err,
        "The VALORANT window couldn't be recorded. Keep VALORANT open and try again.",
    )


def _video_started(proc: subprocess.Popen[bytes], path: Path, timeout_s: float = 3.0) -> bool:
    """True when ffmpeg is running and the MKV header has reached disk."""
    deadline = time.monotonic() + timeout_s
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            return False
        if path.is_file() and path.stat().st_size > 0:
            return True
        time.sleep(0.1)
    return proc.poll() is None and path.is_file() and path.stat().st_size > 0


def _drain_stderr(proc: subprocess.Popen[bytes]) -> None:
    """Keep ffmpeg from blocking on a full stderr pipe."""
    chunks: list[bytes] = []

    def run() -> None:
        if proc.stderr is None:
            return
        while True:
            piece = proc.stderr.read(4096)
            if not piece:
                break
            chunks.append(piece)
        proc._pango_stderr = b"".join(chunks).decode("utf-8", "replace")[-400:]  # type: ignore[attr-defined]

    threading.Thread(target=run, name="ffmpeg-stderr", daemon=True).start()


def _stop_video(proc: subprocess.Popen[bytes]) -> None:
    if proc.poll() is not None:
        return
    try:
        if proc.stdin:
            proc.stdin.write(b"q")
            proc.stdin.flush()
            proc.stdin.close()
        proc.wait(timeout=8)
    except Exception:  # noqa: BLE001
        proc.kill()
        proc.wait(timeout=2)


class _SilentCapture:
    """Stand-in when Discord loopback cannot start. The writer pads silence to the session clock."""

    rate = 48000
    channels = 2

    def start(self) -> None:
        return

    def read(self, timeout_s: float = 0.2) -> bytes:
        time.sleep(min(timeout_s, 0.05))
        return b""

    def stop(self) -> None:
        return


class _AudioWriter:
    def __init__(self, wav_path: Path, *, device_id: str | None = None, capture: Any | None = None):
        self.wav_path = wav_path
        self.device_id = device_id
        self.capture = capture
        self.silent = True
        self._pcm = bytearray()
        self._live = bytearray()
        self._lock = threading.Lock()
        self._thread: threading.Thread | None = None
        self._stop = threading.Event()
        self._ready = threading.Event()
        self._fail: BaseException | None = None
        self._t0 = 0.0
        self.rate = 48000
        self.channels = 2

    def start(self) -> None:
        self._ready.clear()
        self._fail = None
        self._stop.clear()
        self._thread = threading.Thread(target=self._loop, name=f"audio-{self.wav_path.name}", daemon=True)
        self._thread.start()
        if not self._ready.wait(8):
            self._stop.set()
            raise OSError("audio capture did not start")
        if self._fail is not None:
            raise OSError(str(self._fail)) from self._fail

    def _loop(self) -> None:
        try:
            if self.capture is None:
                from .wasapi import LoopbackCapture

                self.capture = LoopbackCapture(device_id=self.device_id)
            self.capture.start()
            self.rate = int(self.capture.rate)
            self.channels = int(self.capture.channels)
        except Exception as exc:  # noqa: BLE001
            self._fail = exc
            self._ready.set()
            return
        self._t0 = time.monotonic()
        self._ready.set()
        while not self._stop.is_set():
            try:
                chunk = self.capture.read(0.05)
            except OSError:
                break
            with self._lock:
                if chunk:
                    if any(chunk):
                        self.silent = False
                    self._pcm.extend(chunk)
                    self._live.extend(chunk)
                pad_pcm(self._pcm, rate=self.rate, channels=self.channels,
                        elapsed_s=time.monotonic() - self._t0)
        with self._lock:
            pad_pcm(self._pcm, rate=self.rate, channels=self.channels,
                    elapsed_s=time.monotonic() - self._t0, slack_s=0.0)

    def take_pcm(self) -> tuple[bytes, int, int]:
        with self._lock:
            data = bytes(self._live)
            self._live.clear()
        return data, self.rate, self.channels

    def stop(self) -> None:
        self._stop.set()
        if self._thread:
            self._thread.join(timeout=2)
        if self.capture is None:
            return
        try:
            self.capture.stop()
        except OSError:
            return

    def close_wav(self) -> None:
        with self._lock:
            pcm = bytes(self._pcm)
        with wave.open(str(self.wav_path), "wb") as wav:
            wav.setnchannels(self.channels)
            wav.setsampwidth(2)
            wav.setframerate(self.rate)
            wav.writeframes(pcm or b"\x00\x00" * self.channels * self.rate // 10)


def _mmss(ms: int) -> str:
    s = ms // 1000
    return f"{s // 60}:{s % 60:02d}"
