# Cria um certificado de assinatura de código "JoaoLatczuk" para assinar o Essentials.exe e o instalador.
#
# ATENÇÃO: é um certificado AUTOASSINADO. Ele só faz o UAC mostrar "Editor verificado: JoaoLatczuk"
# nos PCs que confiam nele (este, com -Confiar). Em outros PCs continua "Editor desconhecido".
# Para aparecer em qualquer PC é preciso um certificado comprado de uma autoridade certificadora;
# o build.ps1 usa qualquer um dos dois do mesmo jeito.
#
# Uso: powershell -ExecutionPolicy Bypass -File build\make-cert.ps1 [-Confiar]
#   -Confiar  instala o certificado como confiável NESTE PC (pede administrador)
param([switch]$Confiar, [string]$Nome = 'JoaoLatczuk')
$ErrorActionPreference = 'Stop'

$cert = Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Where-Object { $_.Subject -eq "CN=$Nome" -and $_.NotAfter -gt (Get-Date) } | Select-Object -First 1
if ($cert) { Write-Host "já existe: $($cert.Subject) ($($cert.Thumbprint)), vale até $($cert.NotAfter.ToString('dd/MM/yyyy'))" }
else {
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject "CN=$Nome" -FriendlyName "$Nome (assinatura do Essentials)" `
        -CertStoreLocation Cert:\CurrentUser\My -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 -NotAfter (Get-Date).AddYears(5)
    Write-Host "criado: $($cert.Subject) ($($cert.Thumbprint)), vale até $($cert.NotAfter.ToString('dd/MM/yyyy'))"
}

if ($Confiar) {
    # Só a parte pública vai para os repositórios de confiança; a chave privada fica no seu usuário
    $cer = Join-Path $env:TEMP "$Nome-assinatura.cer"
    Export-Certificate -Cert $cert -FilePath $cer | Out-Null
    $cmd = "Import-Certificate -FilePath '$cer' -CertStoreLocation Cert:\LocalMachine\Root | Out-Null; " +
           "Import-Certificate -FilePath '$cer' -CertStoreLocation Cert:\LocalMachine\TrustedPublisher | Out-Null"
    Start-Process powershell.exe -Verb RunAs -Wait -ArgumentList "-NoProfile -Command $cmd"
    Remove-Item $cer -ErrorAction SilentlyContinue
    Write-Host 'certificado marcado como confiável neste PC'
}
Write-Host 'agora rode o build: powershell -ExecutionPolicy Bypass -File build\build.ps1 -Version 1.1.0'
