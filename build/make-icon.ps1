# Gera assets\essentials.ico a partir dos PNGs do kit de marca (assets\icone).
# Pelo kit, abaixo de 64 px o ponto some: 16-64 usam o "e" sozinho, 128 e 256 usam o "e." completo.
param([string]$Out = (Join-Path (Split-Path $PSScriptRoot -Parent) 'assets\essentials.ico'))
$ErrorActionPreference = 'Stop'

$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'assets\icone'
$frames = [ordered]@{
    16  = 'icone-laranja-pequeno-16.png'
    32  = 'icone-laranja-pequeno-32.png'
    48  = 'icone-laranja-pequeno-48.png'
    64  = 'icone-laranja-pequeno-64.png'
    128 = 'icone-laranja-128.png'
    256 = 'icone-laranja-256.png'
}
$pngs = foreach ($f in $frames.Values) { , [IO.File]::ReadAllBytes((Join-Path $dir $f)) }

# ICO com imagens PNG (suportado desde o Windows Vista)
$sizes = @($frames.Keys)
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
