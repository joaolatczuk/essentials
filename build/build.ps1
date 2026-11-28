# Gera dist\Essentials.exe (launcher) e dist\Essentials-Setup-<versão>.exe (instalador)
# Uso: powershell -ExecutionPolicy Bypass -File build\build.ps1 [-Version 1.0.0] [-ComInstaladores] [-Certificado <thumbprint>]
#   -ComInstaladores  embute a pasta instaladores\ no setup (fica bem maior)
#   -Certificado      assina com esse certificado (Cert:\CurrentUser\My). Sem ele, usa o primeiro
#                     certificado de assinatura de código com "JoaoLatczuk" no nome, se existir.
#   -SemAssinatura    não assina, mesmo havendo certificado
param([string]$Version = '1.0.0', [switch]$ComInstaladores, [string]$Certificado, [switch]$SemAssinatura)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$dist = Join-Path (Split-Path $here -Parent) 'dist'
New-Item -ItemType Directory $dist -Force | Out-Null
$Publisher = 'JoaoLatczuk'

# Certificado para assinar (o UAC mostra "Editor verificado: JoaoLatczuk" em vez de "desconhecido")
$cert = $null
if (-not $SemAssinatura) {
    $all = @(Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date) })
    $cert = if ($Certificado) { $all | Where-Object Thumbprint -eq $Certificado | Select-Object -First 1 }
            else { $all | Where-Object Subject -match $Publisher | Sort-Object NotAfter -Descending | Select-Object -First 1 }
    if ($Certificado -and -not $cert) { throw "certificado $Certificado não encontrado (ou sem chave privada / vencido)" }
}
function Set-Signature([string]$file) {
    if (-not $cert) { Write-Host "  (sem certificado: $([IO.Path]::GetFileName($file)) não foi assinado)"; return }
    $r = Set-AuthenticodeSignature -FilePath $file -Certificate $cert -HashAlgorithm SHA256 -TimestampServer 'http://timestamp.digicert.com'
    if ($r.Status -notin 'Valid', 'UnknownError') { throw "falha ao assinar ${file}: $($r.StatusMessage)" }
    Write-Host "  assinado por $($cert.GetNameInfo('SimpleName', $false)): $([IO.Path]::GetFileName($file)) ($($r.Status))"
}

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
Set-Signature "$dist\Essentials.exe"

# 3. Instalador (Inno Setup 6)
$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 não encontrado. Instale com: winget install JRSoftware.InnoSetup' }
$defs = @("/DAppVersion=$Version")
if ($ComInstaladores) { $defs += '/DComInstaladores' }
& $iscc /Q @defs (Join-Path $here 'essentials.iss')
if ($LASTEXITCODE) { throw 'falha ao compilar o instalador' }
Write-Host "instalador: $dist\Essentials-Setup-$Version.exe"
Set-Signature "$dist\Essentials-Setup-$Version.exe"
