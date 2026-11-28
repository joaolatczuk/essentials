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

# ---------- Perfis (seleções prontas de programas) ----------
# Embutidos: seção "perfis" do apps.json. Do usuário: arquivos .json em <dados>\perfis.
$ProfilesDir = Join-Path $DataDir 'perfis'

function Read-ProfileFile([string]$file) {
    $p = Get-Content $file -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $p.apps) { throw "o arquivo não tem a lista 'apps'" }
    $nome = if ($p.nome) { "$($p.nome)" } else { [IO.Path]::GetFileNameWithoutExtension($file) }
    [pscustomobject]@{ Nome = $nome; Apps = @($p.apps | ForEach-Object { "$_" }); Arquivo = $file; Descricao = "$($p.descricao)" }
}

function Get-BuiltinProfiles {
    $cfg = Get-Content $AppsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in @($cfg.perfis)) {
        if ($p.nome -and $p.apps) { [pscustomobject]@{ Nome = "$($p.nome)"; Apps = @($p.apps | ForEach-Object { "$_" }); Arquivo = $null; Descricao = "$($p.descricao)"; Destaque = [bool]$p.destaque } }
    }
}

function Get-UserProfiles {
    if (-not (Test-Path $ProfilesDir)) { return }
    foreach ($f in Get-ChildItem $ProfilesDir -Filter *.json | Sort-Object Name) {
        try { Read-ProfileFile $f.FullName } catch {}
    }
}

function Save-ProfileFile([string]$file, [string]$nome, [string[]]$keys) {
    $dir = Split-Path $file -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir -Force | Out-Null }
    [ordered]@{ nome = $nome; apps = @($keys) } | ConvertTo-Json | Set-Content $file -Encoding UTF8
}

# ---------- Ajustes do Windows ----------
# Cada ajuste lê o estado atual (Get) e liga/desliga (Set). Shell = precisa reiniciar o Explorador.
$KeyAdv   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$KeyPers  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$KeyCdm   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$KeyMouse = 'HKCU:\Control Panel\Mouse'
$PowerHigh = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$PowerBalanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$CdmValues = 'SystemPaneSuggestionsEnabled', 'SilentInstalledAppsEnabled', 'SubscribedContent-338388Enabled',
             'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled'

function Get-Reg($path, $name, $default = $null) {
    try { (Get-ItemProperty -Path $path -Name $name -ErrorAction Stop).$name } catch { $default }
}
function Set-Reg($path, $name, $value, $type = 'DWord') {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    Set-ItemProperty -Path $path -Name $name -Value $value -Type $type -Force
}

$TweakDefs = @(
    @{ Id = 'ext'; Grupo = 'Explorador de Arquivos'; Nome = 'Mostrar extensões de arquivo'; Desc = 'foto.jpg em vez de só "foto"'; Shell = $true
       Get = { (Get-Reg $KeyAdv 'HideFileExt' 1) -eq 0 }
       Set = { param($on) Set-Reg $KeyAdv 'HideFileExt' $(if ($on) { 0 } else { 1 }) } }
    @{ Id = 'hidden'; Grupo = 'Explorador de Arquivos'; Nome = 'Mostrar arquivos ocultos'; Desc = 'pastas como AppData aparecem'; Shell = $true
       Get = { (Get-Reg $KeyAdv 'Hidden' 2) -eq 1 }
       Set = { param($on) Set-Reg $KeyAdv 'Hidden' $(if ($on) { 1 } else { 2 }) } }
    @{ Id = 'thispc'; Grupo = 'Explorador de Arquivos'; Nome = 'Abrir em "Este Computador"'; Desc = 'o Explorador abre nos discos, não no Início'; Shell = $true
       Get = { (Get-Reg $KeyAdv 'LaunchTo' 2) -eq 1 }
       Set = { param($on) Set-Reg $KeyAdv 'LaunchTo' $(if ($on) { 1 } else { 2 }) } }

    @{ Id = 'dark'; Grupo = 'Aparência'; Nome = 'Modo escuro do Windows'; Desc = 'janelas, menus e apps no tema escuro'
       Get = { (Get-Reg $KeyPers 'AppsUseLightTheme' 1) -eq 0 }
       Set = { param($on) $v = if ($on) { 0 } else { 1 }; Set-Reg $KeyPers 'AppsUseLightTheme' $v; Set-Reg $KeyPers 'SystemUsesLightTheme' $v } }
    @{ Id = 'startleft'; Grupo = 'Aparência'; Nome = 'Menu Iniciar à esquerda'; Desc = 'barra de tarefas alinhada como no Windows 10'; Shell = $true
       Only = { [Environment]::OSVersion.Version.Build -ge 22000 }
       Get = { (Get-Reg $KeyAdv 'TaskbarAl' 1) -eq 0 }
       Set = { param($on) Set-Reg $KeyAdv 'TaskbarAl' $(if ($on) { 0 } else { 1 }) } }
    @{ Id = 'searchicon'; Grupo = 'Aparência'; Nome = 'Pesquisa só como ícone'; Desc = 'troca a caixa de pesquisa da barra por uma lupa'; Shell = $true
       Get = { (Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 2) -eq 1 }
       Set = { param($on) Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' $(if ($on) { 1 } else { 2 }) } }

    @{ Id = 'power'; Grupo = 'Desempenho'; Nome = 'Plano de energia Alto desempenho'; Desc = 'processador sempre no máximo (ideal em desktop)'
       Get = { "$(powercfg /getactivescheme)" -match "$PowerHigh|Alto desempenho|High performance" }
       Set = { param($on)
               if (-not $on) { powercfg /setactive $PowerBalanced | Out-Null; return }
               powercfg /setactive $PowerHigh 2>$null | Out-Null
               if ($LASTEXITCODE) {
                   # Alguns notebooks escondem o plano: cria uma cópia dele e ativa
                   $guid = [regex]::Match("$(powercfg -duplicatescheme $PowerHigh)", '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}').Value
                   if (-not $guid) { throw 'plano Alto desempenho não disponível neste PC' }
                   powercfg /setactive $guid | Out-Null
               } } }
    @{ Id = 'mouseacc'; Grupo = 'Desempenho'; Nome = 'Desativar aceleração do mouse'; Desc = 'mira mais consistente em jogos'
       Get = { "$(Get-Reg $KeyMouse 'MouseSpeed' '1')" -eq '0' }
       Set = { param($on)
               $v = if ($on) { '0', '0', '0' } else { '1', '6', '10' }
               Set-Reg $KeyMouse 'MouseSpeed' $v[0] 'String'; Set-Reg $KeyMouse 'MouseThreshold1' $v[1] 'String'; Set-Reg $KeyMouse 'MouseThreshold2' $v[2] 'String'
               # aplica na hora, sem sair da conta
               if (-not ('Essentials.Mouse' -as [type])) {
                   Add-Type -Name Mouse -Namespace Essentials -MemberDefinition '[DllImport("user32.dll")] public static extern bool SystemParametersInfo(int a, int b, int[] c, int d);'
               }
               [void][Essentials.Mouse]::SystemParametersInfo(4, 0, [int[]]@([int]$v[1], [int]$v[2], [int]$v[0]), 3) } }

    @{ Id = 'bing'; Grupo = 'Privacidade e Menu Iniciar'; Nome = 'Tirar o Bing da pesquisa'; Desc = 'a busca do Iniciar mostra só o que está no PC'; Shell = $true
       Get = { (Get-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 0) -eq 1 }
       Set = { param($on)
               if ($on) { Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1 }
               else { Remove-ItemProperty 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' -ErrorAction SilentlyContinue } } }
    @{ Id = 'suggest'; Grupo = 'Privacidade e Menu Iniciar'; Nome = 'Sem sugestões e apps patrocinados'; Desc = 'tira propagandas do Iniciar e das Configurações'
       Get = { -not ($CdmValues | Where-Object { (Get-Reg $KeyCdm $_ 1) -ne 0 }) }
       Set = { param($on) foreach ($n in $CdmValues) { Set-Reg $KeyCdm $n $(if ($on) { 0 } else { 1 }) } } }
    @{ Id = 'adid'; Grupo = 'Privacidade e Menu Iniciar'; Nome = 'Desativar ID de anúncios'; Desc = 'apps não usam um ID para anúncios personalizados'
       Get = { (Get-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 1) -eq 0 }
       Set = { param($on) Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' $(if ($on) { 0 } else { 1 }) } }
)

# Apps que vêm com o Windows e quase ninguém usa (só aparecem os que estão instalados)
$BloatApps = [ordered]@{
    'Microsoft.BingNews' = 'Notícias'; 'Microsoft.BingWeather' = 'Clima'; 'Microsoft.BingSearch' = 'Bing Search'
    'Clipchamp.Clipchamp' = 'Clipchamp'; 'Microsoft.MicrosoftSolitaireCollection' = 'Paciência (Solitaire)'
    'Microsoft.GetHelp' = 'Obter Ajuda'; 'Microsoft.Getstarted' = 'Dicas'; 'Microsoft.WindowsFeedbackHub' = 'Hub de Comentários'
    'Microsoft.Todos' = 'Microsoft To Do'; 'Microsoft.PowerAutomateDesktop' = 'Power Automate'; 'Microsoft.549981C3F5F10' = 'Cortana'
    'Microsoft.WindowsMaps' = 'Mapas'; 'Microsoft.ZuneVideo' = 'Filmes e TV'; 'MicrosoftCorporationII.MicrosoftFamily' = 'Microsoft Family'
    'Microsoft.MicrosoftOfficeHub' = 'Microsoft 365 (atalho do Office)'; 'Microsoft.OutlookForWindows' = 'Outlook (novo)'
    '*CandyCrush*' = 'Candy Crush'; '*LinkedIn*' = 'LinkedIn'; '*TikTok*' = 'TikTok'; '*Disney*' = 'Disney+'
}

# Inicialização: chaves Run + pasta Inicializar. O Gerenciador de Tarefas guarda ligado/desligado em StartupApproved.
$StartupSources = @(
    @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
    @{ Run = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run' }
    @{ Run = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32' }
    @{ Folder = [Environment]::GetFolderPath('Startup'); Approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
    @{ Folder = [Environment]::GetFolderPath('CommonStartup'); Approved = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder' }
)

function Get-StartupItems {
    for ($i = 0; $i -lt $StartupSources.Count; $i++) {
        $src = $StartupSources[$i]
        $entries = @()
        if ($src.Run) {
            $props = Get-ItemProperty $src.Run -ErrorAction SilentlyContinue
            if ($props) { $entries = $props.psobject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { @{ Name = $_.Name; Cmd = "$($_.Value)" } } }
        } elseif ($src.Folder -and (Test-Path $src.Folder)) {
            $entries = Get-ChildItem $src.Folder -File | Where-Object Name -ne 'desktop.ini' | ForEach-Object { @{ Name = $_.Name; Cmd = $_.FullName } }
        }
        foreach ($e in $entries) {
            $bytes = Get-Reg $src.Approved $e.Name
            $on = (-not $bytes) -or ($bytes[0] % 2 -eq 0)   # 2 = ligado, 3 = desligado
            $exe = [regex]::Match($e.Cmd, '([^\\"/]+\.(exe|lnk|bat|cmd))', 'IgnoreCase').Groups[1].Value
            [pscustomobject]@{ Id = "startup:$i`:$($e.Name)"; Tipo = 'startup'; Grupo = 'Abrir com o Windows'
                               Nome = ($e.Name -replace '\.lnk$', ''); Desc = $(if ($exe) { $exe } else { $e.Cmd }); Ativo = $on; Shell = $false }
        }
    }
}

function Set-StartupItem([int]$src, [string]$name, [bool]$on) {
    $bytes = New-Object byte[] 12
    $bytes[0] = if ($on) { 2 } else { 3 }
    if (-not $on) { [BitConverter]::GetBytes((Get-Date).ToFileTime()).CopyTo($bytes, 4) }
    Set-Reg $StartupSources[$src].Approved $name $bytes 'Binary'
}

function Get-TweakStates {
    Set-Progress -1 'Lendo os ajustes do Windows...'
    foreach ($t in $TweakDefs) {
        if ($t.Only -and -not (& $t.Only)) { continue }
        $on = try { [bool](& $t.Get) } catch { $false }
        [pscustomobject]@{ Id = $t.Id; Tipo = 'tweak'; Grupo = $t.Grupo; Nome = $t.Nome; Desc = $t.Desc; Ativo = $on; Shell = [bool]$t.Shell }
    }
    Get-StartupItems
    foreach ($pat in $BloatApps.Keys) {
        $pkg = Get-AppxPackage -Name $pat -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkg) {
            [pscustomobject]@{ Id = "appx:$($pkg.Name)"; Tipo = 'appx'; Grupo = 'Remover apps que vêm com o Windows'
                               Nome = $BloatApps[$pat]; Desc = $pkg.Name; Ativo = $false; Shell = $false }
        }
    }
    Set-Progress 100 'pronto'
}

function Set-Tweaks($changes) {
    Write-Log '// aplicando ajustes do Windows' 'head'
    $shell = $false; $i = 0; $total = @($changes).Count
    foreach ($c in $changes) {
        $i++
        Set-Progress ([int](100 * ($i - 1) / [Math]::Max(1, $total))) "Ajuste $i de ${total}: $($c.Nome)"
        try {
            switch -Wildcard ($c.Id) {
                'startup:*' {
                    $parts = $c.Id.Split(':', 3)
                    Set-StartupItem ([int]$parts[1]) $parts[2] $c.On
                    Write-Log ("  {0}: {1}" -f $c.Nome, $(if ($c.On) { 'abre com o Windows' } else { 'não abre mais com o Windows' })) 'ok'
                }
                'appx:*' {
                    $name = $c.Id.Substring(5)
                    Get-AppxPackage -Name $name -AllUsers -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction Stop
                    # tira também da imagem do Windows, para não voltar em contas novas
                    Get-AppxProvisionedPackage -Online | Where-Object DisplayName -eq $name | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null
                    Write-Log ("  {0}: removido" -f $c.Nome) 'ok'
                }
                default {
                    $t = $TweakDefs | Where-Object { $_.Id -eq $c.Id } | Select-Object -First 1
                    if (-not $t) { throw "ajuste desconhecido: $($c.Id)" }
                    & $t.Set $c.On
                    if ($t.Shell) { $shell = $true }
                    Write-Log ("  {0}: {1}" -f $c.Nome, $(if ($c.On) { 'ligado' } else { 'desligado' })) 'ok'
                }
            }
        } catch {
            Write-Log ("  {0}: falhou ({1})" -f $c.Nome, $_.Exception.Message) 'err'
        }
    }
    if ($shell) {
        Write-Log 'reiniciando o Explorador para aplicar (a barra de tarefas pisca)' 'dim'
        Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Sleep -Seconds 3
        if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    }
    Set-Progress 100 'Concluído'
    Write-Log 'ajustes aplicados' 'ok'
}
