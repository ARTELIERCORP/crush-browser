<#
.SYNOPSIS
    Downloads, verifies, extracts, patches, and brands the upstream Firefox Release source tree for Crush Browser.
#>
[CmdletBinding()]
param(
    [string]$Version = "",
    [string]$EngineDir = "",
    [string]$Mozconfig = "configs\mozconfig.ci",
    [string]$CacheDir = "",
    [switch]$SkipDownload
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = (Get-Content (Join-Path $repoRoot "VERSION") -Raw).Trim()
}
if ([string]::IsNullOrWhiteSpace($EngineDir)) {
    $EngineDir = Join-Path $repoRoot "engine"
}
if ([string]::IsNullOrWhiteSpace($CacheDir)) {
    $CacheDir = Join-Path $env:TEMP "crush-cache"
}

$mozconfigSrc = if ([System.IO.Path]::IsPathRooted($Mozconfig)) { $Mozconfig } else { Join-Path $repoRoot $Mozconfig }
if (-not (Test-Path $mozconfigSrc)) {
    throw "Mozconfig file not found at: $mozconfigSrc"
}

function Write-Utf8LfFile {
    param(
        [string]$Path,
        [string]$Text
    )
    $normalized = ($Text -replace "`r`n", "`n") -replace "`r", "`n"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $normalized, $utf8NoBom)
}

function Copy-FileLf {
    param(
        [string]$Source,
        [string]$Destination
    )
    $parent = Split-Path -Parent $Destination
    if (-not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $text = [System.IO.File]::ReadAllText($Source)
    Write-Utf8LfFile -Path $Destination -Text $text
}

function Ensure-Directory {
    param([string]$Path)
    if (-not (Test-Path $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

Ensure-Directory -Path $CacheDir

$archiveName = "firefox-$Version.source.tar.xz"
$archivePath = Join-Path $CacheDir $archiveName
$sumsPath = Join-Path $CacheDir "firefox-$Version.SHA256SUMS"
$baseUrl = "https://archive.mozilla.org/pub/firefox/releases/$Version"

if (-not (Test-Path $EngineDir)) {
    if (-not $SkipDownload) {
        if (-not (Test-Path $sumsPath)) {
            Write-Host "[*] Downloading Mozilla SHA256SUMS for Firefox $Version..."
            curl.exe -fsSL -o $sumsPath "$baseUrl/SHA256SUMS"
            if ($LASTEXITCODE -ne 0) { throw "Failed to download SHA256SUMS for Firefox $Version" }
        }

        if (-not (Test-Path $archivePath)) {
            Write-Host "[*] Downloading Firefox $Version source archive ($archiveName)..."
            curl.exe -fL --retry 3 --progress-bar -o $archivePath "$baseUrl/source/$archiveName"
            if ($LASTEXITCODE -ne 0) { throw "Failed to download $archiveName" }
        } else {
            Write-Host "[OK] Using cached source archive: $archivePath"
        }

        $expectedLine = Get-Content $sumsPath | Where-Object { $_ -match "source/$([regex]::Escape($archiveName))$" } | Select-Object -First 1
        if (-not $expectedLine) {
            throw "Could not find checksum entry for source/$archiveName in SHA256SUMS"
        }
        $expectedHash = ($expectedLine -split '\s+')[0].Trim().ToUpperInvariant()
        Write-Host "[*] Verifying SHA-256 checksum of $archiveName..."
        $actualHash = (Get-FileHash -Algorithm SHA256 -Path $archivePath).Hash.ToUpperInvariant()
        if ($actualHash -ne $expectedHash) {
            throw "Checksum mismatch for $archiveName! Expected $expectedHash, got $actualHash"
        }
        Write-Host "[OK] SHA-256 verified: $actualHash"
    } elseif (-not (Test-Path $archivePath)) {
        throw "-SkipDownload set, but cached archive missing at $archivePath"
    }

    $engineParent = Split-Path -Parent $EngineDir
    Ensure-Directory -Path $engineParent

    $sevenZip = "C:\Program Files\7-Zip\7z.exe"
    Write-Host "[*] Extracting Firefox $Version source into $engineParent..."
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    if (Test-Path $sevenZip) {
        cmd.exe /c "`"$sevenZip`" x -so `"$archivePath`" | `"$sevenZip`" x -si -ttar -o`"$engineParent`""
        if ($LASTEXITCODE -ne 0) { throw "7-Zip extraction failed with exit code $LASTEXITCODE" }
    } else {
        tar.exe -xf $archivePath -C $engineParent
        if ($LASTEXITCODE -ne 0) { throw "tar extraction failed with exit code $LASTEXITCODE" }
    }

    $extractedDir = Join-Path $engineParent "firefox-$Version"
    if (-not (Test-Path $extractedDir)) {
        throw "Expected extracted folder not found at $extractedDir"
    }
    if ($extractedDir -ne $EngineDir) {
        Move-Item -Path $extractedDir -Destination $EngineDir -Force
    }
    $sw.Stop()
    Write-Host "[OK] Extracted source tree in $($sw.Elapsed.TotalSeconds.ToString('F1'))s"
} else {
    Write-Host "[OK] Engine source directory already exists at $EngineDir"
}

# Apply numbered patches from patches/ (idempotently skip already-applied patches)
$patchDir = Join-Path $repoRoot "patches"
if (Test-Path $patchDir) {
    $patches = Get-ChildItem -Path $patchDir -Filter "*.patch" | Sort-Object Name
    foreach ($patch in $patches) {
        Write-Host "[*] Applying patch $($patch.Name)..."
        git -C $EngineDir apply --reverse --check $patch.FullName 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] Patch $($patch.Name) already applied, skipping."
            continue
        }
        git -C $EngineDir apply --check $patch.FullName
        if ($LASTEXITCODE -ne 0) { throw "Patch check failed for $($patch.Name)" }
        git -C $EngineDir apply $patch.FullName
        if ($LASTEXITCODE -ne 0) { throw "Failed to apply patch $($patch.Name)" }
    }
}

# Assemble browser/branding/crush from upstream unofficial baseline + Crush branding overlay
$unofficialBranding = Join-Path $EngineDir "browser\branding\unofficial"
$crushEngineBranding = Join-Path $EngineDir "browser\branding\crush"
if (-not (Test-Path $unofficialBranding)) {
    throw "Upstream baseline branding directory missing: $unofficialBranding"
}

Write-Host "[*] Configuring Crush branding at $crushEngineBranding..."
if (Test-Path $crushEngineBranding) {
    Remove-Item -Path $crushEngineBranding -Recurse -Force
}
Copy-Item -Path $unofficialBranding -Destination $crushEngineBranding -Recurse -Force

$brandingSrc = Join-Path $repoRoot "branding\crush"
$lfExtensions = @(".sh", ".ftl", ".properties", ".js", ".css", ".svg", ".xml", ".mozbuild")

Get-ChildItem -Path $brandingSrc -Recurse -File | Where-Object { $_.Name -ne "logo.png" } | ForEach-Object {
    $relPath = $_.FullName.Substring($brandingSrc.Length + 1)
    $destPath = Join-Path $crushEngineBranding $relPath
    if ($lfExtensions -contains $_.Extension.ToLowerInvariant()) {
        Copy-FileLf -Source $_.FullName -Destination $destPath
    } else {
        Ensure-Directory -Path (Split-Path -Parent $destPath)
        Copy-Item -Path $_.FullName -Destination $destPath -Force
    }
}

# Merge distribution/preferences/crush.js into branding firefox-branding.js so ./mach package includes it cleanly
$crushPrefsFile = Join-Path $repoRoot "distribution\preferences\crush.js"
$brandPrefsDest = Join-Path $crushEngineBranding "pref\firefox-branding.js"
if (Test-Path $crushPrefsFile) {
    $mergedPrefs = ([System.IO.File]::ReadAllText($brandPrefsDest)).TrimEnd() + "`n`n" + ([System.IO.File]::ReadAllText($crushPrefsFile))
    Write-Utf8LfFile -Path $brandPrefsDest -Text $mergedPrefs
}

# Bundle distribution/policies.json into engine branding and unguard package-manifest.in so installer + zip include it
$policiesSrc = Join-Path $repoRoot "distribution\policies.json"
if (Test-Path $policiesSrc) {
    Copy-FileLf -Source $policiesSrc -Destination (Join-Path $crushEngineBranding "policies.json")
    $brandingMozBuild = Join-Path $crushEngineBranding "moz.build"
    $mozBuildText = [System.IO.File]::ReadAllText($brandingMozBuild)
    if ($mozBuildText -notmatch 'policies\.json') {
        $mozBuildText = $mozBuildText.TrimEnd() + "`n`nFINAL_TARGET_FILES[`"..`"].distribution += [`"policies.json`"]`n"
        Write-Utf8LfFile -Path $brandingMozBuild -Text $mozBuildText
    }

    $pkgManifest = Join-Path $EngineDir "browser\installer\package-manifest.in"
    if (Test-Path $pkgManifest) {
        $pkgText = [System.IO.File]::ReadAllText($pkgManifest)
        $guardedBlock = "#if defined(BUILT_BY_MOZILLA)`r?`n@RESPATH@/distribution/\*`r?`n#endif"
        if ($pkgText -match $guardedBlock) {
            $pkgText = [regex]::Replace($pkgText, $guardedBlock, "@RESPATH@/distribution/*")
            Write-Utf8LfFile -Path $pkgManifest -Text $pkgText
            Write-Host "[OK] Enabled @RESPATH@/distribution/* in browser/installer/package-manifest.in"
        }
    }
}

# Generate PNG, ICO, Start Menu VisualElements, and 24-bpp NSIS BMP branding assets from logo.png
$genScript = Join-Path $PSScriptRoot "generate-branding.ps1"
& powershell -NoProfile -ExecutionPolicy Bypass -File $genScript -OutputDir $crushEngineBranding
if ($LASTEXITCODE -ne 0) { throw "generate-branding.ps1 failed with exit code $LASTEXITCODE" }

# Copy selected mozconfig with LF line endings and no BOM
$destMozconfig = Join-Path $EngineDir "mozconfig"
Copy-FileLf -Source $mozconfigSrc -Destination $destMozconfig
Write-Host "[OK] Written mozconfig from $mozconfigSrc -> $destMozconfig"

# Write non-interactive machrc so CI never hangs waiting on telemetry prompts
$statePath = if ($env:MOZBUILD_STATE_PATH) { $env:MOZBUILD_STATE_PATH } else { Join-Path $env:USERPROFILE ".mozbuild" }
Ensure-Directory -Path $statePath
$machrcPath = Join-Path $statePath "machrc"
$machrcText = @"
[mach_telemetry]
is_enabled = False
is_set_up = True

[build]
telemetry = false
"@
Write-Utf8LfFile -Path $machrcPath -Text $machrcText

# Also populate default ~/.mozbuild/machrc when MOZBUILD_STATE_PATH is customized
$defaultMozbuild = Join-Path $env:USERPROFILE ".mozbuild"
if ($statePath -ne $defaultMozbuild) {
    Ensure-Directory -Path $defaultMozbuild
    Write-Utf8LfFile -Path (Join-Path $defaultMozbuild "machrc") -Text $machrcText
}

Write-Host "[SUCCESS] Firefox $Version source synced and branded for Crush at $EngineDir"
