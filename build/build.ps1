# Gera dist\Essentials.exe (launcher) e dist\Essentials-Setup-<versão>.exe (instalador)
# Uso: powershell -ExecutionPolicy Bypass -File build\build.ps1 [-Version 1.0.0] [-ComInstaladores]
#   -ComInstaladores  embute a pasta instaladores\ no setup (fica bem maior)
param([string]$Version = '1.0.0', [switch]$ComInstaladores)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$dist = Join-Path (Split-Path $here -Parent) 'dist'
New-Item -ItemType Directory $dist -Force | Out-Null

# 1. Ícone (assets\essentials.ico, montado com os PNGs do kit de marca)
$ico = Join-Path (Split-Path $here -Parent) 'assets\essentials.ico'
& (Join-Path $here 'make-icon.ps1') -Out $ico

# 2. Launcher (csc do .NET Framework, já vem no Windows)
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "csc.exe não encontrado: $csc" }
$v4 = "$Version.0"
$src = Join-Path $env:TEMP 'essentials-launcher.cs'
(Get-Content (Join-Path $here 'launcher.cs') -Raw -Encoding UTF8) -replace '1\.0\.0\.0', $v4 | Set-Content $src -Encoding UTF8
& $csc /nologo /target:winexe /optimize+ /codepage:65001 /r:System.Windows.Forms.dll `
    "/out:$dist\Essentials.exe" "/win32icon:$ico" "/win32manifest:$here\launcher.manifest" $src
if ($LASTEXITCODE) { throw 'falha ao compilar o launcher' }
Remove-Item $src
Write-Host "launcher: $dist\Essentials.exe"

# 3. Instalador (Inno Setup 6)
$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 não encontrado. Instale com: winget install JRSoftware.InnoSetup' }
$defs = @("/DAppVersion=$Version")
if ($ComInstaladores) { $defs += '/DComInstaladores' }
& $iscc /Q @defs (Join-Path $here 'essentials.iss')
if ($LASTEXITCODE) { throw 'falha ao compilar o instalador' }
Write-Host "instalador: $dist\Essentials-Setup-$Version.exe"
