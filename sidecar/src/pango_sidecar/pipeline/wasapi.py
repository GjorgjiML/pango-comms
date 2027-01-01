# Icarus Pango addition — Apache-2.0
"""WASAPI playback-device loopback and process loopback, as 16-bit PCM.

ffmpeg on this PC has no WASAPI demuxer, so capture lives here. Device loopback records desktop/game
audio. Process loopback records Discord without mixing in the game, when Windows can open that path.
"""

from __future__ import annotations

import ctypes
import os
import threading
import time
from ctypes import HRESULT, POINTER, byref, c_uint32, c_void_p, c_wchar_p
from typing import Any

ole32 = ctypes.WinDLL("ole32") if os.name == "nt" else None

CLSCTX_ALL = 23
COINIT_MULTITHREADED = 0
eRender = 0
eConsole = 0
DEVICE_STATE_ACTIVE = 1
AUDCLNT_SHAREMODE_SHARED = 0
AUDCLNT_STREAMFLAGS_LOOPBACK = 0x00020000
AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM = 0x80000000
AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY = 0x08000000
AUDCLNT_BUFFERFLAGS_SILENT = 0x2
WAVE_FORMAT_PCM = 1
WAVE_FORMAT_IEEE_FLOAT = 3
WAVE_FORMAT_EXTENSIBLE = 0xFFFE
VT_BLOB = 65
AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK = 1
PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE = 0
VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK = "VAD\\Process_Loopback"


class GUID(ctypes.Structure):
    _fields_ = [("Data1", ctypes.c_uint32), ("Data2", ctypes.c_uint16),
                ("Data3", ctypes.c_uint16), ("Data4", ctypes.c_ubyte * 8)]

    def __init__(self, text: str = "00000000-0000-0000-0000-000000000000"):
        super().__init__()
        import uuid

        u = uuid.UUID(text)
        self.Data1, self.Data2, self.Data3 = u.time_low, u.time_mid, u.time_hi_version
        for i, b in enumerate(u.bytes[8:]):
            self.Data4[i] = b


class WAVEFORMATEX(ctypes.Structure):
    _fields_ = [
        ("wFormatTag", ctypes.c_uint16),
        ("nChannels", ctypes.c_uint16),
        ("nSamplesPerSec", ctypes.c_uint32),
        ("nAvgBytesPerSec", ctypes.c_uint32),
        ("nBlockAlign", ctypes.c_uint16),
        ("wBitsPerSample", ctypes.c_uint16),
        ("cbSize", ctypes.c_uint16),
    ]


IID_IMMDeviceEnumerator = GUID("A95664D2-9614-4F35-A746-DE8DB63617E6")
CLSID_MMDeviceEnumerator = GUID("BCDE0395-E52F-467C-8E3D-C4579291692E")
IID_IAudioClient = GUID("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2")
IID_IAudioCaptureClient = GUID("C8ADBD64-E71E-48A0-A4DE-185C395CD317")
IID_IActivateAudioInterfaceCompletionHandler = GUID("41D949AB-9862-444A-80F6-C261334DA5EB")
IID_IUnknown = GUID("00000000-0000-0000-C000-000000000046")
IID_IAgileObject = GUID("94EA2B94-E9CC-49E0-C0FF-EE64CA8F5B90")
KSDATAFORMAT_SUBTYPE_IEEE_FLOAT = GUID("00000003-0000-0010-8000-00AA00389B71")
PKEY_Device_FriendlyName_fmtid = GUID("A45C254E-DF1C-4EFD-8020-67D146A850E0")


def _hr(code: int, what: str) -> None:
    if code < 0:
        raise OSError(f"{what} failed: 0x{code & 0xFFFFFFFF:08X}")


def _vtbl(obj: c_void_p, index: int, restype: Any, *argtypes: Any) -> Any:
    vtbl = ctypes.cast(obj, POINTER(c_void_p))[0]
    fn = ctypes.cast(vtbl, POINTER(c_void_p))[index]
    return ctypes.WINFUNCTYPE(restype, c_void_p, *argtypes)(fn)


def _release(obj: c_void_p | None) -> None:
    if obj:
        _vtbl(obj, 2, ctypes.c_ulong)(obj)


def _co_init() -> None:
    if ole32 is None:
        raise OSError("WASAPI capture is Windows-only")
    ole32.CoInitializeEx(None, COINIT_MULTITHREADED)


def playback_devices() -> list[dict[str, Any]]:
    if os.name != "nt":
        return []
    _co_init()
    enumerator = c_void_p()
    _hr(ole32.CoCreateInstance(byref(CLSID_MMDeviceEnumerator), None, CLSCTX_ALL,
                               byref(IID_IMMDeviceEnumerator), byref(enumerator)),
        "MMDeviceEnumerator")
    try:
        default_id = _default_id(enumerator)
        collection = c_void_p()
        _hr(_vtbl(enumerator, 3, HRESULT, ctypes.c_int, ctypes.c_uint32, POINTER(c_void_p))(
            enumerator, eRender, DEVICE_STATE_ACTIVE, byref(collection)), "EnumAudioEndpoints")
        try:
            count = c_uint32()
            _hr(_vtbl(collection, 3, HRESULT, POINTER(c_uint32))(collection, byref(count)), "GetCount")
            out = []
            for i in range(count.value):
                device = c_void_p()
                _hr(_vtbl(collection, 4, HRESULT, c_uint32, POINTER(c_void_p))(collection, i, byref(device)),
                    "Item")
                try:
                    ident = _device_id(device)
                    out.append({"id": ident, "name": _device_name(device) or ident,
                                "default": ident == default_id})
                finally:
                    _release(device)
            return out
        finally:
            _release(collection)
    finally:
        _release(enumerator)


def _default_id(enumerator: c_void_p) -> str | None:
    device = c_void_p()
    try:
        hr = _vtbl(enumerator, 4, HRESULT, ctypes.c_int, ctypes.c_int, POINTER(c_void_p))(
            enumerator, eRender, eConsole, byref(device))
    except OSError:
        return None
    if hr < 0:
        return None
    try:
        return _device_id(device)
    finally:
        _release(device)


def _device_id(device: c_void_p) -> str:
    ptr = c_wchar_p()
    _hr(_vtbl(device, 5, HRESULT, POINTER(c_wchar_p))(device, byref(ptr)), "GetId")
    ident = ptr.value or ""
    ole32.CoTaskMemFree(ptr)
    return ident


def _device_name(device: c_void_p) -> str:
    store = c_void_p()
    hr = _vtbl(device, 4, HRESULT, ctypes.c_uint32, POINTER(c_void_p))(device, 0, byref(store))
    if hr < 0:
        return ""
    try:
        class PROPERTYKEY(ctypes.Structure):
            _fields_ = [("fmtid", GUID), ("pid", ctypes.c_uint32)]

        class PROPVARIANT(ctypes.Structure):
            _fields_ = [("vt", ctypes.c_uint16), ("wReserved1", ctypes.c_uint16),
                        ("wReserved2", ctypes.c_uint16), ("wReserved3", ctypes.c_uint16),
                        ("data", ctypes.c_void_p), ("pad", ctypes.c_void_p)]

        key = PROPERTYKEY(PKEY_Device_FriendlyName_fmtid, 14)
        value = PROPVARIANT()
        hr = _vtbl(store, 5, HRESULT, POINTER(PROPERTYKEY), POINTER(PROPVARIANT))(
            store, byref(key), byref(value))
        if hr < 0 or value.vt != 31 or not value.data:  # VT_LPWSTR
            return ""
        name = ctypes.wstring_at(value.data)
        ole32.PropVariantClear(byref(value))
        return name
    finally:
        _release(store)


class LoopbackCapture:
    """Shared-mode loopback of one playback device, or of one process tree."""

    def __init__(self, *, device_id: str | None = None, pid: int | None = None):
        if pid is not None and device_id is not None:
            raise ValueError("pass device_id or pid, not both")
        self.device_id = device_id
        self.pid = pid
        self.rate = 48000
        self.channels = 2
        self._client = c_void_p()
        self._capture = c_void_p()
        self._format: WAVEFORMATEX | None = None
        self._float = False
        self._bits = 16
        self._started = False

    def start(self) -> None:
        _co_init()
        if self.pid is not None:
            self._client = _activate_process_loopback(self.pid)
        else:
            self._client = _activate_device(self.device_id)
        mix = POINTER(WAVEFORMATEX)()
        owned_format = None
        if self.pid is not None:
            # Process loopback does not implement GetMixFormat. Ask for 48 kHz stereo PCM and convert.
            owned_format = WAVEFORMATEX(WAVE_FORMAT_PCM, 2, 48000, 48000 * 4, 4, 16, 0)
            fmt_ptr = ctypes.pointer(owned_format)
            flags = (AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                     AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY)
        else:
            _hr(_vtbl(self._client, 8, HRESULT, POINTER(POINTER(WAVEFORMATEX)))(self._client, byref(mix)),
                "GetMixFormat")
            fmt_ptr = mix
            flags = AUDCLNT_STREAMFLAGS_LOOPBACK
        fmt = fmt_ptr.contents
        self._format = WAVEFORMATEX(fmt.wFormatTag, fmt.nChannels, fmt.nSamplesPerSec, fmt.nAvgBytesPerSec,
                                    fmt.nBlockAlign, fmt.wBitsPerSample, fmt.cbSize)
        self.rate = int(fmt.nSamplesPerSec)
        self.channels = int(fmt.nChannels)
        self._bits = int(fmt.wBitsPerSample)
        self._float = _is_float(fmt)
        # 1 second buffer. Process loopback still uses shared mode.
        _hr(_vtbl(self._client, 3, HRESULT, ctypes.c_int, ctypes.c_uint32, ctypes.c_int64, ctypes.c_int64,
                  POINTER(WAVEFORMATEX), c_void_p)(
            self._client, AUDCLNT_SHAREMODE_SHARED, flags, 10_000_000, 0, fmt_ptr, None),
            "Initialize")
        if mix:
            ole32.CoTaskMemFree(mix)
        self._owned_format = owned_format
        capture = c_void_p()
        _hr(_vtbl(self._client, 14, HRESULT, POINTER(GUID), POINTER(c_void_p))(
            self._client, byref(IID_IAudioCaptureClient), byref(capture)), "GetService")
        self._capture = capture
        _hr(_vtbl(self._client, 10, HRESULT)(self._client), "Start")
        self._started = True

    def read(self, timeout_s: float = 0.2) -> bytes:
        """Next packet as interleaved s16le, or b'' if nothing arrived."""
        if not self._started:
            return b""
        packet = c_uint32()
        deadline = time.monotonic() + timeout_s
        while True:
            _hr(_vtbl(self._capture, 5, HRESULT, POINTER(c_uint32))(self._capture, byref(packet)),
                "GetNextPacketSize")
            if packet.value:
                break
            if time.monotonic() >= deadline:
                return b""
            time.sleep(0.005)
        data = c_void_p()
        frames = c_uint32()
        flags = c_uint32()
        _hr(_vtbl(self._capture, 3, HRESULT, POINTER(c_void_p), POINTER(c_uint32), POINTER(c_uint32),
                  c_void_p, c_void_p)(self._capture, byref(data), byref(frames), byref(flags), None, None),
            "GetBuffer")
        try:
            nbytes = frames.value * (self._format.nBlockAlign if self._format else self.channels * 2)
            if flags.value & AUDCLNT_BUFFERFLAGS_SILENT or not data:
                raw = b"\x00" * nbytes
            else:
                raw = ctypes.string_at(data, nbytes)
            return _to_s16(raw, self._bits, self._float, silent=bool(flags.value & AUDCLNT_BUFFERFLAGS_SILENT))
        finally:
            _vtbl(self._capture, 4, HRESULT, c_uint32)(self._capture, frames)

    def stop(self) -> None:
        if self._started and self._client:
            _vtbl(self._client, 11, HRESULT)(self._client)
        self._started = False
        _release(self._capture)
        _release(self._client)
        self._capture = c_void_p()
        self._client = c_void_p()


def _is_float(fmt: WAVEFORMATEX) -> bool:
    if fmt.wFormatTag == WAVE_FORMAT_IEEE_FLOAT:
        return True
    return fmt.wFormatTag == WAVE_FORMAT_EXTENSIBLE and fmt.wBitsPerSample == 32


def _to_s16(raw: bytes, bits: int, is_float: bool, silent: bool) -> bytes:
    import numpy as np

    if silent or not raw:
        return raw if bits == 16 and not is_float else b"\x00" * (len(raw) // max(bits // 8, 1) * 2)
    if is_float or bits == 32:
        samples = np.frombuffer(raw, dtype=np.float32)
        clipped = np.clip(samples, -1.0, 1.0)
        return (clipped * 32767.0).astype(np.int16).tobytes()
    if bits == 16:
        return raw
    if bits == 24:
        packed = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 3)
        ints = (packed[:, 0].astype(np.int32) | (packed[:, 1].astype(np.int32) << 8) |
                (packed[:, 2].astype(np.int32) << 16))
        ints = np.where(ints >= 0x800000, ints - 0x1000000, ints)
        return (ints >> 8).astype(np.int16).tobytes()
    return raw


def _activate_device(device_id: str | None) -> c_void_p:
    enumerator = c_void_p()
    _hr(ole32.CoCreateInstance(byref(CLSID_MMDeviceEnumerator), None, CLSCTX_ALL,
                               byref(IID_IMMDeviceEnumerator), byref(enumerator)),
        "MMDeviceEnumerator")
    try:
        device = c_void_p()
        if device_id:
            _hr(_vtbl(enumerator, 5, HRESULT, c_wchar_p, POINTER(c_void_p))(
                enumerator, device_id, byref(device)), "GetDevice")
        else:
            _hr(_vtbl(enumerator, 4, HRESULT, ctypes.c_int, ctypes.c_int, POINTER(c_void_p))(
                enumerator, eRender, eConsole, byref(device)), "GetDefaultAudioEndpoint")
        try:
            client = c_void_p()
            _hr(_vtbl(device, 3, HRESULT, POINTER(GUID), ctypes.c_uint32, c_void_p, POINTER(c_void_p))(
                device, byref(IID_IAudioClient), CLSCTX_ALL, None, byref(client)), "Activate")
            return client
        finally:
            _release(device)
    finally:
        _release(enumerator)


class _PROPVARIANT_BLOB(ctypes.Structure):
    _fields_ = [
        ("vt", ctypes.c_uint16),
        ("wReserved1", ctypes.c_uint16),
        ("wReserved2", ctypes.c_uint16),
        ("wReserved3", ctypes.c_uint16),
        ("cbSize", ctypes.c_uint32),
        ("pad", ctypes.c_uint32),
        ("pBlobData", c_void_p),
    ]


class _ActivationParams(ctypes.Structure):
    _fields_ = [
        ("ActivationType", ctypes.c_int),
        ("TargetProcessId", ctypes.c_uint32),
        ("ProcessLoopbackMode", ctypes.c_int),
    ]


def _activate_process_loopback(pid: int) -> c_void_p:
    """Windows 10 2004+ process loopback. Raises OSError when the API is missing or refused."""
    mmdev = ctypes.WinDLL("Mmdevapi")
    activate = mmdev.ActivateAudioInterfaceAsync
    activate.restype = HRESULT
    activate.argtypes = [c_wchar_p, POINTER(GUID), c_void_p, c_void_p, POINTER(c_void_p)]

    params = _ActivationParams(AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK, pid,
                               PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE)
    blob = _PROPVARIANT_BLOB()
    blob.vt = VT_BLOB
    blob.cbSize = ctypes.sizeof(params)
    blob.pBlobData = ctypes.cast(byref(params), c_void_p)

    done = threading.Event()
    result: dict[str, Any] = {"hr": -1, "client": None}

    class Handler(ctypes.Structure):
        pass

    # IActivateAudioInterfaceCompletionHandler: QueryInterface, AddRef, Release, ActivateCompleted
    refs = ctypes.c_ulong(1)

    @ctypes.WINFUNCTYPE(HRESULT, c_void_p, POINTER(GUID), POINTER(c_void_p))
    def query(this, riid, out):
        iid = GUID()
        ctypes.memmove(byref(iid), riid, ctypes.sizeof(GUID))
        if (_guid_eq(iid, IID_IUnknown) or _guid_eq(iid, IID_IActivateAudioInterfaceCompletionHandler)
                or _guid_eq(iid, IID_IAgileObject)):
            out[0] = this
            refs.value += 1
            return 0
        out[0] = None
        return 0x80004002  # E_NOINTERFACE

    @ctypes.WINFUNCTYPE(ctypes.c_ulong, c_void_p)
    def add_ref(_this):
        refs.value += 1
        return refs.value

    @ctypes.WINFUNCTYPE(ctypes.c_ulong, c_void_p)
    def release(_this):
        refs.value -= 1
        return refs.value

    @ctypes.WINFUNCTYPE(HRESULT, c_void_p, c_void_p)
    def completed(_this, operation):
        hr_activate = HRESULT()
        punk = c_void_p()
        try:
            op = c_void_p(operation)
            get = _vtbl(op, 3, HRESULT, POINTER(HRESULT), POINTER(c_void_p))
            hr = get(op, byref(hr_activate), byref(punk))
            if hr < 0 or hr_activate.value < 0:
                result["hr"] = hr if hr < 0 else hr_activate.value
            else:
                client = c_void_p()
                qi = _vtbl(punk, 0, HRESULT, POINTER(GUID), POINTER(c_void_p))
                qhr = qi(punk, byref(IID_IAudioClient), byref(client))
                result["hr"] = qhr
                result["client"] = client if qhr >= 0 else None
                _release(punk)
        except Exception as exc:  # noqa: BLE001
            result["hr"] = -1
            result["error"] = str(exc)
        finally:
            done.set()
        return 0

    class ComObject(ctypes.Structure):
        _fields_ = [("lpVtbl", c_void_p)]

    vtbl = (c_void_p * 4)(
        ctypes.cast(query, c_void_p),
        ctypes.cast(add_ref, c_void_p),
        ctypes.cast(release, c_void_p),
        ctypes.cast(completed, c_void_p),
    )
    com = ComObject(ctypes.addressof(vtbl))
    handler = ctypes.cast(byref(com), c_void_p)
    # Keep callbacks alive for the duration of the call.
    handler_keep = (query, add_ref, release, completed, vtbl, com, params, blob)

    operation = c_void_p()
    _hr(activate(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, byref(IID_IAudioClient), byref(blob),
                 handler, byref(operation)), "ActivateAudioInterfaceAsync")
    if not done.wait(5):
        _release(operation)
        raise OSError("process loopback timed out")
    _release(operation)
    del handler_keep
    if result.get("client") is None:
        raise OSError(f"process loopback failed: 0x{int(result['hr']) & 0xFFFFFFFF:08X}")
    return result["client"]


def _guid_eq(a: GUID, b: GUID) -> bool:
    return bytes(a) == bytes(b)
