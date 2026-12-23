# Icarus Pango addition — Apache-2.0
"""`assets/manifest.json`: every file Pango downloads, with its url, size, sha256, licence and GPU tier.

The app bundles the file and passes its path in `PANGO_MANIFEST`; a dev run reads it from the repo.
"""

from __future__ import annotations

import json
import os
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import Any

MANIFEST_ENV = "PANGO_MANIFEST"
TIERS = ("high", "mid", "low")


@dataclass(frozen=True)
class AssetFile:
    name: str
    url: str | None
    size: int
    sha256: str | None
    member: str | None = None  # the wheel to take out of a zip that holds several


@dataclass(frozen=True)
class Asset:
    id: str
    title: str
    kind: str
    priority: int
    licence: str
    required_for: tuple[str, ...]
    gpu_tier: tuple[str, ...]
    dir: str | None
    files: tuple[AssetFile, ...] = ()
    family: str | None = None
    revision: str | None = None
    auth: str | None = None
    note: str | None = None
    source: str | None = None
    exes: tuple[str, ...] = ()
    unpacked: int = 0  # extra disk space once unpacked, on top of the archives
    cards: dict[str, tuple[tuple[AssetFile, ...], int]] = field(default_factory=dict)
    extra: dict[str, Any] = field(default_factory=dict)

    @property
    def size(self) -> int:
        return sum(f.size for f in self.files)

    @property
    def downloadable(self) -> bool:
        return bool(self.files) and all(f.url for f in self.files)

    def for_card(self, gfx: str | None) -> Asset | None:
        """This entry with the files for AMD chip `gfx`, or None when it is for other chips only."""
        if not self.cards:
            return self
        if gfx not in self.cards:
            return None
        files, unpacked = self.cards[gfx]
        return replace(self, files=self.files + files, unpacked=self.unpacked + unpacked, cards={})


def manifest_path() -> Path:
    env = os.environ.get(MANIFEST_ENV)
    if env:
        return Path(env)
    root = Path(__file__).resolve().parents[4]
    direct = root / "assets" / "manifest.json"
    if direct.exists():
        return direct
    bundled = root / "data" / "flutter_assets" / "assets" / "manifest.json"
    if bundled.exists():
        return bundled
    return direct


_KNOWN = {"id", "title", "kind", "priority", "licence", "required_for", "gpu_tier", "dir", "files", "family",
          "revision", "auth", "note", "source", "exes", "unpackedBytes", "cards"}
ALTERNATIVE_KINDS = ("whisper", "llm")


def _files(rows: list[dict[str, Any]]) -> tuple[AssetFile, ...]:
    return tuple(AssetFile(f["name"], f.get("url"), int(f["size"]), f.get("sha256"), f.get("member")) for f in rows)


def parse(data: dict[str, Any]) -> list[Asset]:
    assets = []
    for row in data["assets"]:
        assets.append(Asset(
            id=row["id"], title=row["title"], kind=row["kind"], priority=int(row["priority"]),
            licence=row["licence"], required_for=tuple(row["required_for"]), gpu_tier=tuple(row["gpu_tier"]),
            dir=row.get("dir"),
            files=_files(row["files"]), unpacked=int(row.get("unpackedBytes", 0)),
            cards={g: (_files(c["files"]), int(c["unpackedBytes"])) for g, c in row.get("cards", {}).items()},
            family=row.get("family"), revision=row.get("revision"), auth=row.get("auth"), note=row.get("note"),
            source=row.get("source"), exes=tuple(row.get("exes", ())), extra={k: v for k, v in row.items() if k not in _KNOWN},
        ))
    return sorted(assets, key=lambda a: a.priority)


def load(path: Path | None = None) -> list[Asset]:
    return parse(json.loads((path or manifest_path()).read_text(encoding="utf-8")))


def by_id(assets: list[Asset], asset_id: str) -> Asset:
    for asset in assets:
        if asset.id == asset_id:
            return asset
    raise KeyError(asset_id)
