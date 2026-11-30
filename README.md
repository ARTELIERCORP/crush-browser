# Crush Browser

Custom Windows x64 web browser built directly from upstream **Mozilla Firefox Release** source (`VERSION`: `161.0`) using a clean patch, branding, and CI overlay repository.

## Repository Layout

- `VERSION` — Target upstream Firefox Release version (`161.0`).
- `branding/crush/` — Complete custom Crush identity (`configure.sh`, `branding.nsi`, Fluent/properties strings, Start Menu `VisualElementsManifest.xml`, SVG wordmarks/logo, dark `aboutDialog.css`, and source `logo.png`).
- `configs/` — Build configurations:
  - `mozconfig.ci` — Tuned for GitHub-hosted `windows-latest` runners (no LTO, no PDB debug symbols, `--enable-bootstrap`, `sccache`).
  - `mozconfig.release` — Tuned for high-RAM `self-hosted` runners (ThinLTO enabled).
- `distribution/` — Clean enterprise `policies.json` and telemetry-free default `preferences/crush.js`.
- `patches/` — Ordered unified diff patches applied via `git apply` during source sync.
- `scripts/` — PowerShell automation (`sync-source.ps1`, `generate-branding.ps1`, `build-windows.ps1`, `setup-azure-runner.ps1`).
- `.github/workflows/` — `ci-check.yml` (fast validation) and `build-windows.yml` (full Windows x64 compile + NSIS `.installer.exe` and portable `.zip` packaging).

## Local or CI Build Steps

1. Sync, SHA-256 verify, patch, and brand the Firefox source tree:
   ```powershell
   .\scripts\sync-source.ps1 -Mozconfig configs\mozconfig.ci
   ```
2. Compile and package (requires MozillaBuild + Visual Studio C++ Build Tools + Rust + Python):
   ```powershell
   .\scripts\build-windows.ps1
   ```
   Packaged artifacts (`*.win64.zip` and `*.installer.exe`) are collected in `dist\`.

## GitHub Actions & Student Compute

- **`windows-latest` mode:** Uses `sccache` backed by GitHub Actions Cache (`SCCACHE_GHA_ENABLED=true`), disk cleanup, and `D:\` workspace placement. Because cold full-source Firefox builds on 4 vCPUs are tight against the 6-hour limit, you can run `bootstrap_only: true` first to populate toolchains or use a `self-hosted` runner.
- **`self-hosted` Azure Student VM mode:** See [docs/AZURE_STUDENT_RUNNER.md](docs/AZURE_STUDENT_RUNNER.md) for using Azure Student credits with `scripts/setup-azure-runner.ps1`.
