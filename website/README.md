# Pango Comms website

Marketing and download site for [Pango Comms](https://comms.pango-coach.app) — the free, open-source Windows app for local VALORANT VOD and team comms review.

Deploy this folder as the Railway service root. The production image builds the Astro static site and serves it with a small Node server on `0.0.0.0:$PORT` (default `4321`), including a `/health` endpoint.

## Scripts

```bash
npm install
npm run dev      # local Astro dev server
npm run build    # write static files to dist/
npm run preview  # Astro preview of dist/
npm start        # production server (serves dist/, needs build first)
```

## Page structure

1. **Hero** — brand, value prop, primary Windows installer CTA (`PangoComms-Setup.exe`), quick install / auto-update note
2. **What Pango Comms is about** — audience (players, IGLs, coaches), 100% local storage under `%LOCALAPPDATA%\IcarusPango`, workflow from VOD drop-in to PDF
3. **Interface showcase** — high-detail UI previews (or real screenshots when present)
4. **Features / Offline / Download** — feature cards, privacy, full installer panel with `latest.json` metadata

## Download metadata

The page fetches `https://downloads.pango-coach.app/windows/stable/latest.json` in the browser and fills version, date, size, SHA-256, and notes on every download CTA. If that file is missing or unreachable, the stable installer URL still works and the UI points at [GitHub Releases](https://github.com/GjorgjiML/pango-comms/releases).

Primary installer:

`https://downloads.pango-coach.app/windows/stable/PangoComms-Setup.exe`

## Real screenshots

Drop PNGs into `public/screenshots/` and rebuild:

| File | Screen |
| --- | --- |
| `library.png` | Video library & weekly dashboard |
| `review.png` | Match review (player + scrubber + transcript) |
| `comms.png` | Call score & four focus cards |

See `public/screenshots/README.md`.

## Docker / Railway

```bash
docker build -t pango-comms-website .
docker run --rm -p 4321:4321 -e PORT=4321 pango-comms-website
curl -i http://127.0.0.1:4321/health
```

Set the Railway service root directory to `website/`. Map the public domain to `comms.pango-coach.app`. The container listens on whatever `PORT` Railway injects.
