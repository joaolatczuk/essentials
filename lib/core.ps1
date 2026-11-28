# Essentials - lógica (instalação, drivers, backup). Roda em segundo plano, sem tocar na interface.
# Comunica com a tela pela fila $sync.Queue (mensagens: log, status, progress).

$AppsFile  = Join-Path $Root 'apps.json'
# Versão instalada (Arquivos de Programas): dados do usuário ficam em Documentos\Essentials
if (-not $DataDir) {
    $DataDir = if (Test-Path (Join-Path $Root '.instalado')) { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Essentials' } else { $Root }
}
$BackupDir = Join-Path $DataDir 'backup'
$LogDir    = Join-Path $DataDir 'logs'
if (-not $LogFile) { $LogFile = Join-Path $LogDir ("essentials-{0:yyyy-MM-dd_HH-mm}.log" -f (Get-Date)) }

# ---------- Comunicação com a tela ----------
function Send-Msg([hashtable]$m) { if ($sync) { $sync.Queue.Enqueue($m) } }

function Write-Log([string]$msg, [string]$kind = 'info') {
    # kind: info | ok | warn | err | dim | cmd | head
    Send-Msg @{ t = 'log'; text = $msg; kind = $kind }
    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory $LogDir | Out-Null }
    Add-Content -Path $LogFile -Value ("[{0:HH:mm:ss}] {1}" -f (Get-Date), $msg) -Encoding UTF8
}
function Set-AppStatus($key, $text, $kind) { Send-Msg @{ t = 'status'; key = $key; text = $text; kind = $kind } }
function Set-Progress($value, $text) { Send-Msg @{ t = 'progress'; value = $value; text = $text } }

# Executa um programa de linha de comando e manda a saída para o terminal da tela (sem barras de progresso)
function Invoke-Native([string]$exe, [string[]]$arguments) {
    Write-Log ("> {0} {1}" -f $exe, ($arguments -join ' ')) 'cmd'
    & $exe @arguments 2>&1 | ForEach-Object {
        $line = "$_".TrimEnd()
        if ($line -and $line -notmatch '^[\s\-\\|/]*$' -and $line -notmatch '[█▒░]') { Write-Log "  $line" 'dim' }
    }
    return $LASTEXITCODE
}

# ---------- Lista de apps ----------
function Get-AppList {
    $cfg = Get-Content $AppsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $list = @()
    foreach ($cat in $cfg.categorias) {
        foreach ($a in $cat.apps) {
            $list += [pscustomobject]@{
                Key         = if ($a.id) { $a.id } else { $a.nome }
                Categoria   = $cat.nome
                Nome        = $a.nome
                Id          = $a.id
                Source      = if ($a.source) { $a.source } else { 'winget' }
                Recomendado = [bool]$a.recomendado
                Instalador  = $a.instalador   # .exe/.msi local (relativo à pasta Essentials)
                Args        = $a.args         # argumentos de instalação silenciosa
                Detectar    = $a.detectar     # nome(s) em "Aplicativos instalados"
            }
        }
    }
    return $list
}

function Get-InstalledNames {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    @(Get-ItemProperty $keys -ErrorAction SilentlyContinue | ForEach-Object { $_.DisplayName } | Where-Object { $_ })
}

function Test-Installed($displayNames, $installed = $null) {
    if ($null -eq $installed) { $installed = Get-InstalledNames }
    foreach ($name in @($displayNames)) {
        if ($installed | Where-Object { $_ -like "*$name*" }) { return $true }
    }
    return $false
}

# Descobre quais apps da lista já estão no PC (um único 'winget export' é bem mais rápido que um 'winget list' por app)
function Get-InstalledKeys($list) {
    $tmp = Join-Path $env:TEMP ("essentials-scan-{0}.json" -f [guid]::NewGuid())
    winget export -o $tmp --accept-source-agreements --disable-interactivity *> $null
    $ids = @{}
    if (Test-Path $tmp) {
        foreach ($src in (Get-Content $tmp -Raw | ConvertFrom-Json).Sources) {
            foreach ($p in $src.Packages) { $ids[$p.PackageIdentifier.ToLower()] = $true }
        }
        Remove-Item $tmp -ErrorAction SilentlyContinue
    }
    $names = Get-InstalledNames
    $result = @()
    foreach ($a in $list) {
        if ($a.Instalador) { if ($a.Detectar -and (Test-Installed $a.Detectar $names)) { $result += $a.Key } }
        elseif ($ids.ContainsKey($a.Id.ToLower())) { $result += $a.Key }
    }
    return $result
}

# ---------- Instalação ----------
function Install-Local($app) {
    if ($app.Detectar -and (Test-Installed $app.Detectar)) { Write-Log "  já instalado - pulando" 'warn'; return 'skip' }
    $file = Join-Path $Root $app.Instalador
    if (-not (Test-Path $file)) { Write-Log "  instalador não encontrado: $file" 'err'; return 'fail' }

    # Só executa instaladores com assinatura digital válida
    $sig = Get-AuthenticodeSignature $file
    if ($sig.Status -ne 'Valid') { Write-Log "  assinatura digital inválida ($($sig.Status)) - não vou executar" 'err'; return 'fail' }
    Write-Log ("  assinado por: {0}" -f ($sig.SignerCertificate.Subject -replace '^CN=([^,]+).*', '$1')) 'dim'
    Write-Log ("> {0} {1}" -f (Split-Path $file -Leaf), $app.Args) 'cmd'

    if ($file -like '*.msi') {
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$file`" /qn /norestart $($app.Args)" -Wait -PassThru
    } elseif ($app.Args) {
        $p = Start-Process $file -ArgumentList $app.Args -Wait -PassThru
    } else {
        $p = Start-Process $file -Wait -PassThru
    }
    switch ($p.ExitCode) {
        0 { return 'ok' }
        { $_ -in 3010, 1641 } { $sync.Reboot = $true; return 'reboot' }
        default { Write-Log ("  código de saída {0}" -f $p.ExitCode) 'err'; return 'fail' }
    }
}

function Install-Winget($app) {
    winget list --id $app.Id -e --source $app.Source --accept-source-agreements --disable-interactivity *> $null
    if ($LASTEXITCODE -eq 0) { Write-Log "  já instalado - pulando" 'warn'; return 'skip' }

    $code = Invoke-Native 'winget' @('install', '--id', $app.Id, '-e', '--source', $app.Source, '--silent',
        '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    # 0 = ok; 0x8A15002B = já instalado/sem atualização; 0x8A150109 = ok, reinício necessário
    if ($code -eq -1978334967) { $sync.Reboot = $true; return 'reboot' }
    if ($code -eq 0 -or $code -eq -1978335189) { return 'ok' }
    Write-Log ("  código de saída {0}" -f $code) 'err'
    return 'fail'
}

function Install-Apps($apps) {
    $apps = @($apps)
    Write-Log "// instalando $($apps.Count) programa(s)" 'head'
    Set-Progress 0 "Atualizando fontes do winget..."
    winget source update --disable-interactivity *> $null

    $ok = @(); $skip = @(); $fail = @()
    for ($i = 0; $i -lt $apps.Count; $i++) {
        $app = $apps[$i]
        Set-Progress ($i / $apps.Count * 100) ("[{0}/{1}] {2}" -f ($i + 1), $apps.Count, $app.Nome)
        Write-Log ""
        Write-Log ("[{0}/{1}] {2}" -f ($i + 1), $apps.Count, $app.Nome) 'head'
        Set-AppStatus $app.Key 'instalando…' 'busy'

        $r = if ($app.Instalador) { Install-Local $app } else { Install-Winget $app }
        switch ($r) {
            'ok'     { Write-Log "  OK" 'ok'; Set-AppStatus $app.Key 'instalado' 'ok'; $ok += $app.Nome }
            'reboot' { Write-Log "  OK (precisa reiniciar)" 'ok'; Set-AppStatus $app.Key 'reiniciar' 'warn'; $ok += $app.Nome }
            'skip'   { Set-AppStatus $app.Key 'instalado' 'ok'; $skip += $app.Nome }
            default  { Write-Log "  FALHOU" 'err'; Set-AppStatus $app.Key 'falhou' 'err'; $fail += $app.Nome }
        }
    }
    Set-Progress 100 "Concluído"
    Write-Log ""
    Write-Log "// resumo" 'head'
    Write-Log ("instalados: {0}   já existiam: {1}   falharam: {2}" -f $ok.Count, $skip.Count, $fail.Count) $(if ($fail) { 'warn' } else { 'ok' })
    if ($fail) { Write-Log ("falharam: {0}  (tente de novo; falhas de rede costumam se resolver)" -f ($fail -join ', ')) 'err' }
    Write-Log "log: $LogFile" 'dim'
    return @{ ok = $ok.Count; skip = $skip.Count; fail = $fail.Count }
}

function Update-AllApps {
    Write-Log "// atualizando todos os programas" 'head'
    Set-Progress -1 "Atualizando programas..."
    $code = Invoke-Native 'winget' @('upgrade', '--all', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    if ($code -eq -1978334967) { $sync.Reboot = $true }
    Set-Progress 100 "Concluído"
    Write-Log "atualização concluída" 'ok'
}

# ---------- Backup ----------
function Save-Backup {
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory $BackupDir | Out-Null }
    $file = Join-Path $BackupDir ("apps-{0}-{1:yyyy-MM-dd}.json" -f $env:COMPUTERNAME, (Get-Date))
    Write-Log "// backup dos programas deste PC" 'head'
    Set-Progress -1 "Lendo programas instalados..."
    Invoke-Native 'winget' @('export', '-o', $file, '--accept-source-agreements', '--disable-interactivity') | Out-Null
    Set-Progress 100 "Concluído"
    if (Test-Path $file) {
        $count = @((Get-Content $file -Raw | ConvertFrom-Json).Sources | ForEach-Object { $_.Packages }).Count
        Write-Log "backup salvo com $count programas: $file" 'ok'
        Write-Log "copie a pasta Essentials para um pen drive ou nuvem antes de formatar!" 'warn'
    } else {
        Write-Log "não foi possível criar o backup" 'err'
    }
}

function Restore-Backup($file) {
    Write-Log "// restaurando $(Split-Path $file -Leaf)" 'head'
    Set-Progress -1 "Restaurando backup..."
    Invoke-Native 'winget' @('import', '-i', $file, '--accept-package-agreements', '--accept-source-agreements', '--ignore-unavailable', '--disable-interactivity') | Out-Null
    Set-Progress 100 "Concluído"
    Write-Log "restauração concluída" 'ok'
}

# ---------- Drivers ----------
function Get-GpuInfo {
    foreach ($g in Get-CimInstance Win32_VideoController) {
        $ver = $g.DriverVersion
        if ($g.Name -match 'NVIDIA' -and $ver -match '(\d)\.(\d{4})$') {
            $n = $matches[1] + $matches[2]; $ver = "{0}.{1}" -f $n.Substring(0, 3), $n.Substring(3)   # 32.0.16.1692 -> 616.92
        }
        [pscustomobject]@{ Nome = $g.Name; Versao = $ver; Data = $g.DriverDate; Nvidia = ($g.Name -match 'NVIDIA') }
    }
}

function Search-Drivers {
    Write-Log "// procurando drivers no Windows Update" 'head'
    Set-Progress -1 "Consultando o Windows Update (pode levar alguns minutos)..."
    $session  = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $searcher.ServerSelection = 2   # Windows Update
    $result = $searcher.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")
    $found = @(foreach ($u in $result.Updates) {
        [pscustomobject]@{
            UpdateId = $u.Identity.UpdateID
            Titulo   = $u.Title
            Classe   = "$($u.DriverClass)"
            Data     = $u.DriverVerDate
        }
    })
    Set-Progress 100 "Concluído"
    Write-Log ("{0} driver(s) disponível(is)" -f $found.Count) $(if ($found.Count) { 'info' } else { 'ok' })
    return $found
}

function Install-Drivers([string[]]$updateIds) {
    Write-Log "// instalando $($updateIds.Count) driver(s)" 'head'
    Set-Progress -1 "Preparando..."
    $session  = New-Object -ComObject Microsoft.Update.Session
    $searcher = $session.CreateUpdateSearcher()
    $searcher.ServerSelection = 2
    $result = $searcher.Search("IsInstalled=0 and Type='Driver' and IsHidden=0")

    $coll = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $result.Updates) {
        if ($updateIds -contains $u.Identity.UpdateID) {
            if (-not $u.EulaAccepted) { $u.AcceptEula() }
            [void]$coll.Add($u)
        }
    }
    if ($coll.Count -eq 0) { Write-Log "os drivers escolhidos não estão mais disponíveis" 'warn'; return }

    Set-Progress -1 "Baixando $($coll.Count) driver(s)..."
    Write-Log "baixando..." 'dim'
    $dl = $session.CreateUpdateDownloader(); $dl.Updates = $coll; [void]$dl.Download()

    Set-Progress -1 "Instalando..."
    Write-Log "instalando..." 'dim'
    $inst = $session.CreateUpdateInstaller(); $inst.Updates = $coll
    $r = $inst.Install()
    for ($n = 0; $n -lt $coll.Count; $n++) {
        $code = $r.GetUpdateResult($n).ResultCode   # 2 = ok, 3 = ok com avisos, 4 = falhou, 5 = cancelado
        $txt  = switch ($code) { 2 { 'OK' } 3 { 'OK (com avisos)' } 4 { 'FALHOU' } 5 { 'CANCELADO' } default { "código $code" } }
        $kind = if ($code -in 2, 3) { 'ok' } else { 'err' }
        Write-Log ("  {0}: {1}" -f $coll.Item($n).Title, $txt) $kind
        Send-Msg @{ t = 'driver'; id = $coll.Item($n).Identity.UpdateID; kind = $kind; text = $txt }
    }
    if ($r.RebootRequired) { $sync.Reboot = $true }
    Set-Progress 100 "Concluído"
}

# ---------- Reinício ----------
function Test-PendingReboot {
    # Marcadores que o próprio Windows usa quando há reinício pendente
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}
