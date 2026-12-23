# Icarus Pango addition — Apache-2.0
"""Radeon RX support with pretend cards, small fake wheels and a fake test process. No AMD hardware, no network."""

from __future__ import annotations

import hashlib
import io
import json
import sys
import tarfile
import time
import zipfile
from pathlib import Path
from types import SimpleNamespace

import pytest

from pango_sidecar import gpu_check
from pango_sidecar.assets import hardware, manager, rocm
from pango_sidecar.assets import manifest as M
from pango_sidecar.pipeline import asr, comms, diarize, run
from pango_sidecar.protocol import SidecarError
from pango_sidecar.workers import rocm_probe

from .test_run import FakeModel, Recorder, game, params  # noqa: F401  # `game` is a fixture

GB = 1024
CARD = hardware.Gpu("AMD Radeon RX 7900 XTX", 24 * GB, 20 * GB, "32.0.1", "vulkan", "gfx1100", True)
RTX = hardware.Gpu("RTX 3070", 8192, 6000, "591")
windows_only = pytest.mark.skipif(sys.platform != "win32", reason="AMD's packs are Windows wheels")


def adapter(name: str, mb: int = 16 * GB, vendor: int = hardware.AMD_VENDOR) -> hardware.Adapter:
    return hardware.Adapter(name, vendor, 1, "32.0.1", mb)


# Detection


@pytest.mark.parametrize(("name", "gfx"), [
    ("AMD Radeon RX 6800 XT", "gfx1030"), ("AMD Radeon RX 6700 XT", "gfx1031"), ("AMD Radeon(TM) RX 6800M", "gfx1031"),
    ("AMD Radeon RX 6600", "gfx1032"), ("AMD Radeon RX 6700S", "gfx1032"), ("AMD Radeon RX 7900 GRE", "gfx1100"),
    ("AMD Radeon RX 7800 XT", "gfx1101"), ("AMD Radeon RX 7700S", "gfx1102"), ("AMD Radeon RX 7600", "gfx1102"),
    ("AMD Radeon RX 9060 XT", "gfx1200"), ("AMD Radeon RX 9070 XT", "gfx1201"),
    ("AMD Radeon RX 6500 XT", None), ("AMD Radeon RX 7900", None), ("AMD Radeon RX 7900M", None),
    ("AMD Radeon RX 5700 XT", None), ("AMD Radeon(TM) Graphics", None), ("NVIDIA GeForce RTX 3070", None),
])
def test_only_exact_card_names_get_a_chip_code(name: str, gfx: str | None) -> None:
    assert hardware.gfx_for(name) == gfx


def test_a_radeon_card_wins_over_built_in_graphics_and_reports_measured_memory() -> None:
    found = [adapter("Microsoft Basic Display Adapter", vendor=0x1414), adapter("AMD Radeon(TM) Graphics", 32 * GB),
             adapter("AMD Radeon RX 7900 XTX", 24 * GB)]
    card = hardware.graphics_card(found, lambda _a: 2 * GB)
    assert (card.name, card.gfx, card.discrete) == ("AMD Radeon RX 7900 XTX", "gfx1100", True)
    assert (card.total_mb, card.free_mb) == (24 * GB, 22 * GB)
    assert hardware.graphics_card(found, lambda _a: None).free_mb is None  # unknown, not guessed
    built_in = hardware.graphics_card([adapter("AMD Radeon RX Vega 11 Graphics", 2 * GB)])
    assert not built_in.discrete and built_in.gfx is None and built_in.free_mb is None


def test_speech_and_comms_have_their_own_tiers() -> None:
    assert (hardware.tier_for(CARD), hardware.speech_tier(CARD)) == ("high", "high")
    assert hardware.speech_tier(CARD, failed=True) == "low"
    old = hardware.graphics_card([adapter("AMD Radeon RX 5700 XT", 8 * GB)])
    assert (hardware.tier_for(old), hardware.speech_tier(old)) == ("high", "low")
    small = hardware.graphics_card([adapter("AMD Radeon RX 6500 XT", 4 * GB)])
    assert (hardware.tier_for(small), hardware.speech_tier(small)) == ("mid", "low")
    assert hardware.speech_tier(RTX) == hardware.tier_for(RTX) == "high"


def test_registry_memory_is_read_as_a_number_or_as_bytes() -> None:
    assert hardware._bytes(8 << 30) == 8 << 30
    assert hardware._bytes((16 << 30).to_bytes(8, "little")) == 16 << 30
    assert hardware._bytes(None) == 0


# The pack


def _zip(files: dict[str, bytes]) -> bytes:
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in files.items():
            z.writestr(name, data)
    return out.getvalue()


def _tar(files: dict[str, bytes]) -> bytes:
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz") as t:
        for name, data in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            t.addfile(info, io.BytesIO(data))
    return out.getvalue()


ARCHIVES = {
    "wheels.zip": _zip({"w/ct2-cp312.whl": _zip({"ctranslate2/__init__.py": b"x = 1", "ctranslate2/ct2.dll": b"dll" * 99}),
                        "w/ct2-cp311.whl": b"other python"}),
    "core.whl": _zip({"_rocm_sdk_core/bin/amdhip64_7.dll": b"hip", "_rocm_sdk_core/bin/tool.exe": b"no",
                      "_rocm_sdk_core/lib/llvm/clang.dll": b"no", "_rocm_sdk_core/include/hip.h": b"no"}),
    "sdk.tar.gz": _tar({"rocm-1/src/rocm_sdk/__init__.py": b"sdk", "rocm-1/src/rocm_sdk/tests/t.py": b"no",
                        "rocm-1/setup.py": b"no"}),
    "gfx1100.whl": _zip({"_rocm_sdk_libraries/bin/kernels_gfx1100.kpack": b"k" * 50}),
    "gfx1030.whl": _zip({"_rocm_sdk_libraries/bin/kernels_gfx1030.kpack": b"k" * 50}),
}


def _file(name: str, member: str | None = None) -> M.AssetFile:
    data = ARCHIVES[name]
    return M.AssetFile(name, f"https://example.test/{name}", len(data), hashlib.sha256(data).hexdigest(), member)


def _pack_row(asset_id: str = rocm.SPEECH, kind: str = "rocm", **kw) -> M.Asset:
    return M.Asset(id=asset_id, title="AMD speech", kind=kind, priority=2, licence="MIT", required_for=("asr",),
                   gpu_tier=("high", "mid"), dir=kw.pop("dir", "tools/rocm"),
                   files=(_file("wheels.zip", "w/ct2-cp312.whl"), _file("core.whl"), _file("sdk.tar.gz")), unpacked=500,
                   cards={g: ((_file(f"{g}.whl"),), 50) for g in ("gfx1100", "gfx1030")}, **kw)


def _whisper(name: str, *tiers: str) -> M.Asset:
    return M.Asset(id=name, title=name, kind="whisper", priority=3, licence="MIT", required_for=("asr",),
                   gpu_tier=tiers, dir=f"models/{name}", files=(M.AssetFile("m", "https://x/m", 5, None),))


ROWS = [_pack_row(), _whisper("large", "high"), _whisper("small", "low")]
FILES = {"ctranslate2/__init__.py", "ctranslate2/ct2.dll", "_rocm_sdk_core/bin/amdhip64_7.dll",
         "rocm_sdk/__init__.py", "_rocm_sdk_libraries/bin/kernels_gfx1100.kpack"}


@pytest.fixture
def local(tmp_path: Path, monkeypatch):
    monkeypatch.setenv("LOCALAPPDATA", str(tmp_path))
    monkeypatch.setattr(hardware, "gpu", lambda: CARD)
    monkeypatch.setattr(M, "load", lambda path=None: ROWS)
    monkeypatch.delitem(sys.modules, "ctranslate2", raising=False)
    monkeypatch.setattr(sys, "path", list(sys.path))
    return tmp_path / "IcarusPango"


def _manager(card: hardware.Gpu | None, free: int = 100 * 1024**3, archives: dict[str, bytes] = ARCHIVES):
    def fetcher(spec, target, **_kw):
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(archives[spec.name])
        return target

    return manager.Manager(ROWS, gpu=lambda: card, fetcher=fetcher, free_bytes=lambda _p: free, token=lambda: None,
                           which=lambda _n: None)


def _install(m: manager.Manager) -> dict:
    m.download([rocm.SPEECH])
    end = time.monotonic() + 10
    while m.active():
        assert time.monotonic() < end
        time.sleep(0.01)
    return next(r for r in m.status()["assets"] if r["id"] == rocm.SPEECH)


def _files(folder: Path) -> set[str]:
    return {p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file()} - {".verified"}


def test_the_pack_is_only_listed_with_a_supported_card_and_only_its_own_chip(local: Path) -> None:
    assert [a.id for a in _manager(RTX).assets] == ["large", "small"]
    assert [a.id for a in _manager(None).assets] == ["large", "small"]
    m = _manager(CARD)
    assert [f.name for f in m.assets[0].files] == ["wheels.zip", "core.whl", "sdk.tar.gz", "gfx1100.whl"]
    assert m.recommended() == [rocm.SPEECH, "large", "small"]  # small is what a failed match falls back to
    assert _manager(RTX).recommended() == ["large"]


@windows_only
def test_the_pack_unpacks_what_the_engine_needs_and_can_be_repaired(local: Path) -> None:
    m = _manager(CARD)
    row = _install(m)
    folder = local / "tools" / "rocm"
    assert row["state"] == "installed" and row["doneBytes"] == row["bytes"]
    assert _files(folder) == FILES
    assert rocm.folder(rocm.SPEECH, "gfx1100") == folder
    assert rocm.folder(rocm.SPEECH, "gfx1030") is None  # another chip's pack doesn't count
    assert m.verify() == [{"id": rocm.SPEECH, "ok": True, "bad": []}]
    dll = folder / "ctranslate2" / "ct2.dll"
    dll.write_bytes(b"bad" * 99)  # same size, other bytes
    (folder / "old_version.dll").write_bytes(b"left over")
    assert m.verify() == [{"id": rocm.SPEECH, "ok": False, "bad": ["ctranslate2/ct2.dll"]}]
    assert rocm.folder(rocm.SPEECH, "gfx1100") is None
    assert _install(m)["state"] == "installed"
    assert dll.read_bytes() == b"dll" * 99 and _files(folder) == FILES


def test_the_disk_check_counts_archives_and_unpacked_files(local: Path) -> None:
    size = sum(len(ARCHIVES[n]) for n in ("wheels.zip", "core.whl", "sdk.tar.gz", "gfx1100.whl"))
    row = _install(_manager(CARD, free=manager.RESERVE_BYTES + size + 549))
    assert row["state"] == "failed" and row["error"]["code"] == "LOW_DISK"
    assert _install(_manager(CARD, free=manager.RESERVE_BYTES + size + 550))["state"] == "installed"


def test_an_unsafe_archive_path_is_refused(local: Path) -> None:
    row = _install(_manager(CARD, archives={**ARCHIVES, "core.whl": _zip({"../outside.dll": b"x"})}))
    assert row["state"] == "failed" and row["error"]["code"] == "UNPACK_FAILED"
    assert not (local / "tools" / "outside.dll").exists()


def test_the_real_manifest_has_every_supported_chip() -> None:
    rows = {a.id: a for a in M.parse(json.loads(M.manifest_path().read_text(encoding="utf-8")))}
    for asset_id in (rocm.SPEECH, rocm.TORCH):
        assert set(rows[asset_id].cards) == set(hardware._CHIPS)
        assert rows[asset_id].unpacked > 0
        for gfx, (files, unpacked) in rows[asset_id].cards.items():
            assert unpacked > 0 and all(f"_{gfx}-" in f.name for f in files)
        assert all("+" not in (f.url or "") for f in rows[asset_id].for_card("gfx1100").files)  # the server needs %2B


# Testing and using the card


@pytest.fixture
def installed(local: Path, monkeypatch):
    if sys.platform != "win32":
        pytest.skip("AMD's packs are Windows wheels")
    _install(_manager(CARD))
    answers: list[dict] = []
    ran: list[str] = []

    def fake(_where, _gpu, model=None, ctx=None, extra=None):
        ran.append(model.name if model else "device")
        return answers.pop(0) if answers else {"ok": True, "device": 1}

    monkeypatch.setattr(rocm, "run_test", fake)
    return SimpleNamespace(answers=answers, ran=ran, folder=local / "tools" / "rocm")


def test_a_result_is_kept_until_the_driver_changes(installed) -> None:
    assert rocm.status(CARD)["state"] == "untested"
    assert rocm.check(CARD) == rocm.Result(True, "", 1)
    assert rocm.check(CARD).ok and installed.ran == ["device"]
    assert rocm.status(CARD)["state"] == "ready"
    newer = hardware.Gpu(**{**CARD.__dict__, "driver": "33"})
    assert rocm.status(newer)["state"] == "untested"
    rocm.check(newer)
    assert installed.ran == ["device", "device"]


def test_a_failure_is_kept_and_lowers_the_speech_tier_but_low_memory_is_not(installed) -> None:
    installed.answers.append({"ok": False, "error": "x", "outOfMemory": True})
    assert "free memory" in rocm.check(CARD, Path("large-v3")).reason
    assert not rocm.failed(CARD)
    installed.answers.append({"ok": False, "error": "no kernel"})
    assert "no kernel" in rocm.check(CARD).reason
    assert rocm.failed(CARD) and rocm.status(CARD)["state"] == "failed"
    assert not rocm.check(CARD, Path("large-v3")).ok and installed.ran == ["large-v3", "device"]
    assert _manager(CARD).recommended() == ["small"]
    installed.answers.append({"ok": True, "device": 0})
    assert rocm.check(CARD, fresh=True).ok and not rocm.failed(CARD)


def test_the_standard_engine_already_in_memory_asks_for_a_restart(installed, monkeypatch) -> None:
    rocm.check(CARD)
    monkeypatch.setitem(sys.modules, "ctranslate2", SimpleNamespace(__file__=r"C:\venv\ctranslate2\__init__.py"))
    assert rocm.status(CARD)["state"] == "restart"
    assert not rocm.check(CARD).ok and "Restart" in rocm.check(CARD).reason
    monkeypatch.setitem(sys.modules, "ctranslate2",
                        SimpleNamespace(__file__=str(installed.folder / "ctranslate2" / "__init__.py")))
    assert rocm.check(CARD).ok and rocm.loaded()
    with pytest.raises(SidecarError) as err:
        _manager(CARD).move_storage(installed.folder.parent / "elsewhere")
    assert err.value.code == "BUSY"


@pytest.fixture
def built(monkeypatch):
    """`_build` without faster-whisper: records presets and raises what is queued."""
    out = SimpleNamespace(presets=[], errors=[])

    def fake(preset, ctx, allow_download, root):
        out.presets.append(preset)
        if preset.device == "cuda" and out.errors:
            raise out.errors.pop(0)
        return "model"

    monkeypatch.setattr(asr, "_build", fake)
    monkeypatch.setattr(asr, "_need_model", lambda *a: None)
    return out


def test_accurate_runs_on_the_card_through_the_pack(installed, built) -> None:
    _model, used, warnings = asr.load_model("accurate")
    assert (used.model, used.device, used.compute_type, used.device_index, used.radeon) == (
        "large-v3", "cuda", "float16", 1, True)
    assert warnings == [] and sys.path[0] == str(installed.folder)
    assert installed.ran == ["device", "faster-whisper-large-v3"]
    status = asr.model_status("fast")
    assert (status["model"], status["cuda"], status["gpuNote"]) == ("large-v3-turbo", True, None)


def test_a_card_that_fails_falls_back_with_the_reason(installed, built) -> None:
    installed.answers += [{"ok": True, "device": 0}, {"ok": False, "error": "no kernel"}]
    _model, used, warnings = asr.load_model("accurate")
    assert used == asr.PRESETS["cpu"] and "no kernel" in warnings[0] and "processor" in warnings[0]
    assert str(installed.folder) not in sys.path


def test_running_out_of_memory_while_loading_falls_back(installed, built) -> None:
    built.errors.append(RuntimeError("CUDA failed with error out of memory"))
    _model, used, warnings = asr.load_model("accurate")
    assert used == asr.PRESETS["cpu"] and "ran out of memory" in warnings[0]
    assert not rocm.failed(CARD)


def test_without_the_pack_nothing_imports_ctranslate2(local: Path) -> None:
    status = asr.model_status("accurate")
    assert (status["cuda"], status["model"]) == (False, "small") and "Downloads" in status["gpuNote"]
    assert "ctranslate2" not in sys.modules


def test_a_card_that_stops_mid_match_redoes_every_round_with_one_model(game, monkeypatch) -> None:  # noqa: F811
    monkeypatch.setattr(diarize, "label", lambda segs, **_: (segs, None, {"status": "skipped", "reason": "test"}))
    class Stops(FakeModel):
        def transcribe(self, audio, **kw):
            if self.calls == 1:
                raise RuntimeError("HIP error")
            return super().transcribe(audio, **kw)

    asked = []

    def load(preset_name, ctx=None, allow_download=False, root=None):
        asked.append(preset_name)
        if preset_name == "cpu":
            return game.models[-1], asr.PRESETS["cpu"], []
        return Stops(), asr.Preset("large-v3", "cuda", "float16", radeon=True), []

    monkeypatch.setattr(asr, "load_model", load)
    monkeypatch.setattr(asr, "radeon_driver", lambda: "32.0.1")
    monkeypatch.setattr(asr, "cuda_available", lambda: True)
    game.models.append(FakeModel())
    rec = Recorder()
    doc = json.loads(Path(run.analyze(params(game), rec.ctx)["path"]).read_text(encoding="utf-8"))
    assert asked == ["accurate", "cpu"] and game.models[-1].calls == 3
    assert doc["transcript"]["asrModel"] == "small" and len(doc["transcript"]["segments"]) == 3
    assert any("HIP error" in w for w in doc["quality"]["warnings"])
    run.analyze(params(game), Recorder().ctx)
    assert asked == ["accurate", "cpu"]  # the same driver isn't tried again on this match
    monkeypatch.setattr(asr, "radeon_driver", lambda: "33")
    run.analyze(params(game), Recorder().ctx)
    assert asked == ["accurate", "cpu", "accurate", "cpu"]


def test_a_transcript_from_before_the_card_worked_is_made_again(game, monkeypatch) -> None:  # noqa: F811
    monkeypatch.setattr(diarize, "label", lambda segs, **_: (segs, None, {"status": "skipped", "reason": "test"}))
    monkeypatch.setattr(asr, "load_model", lambda preset_name, **kw: (game.models[-1], asr.PRESETS["cpu"], []))
    monkeypatch.setattr(asr, "radeon_driver", lambda: "32.0.1")
    monkeypatch.setattr(asr, "cuda_available", lambda: False)
    game.models.append(FakeModel())
    run.analyze(params(game), Recorder().ctx)
    game.models.append(FakeModel())
    run.analyze(params(game), Recorder().ctx)
    assert game.models[-1].calls == 0
    monkeypatch.setattr(asr, "cuda_available", lambda: True)
    monkeypatch.setattr(asr, "load_model", lambda preset_name, **kw: (
        game.models[-1], asr.Preset("large-v3", "cuda", "float16", radeon=True), []))
    run.analyze(params(game), Recorder().ctx)
    assert game.models[-1].calls == 3


# Comms and speaker labels


def _llm(name: str, size: int) -> tuple[M.Asset, Path]:
    return M.Asset(id=name, title=name, kind="llm", priority=4, licence="x", required_for=(), gpu_tier=("high",),
                   dir=name, files=(M.AssetFile("m.gguf", None, size, "a" * 64),),
                   extra={"layers": 28, "kvBytesPerToken": 57344}), Path(name)


def test_a_radeon_card_gets_the_larger_model_through_vulkan() -> None:
    found = [_llm("big", 4 << 30), _llm("small", 2 << 30)]
    plans = comms.plans_for(CARD, found)
    assert (plans[0].asset_id, plans[0].backend, plans[0].gpu_layers) == ("big", "vulkan", -1)
    assert {p.backend for p in plans[:-1]} == {"vulkan"} and plans[-1].backend == "cpu"
    tight = comms.plans_for(hardware.Gpu(**{**CARD.__dict__, "free_mb": 2 * GB}), found)
    assert tight[0].slow and tight[0].backend == "vulkan" and 0 < tight[0].gpu_layers < 28
    unknown = comms.plans_for(hardware.Gpu(**{**CARD.__dict__, "free_mb": None}), found)
    assert (unknown[0].asset_id, unknown[0].backend) == ("small", "vulkan")
    assert comms.plans_for(RTX, found)[0].backend == "cuda"
    assert [p.backend for p in comms.plans_for(None, found)] == ["cpu"]


def test_speaker_labels_use_amds_pytorch_only_after_a_good_test(installed, monkeypatch) -> None:
    assert rocm.torch_env(RTX) is None and rocm.torch_env(CARD) is None
    folder = installed.folder.parent / "rocm-torch"
    monkeypatch.setattr(rocm, "folder", lambda asset_id, _gfx: folder if asset_id == rocm.TORCH else installed.folder)
    assert rocm.torch_env(CARD) is None  # nothing tested yet
    rocm.check(CARD)
    env = rocm.torch_env(CARD)
    assert env["PYTHONPATH"].split(";")[:2] == [str(folder), str(installed.folder)]
    assert env["HIP_VISIBLE_DEVICES"] == "1"


def test_a_failed_speaker_run_on_the_card_goes_to_the_processor(monkeypatch) -> None:
    runs = []

    def once(_wav, _ctx, env):
        runs.append(env)
        if "PYTHONPATH" in env:
            raise SidecarError("DIARIZE_FAILED", "crashed", "x")
        return {"device": "cpu"}

    monkeypatch.setattr(diarize, "_run_once", once)
    monkeypatch.setattr(rocm, "card", lambda: CARD)
    monkeypatch.setattr(rocm, "torch_env", lambda _c: {"PYTHONPATH": "amd"})
    assert diarize._run_worker(Path("a.wav"), None) == {"device": "cpu"}
    assert runs == [{"PYTHONPATH": "amd"}, {"PANGO_DIARIZE_CPU": "1"}]


# The test process and the report


def test_the_probe_picks_the_card_by_name_not_the_first_device() -> None:
    found = [{"name": "AMD Radeon(TM) Graphics", "totalMb": 32 * GB}, {"name": "AMD Radeon RX 7900 XTX", "totalMb": 24 * GB}]
    assert rocm_probe.pick_device(found, "AMD Radeon RX 7900 XTX") == 1
    assert rocm_probe.pick_device(found, "Radeon RX 7900 XTX") == 1
    assert rocm_probe.pick_device([], "x") == 0


@windows_only
def test_a_crashing_test_process_becomes_a_reason(local: Path) -> None:
    folder = local / "fake"
    (folder / "ctranslate2").mkdir(parents=True)
    (folder / "ctranslate2" / "__init__.py").write_text("import os\nos._exit(5)", encoding="utf-8")
    answer = rocm.run_test(folder, CARD)
    assert answer["ok"] is False and "crashed" in answer["error"] and "0x5" in answer["error"]


def test_word_agreement() -> None:
    assert gpu_check.word_agreement("Two B, one lit!", "two b one lit") == 1.0
    assert gpu_check.word_agreement("one two three four", "one two") == pytest.approx(0.667)
    assert gpu_check.word_agreement("", "") is None
