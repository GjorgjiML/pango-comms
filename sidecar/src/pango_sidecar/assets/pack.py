# Icarus Pango addition — Apache-2.0
"""Unpack AMD's Python wheels into one folder that can be put on `sys.path`, without touching the environment.

The archives land in `<folder>/_download` and go away once everything is unpacked. `<folder>/.verified` is
written last and lists every file with its size and CRC, so a half-unpacked folder never counts as installed
and a check can find a damaged file. Compiler tools and headers in the wheels are left out: the engine loads
and runs without them.
"""

from __future__ import annotations

import hashlib
import json
import shutil
import tarfile
import zipfile
import zlib
from collections.abc import Callable, Iterator
from contextlib import closing
from pathlib import Path, PurePosixPath
from typing import IO

from . import fetch
from . import manifest as M

STAMP = ".verified"
DOWNLOADS = "_download"
BINARIES = (".dll", ".pyd", ".kpack")
_SKIP_DIRS = ("_rocm_sdk_core/lib/", "_rocm_sdk_core/include/", "_rocm_sdk_core/libexec/", "torch/include/")
_SKIP_ENDS = (".exe", ".lib")


def pins(asset: M.Asset) -> str:
    return hashlib.sha256("+".join(f.sha256 or "" for f in asset.files).encode()).hexdigest()


def read_stamp(folder: Path) -> dict:
    try:
        data = json.loads((folder / STAMP).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return data if isinstance(data, dict) and isinstance(data.get("files"), dict) else {}


def intact(folder: Path, asset: M.Asset) -> bool:
    """The stamp matches this manifest and every library is there at its size. Cheap enough to poll."""
    stamp = read_stamp(folder)
    if not stamp or stamp.get("pins") != pins(asset):
        return False
    return all(_size(folder / name) == size for name, (size, _crc) in stamp["files"].items()
               if name.endswith(BINARIES))


def unpacked_bytes(folder: Path) -> int:
    return sum(size for size, _crc in read_stamp(folder).get("files", {}).values())


def broken(folder: Path) -> list[str]:
    """Files whose size or CRC no longer matches the stamp."""
    return [name for name, (size, crc) in read_stamp(folder).get("files", {}).items()
            if not _same(folder / name, size, crc)]


def unpack(asset: M.Asset, folder: Path, should_stop: Callable[[], bool] = lambda: False) -> None:
    """Fill `folder` from the archives in its download folder. A file that is already right is left alone, which
    is what lets a repair run while another file of the pack is loaded."""
    downloads = folder / DOWNLOADS
    (folder / STAMP).unlink(missing_ok=True)
    files: dict[str, list[int]] = {}
    for spec in asset.files:
        with closing(_members(downloads / spec.name, spec.member)) as members:
            for name, size, crc, open_source in members:
                if should_stop():
                    raise fetch.Paused()
                target = folder / name
                if not _same(target, size, crc):
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with open_source() as src, target.open("wb") as dst:
                        shutil.copyfileobj(src, dst, 1 << 20)
                files[name] = [size, crc]
    for path in [p for p in folder.rglob("*") if p.is_file()]:
        name = path.relative_to(folder).as_posix()
        if name not in files and not name.startswith(DOWNLOADS + "/"):
            path.unlink(missing_ok=True)  # left over from an older version of the pack
    tmp = folder / (STAMP + ".partial")
    tmp.write_text(json.dumps({"pins": pins(asset), "files": files}), encoding="utf-8")
    tmp.replace(folder / STAMP)
    shutil.rmtree(downloads, ignore_errors=True)


def _members(archive: Path, member: str | None) -> Iterator[tuple[str, int, int, Callable[[], IO[bytes]]]]:
    """(path in the pack, size, CRC, opener) for every file of an archive that the engine needs."""
    if archive.name.endswith(".tar.gz"):
        yield from _source_members(archive)
        return
    if member is not None:  # a wheel inside a zip
        inner = archive.with_name(PurePosixPath(member).name)
        with zipfile.ZipFile(archive) as z, z.open(member) as src, inner.open("wb") as dst:
            shutil.copyfileobj(src, dst, 1 << 20)
        archive = inner
    with zipfile.ZipFile(archive) as z:
        for info in z.infolist():
            if not info.is_dir() and _wanted(info.filename):
                yield info.filename, info.file_size, info.CRC, lambda info=info: z.open(info)


def _source_members(archive: Path) -> Iterator[tuple[str, int, int, Callable[[], IO[bytes]]]]:
    """A pure-Python source archive: what is under `src/`, without its tests."""
    with tarfile.open(archive, "r:gz") as t:
        for info in t:
            _, _, name = info.name.partition("/src/")
            if not info.isfile() or not name.endswith(".py") or "/tests/" in name or not _wanted(name):
                continue
            source = t.extractfile(info)
            assert source is not None
            crc = zlib.crc32(source.read())
            yield name, info.size, crc, lambda info=info: t.extractfile(info)


def _wanted(name: str) -> bool:
    parts = PurePosixPath(name).parts
    if name.startswith(("/", "\\")) or ".." in parts or ":" in name or "\\" in name:
        raise ValueError(f"unsafe path in archive: {name}")
    return not name.startswith(_SKIP_DIRS) and not name.lower().endswith(_SKIP_ENDS)


def _size(path: Path) -> int:
    try:
        return path.stat().st_size
    except OSError:
        return -1


def _same(path: Path, size: int, crc: int) -> bool:
    if _size(path) != size:
        return False
    value = 0
    with path.open("rb") as handle:
        while block := handle.read(1 << 20):
            value = zlib.crc32(block, value)
    return value == crc
