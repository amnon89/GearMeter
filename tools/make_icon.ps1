<#
.SYNOPSIS
  Converts art/UpgradeScout-icon-128.jpeg to Media/UpgradeScout-icon.tga (uncompressed 32-bit, 128x128,
  top-left origin). The WoW client loads only BLP/TGA. Uses System.Drawing: no extra dependencies.
#>
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'art\UpgradeScout-icon-128.jpeg'
$dst = Join-Path $root 'Media\UpgradeScout-icon.tga'
$bmp = New-Object System.Drawing.Bitmap($src)
if ($bmp.Width -ne 128 -or $bmp.Height -ne 128) { throw "expected 128x128, got $($bmp.Width)x$($bmp.Height)" }
$w = 128; $h = 128
$buf = New-Object byte[] (18 + $w * $h * 4)
$buf[2] = 2; $buf[12] = $w -band 255; $buf[13] = $w -shr 8; $buf[14] = $h -band 255; $buf[15] = $h -shr 8
$buf[16] = 32; $buf[17] = 0x28   # 32 bpp, 8 alpha bits, top-left origin
$i = 18
for ($y = 0; $y -lt $h; $y++) { for ($x = 0; $x -lt $w; $x++) {
    $c = $bmp.GetPixel($x, $y)
    $buf[$i] = $c.B; $buf[$i+1] = $c.G; $buf[$i+2] = $c.R; $buf[$i+3] = 255; $i += 4
} }
$bmp.Dispose()
New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
[IO.File]::WriteAllBytes($dst, $buf)
Write-Host "wrote $dst ($($buf.Length) bytes)"
