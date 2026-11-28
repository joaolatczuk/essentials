# Gera essentials.ico a partir do logo (mesmo desenho do ícone da janela, na cor do site)
param([string]$Out = (Join-Path $PSScriptRoot 'essentials.ico'))
Add-Type -AssemblyName PresentationCore, WindowsBase

$root = Split-Path $PSScriptRoot -Parent
$logo = [regex]::Match((Get-Content (Join-Path $root 'Essentials.ps1') -Raw -Encoding UTF8), "\`$LogoData = '([^']+)'").Groups[1].Value
if (-not $logo) { throw 'LogoData não encontrado em Essentials.ps1' }

$bg     = [Windows.Media.SolidColorBrush]::new([Windows.Media.ColorConverter]::ConvertFromString('#07100e'))
$accent = [Windows.Media.SolidColorBrush]::new([Windows.Media.ColorConverter]::ConvertFromString('#8fc4b2'))

function New-Png([int]$size) {
    $k = $size / 64.0
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $dc.DrawRoundedRectangle($bg, $null, (New-Object Windows.Rect 0, 0, $size, $size), (14 * $k), (14 * $k))
    $geo = [Windows.Media.Geometry]::Parse($logo).Clone()
    $b = $geo.Bounds; $scale = 46 * $k / $b.Width
    $tg = New-Object Windows.Media.TransformGroup
    $tg.Children.Add((New-Object Windows.Media.TranslateTransform (-$b.X), (-$b.Y)))
    $tg.Children.Add((New-Object Windows.Media.ScaleTransform $scale, $scale))
    $tg.Children.Add((New-Object Windows.Media.TranslateTransform (9 * $k), (($size - $b.Height * $scale) / 2)))
    $geo.Transform = $tg
    $dc.DrawGeometry($accent, $null, $geo)
    $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $size, $size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $ms = New-Object IO.MemoryStream; $enc.Save($ms); , $ms.ToArray()
}

# ICO com imagens PNG (suportado desde o Windows Vista)
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) { , (New-Png $s) }
$fs = [IO.File]::Create($Out); $w = New-Object IO.BinaryWriter $fs
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $d = if ($s -ge 256) { 0 } else { $s }
    $w.Write([byte]$d); $w.Write([byte]$d); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write($p) }
$w.Close()
Write-Host "ícone: $Out"
