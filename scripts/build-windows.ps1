<#
.SYNOPSIS
    Compiles and packages Crush Browser on Windows x64 inside MozillaBuild using mach.
#>
[CmdletBinding()]
param(
    [string]$EngineDir = "",
    [string]$OutDir = "",
    [switch]$BootstrapOnly,
    [switch]$Clobber,
    [switch]$SkipPackage
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($EngineDir)) {
    $EngineDir = Join-Path $repoRoot "engine"
}
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $OutDir = Join-Path $repoRoot "dist"
}

$machFile = Join-Path $EngineDir "mach"
if (-not (Test-Path $machFile)) {
    throw "mach entrypoint not found at $machFile. Run scripts/sync-source.ps1 first."
}

$mozillaBuild = if ($env:MOZILLABUILD) { $env:MOZILLABUILD } else { "C:\mozilla-build" }
$startShell = Join-Path $mozillaBuild "start-shell.bat"
if (-not (Test-Path $startShell)) {
    throw "MozillaBuild start-shell.bat not found at $startShell."
}

# Ensure MSYS2 tmp directories exist to prevent bash startup warnings
foreach ($rel in @("msys2\tmp", "msys2\var\tmp")) {
    $dir = Join-Path $mozillaBuild $rel
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
}

$env:MOZILLABUILD = $mozillaBuild
$env:DISABLE_TELEMETRY = "1"
$env:MSYS2_PATH_TYPE = "inherit"
$env:CHERE_INVOKING = "1"
$env:USE_MINTTY = "0"
Remove-Item Env:\MOZ_AUTOMATION -ErrorAction SilentlyContinue

function Invoke-MozillaBuildMach {
    param(
        [string]$WorkingDir,
        [string]$MachCommand
    )

    Write-Host "[*] Running in MozillaBuild: $MachCommand"
    Push-Location $WorkingDir
    try {
        & $startShell -no-start -defterm -here -c $MachCommand
        if ($LASTEXITCODE -ne 0) {
            throw "Command '$MachCommand' failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }
}

if ($Clobber) {
    Invoke-MozillaBuildMach -WorkingDir $EngineDir -MachCommand "./mach clobber"
}

if ($BootstrapOnly) {
    Invoke-MozillaBuildMach -WorkingDir $EngineDir -MachCommand "./mach --no-interactive bootstrap --application-choice=browser --no-system-changes"
    exit 0
}

$buildTimer = [System.Diagnostics.Stopwatch]::StartNew()
Invoke-MozillaBuildMach -WorkingDir $EngineDir -MachCommand "./mach build"
$buildTimer.Stop()
Write-Host "[OK] mach build completed in $($buildTimer.Elapsed.TotalMinutes.ToString('F1')) minutes"

if (-not $SkipPackage) {
    $pkgTimer = [System.Diagnostics.Stopwatch]::StartNew()
    Invoke-MozillaBuildMach -WorkingDir $EngineDir -MachCommand "./mach package"
    $pkgTimer.Stop()
    Write-Host "[OK] mach package completed in $($pkgTimer.Elapsed.TotalSeconds.ToString('F1'))s"
}

if (Get-Command sccache -ErrorAction SilentlyContinue) {
    Write-Host "[*] sccache statistics:"
    & sccache --show-stats
}

# Collect packaged artifacts into OutDir
if (-not (Test-Path $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}

$objDist = Join-Path $EngineDir "o\dist"
if (-not (Test-Path $objDist)) {
    $objDist = Join-Path $EngineDir "obj-crush\dist"
}
if (Test-Path $objDist) {
    Get-ChildItem -Path $objDist -Filter "*.win64.zip" -File | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination $OutDir -Force
        Write-Host "[OK] Collected portable archive: $($_.Name)"
    }
    $installerDir = Join-Path $objDist "install\sea"
    if (Test-Path $installerDir) {
        Get-ChildItem -Path $installerDir -Filter "*.installer.exe" -File | ForEach-Object {
            Copy-Item -Path $_.FullName -Destination $OutDir -Force
            Write-Host "[OK] Collected Windows installer: $($_.Name)"
        }
    }
}

Write-Host "[SUCCESS] Crush Browser build artifacts ready in $OutDir"
