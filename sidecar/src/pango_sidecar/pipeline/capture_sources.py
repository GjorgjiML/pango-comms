# Icarus Pango addition — Apache-2.0
"""Playback devices, Discord and VALORANT process ids, and the VALORANT window.

Windows only. Other platforms return empty lists so tests can still import the module.
"""

from __future__ import annotations

import ctypes
import os
from ctypes import wintypes
from typing import Any

DISCORD_EXES = {
    "discord.exe",
    "discordcanary.exe",
    "discordptb.exe",
    "discorddevelopment.exe",
}
VALORANT_EXES = {
    "valorant-win64-shipping.exe",
    "valorant.exe",
}
VALORANT_TITLES = ("VALORANT",)


def list_sources() -> dict[str, Any]:
    """What `list_capture_sources` returns."""
    if os.name != "nt":
        return {"playbackDevices": [], "discord": [], "valorant": [], "valorantWindow": None,
                "defaultPlayback": None}
    devices = playback_devices()
    default = next((d["id"] for d in devices if d["default"]), None)
    return {
        "playbackDevices": devices,
        "discord": processes_named(DISCORD_EXES),
        "valorant": processes_named(VALORANT_EXES),
        "valorantWindow": valorant_window(),
        "defaultPlayback": default,
    }


def playback_devices() -> list[dict[str, Any]]:
    from . import wasapi

    return wasapi.playback_devices()


def processes_named(names: set[str]) -> list[dict[str, Any]]:
    if os.name != "nt":
        return []
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    TH32CS_SNAPPROCESS = 0x00000002

    class PROCESSENTRY32W(ctypes.Structure):
        _fields_ = [
            ("dwSize", wintypes.DWORD),
            ("cntUsage", wintypes.DWORD),
            ("th32ProcessID", wintypes.DWORD),
            ("th32DefaultHeapID", ctypes.POINTER(ctypes.c_ulong)),
            ("th32ModuleID", wintypes.DWORD),
            ("cntThreads", wintypes.DWORD),
            ("th32ParentProcessID", wintypes.DWORD),
            ("pcPriClassBase", ctypes.c_long),
            ("dwFlags", wintypes.DWORD),
            ("szExeFile", wintypes.WCHAR * 260),
        ]

    snap = kernel32.CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)
    if snap == wintypes.HANDLE(-1).value:
        return []
    try:
        entry = PROCESSENTRY32W()
        entry.dwSize = ctypes.sizeof(PROCESSENTRY32W)
        found: list[dict[str, Any]] = []
        if not kernel32.Process32FirstW(snap, ctypes.byref(entry)):
            return []
        while True:
            exe = entry.szExeFile
            if exe.lower() in names:
                found.append({"pid": int(entry.th32ProcessID), "name": exe,
                              "parent": int(entry.th32ParentProcessID)})
            if not kernel32.Process32NextW(snap, ctypes.byref(entry)):
                break
        return _prefer_roots(found)
    finally:
        kernel32.CloseHandle(snap)


def _prefer_roots(found: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Keep processes whose parent is not the same app, so loopback can include the tree."""
    pids = {p["pid"] for p in found}
    roots = [p for p in found if p["parent"] not in pids]
    chosen = roots or found
    return [{"pid": p["pid"], "name": p["name"]} for p in chosen]


def valorant_window() -> dict[str, Any] | None:
    if os.name != "nt":
        return None
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    found: dict[str, Any] | None = None

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def callback(hwnd: int, _lparam: int) -> bool:
        nonlocal found
        if not user32.IsWindowVisible(hwnd):
            return True
        length = user32.GetWindowTextLengthW(hwnd)
        if length <= 0:
            return True
        buf = ctypes.create_unicode_buffer(length + 1)
        user32.GetWindowTextW(hwnd, buf, length + 1)
        title = buf.value
        if any(title == t or title.startswith(t) for t in VALORANT_TITLES):
            found = {"hwnd": int(hwnd), "title": title}
            return False
        return True

    user32.EnumWindows(callback, 0)
    return found
