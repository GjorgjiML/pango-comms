# AGENTS.md — Pango Comms

You are building **Pango Comms**: a standalone Windows desktop app for local VOD and comms review.
The home screen is the video library. Record a match captures the game, desktop audio and Discord,
and can show the chosen spoken language as English captions. Opening a video shows rounds, round scores, scrubber marks,
and the transcript. Product + technical truth lives in [`SPEC.md`](SPEC.md).

Owner: Gjorgji (GitHub `GjorgjiML`). Upstream author: Dara Adedeji. Upstream's own agent guide is preserved
verbatim in [`AGENTS.icarus.md`](AGENTS.icarus.md): its engineering philosophy (simple, obvious, library is
sacred, round-trip everything, user is mid-thought) **still applies** to all code you touch. Its rules about
Dara's Convex deployments, release publishing, test accounts on Dara's PC, and merging your own PRs do
**not** apply here — this section overrides them.

## Hard rules
1. **Everything local.** No cloud APIs, telemetry or uploads for VODs, audio, transcripts or positions. Network is
   allowed only for user-initiated, pinned + SHA-256-checked model downloads and dev-time tooling.
2. **Never push to `upstream`** (SunkenInTime/icarus; its push URL is deliberately disabled). Work on branches, push
   only to `origin` (Gjorgji's fork) when asked. Never run `scripts/publish_prerelease_local.ps1` or release
   workflows (they force-push gh-pages / publish builds). Never deploy or run `npx convex deploy`, and never point
   the app at Icarus production Convex; run in **local mode (signed out)**.
3. **Keep match data.** Analyses, VOD copies, folders, models, and settings stay in
   `%LOCALAPPDATA%\IcarusPango`. Do not delete the user's original video files. Never edit generated
   files (`*.g.dart`); regenerate with `fvm dart run build_runner build --delete-conflicting-outputs`.
4. **Licences.** Keep `LICENSE` + `NOTICE`. New files get a header comment `// Icarus Pango addition — Apache-2.0`
   (Python: `#`). When you substantially modify an upstream file, add it to `docs/pango/MODIFIED_FILES.md`
   (Apache-2.0 §4(b)). No GPL/AGPL code or models in anything that ships (no Ultralytics, no ooz/oozextract,
   Demucs weights dev-only). Record every new dependency + licence in `docs/pango/THIRD_PARTY.md`.
5. **Don't invent accuracy.** Every CV/ASR output carries `source` and `confidence`; the UI shows uncertainty.
   Report metrics from the eval scripts, never guesses.
6. **One milestone at a time.** Finish the milestone's exit criteria (SPEC §11) with tests before starting the next.
   If the spec is wrong or ambiguous, say so loudly and propose the fix in `SPEC.md` rather than silently diverging.

## Repo layout
```
lib/                     Flutter app (Riverpod). Home is the VOD library; review is rounds, video, and comms.
lib/pango/               Match review, comms, models, sidecar client, and model downloads.
sidecar/                 Python 3.12 analysis engine (uv). NDJSON over stdio. See sidecar/README.md.
sidecar/vocab/valorant.yaml  VALORANT vocabulary (generated + hand-kept slang/aliases).
test/pango/              Dart tests.
SPEC.md                  Product and technical spec.
```

## Stack
- Flutter **3.44.4 via FVM** (`.fvmrc`), Dart ≥3.4.3, Riverpod, shadcn_ui. Windows desktop is the target.
- Sidecar: Python 3.12 + uv; OpenCV, numpy, pydantic, rapidfuzz; faster-whisper (CUDA) for ASR; optional WhisperX
  (alignment/diarization), Demucs (separation, dev-only). ffmpeg/ffprobe as subprocesses.
- Video playback in Flutter: `media_kit` + `media_kit_video` + `media_kit_libs_video` (add in M1; record licence).
- Reference machine: Windows 11, Ryzen 7 5800X, 32 GB, RTX 3070 8 GB (keep VRAM ≤ 6 GB).

## Commands (PowerShell, from repo root)
```powershell
fvm flutter pub get
fvm flutter run -d windows
fvm flutter analyze
fvm flutter test test/pango
fvm dart run build_runner build --delete-conflicting-outputs
cd sidecar; uv sync --extra dev --extra asr --extra gpu; uv run pytest; uv run pango-sidecar --selftest; cd ..
'{"id":"1","method":"ping"}' | uv run --directory sidecar pango-sidecar
```
Dev runs read the real analyses in `%LOCALAPPDATA%\IcarusPango`. Do not set `PANGO_ANALYSES_DIR` unless a test needs its own folder.

## Conventions
- Dart: follow `analysis_options.yaml`, `DESIGN.md` and values in `lib/const/settings.dart`; domain words from
  `CONTEXT.md` (Replay, Perspective, Strategy, Page…). New Pango words: **VOD** (a video file, distinct from a
  Replay `.vrf`), **Analysis** (the cache for one VOD), **Round** (index 0-based, number 1-based), **Callout**,
  **Comms** (voice track/transcript).
- Pango feature code lives under `lib/pango/`. The window shell is `lib/main.dart` and `lib/home_page.dart`.
- Sidecar: one module per pipeline stage; pure functions where possible; stdout = protocol only, logs to stderr;
  type hints + pydantic models mirroring `analysis.json`; ruff clean.
- `analysis.json` schema changes: bump `schemaVersion`, update SPEC §5, the Dart model, the pydantic model and a
  fixture test in the same commit.
- Tests ship with features: pytest for sidecar stages (fixtures = small cropped PNGs/short WAVs under
  `sidecar/tests/fixtures/`, never full VODs), Dart unit/widget tests in `test/pango/`.
- Commits: small, imperative subject, mention milestone (e.g. `M1: round state machine from HUD digits`).

## Definition of done (every task)
`fvm flutter analyze` clean · `fvm flutter test test/pango` pass · `uv run pytest` pass · the app opens a folder
and a saved video · SPEC/THIRD_PARTY/MODIFIED_FILES updated if affected · a short note of what was
measured (metrics) and what is still approximate.
