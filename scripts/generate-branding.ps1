<#
.SYNOPSIS
    Generates Crush Browser PNG, multi-frame ICO, Start Menu tile, and 24-bpp NSIS BMP branding assets from a source logo.
#>
[CmdletBinding()]
param(
    [string]$SourceLogo = "",
    [Parameter(Mandatory = $true)]
    [string]$OutputDir
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($SourceLogo)) {
    $SourceLogo = Join-Path $repoRoot "branding\crush\logo.png"
}

if (-not (Test-Path $SourceLogo)) {
    throw "Source logo not found at: $SourceLogo"
}

Add-Type -AssemblyName System.Drawing

function New-ResizedBitmap {
    param(
        [System.Drawing.Image]$Image,
        [int]$Width,
        [int]$Height,
        [System.Drawing.Imaging.PixelFormat]$PixelFormat = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb,
        [System.Drawing.Color]$BackgroundColor = [System.Drawing.Color]::Transparent,
        [double]$PaddingRatio = 0.0
    )

    $destImage = New-Object System.Drawing.Bitmap($Width, $Height, $PixelFormat)
    $graphics = [System.Drawing.Graphics]::FromImage($destImage)
    try {
        $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
        $graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        if ($BackgroundColor -ne [System.Drawing.Color]::Transparent) {
            $graphics.Clear($BackgroundColor)
        }

        $minDim = [Math]::Min($Width, $Height)
        $drawSize = [int][Math]::Round($minDim * (1.0 - (2.0 * $PaddingRatio)))
        $offsetX = [int][Math]::Round(($Width - $drawSize) / 2.0)
        $offsetY = [int][Math]::Round(($Height - $drawSize) / 2.0)

        $destRect = New-Object System.Drawing.Rectangle($offsetX, $offsetY, $drawSize, $drawSize)
        $graphics.DrawImage($Image, $destRect, 0, 0, $Image.Width, $Image.Height, [System.Drawing.GraphicsUnit]::Pixel)
        return $destImage
    } finally {
        $graphics.Dispose()
    }
}

function Save-Png {
    param(
        [System.Drawing.Image]$SourceImage,
        [int]$Size,
        [string]$Path,
        [System.Drawing.Color]$BackgroundColor = [System.Drawing.Color]::Transparent,
        [double]$PaddingRatio = 0.0
    )

    $bmp = New-ResizedBitmap -Image $SourceImage -Width $Size -Height $Size -BackgroundColor $BackgroundColor -PaddingRatio $PaddingRatio
    try {
        $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $bmp.Dispose()
    }
}

function Save-MultiFrameIco {
    param(
        [System.Drawing.Image]$SourceImage,
        [int[]]$Sizes,
        [string]$OutputPath
    )

    $frames = @()
    try {
        foreach ($size in $Sizes) {
            $bmp = New-ResizedBitmap -Image $SourceImage -Width $size -Height $size
            $ms = New-Object System.IO.MemoryStream
            try {
                $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
                $frames += [PSCustomObject]@{ Size = $size; Bytes = $ms.ToArray() }
            } finally {
                $ms.Dispose()
                $bmp.Dispose()
            }
        }

        $fs = New-Object System.IO.FileStream($OutputPath, [System.IO.FileMode]::Create)
        $bw = New-Object System.IO.BinaryWriter($fs)
        try {
            $bw.Write([uint16]0)
            $bw.Write([uint16]1)
            $bw.Write([uint16]$frames.Count)

            $offset = 6 + ($frames.Count * 16)
            foreach ($frame in $frames) {
                $bDim = if ($frame.Size -ge 256) { [byte]0 } else { [byte]$frame.Size }
                $bw.Write($bDim)
                $bw.Write($bDim)
                $bw.Write([byte]0)
                $bw.Write([byte]0)
                $bw.Write([uint16]1)
                $bw.Write([uint16]32)
                $bw.Write([uint32]$frame.Bytes.Length)
                $bw.Write([uint32]$offset)
                $offset += $frame.Bytes.Length
            }

            foreach ($frame in $frames) {
                $bw.Write($frame.Bytes)
            }
            $bw.Flush()
        } finally {
            $bw.Dispose()
            $fs.Dispose()
        }
    } finally {
        $frames = $null
    }
}

function Save-NsisBmp {
    param(
        [System.Drawing.Image]$SourceImage,
        [int]$Width,
        [int]$Height,
        [int]$LogoSize,
        [int]$LogoX,
        [int]$LogoY,
        [System.Drawing.Color]$BgColor,
        [string]$OutputPath
    )

    # NSIS requires 24-bpp uncompressed RGB BMP images.
    $bmp = New-Object System.Drawing.Bitmap($Width, $Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $graphics = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver
        $graphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        $graphics.Clear($BgColor)
        $rect = New-Object System.Drawing.Rectangle($LogoX, $LogoY, $LogoSize, $LogoSize)
        $graphics.DrawImage($SourceImage, $rect, 0, 0, $SourceImage.Width, $SourceImage.Height, [System.Drawing.GraphicsUnit]::Pixel)
        $bmp.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Bmp)
    } finally {
        $graphics.Dispose()
        $bmp.Dispose()
    }
}

$contentDir = Join-Path $OutputDir "content"
New-Item -ItemType Directory -Path $OutputDir, $contentDir -Force | Out-Null

Write-Host "[*] Generating Crush branding assets from $SourceLogo -> $OutputDir"
$srcImg = [System.Drawing.Image]::FromFile($SourceLogo)
try {
    # 1. Standard desktop & GTK icon sizes
    foreach ($size in @(16, 22, 24, 32, 48, 64, 128, 256)) {
        Save-Png -SourceImage $srcImg -Size $size -Path (Join-Path $OutputDir "default$size.png")
    }

    # 2. Windows Start Menu VisualElements tiles (142x142 and 300x300 in upstream branding)
    $srcBmp = New-Object System.Drawing.Bitmap($srcImg)
    try {
        $backdrop = $srcBmp.GetPixel(0, 0)
    } finally {
        $srcBmp.Dispose()
    }
    $tileBg = [System.Drawing.Color]::FromArgb(255, $backdrop.R, $backdrop.G, $backdrop.B)
    Save-Png -SourceImage $srcImg -Size 142 -Path (Join-Path $OutputDir "VisualElements_70.png") -BackgroundColor $tileBg -PaddingRatio 0.14
    Save-Png -SourceImage $srcImg -Size 300 -Path (Join-Path $OutputDir "VisualElements_150.png") -BackgroundColor $tileBg -PaddingRatio 0.16
    Save-Png -SourceImage $srcImg -Size 142 -Path (Join-Path $OutputDir "PrivateBrowsing_70.png") -BackgroundColor $tileBg -PaddingRatio 0.14
    Save-Png -SourceImage $srcImg -Size 300 -Path (Join-Path $OutputDir "PrivateBrowsing_150.png") -BackgroundColor $tileBg -PaddingRatio 0.16

    # 3. About dialog & content PNGs
    Save-Png -SourceImage $srcImg -Size 256 -Path (Join-Path $contentDir "about.png")
    Save-Png -SourceImage $srcImg -Size 256 -Path (Join-Path $contentDir "about-logo.png")
    Save-Png -SourceImage $srcImg -Size 512 -Path (Join-Path $contentDir "about-logo@2x.png")
    Save-Png -SourceImage $srcImg -Size 256 -Path (Join-Path $contentDir "about-logo-private.png")
    Save-Png -SourceImage $srcImg -Size 512 -Path (Join-Path $contentDir "about-logo-private@2x.png")

    # 4. Multi-resolution Windows ICO files
    $icoSizes = @(16, 24, 32, 48, 64, 128, 256)
    foreach ($icoName in @("firefox.ico", "firefox64.ico", "document.ico", "document_pdf.ico", "newtab.ico", "newwindow.ico", "pbmode.ico")) {
        Save-MultiFrameIco -SourceImage $srcImg -Sizes $icoSizes -OutputPath (Join-Path $OutputDir $icoName)
    }

    # 5. NSIS installer 24-bpp BMP images matching upstream dimensions (150x57 and 164x314)
    Save-NsisBmp -SourceImage $srcImg -Width 150 -Height 57 -LogoSize 45 -LogoX 97 -LogoY 6 -BgColor $tileBg -OutputPath (Join-Path $OutputDir "wizHeader.bmp")
    Save-NsisBmp -SourceImage $srcImg -Width 150 -Height 57 -LogoSize 45 -LogoX 8 -LogoY 6 -BgColor $tileBg -OutputPath (Join-Path $OutputDir "wizHeaderRTL.bmp")
    Save-NsisBmp -SourceImage $srcImg -Width 164 -Height 314 -LogoSize 120 -LogoX 22 -LogoY 97 -BgColor $tileBg -OutputPath (Join-Path $OutputDir "wizWatermark.bmp")
} finally {
    $srcImg.Dispose()
}

Write-Host "[OK] Branding assets generated cleanly in $OutputDir"
