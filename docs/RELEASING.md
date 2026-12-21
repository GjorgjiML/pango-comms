# Releasing Pango Comms (Windows)

One workflow ships the Windows installer, the auto-update feed, and the GitHub
Release: [`.github/workflows/release-windows.yml`](../.github/workflows/release-windows.yml).

Public downloads live on Cloudflare R2 behind
`https://downloads.pango-coach.app/windows/stable/`.

The older Icarus workflows (`release-desktop.yml`, Azure Artifact Signing,
`sunkenintime.github.io`) are upstream leftovers and are not used for Pango
Comms. Do not run `scripts/publish_prerelease_local.ps1`.

## What a release produces

| Object | Where |
|---|---|
| `PangoComms-Setup-<version>.exe` | R2 `windows/stable/` + GitHub Release |
| `PangoComms-Setup.exe` | R2 `windows/stable/` (same bytes, stable name) |
| `latest.json` | R2 `windows/stable/` (`Cache-Control: no-cache, max-age=0`) |
| `SHA256SUMS.txt` | R2 + GitHub Release |

`latest.json` is what the in-app updater reads (default feed URL built into
release binaries via `--dart-define=PANGO_UPDATE_FEED_URL=...`).

## Triggering a release

**Manual (preferred):** Actions → *Release Windows* → Run workflow.

- `version_bump`: `none` \| `patch` \| `minor` \| `major`
- `release_notes`: text copied into `latest.json` and the GitHub Release body
- `mandatory`: when true, the updater still lets the user click Update, but the
  notes can call out that the build is required

**Tag:** push a `v*` tag (for example `v1.0.1`). The workflow sets the pubspec
version name from the tag when it differs.

## Local installer build

On a Windows machine with Flutter (FVM) and [Inno Setup 6](https://jrsoftware.org/isinfo.php):

```powershell
fvm flutter pub get
fvm flutter build windows --release
powershell -ExecutionPolicy Bypass -File installer/build_installer.ps1
```

Output lands in `build/installer/`. The script packs
`build/windows/x64/runner/Release` plus the `sidecar/` project (no `.venv`;
first run of the app still runs `uv sync`). User data stays in
`%LOCALAPPDATA%\IcarusPango` and is never removed by the uninstaller.

Install is per-user (`PrivilegesRequired=lowest` →
`%LOCALAPPDATA%\Programs\Pango Comms`) so silent updates do not need elevation.

## GitHub Secrets

| Secret | Required for | Purpose |
|---|---|---|
| `R2_ACCOUNT_ID` | R2 upload | Cloudflare account id (S3 endpoint host) |
| `R2_ACCESS_KEY_ID` | R2 upload | R2 API token access key |
| `R2_SECRET_ACCESS_KEY` | R2 upload | R2 API token secret |
| `SIGNPATH_API_TOKEN` | SignPath signing | API token from [signpath.org](https://signpath.org) |
| `WINDOWS_CERT_PFX_BASE64` | PFX fallback | Base64-encoded `.pfx` |
| `WINDOWS_CERT_PASSWORD` | PFX fallback | Password for that `.pfx` |

R2 bucket name is fixed in the workflow: `pango-comms-downloads`. Point a
custom domain at the bucket (or an r2.dev / Worker front) so
`https://downloads.pango-coach.app` serves `windows/stable/*`.

If R2 secrets are missing, the workflow warns and still creates the GitHub
Release. The in-app updater will not see a new feed until R2 is configured.

## GitHub Variables (SignPath)

| Variable | Purpose |
|---|---|
| `SIGNPATH_ORGANIZATION_ID` | SignPath organization UUID |
| `SIGNPATH_PROJECT_SLUG` | Project slug in SignPath |
| `SIGNPATH_SIGNING_POLICY_SLUG` | Usually `test-signing` or `release-signing` |
| `SIGNPATH_ARTIFACT_CONFIGURATION_SLUG` | Optional; defaults to `windows-installer` |

## SignPath Foundation setup (free open-source Authenticode)

SignPath Foundation signs open-source Windows builds with a trusted certificate
so SmartScreen stops treating the installer like random malware. Apply once:

1. Open [https://signpath.org](https://signpath.org) → *Open Source* / Foundation
   and request an organization for `GjorgjiML/pango-comms` (Apache-2.0).
2. Create a project (slug ends up in `SIGNPATH_PROJECT_SLUG`).
3. Add a signing policy (`test-signing` for CI experiments, `release-signing`
   for public builds) and copy the organization id + policy slug into the
   GitHub variables above.
4. Create an artifact configuration that matches a zip of the installer
   (`actions/upload-artifact` wraps files in a zip). Root type is usually
   `<zip-file>` containing the `.exe`. Slug it `windows-installer` (or set
   `SIGNPATH_ARTIFACT_CONFIGURATION_SLUG`).
5. Install the SignPath GitHub App on the repo and mint an API token for a
   submitter user → repository secret `SIGNPATH_API_TOKEN`.
6. Link the GitHub.com trusted build system to the SignPath project so only
   GitHub-hosted workflow artifacts can be signed.

Until SignPath approves the project, leave those secrets empty. The workflow
falls through to the PFX secrets if present, otherwise ships **unsigned** and
attaches GitHub Artifact Attestations (`actions/attest-build-provenance`).

## PFX fallback

For a self-managed code-signing cert, set `WINDOWS_CERT_PFX_BASE64` and
`WINDOWS_CERT_PASSWORD`. The workflow signs Release binaries and the installer
with `signtool.exe` and DigiCert’s RFC 3161 timestamp
(`http://timestamp.digicert.com`).

## In-app updater

- Active on Windows **release** builds, or whenever
  `--dart-define=PANGO_UPDATE_FEED_URL=...` is set (handy for local testing).
- Default feed:
  `https://downloads.pango-coach.app/windows/stable/latest.json`
- Startup check is non-blocking and silent on network errors.
- Manual path: Downloads panel → *Check for updates*.
- Download → SHA-256 verify → spawn
  `PangoComms-Setup-….exe /SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS`
  → exit the app.

## Smoke checklist

1. Run *Release Windows* with `version_bump=patch` on `main`.
2. Confirm the Actions summary shows the signing path and R2 upload result.
3. Open `https://downloads.pango-coach.app/windows/stable/latest.json` and check
   `version`, `sha256`, and `url`.
4. Install the previous build, launch it, and use *Check for updates* →
   *Update now*. The app should close, install silently, and reopen.
5. Confirm `%LOCALAPPDATA%\IcarusPango` still holds analyses and models after
   the upgrade.
