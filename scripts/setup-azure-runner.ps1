<#
.SYNOPSIS
    Bootstraps a Windows VM (such as an Azure Student VM) as a fast self-hosted GitHub Actions runner for Crush Browser.
.EXAMPLE
    .\scripts\setup-azure-runner.ps1 -RepoUrl "https://github.com/ARTELIERCORP/crush-browser" -RunnerToken "<GITHUB_RUNNER_TOKEN>"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$RepoUrl,
    [Parameter(Mandatory = $true)]
    [string]$RunnerToken,
    [string]$RunnerName = "crush-azure-win64",
    [string]$WorkRoot = "C:\crush-runner"
)

$ErrorActionPreference = "Stop"

Write-Host "[*] Configuring Windows environment for Firefox source compilation..."
if (-not (Test-Path $WorkRoot)) {
    New-Item -ItemType Directory -Path $WorkRoot -Force | Out-Null
}

# Exclude runner & MozillaBuild directories from Windows Defender real-time scanning (major I/O speedup)
try {
    Add-MpPreference -ExclusionPath $WorkRoot, "C:\mozilla-build", "D:\crush-build"
    Write-Host "[OK] Added Windows Defender build exclusions"
} catch {
    Write-Warning "Could not add Defender exclusions (run as Administrator for best build speed): $_"
}

# Install core build prerequisites via winget if missing
$wingetPackages = @(
    "Git.Git",
    "7zip.7zip",
    "Python.Python.3.12",
    "Rustlang.Rustup",
    "Mozilla.MozillaBuild",
    "Mozilla.sccache"
)

if (Get-Command winget -ErrorAction SilentlyContinue) {
    foreach ($pkg in $wingetPackages) {
        Write-Host "[*] Ensuring $pkg via winget..."
        winget install --id $pkg --accept-source-agreements --accept-package-agreements --silent | Out-Null
    }
} else {
    Write-Warning "winget not available. Install Git, 7-Zip, Python 3.12, Rustup, MozillaBuild, and sccache manually."
}

# Install latest GitHub Actions runner into $WorkRoot\actions-runner
$runnerDir = Join-Path $WorkRoot "actions-runner"
if (-not (Test-Path $runnerDir)) {
    New-Item -ItemType Directory -Path $runnerDir -Force | Out-Null
    $release = Invoke-RestMethod -Headers @{ "User-Agent" = "crush-runner-setup" } "https://api.github.com/repos/actions/runner/releases/latest"
    $asset = $release.assets | Where-Object { $_.name -match '^actions-runner-win-x64-[0-9.]+\.zip$' } | Select-Object -First 1
    if (-not $asset) {
        throw "Could not locate Windows x64 actions-runner release asset."
    }

    $zipPath = Join-Path $WorkRoot $asset.name
    Write-Host "[*] Downloading $($asset.name)..."
    curl.exe -fsSL -o $zipPath $asset.browser_download_url
    Expand-Archive -Path $zipPath -DestinationPath $runnerDir -Force
    Remove-Item $zipPath -Force
}

Push-Location $runnerDir
try {
    Write-Host "[*] Registering self-hosted runner '$RunnerName' with labels: self-hosted,Windows,X64,crush-builder..."
    & .\config.cmd --url $RepoUrl --token $RunnerToken --name $RunnerName --labels "crush-builder" --work "_work" --unattended --replace
    if ($LASTEXITCODE -ne 0) {
        throw "Runner registration failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

Write-Host "[SUCCESS] Runner registered in $runnerDir."
Write-Host "Start it interactively with: $runnerDir\run.cmd (or install as a service using config.cmd --runasservice)."
