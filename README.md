# Pango Comms

Pango Comms is a Windows desktop app for local VOD and comms review. It opens on the video library. Opening a video shows the rounds, each round's score, the scrubber marks, and the transcript.

Match data stays in `%LOCALAPPDATA%\IcarusPango`. Nothing is uploaded.

## Run

```powershell
flutter pub get
flutter run -d windows
flutter analyze
flutter test test/pango
```

The analysis engine is in `sidecar/`. See `SPEC.md`.
