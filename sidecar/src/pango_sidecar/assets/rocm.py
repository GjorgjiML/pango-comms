# Icarus Pango addition — Apache-2.0
"""Speech on a Radeon RX card, through AMD's build of CTranslate2 in `tools/rocm`.

The pack replaces the `ctranslate2` module for this process only: it goes first on `sys.path` before anything
imports the installed one. AMD's build also calls its device "cuda", so the rest of the pipeline is unchanged.
A process that already imported the standard build has to restart before it can use the pack.

Nothing runs on the card until `workers/rocm_probe.py` has tried it in a separate process, because a bad driver
can take the whole process down. The result is kept in `<local>/rocm_probe.json` until the card, its driver or
the pack changes. Running out of memory is not kept: another program may just have been using the card.
"""

from __future__ import annotations

import importlib
import json
import logging
import os
import subprocess
import sys
import threading
import time
from collections import deque
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any

from .. import settings
from . import hardware, pack
from . import manifest as M

log = logging.getLogger("pango_sidecar")

SPEECH = "rocm-speech"
TORCH = "rocm-torch"
PROBE_NAME = "rocm_probe.json"
DEVICE_TEST = "device"
TEST_TIMEOUT_S = 600
_CRASHES = {0xC0000005: "access violation", 0xC0000409: "stack buffer overrun", 0xC000001D: "illegal instruction"}
_TEST_LOCK = threading.Lock()


@dataclass(frozen=True)
class Result:
    ok: bool
    reason: str = ""  # a sentence for the user when not ok
    device: int = 0


def card() -> hardware.Gpu | None:
    """The Radeon card AMD's speech engine has code for, or None. An NVIDIA card is always used first."""
    found = hardware.gpu()
    return found if found is not None and found.gfx else None


def folder(asset_id: str, gfx: str | None) -> Path | None:
    """Where an AMD pack is, when it is installed and is the one this version of Pango pins."""
    if sys.platform != "win32" or sys.version_info[:2] != (3, 12):
        return None
    try:
        asset = M.by_id(M.load(), asset_id).for_card(gfx)
    except (OSError, KeyError):
        return None
    if asset is None or asset.dir is None:
        return None
    where = settings.storage_root() / asset.dir
    return where if pack.intact(where, asset) else None


def loaded() -> bool:
    """AMD's build is imported in this process, so its files are in use."""
    module = sys.modules.get("ctranslate2")
    return module is not None and _from(module, settings.storage_root() / "tools" / "rocm")


def _from(module: Any, where: Path) -> bool:
    origin = getattr(module, "__file__", None)
    return bool(origin) and Path(origin).is_relative_to(where)


def needs_restart(where: Path) -> bool:
    module = sys.modules.get("ctranslate2")
    return module is not None and not _from(module, where)


def activate(where: Path) -> None:
    """Make `import ctranslate2` find AMD's build. Call only after `check` passed."""
    if str(where) not in sys.path:
        sys.path.insert(0, str(where))
        importlib.invalidate_caches()


def deactivate(where: Path) -> None:
    """Back to the installed build, for when AMD's could not even be imported here."""
    sys.path[:] = [p for p in sys.path if p != str(where)]
    for name in [n for n in sys.modules if n.split(".")[0] in ("ctranslate2", "faster_whisper")]:
        del sys.modules[name]
    importlib.invalidate_caches()


# Test results


def _probe_path() -> Path:
    return settings.local_root() / PROBE_NAME


def _key(gpu: hardware.Gpu, where: Path) -> str:
    return f"{gpu.name}|{gpu.gfx}|{gpu.driver}|{pack.read_stamp(where).get('pins')}"


def _saved(key: str) -> dict[str, dict]:
    try:
        data = json.loads(_probe_path().read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data.get("tests", {}) if isinstance(data, dict) and data.get("key") == key else {}


def _save(key: str, name: str, result: Result) -> None:
    path = _probe_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".json.partial")
    tmp.write_text(json.dumps({"key": key, "tests": {**_saved(key), name: asdict(result)}}, indent=1), encoding="utf-8")
    tmp.replace(path)


def forget_test() -> None:
    _probe_path().unlink(missing_ok=True)


def failed(gpu: hardware.Gpu | None) -> bool:
    """A saved test says speech doesn't work on this card. Reads a file, never runs the test."""
    if gpu is None or not gpu.gfx:
        return False
    where = folder(SPEECH, gpu.gfx)
    return where is not None and any(not t.get("ok") for t in _saved(_key(gpu, where)).values())


def status(gpu: hardware.Gpu | None) -> dict[str, str] | None:
    """What the Downloads panel says about speech on a Radeon card; None for every other PC.

    state: missing, restart, untested, ready, failed, or unsupported for a card with no speech engine."""
    if gpu is None or not gpu.discrete:
        return None
    if not gpu.gfx:
        return {"state": "unsupported", "reason": ""}
    where = folder(SPEECH, gpu.gfx)
    if where is None:
        return {"state": "missing", "reason": ""}
    tests = _saved(_key(gpu, where))
    bad = next((t for t in tests.values() if not t.get("ok")), None)
    if bad is not None:
        return {"state": "failed", "reason": str(bad.get("reason") or "")}
    if needs_restart(where):
        return {"state": "restart", "reason": ""}
    return {"state": "ready" if tests else "untested", "reason": ""}


def torch_env(gpu: hardware.Gpu | None) -> dict[str, str] | None:
    """Environment for a child process that should use AMD's PyTorch, or None when it can't.

    It needs both packs: PyTorch's own files and the ROCm libraries that come with the speech pack."""
    if gpu is None or not gpu.gfx:
        return None
    where, libraries = folder(TORCH, gpu.gfx), folder(SPEECH, gpu.gfx)
    if where is None or libraries is None:
        return None
    tried = _saved(_key(gpu, libraries)).get(DEVICE_TEST, {})
    if not tried.get("ok"):
        return None
    paths = [str(where), str(libraries), *filter(None, [os.environ.get("PYTHONPATH")])]
    return {"PYTHONPATH": os.pathsep.join(paths), "HIP_VISIBLE_DEVICES": str(tried.get("device") or 0)}


def check(gpu: hardware.Gpu, model: Path | None = None, ctx: Any | None = None, fresh: bool = False) -> Result:
    """Whether speech runs on this card. With `model`, that model has to load and transcribe a few seconds."""
    where = folder(SPEECH, gpu.gfx)
    if where is None:
        return Result(False, f"AMD's speech engine for {gpu.name} isn't downloaded yet. Get it in Downloads.")
    key = _key(gpu, where)
    name = model.name if model else DEVICE_TEST
    with _TEST_LOCK:
        tests = {} if fresh else _saved(key)
        done = tests.get(name) or (tests.get(DEVICE_TEST) if model and not tests.get(DEVICE_TEST, {}).get("ok", True)
                                   else None)
        if done and not (done.get("ok") and needs_restart(where)):
            return Result(bool(done.get("ok")), str(done.get("reason") or ""), int(done.get("device") or 0))
        if needs_restart(where):
            return Result(False, "Restart Pango to use the AMD speech engine.")
        if ctx is not None:
            ctx.progress("asr", 0.0, f"Testing speech on {gpu.name}. This happens once per driver.")
        answer = run_test(where, gpu, model, ctx)
        result = Result(bool(answer.get("ok")), "" if answer.get("ok") else _sentence(gpu, answer),
                        int(answer.get("device") or 0))
        if result.ok or not answer.get("outOfMemory"):
            _save(key, name, result)
        return result


def _sentence(gpu: hardware.Gpu, answer: dict[str, Any]) -> str:
    if answer.get("outOfMemory"):
        return f"{gpu.name} didn't have enough free memory for the speech model."
    return f"The speech engine didn't work on {gpu.name} ({answer.get('error') or 'no answer'})."


def run_test(where: Path, gpu: hardware.Gpu, model: Path | None = None, ctx: Any | None = None,
             extra: list[str] | None = None) -> dict[str, Any]:
    """One run of the test process: {"ok", "device", "devices", "seconds"} or {"ok": false, "error"}."""
    env = os.environ.copy()
    env["HF_HUB_OFFLINE"] = "1"
    for name in ("HF_TOKEN", "HUGGING_FACE_HUB_TOKEN"):
        env.pop(name, None)
    proc = subprocess.Popen(
        [sys.executable, "-m", "pango_sidecar.workers.rocm_probe", str(where), gpu.name, str(model or ""), *(extra or [])],
        env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        encoding="utf-8", errors="replace",
        creationflags=subprocess.CREATE_NO_WINDOW if sys.platform == "win32" else 0)
    lines: deque[str] = deque(maxlen=40)
    reader = threading.Thread(target=lambda: lines.extend(proc.stdout), daemon=True)
    reader.start()
    deadline = time.monotonic() + TEST_TIMEOUT_S
    try:
        while proc.poll() is None:
            if ctx is not None:
                ctx.check_cancelled()
            if time.monotonic() > deadline:
                return {"ok": False, "error": f"no answer after {TEST_TIMEOUT_S // 60} minutes"}
            time.sleep(0.1)
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        reader.join(timeout=5)
    for line in reversed(lines):
        if line.startswith('{"ok"'):
            try:
                return json.loads(line)
            except ValueError:
                break
    code = proc.returncode & 0xFFFFFFFF
    log.warning("AMD speech test ended with %#x: %s", code, " | ".join(x.strip() for x in list(lines)[-4:]))
    return {"ok": False, "error": f"the test crashed, {_CRASHES.get(code, 'exit code')} {code:#x}"}
