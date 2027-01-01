# M6 report

Measured on the reference PC (Ryzen 7 5800X, RTX 3070 8 GB) on 2027-01-01. VALORANT was not running, so the session recorded the primary display. Discord was running. A 740 Hz beep played on the default headphones during the take.

## Recording

One session, Haven, attack, live captions off. ffmpeg `ddagrab` at a 30 fps request, `h264_nvenc`, then a mux of the video with the two WAV tracks.

| | |
|---|---|
| Raw video | 323 frames in 10.866 s, 29.7 fps |
| Muxed match | 299 frames in 10.218 s, 29.3 fps, 1920x1080 |
| Container rate | 30/1 |
| Encoder | h264_nvenc |
| Game WAV | 10.203 s, beep present, peak 16382 |
| Comms WAV | 10.218 s |
| Tracks | 0 `game`, 1 `comms`, both AAC stereo |

The mux uses `-shortest`, so the match file follows the shorter audio clock. Desktop loopback on this HyperX device only delivers packets while something is playing. Idle gaps are filled with silence so the WAV stays on the session clock. Without that pad, a 4.6 s take wrote 1.26 s of game audio and the mux cut the video to 1.28 s.

The first 4 s take, before the pad, is not the fps number above. The 10 s take is.

## Captions

Caption delay was not measured. Whisper small is not in `%LOCALAPPDATA%\IcarusPango\models`. The only Whisper weights on disk are large-v3. This PC has English Windows voices only (David, Zira, Mark). There is no Finnish speech clip in the repo or in the Pango data folder, and no local Finnish synthesizer. A delay or a translation score from English audio, or from a guessed clip, would not be a Finnish measurement.

Live captions stay off until the small model is downloaded. The record screen asks for that download on Start. Review of a finished recording still uses large-v3 on the GPU, with `language="fi"` and a second translate pass.

## What this run did not cover

VALORANT was closed, so window capture and the overlay over a borderless game were not exercised. Exclusive fullscreen still hides the overlay. Discord process loopback opened, and the comms track was nearly silent because nobody was speaking.
