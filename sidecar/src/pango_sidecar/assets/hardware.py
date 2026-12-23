# Icarus Pango addition — Apache-2.0
"""What this PC can run: an NVIDIA GPU from `nvidia-smi`, otherwise a Vulkan graphics chip, plus free disk.

A Radeon RX card gets two extra facts. `discrete` means it has its own memory, so the larger comms models can
run on it through Vulkan. `gfx` is AMD's chip code, which decides whether AMD's speech engine has code for it.
The code comes from a table of exact card names: a name that is not in it stays None and speech stays on the
processor. Total memory is what the driver wrote in the registry, and used memory is Windows' own GPU counter.
"""

from __future__ import annotations

import ctypes
import functools
import json
import re
import shutil
import subprocess
import sys
from dataclasses import asdict, dataclass
from pathlib import Path

HIGH_MB = 6 * 1024
MID_MB = 3 * 1024
AMD_VENDOR = 0x1002
_SKIP = ("microsoft", "basic display", "remote display", "indirect display")

# Model number and letter, then the suffixes that share its chip. From AMD's ROCm target tables. A card that is
# missing here is left out on purpose: RX 6700S is a different chip from RX 6700, so close names are not guessed.
_CHIPS: dict[str, dict[str, tuple[str, ...]]] = {
    "gfx1030": {"6800": ("", "XT"), "6900": ("XT",), "6950": ("XT",)},
    "gfx1031": {"6700": ("", "XT"), "6750": ("XT",), "6700M": ("",), "6800M": ("",), "6850M": ("",)},
    "gfx1032": {"6600": ("", "XT"), "6650": ("XT",), "6600M": ("",), "6600S": ("",), "6650M": ("",), "6700S": ("",)},
    "gfx1100": {"7900": ("XTX", "XT", "GRE")},
    "gfx1101": {"7700": ("", "XT"), "7800": ("", "XT")},
    "gfx1102": {"7400": ("",), "7600": ("", "XT"), "7650": ("GRE",), "7700S": ("",)},
    "gfx1200": {"9060": ("", "XT")},
    "gfx1201": {"9070": ("", "XT", "GRE")},
}
_RX = re.compile(r"\bRX\s*(\d{4}[A-Z]?)\b(?:\s*(XTX|XT|GRE)\b)?", re.IGNORECASE)
_RX_CARD = re.compile(r"\bRX\s*(\d{3,4}[A-Z]?\b|Vega\s*(56|64)\b)", re.IGNORECASE)


@dataclass(frozen=True)
class Gpu:
    name: str
    total_mb: int
    free_mb: int | None  # None when nothing on this PC reports it
    driver: str
    kind: str = "nvidia"
    gfx: str | None = None
    discrete: bool = False


@dataclass(frozen=True)
class Adapter:
    """A display adapter that is present now, as its driver describes it."""

    name: str
    vendor: int
    device: int
    driver: str
    total_mb: int


def gpu() -> Gpu | None:
    card = _nvidia()
    if card is not None:
        return card
    if not vulkan_loader():
        return None
    return graphics_card(adapters(), used_mb) or _old_graphics_chip()


def graphics_card(found: list[Adapter] | tuple[Adapter, ...], used=lambda _a: None) -> Gpu | None:
    """The adapter Vulkan work should use: a Radeon RX card before built-in graphics, then the most memory."""
    real = [a for a in found if not any(part in a.name.lower() for part in _SKIP)]
    if not real:
        return None
    best = max(real, key=lambda a: (_is_radeon_card(a), a.total_mb))
    if not _is_radeon_card(best):
        return Gpu(best.name, best.total_mb, None, best.driver, kind="vulkan")
    busy = used(best) if best.total_mb else None
    free = None if busy is None else max(0, best.total_mb - busy)
    return Gpu(best.name, best.total_mb, free, best.driver, kind="vulkan", gfx=gfx_for(best.name), discrete=True)


def _is_radeon_card(a: Adapter) -> bool:
    """Built-in chips can be called "RX Vega 11 Graphics", so the model number has to be a card's."""
    return a.vendor == AMD_VENDOR and _RX_CARD.search(_plain(a.name)) is not None


def _plain(name: str) -> str:
    return re.sub(r"\((TM|R)\)", " ", name, flags=re.IGNORECASE)


def gfx_for(name: str) -> str | None:
    """AMD's chip code for a card name, or None when the name is not one the table knows."""
    m = _RX.search(_plain(name))
    if m is None:
        return None
    model, suffix = m.group(1).upper(), (m.group(2) or "").upper()
    return next((chip for chip, models in _CHIPS.items() if suffix in models.get(model, ())), None)


@functools.lru_cache(maxsize=1)
def adapters() -> tuple[Adapter, ...]:
    """Adapters Windows lists as present. The driver keys of removed cards stay in the registry, so the list
    comes from EnumDisplayDevices and only the details from the key it points at."""
    if sys.platform != "win32":
        return ()
    import winreg
    from ctypes import wintypes

    class Device(ctypes.Structure):
        _fields_ = (("cb", wintypes.DWORD), ("DeviceName", wintypes.WCHAR * 32),
                    ("DeviceString", wintypes.WCHAR * 128), ("StateFlags", wintypes.DWORD),
                    ("DeviceID", wintypes.WCHAR * 128), ("DeviceKey", wintypes.WCHAR * 128))

    out: list[Adapter] = []
    user32 = ctypes.WinDLL("user32")
    for i in range(64):
        d = Device()
        d.cb = ctypes.sizeof(d)
        if not user32.EnumDisplayDevicesW(None, i, ctypes.byref(d), 0):
            break
        ids = re.search(r"VEN_([0-9A-F]{4})&DEV_([0-9A-F]{4})", d.DeviceID, re.IGNORECASE)
        key = re.sub(r"^\\Registry\\Machine\\", "", d.DeviceKey, flags=re.IGNORECASE)
        if ids is None:
            continue
        driver, memory = "", 0
        try:
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, key) as k:
                driver = str(_value(winreg, k, "DriverVersion") or "")
                memory = _bytes(_value(winreg, k, "HardwareInformation.qwMemorySize"))
        except OSError:
            pass
        row = Adapter(d.DeviceString.strip(), int(ids[1], 16), int(ids[2], 16), driver, memory // (1 << 20))
        if row not in out:  # one row per monitor output
            out.append(row)
    return tuple(out)


def _value(winreg, key, name: str):
    try:
        return winreg.QueryValueEx(key, name)[0]
    except OSError:
        return None


def _bytes(raw: object) -> int:
    """The driver writes a 64-bit number, and some write it as raw little-endian bytes."""
    if isinstance(raw, bytes):
        return int.from_bytes(raw[:8], "little")
    return raw if isinstance(raw, int) else 0


def used_mb(adapter: Adapter) -> int | None:
    """Dedicated memory in use on `adapter` across every program, or None when Windows doesn't say."""
    luids = _luids(adapter)
    if not luids:
        return None
    usage = _dedicated_usage()
    found = [usage[i] for i in luids if i in usage]
    return max(found) // (1 << 20) if found else None


def _luids(adapter: Adapter) -> list[int]:
    if sys.platform != "win32":
        return []
    import winreg

    out = []
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\DirectX") as root:
            for i in range(winreg.QueryInfoKey(root)[0]):
                with winreg.OpenKey(root, winreg.EnumKey(root, i)) as k:
                    if (_value(winreg, k, "VendorId"), _value(winreg, k, "DeviceId")) == (adapter.vendor, adapter.device):
                        luid = _value(winreg, k, "AdapterLuid")
                        if isinstance(luid, int):
                            out.append(luid)
    except OSError:
        return out
    return out


_PDH_LARGE = 0x400
_PDH_MORE_DATA = 0x800007D2


def _dedicated_usage() -> dict[int, int]:
    """Bytes of dedicated memory in use, by adapter id. The English counter name works on every Windows language."""
    if sys.platform != "win32":
        return {}

    class Value(ctypes.Structure):
        _fields_ = (("status", ctypes.c_ulong), ("large", ctypes.c_longlong))

    class Item(ctypes.Structure):
        _fields_ = (("name", ctypes.c_wchar_p), ("value", Value))

    try:
        pdh = ctypes.WinDLL("pdh.dll")
    except OSError:
        return {}
    pdh.PdhGetFormattedCounterArrayW.restype = ctypes.c_ulong
    query, counter = ctypes.c_void_p(), ctypes.c_void_p()
    if pdh.PdhOpenQueryW(None, None, ctypes.byref(query)):
        return {}
    out: dict[int, int] = {}
    try:
        if pdh.PdhAddEnglishCounterW(query, r"\GPU Adapter Memory(*)\Dedicated Usage", None, ctypes.byref(counter)) \
                or pdh.PdhCollectQueryData(query):
            return {}
        size, count = ctypes.c_ulong(0), ctypes.c_ulong(0)
        args = (counter, _PDH_LARGE, ctypes.byref(size), ctypes.byref(count))
        if pdh.PdhGetFormattedCounterArrayW(*args, None) != _PDH_MORE_DATA:
            return {}
        buffer = ctypes.create_string_buffer(size.value)
        if pdh.PdhGetFormattedCounterArrayW(*args, buffer):
            return {}
        for item in ctypes.cast(buffer, ctypes.POINTER(Item * count.value)).contents:
            m = re.match(r"luid_0x([0-9A-F]+)_0x([0-9A-F]+)_phys", item.name or "", re.IGNORECASE)
            if m and item.value.status in (0, 1):
                luid = int(m[1], 16) << 32 | int(m[2], 16)
                out[luid] = out.get(luid, 0) + item.value.large
    finally:
        pdh.PdhCloseQuery(query)
    return out


def _old_graphics_chip() -> Gpu:
    """When EnumDisplayDevices lists nothing usable: the name from Windows' device list, memory unknown or small."""
    name, total = pick_adapter(display_adapters()) or ("Vulkan graphics", 0)
    return Gpu(name, total, None, "vulkan", kind="vulkan")


def _nvidia() -> Gpu | None:
    exe = shutil.which("nvidia-smi")
    if exe is None:
        return None
    try:
        out = subprocess.run(
            [exe, "--query-gpu=name,memory.total,memory.free,driver_version", "--format=csv,noheader,nounits"],
            check=True, capture_output=True, text=True, timeout=10, stdin=subprocess.DEVNULL,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    rows = [r.split(",") for r in out.strip().splitlines() if r.count(",") >= 3]
    if not rows:
        return None
    name, total, free, driver = (c.strip() for c in max(rows, key=lambda r: int(r[1])))
    return Gpu(name, int(total), int(free), driver)


def vulkan_loader() -> bool:
    """True when the driver installed a Vulkan loader. Ryzen graphics ship one with the AMD driver."""
    if sys.platform == "win32":
        try:
            ctypes.WinDLL("vulkan-1.dll")
            return True
        except OSError:
            return False
    return any(Path(p).is_file() for p in ("/usr/lib/libvulkan.so.1", "/usr/lib64/libvulkan.so.1"))


def display_adapters() -> list[dict]:
    if sys.platform != "win32":
        return []
    try:
        out = subprocess.run(
            ["powershell", "-NoProfile", "-Command",
             "Get-CimInstance Win32_VideoController | Select-Object Name, AdapterRAM | ConvertTo-Json -Compress"],
            check=False, capture_output=True, text=True, timeout=15, stdin=subprocess.DEVNULL,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        return []
    try:
        data = json.loads(out) if out.strip() else []
    except json.JSONDecodeError:
        return []
    if isinstance(data, dict):
        return [data]
    return data if isinstance(data, list) else []


def pick_adapter(rows: list[dict]) -> tuple[str, int] | None:
    """The first real graphics chip, skipping Windows' own display adapters. Memory is dedicated RAM in MiB."""
    for row in rows:
        name = str(row.get("Name") or row.get("name") or "").strip()
        if not name or any(part in name.lower() for part in _SKIP):
            continue
        return name, _adapter_mb(row.get("AdapterRAM", row.get("adapterRAM")))
    return None


def _adapter_mb(raw: object) -> int:
    try:
        n = int(raw)  # type: ignore[arg-type]
    except (TypeError, ValueError):
        return 0
    if n < 256 * 1024 * 1024 or n > 16 * 1024 ** 3:
        return 0
    return n // (1024 * 1024)


def tier_for(card: Gpu | None) -> str:
    """The comms model's tier, by total VRAM, so a busy desktop doesn't change which model is downloaded. Free
    VRAM is checked at load.

    Built-in graphics stay on the small models. Their reported memory is shared with the processor and is a
    poor guide to what fits.
    """
    if card is None or card.total_mb < MID_MB or not (card.kind == "nvidia" or card.discrete):
        return "low"
    return "high" if card.total_mb >= HIGH_MB else "mid"


def speech_tier(card: Gpu | None, failed: bool = False) -> str:
    """The speech model's tier. A Radeon card needs a chip AMD's engine has code for, and `failed` is the result
    of testing that engine here. NVIDIA cards have one tier for both."""
    if card is not None and card.kind != "nvidia" and (card.gfx is None or failed):
        return "low"
    return tier_for(card)


def free_bytes(path: Path) -> int:
    probe = path
    while not probe.exists() and probe.parent != probe:
        probe = probe.parent
    return shutil.disk_usage(probe).free


def describe(card: Gpu | None, storage: Path, speech_failed: bool = False) -> dict:
    return {"gpu": asdict(card) if card else None, "tier": tier_for(card),
            "speechTier": speech_tier(card, speech_failed),
            "backend": "cpu" if card is None else card.kind,
            "freeDiskBytes": free_bytes(storage), "storage": str(storage)}
