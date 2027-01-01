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
    from . import live_asr

    live_status = live_asr.live_engine_status()
    if os.name != "nt":
        return {"playbackDevices": [], "discord": [], "valorant": [], "valorantWindow": None,
                "defaultPlayback": None, "liveAsr": live_status}
    devices = playback_devices()
    default = next((d["id"] for d in devices if d["default"]), None)
    return {
        "playbackDevices": devices,
        "discord": processes_named(DISCORD_EXES),
        "valorant": processes_named(VALORANT_EXES),
        "valorantWindow": valorant_window(),
        "defaultPlayback": default,
        "liveAsr": live_status,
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


GW_OWNER = 4
VALORANT_WINDOW_CLASS = "VALORANTUnrealWindow"


def _process_names() -> dict[int, str]:
    """All process ids for VALORANT, including the shipping process under the launcher."""
    if os.name != "nt":
        return {}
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
        return {}
    names: dict[int, str] = {}
    try:
        entry = PROCESSENTRY32W()
        entry.dwSize = ctypes.sizeof(PROCESSENTRY32W)
        if not kernel32.Process32FirstW(snap, ctypes.byref(entry)):
            return {}
        while True:
            exe = entry.szExeFile
            if exe.lower() in VALORANT_EXES:
                names[int(entry.th32ProcessID)] = exe
            if not kernel32.Process32NextW(snap, ctypes.byref(entry)):
                break
    finally:
        kernel32.CloseHandle(snap)
    return names


def choose_valorant_window(candidates: list[dict[str, Any]]) -> dict[str, Any] | None:
    """Pick the game window from windows owned by VALORANT processes.

    Prefer VALORANT-Win64-Shipping.exe and the Unreal window class. Title is only a tiebreaker.
    """
    usable = [c for c in candidates if not c.get("owned") and (c.get("visible") or c.get("minimized"))]
    if not usable:
        return None

    def score(c: dict[str, Any]) -> tuple:
        exe = str(c.get("exe") or "").lower()
        shipping = 1 if exe == "valorant-win64-shipping.exe" else 0
        unreal = 1 if str(c.get("className") or "") == VALORANT_WINDOW_CLASS else 0
        area = int(c.get("width") or 0) * int(c.get("height") or 0)
        return (shipping, unreal, area)

    best = max(usable, key=score)
    return {
        "hwnd": int(best["hwnd"]),
        "title": best.get("title") or "VALORANT",
        "exe": best.get("exe"),
        "pid": best.get("pid"),
        "className": best.get("className"),
        "minimized": bool(best.get("minimized")),
        "width": int(best.get("width") or 0),
        "height": int(best.get("height") or 0),
    }


def valorant_window() -> dict[str, Any] | None:
    if os.name != "nt":
        return None
    names = _process_names()
    if not names:
        return None
    user32 = ctypes.WinDLL("user32", use_last_error=True)
    candidates: list[dict[str, Any]] = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def callback(hwnd: int, _lparam: int) -> bool:
        pid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        exe = names.get(int(pid.value))
        if not exe:
            return True
        length = user32.GetWindowTextLengthW(hwnd)
        buf = ctypes.create_unicode_buffer(max(length, 0) + 1)
        if length > 0:
            user32.GetWindowTextW(hwnd, buf, length + 1)
        cls = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(hwnd, cls, 256)
        rect = wintypes.RECT()
        user32.GetClientRect(hwnd, ctypes.byref(rect))
        owner = user32.GetWindow(hwnd, GW_OWNER)
        candidates.append({
            "hwnd": int(hwnd),
            "pid": int(pid.value),
            "exe": exe,
            "title": buf.value,
            "className": cls.value,
            "owned": bool(owner),
            "visible": bool(user32.IsWindowVisible(hwnd)),
            "minimized": bool(user32.IsIconic(hwnd)),
            "width": int(rect.right - rect.left),
            "height": int(rect.bottom - rect.top),
        })
        return True

    user32.EnumWindows(callback, 0)
    return choose_valorant_window(candidates)
