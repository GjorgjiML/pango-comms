# Files modified from upstream Icarus (Apache-2.0 §4(b))

Upstream: https://github.com/SunkenInTime/icarus — forked at commit 0241dc6eef6b8f2aa1c861bb836037f4cf3c25f9 (2026-11-26).

Pango is now a standalone Windows app. The Icarus editor, library, replay viewer, and cloud code were removed. Remaining upstream files that were changed for this app:

| File | Change |
|---|---|
| `pubspec.yaml`, `pubspec.lock` | Package name `pango`. Dependencies are the ones the comms app imports. |
| `windows/CMakeLists.txt` | Binary name `pango`. The replay and height modules are no longer built. |
| `windows/runner/CMakeLists.txt` | Builds `caption_overlay.cpp` and links `gdi32`. |
| `windows/runner/flutter_window.cpp`, `windows/runner/flutter_window.h` | Caption overlay channel, stop and hide-caption hotkeys. |
| `windows/runner/main.cpp`, `windows/runner/Runner.rc` | Window and product name Pango Comms. App-link handling removed. |
| `windows/runner/resources/app_icon.ico` | Replaced the Icarus icon with the Pango Comms headset mark. |
| `LICENSE`, `NOTICE` | Kept. |

Pango packaging (new, not upstream): `installer/`, `lib/pango/update/`,
`.github/workflows/release-windows.yml`, `docs/RELEASING.md`, and the bump /
manifest helpers under `scripts/`.
