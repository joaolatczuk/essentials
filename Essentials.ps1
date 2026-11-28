# Essentials - instala os programas essenciais depois de formatar o PC
# Interface gráfica (WPF) inspirada em joaolatczuk.com.br. Lógica em lib\core.ps1, layout em lib\ui.xaml.

$ErrorActionPreference = 'Continue'
$Root = $PSScriptRoot

# ---------- Elevação para administrador (evita um UAC por programa) ----------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    exit
}

# Esconde a janela preta do console (a interface é a janela do app)
Add-Type -Name Win -Namespace Essentials -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
[void][Essentials.Win]::ShowWindow([Essentials.Win]::GetConsoleWindow(), 0)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
[Console]::OutputEncoding = [Text.Encoding]::UTF8

# Versão instalada (Arquivos de Programas): dados do usuário ficam em Documentos\Essentials
$DataDir  = if (Test-Path (Join-Path $Root '.instalado')) { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Essentials' } else { $Root }
if (-not (Test-Path $DataDir)) { New-Item -ItemType Directory $DataDir -Force | Out-Null }
$LogDir   = Join-Path $DataDir 'logs'
$LogFile  = Join-Path $LogDir ("essentials-{0:yyyy-MM-dd_HH-mm}.log" -f (Get-Date))
$CoreFile = Join-Path $Root 'lib\core.ps1'
$ConfigFile = Join-Path $DataDir 'config.json'
$sync = [hashtable]::Synchronized(@{ Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'; Reboot = $false })
. $CoreFile

# Marca (kit em assets\: ícone do app e fonte Inter)
$AssetsDir = Join-Path $Root 'assets'
$IconFile  = Join-Path $AssetsDir 'essentials.ico'
$FontsDir  = Join-Path $AssetsDir 'fontes'

# =====================================================================
#  TEMA - cores fixas do kit de marca (essentials-kit-de-marca\3-cores)
#  Tinta #111418 · Laranja #F76B1C · Laranja claro #FF9A5C (fundo escuro)
#  Névoa #F2F3F5 · Grafite #5B6270 · Branco #FFFFFF
# =====================================================================
$Themes = @{
    escuro = [ordered]@{
        Deep = '#0b0d10'; Bg = '#111418'; Sunk = '#161a1f'; Surface = '#1a1e24'; Raised = '#22272e'
        Line = '#2a3038'; LineHover = '#3b424d'; Faint = '#4f5763'; Ink = '#f2f3f5'; Muted = '#a3a9b4'
        Accent = '#ff9a5c'; AccentSoft = '#1fff9a5c'; AccentInk = '#111418'
        Amber = '#e3c07a'; Red = '#ec9393'; Overlay = '#b3000000'
        LogoText = '#ffffff'; LogoDot = '#ff9a5c'     # logo "negativa"
    }
    claro = [ordered]@{
        Deep = '#f2f3f5'; Bg = '#ffffff'; Sunk = '#eaecef'; Surface = '#ffffff'; Raised = '#f2f3f5'
        Line = '#e1e3e8'; LineHover = '#c5c9d1'; Faint = '#a3a9b4'; Ink = '#111418'; Muted = '#5b6270'
        Accent = '#f76b1c'; AccentSoft = '#1ff76b1c'; AccentInk = '#ffffff'
        Amber = '#b7791f'; Red = '#c53030'; Overlay = '#66111418'
        LogoText = '#111418'; LogoDot = '#f76b1c'     # logo "principal"
    }
}

function ConvertTo-Color([string]$hex) { [Windows.Media.ColorConverter]::ConvertFromString($hex) }

function Set-Brush($key, [Windows.Media.Color]$color) {
    $br = [Windows.Media.SolidColorBrush]::new($color); $br.Freeze()
    $win.Resources[$key] = $br.psobject.BaseObject   # sem o "embrulho" PSObject, que o WPF rejeita
}

function Get-SystemTheme {
    # Segue o modo do Windows (Configurações > Personalização > Cores) na primeira vez que o app abre
    try {
        $light = Get-ItemPropertyValue 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme' -ErrorAction Stop
        if ($light -eq 1) { return 'claro' }
    } catch {}
    return 'escuro'
}

function Set-Theme([string]$name, [switch]$NoSave) {
    if (-not $Themes.ContainsKey($name)) { $name = 'escuro' }
    $pal = $Themes[$name]
    foreach ($k in $pal.Keys) { Set-Brush $k (ConvertTo-Color $pal[$k]) }
    $script:theme = $name
    $ui.ThemeDark.IsChecked = ($name -eq 'escuro')
    $ui.ThemeLight.IsChecked = ($name -eq 'claro')
    Update-WindowIcon
    if (-not $NoSave) { @{ tema = $name } | ConvertTo-Json | Set-Content $ConfigFile -Encoding UTF8 }
}

function Update-WindowIcon {
    # Ícone da marca (laranja); o .ico traz 16 a 256 px e o Windows escolhe o tamanho certo
    if ($win.Icon -or -not (Test-Path $IconFile)) { return }
    $win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$IconFile)
}

# =====================================================================
#  TERMINAL
# =====================================================================
$KindRes = @{ info = 'Ink'; ok = 'Accent'; warn = 'Amber'; err = 'Red'; dim = 'Muted'; cmd = 'Accent'; head = 'Ink' }

function Add-TermLine([string]$text, [string]$kind) {
    $inl = $ui.TermPara.Inlines
    if ($text) {
        $ts = New-Object Windows.Documents.Run ("{0:HH:mm:ss}  " -f (Get-Date))
        $ts.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'Faint')
        $inl.Add($ts)
        $run = New-Object Windows.Documents.Run $text
        $key = $KindRes[$kind]; if (-not $key) { $key = 'Ink' }
        $run.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, $key)
        if ($kind -eq 'head') { $run.FontWeight = 'SemiBold' }
        $inl.Add($run)
    }
    $inl.Add((New-Object Windows.Documents.LineBreak))
    while ($inl.Count -gt 8000) { $inl.Remove($inl.FirstInline) }
}

# =====================================================================
#  TAREFAS EM SEGUNDO PLANO (a janela não trava durante instalações)
# =====================================================================
$script:job = $null

function Start-Task([scriptblock]$work, $arg, [scriptblock]$onDone, [switch]$NoRebootCheck) {
    if ($script:job) { Write-Log "aguarde a tarefa atual terminar" 'warn'; return }
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    foreach ($v in 'sync', 'Root', 'DataDir', 'LogFile', 'arg') { $rs.SessionStateProxy.SetVariable($v, (Get-Variable $v -ValueOnly)) }
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript("[Console]::OutputEncoding = [Text.Encoding]::UTF8`n. '$CoreFile'`n" + $work.ToString())
    $script:job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Done = $onDone; Reboot = -not $NoRebootCheck }
    Set-Busy $true
}

function Complete-Task {
    $j = $script:job; $out = $null
    try { $out = $j.PS.EndInvoke($j.Handle) } catch { Write-Log "erro: $($_.Exception.InnerException.Message)" 'err' }
    foreach ($e in $j.PS.Streams.Error) { Write-Log "erro: $e" 'err' }
    $j.PS.Dispose(); $j.RS.Dispose()
    $script:job = $null
    Read-Queue
    Set-Busy $false
    if ($j.Done) { & $j.Done $out }
    if ($j.Reboot) { Request-Reboot }
}

function Read-Queue {
    $m = $null; $n = 0
    while ($n -lt 400 -and $sync.Queue.TryDequeue([ref]$m)) {
        $n++
        switch ($m.t) {
            'log'      { Add-TermLine $m.text $m.kind }
            'status'   { Set-AppState $m.key $m.text $m.kind }
            'progress' {
                if ($m.value -lt 0) { $ui.Progress.IsIndeterminate = $true }
                else { $ui.Progress.IsIndeterminate = $false; $ui.Progress.Value = $m.value }
                if ($m.text) { $ui.StatusText.Text = $m.text }
            }
            'driver'   { $c = $script:drvCards[$m.id]; if ($c) { Set-Badge $c $m.text $m.kind; $c.Toggle.IsChecked = $false } }
        }
    }
    if ($n) { $ui.Term.ScrollToEnd() }
}

function Set-Busy([bool]$busy) {
    foreach ($b in 'BtnInstall', 'BtnScan', 'BtnDrvInstall', 'BtnBackup', 'BtnRestore', 'BtnUpgrade') {
        $ui[$b].IsEnabled = -not $busy
    }
    if (-not $busy) {
        $ui.BtnDrvInstall.IsEnabled = [bool]($script:drvCards.Values | Where-Object { $_.Toggle.IsChecked })
        $ui.BtnRestore.IsEnabled = [bool]($ui.BackupList.Children | Where-Object { $_.IsChecked })
        $ui.Progress.IsIndeterminate = $false
        if ($ui.StatusText.Text -notmatch 'Concluído') { $ui.StatusText.Text = 'pronto' }
    }
    $ui.LiveDot.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $(if ($busy) { 'Amber' } else { 'Accent' }))
}

# =====================================================================
#  DIÁLOGO / REINÍCIO
# =====================================================================
function Show-Dialog($chip, $title, $text, $okText, $cancelText, [scriptblock]$onOk, [scriptblock]$onCancel) {
    $ui.DlgChip.Text = $chip; $ui.DlgTitle.Text = $title; $ui.DlgText.Text = $text
    $ui.DlgOk.Content = $okText
    $ui.DlgCancel.Content = $cancelText
    $ui.DlgCancel.Visibility = if ($cancelText) { 'Visible' } else { 'Collapsed' }
    $script:dlgOk = $onOk; $script:dlgCancel = $onCancel
    $ui.Overlay.Visibility = 'Visible'
}

function Close-Dialog([bool]$ok) {
    $ui.Overlay.Visibility = 'Collapsed'
    $cb = if ($ok) { $script:dlgOk } else { $script:dlgCancel }
    $script:dlgOk = $null; $script:dlgCancel = $null
    if ($cb) { & $cb }
}

function Request-Reboot([string]$laterText = 'Depois') {
    if (-not ($sync.Reboot -or (Test-PendingReboot))) { return $false }
    Write-Log "reinício necessário - perguntando ao usuário" 'warn'
    Show-Dialog 'shutdown /r' 'É preciso reiniciar o PC' `
        "Algumas instalações só terminam depois de reiniciar.`nSalve seus arquivos antes de continuar." `
        'Reiniciar agora' $laterText `
        { Start-RebootCountdown } `
        { Write-Log "reinício adiado pelo usuário (vou perguntar de novo depois da próxima tarefa)" 'dim'
          if ($script:afterReboot) { $cb = $script:afterReboot; $script:afterReboot = $null; & $cb } }
    return $true
}

function Start-RebootCountdown {
    Write-Log "usuário autorizou o reinício" 'dim'
    shutdown.exe /r /t 15 /c "Essentials: reiniciando para concluir as instalações." | Out-Null
    $script:countdown = 15
    Show-Dialog 'shutdown /r /t 15' 'Reiniciando em 15 s' 'O PC vai reiniciar sozinho. Clique em Cancelar se mudou de ideia.' `
        'Reiniciar já' 'Cancelar' `
        { $script:cdTimer.Stop(); shutdown.exe /r /t 0 | Out-Null } `
        { $script:cdTimer.Stop(); shutdown.exe /a | Out-Null; Write-Log "reinício cancelado" 'warn'; $script:afterReboot = $null }
    $script:cdTimer = New-Object Windows.Threading.DispatcherTimer
    $script:cdTimer.Interval = [TimeSpan]::FromSeconds(1)
    $script:cdTimer.Add_Tick({
        $script:countdown--
        $ui.DlgTitle.Text = "Reiniciando em $($script:countdown) s"
        if ($script:countdown -le 0) { $script:cdTimer.Stop() }
    })
    $script:cdTimer.Start()
}

# =====================================================================
#  CARDS
# =====================================================================
function New-Text($text, $size = 13, $res = 'Ink', [switch]$Mono, [switch]$Bold) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $text; $t.FontSize = $size; $t.TextTrimming = 'CharacterEllipsis'
    $t.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $res)
    if ($Mono) { $t.SetResourceReference([Windows.Controls.TextBlock]::FontFamilyProperty, 'Mono') }
    if ($Bold) { $t.FontWeight = 'SemiBold' }
    $t
}

function New-CardContent($title, $sub, [switch]$Wrap) {
    $badge = New-Object Windows.Controls.Border
    $badge.CornerRadius = 6; $badge.Padding = '7,1,7,2'; $badge.Margin = '8,0,0,0'
    $badge.VerticalAlignment = 'Top'; $badge.Visibility = 'Collapsed'
    [Windows.Controls.DockPanel]::SetDock($badge, 'Right')
    $bt = New-Text '' 10.5 'Muted' -Mono; $badge.Child = $bt

    $top = New-Object Windows.Controls.DockPanel
    [void]$top.Children.Add($badge)
    $tt = New-Text $title 14 'Ink' -Bold
    if ($Wrap) { $tt.TextWrapping = 'Wrap'; $tt.TextTrimming = 'None' }
    [void]$top.Children.Add($tt)

    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add($top)
    $st = New-Text $sub 11.5 'Muted' -Mono; $st.Margin = '0,4,0,0'
    [void]$sp.Children.Add($st)
    return @{ Panel = $sp; Badge = $badge; BadgeText = $bt }
}

function Set-Badge($card, $text, $kind) {
    if (-not $text) { $card.Badge.Visibility = 'Collapsed'; return }
    $card.Badge.Visibility = 'Visible'; $card.BadgeText.Text = $text
    $fg = switch ($kind) { 'ok' { 'Accent' } 'busy' { 'Amber' } 'warn' { 'Amber' } 'err' { 'Red' } default { 'Muted' } }
    $bg = if ($kind -eq 'ok') { 'AccentSoft' } else { 'Sunk' }
    $card.BadgeText.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, $fg)
    $card.Badge.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $bg)
}

$script:cards = [ordered]@{}
$script:installed = @{}
$script:drvCards = @{}

function Build-AppCards {
    $ui.AppsPanel.Children.Clear(); $script:cards.Clear()
    $groups = $script:apps | Group-Object Categoria
    foreach ($g in $groups) {
        $h = New-Text ("// {0}" -f $g.Name.ToLower()) 12 'Muted' -Mono
        $h.Margin = '0,6,0,12'
        $cnt = New-Object Windows.Documents.Run ("  ({0})" -f $g.Count); $cnt.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'Faint')
        $h.Inlines.Add($cnt)
        [void]$ui.AppsPanel.Children.Add($h)

        $wrap = New-Object Windows.Controls.WrapPanel; $wrap.Margin = '0,0,0,14'
        foreach ($a in $g.Group) {
            $tb = New-Object Windows.Controls.Primitives.ToggleButton
            $tb.Style = $win.FindResource('Card'); $tb.Tag = $a.Key
            $sub = if ($a.Instalador) { 'instalador local' } else { $a.Id }
            $c = New-CardContent $a.Nome $sub
            $tb.Content = $c.Panel
            $tb.IsChecked = $a.Recomendado
            $tb.ToolTip = if ($a.Source -eq 'msstore') { 'Microsoft Store' } elseif ($a.Instalador) { $a.Instalador } else { 'winget' }
            $tb.Add_Checked({ Update-SelCount }); $tb.Add_Unchecked({ Update-SelCount })
            $c.Toggle = $tb; $c.App = $a
            Set-Badge $c 'verificando…' 'dim'
            $script:cards[$a.Key] = $c
            [void]$wrap.Children.Add($tb)
        }
        [void]$ui.AppsPanel.Children.Add($wrap)
    }
    Update-SelCount
}

function Set-AppState($key, $text, $kind) {
    $c = $script:cards[$key]; if (-not $c) { return }
    Set-Badge $c $text $kind
    if ($kind -eq 'ok' -or $text -eq 'reiniciar') { $script:installed[$key] = $true; $c.Toggle.IsChecked = $false }
}

function Update-SelCount {
    $sel = @($script:cards.Values | Where-Object { $_.Toggle.IsChecked }).Count
    $inst = $script:installed.Count
    $ui.SelCount.Text = "// {0} selecionado(s) de {1}  ·  {2} já instalado(s)" -f $sel, $script:cards.Count, $inst
    $ui.BtnInstall.Content = if ($sel) { "Instalar $sel programa(s)" } else { 'Instalar selecionados' }
}

function Select-Apps([string]$mode) {
    foreach ($c in $script:cards.Values) {
        $free = -not $script:installed.ContainsKey($c.App.Key)
        $c.Toggle.IsChecked = switch ($mode) { 'rec' { $free -and $c.App.Recomendado } 'all' { $free } default { $false } }
    }
}

function Start-Scan {
    Start-Task { Get-InstalledKeys $arg } $script:apps {
        param($r)
        $script:installed = @{}
        foreach ($k in @($r)) { $script:installed[$k] = $true }
        foreach ($c in $script:cards.Values) {
            if ($script:installed.ContainsKey($c.App.Key)) { Set-Badge $c 'instalado' 'ok'; $c.Toggle.IsChecked = $false }
            else { Set-Badge $c '' '' }
        }
        Update-SelCount
        Write-Log ("{0} de {1} programas da lista já estão instalados" -f $script:installed.Count, $script:cards.Count) 'dim'
        $ui.StatusText.Text = 'pronto'
    } -NoRebootCheck
}

function Build-GpuCards {
    $ui.GpuPanel.Children.Clear()
    $hasNvidia = $false
    foreach ($g in Get-GpuInfo) {
        if ($g.Nvidia) { $hasNvidia = $true }
        $b = New-Object Windows.Controls.Border
        $b.Style = $win.FindResource('Panel'); $b.Padding = '16,12'; $b.Margin = '0,0,12,12'; $b.MinWidth = 300
        $sp = New-Object Windows.Controls.StackPanel
        [void]$sp.Children.Add((New-Text '// placa de vídeo' 11 'Muted' -Mono))
        $n = New-Text $g.Nome 14.5 'Ink' -Bold; $n.Margin = '0,6,0,2'; [void]$sp.Children.Add($n)
        $date = if ($g.Data) { ' · {0:dd/MM/yyyy}' -f $g.Data } else { '' }
        [void]$sp.Children.Add((New-Text ("driver {0}{1}" -f $g.Versao, $date) 11.5 'Accent' -Mono))
        $b.Child = $sp
        [void]$ui.GpuPanel.Children.Add($b)
    }
    $ui.BtnNvidia.Visibility = if ($hasNvidia) { 'Visible' } else { 'Collapsed' }
}

function Build-DriverCards($found) {
    $ui.DriversPanel.Children.Clear(); $script:drvCards = @{}
    $found = @($found | Where-Object { $_ })
    $ui.FirmwareWarn.Visibility = if ($found | Where-Object Classe -eq 'Firmware') { 'Visible' } else { 'Collapsed' }
    $ui.DrvHint.Text = if ($found.Count) { "// {0} driver(s) novo(s) no Windows Update" -f $found.Count } else { '// nenhum driver novo no Windows Update — tudo em dia' }
    foreach ($d in $found) {
        $tb = New-Object Windows.Controls.Primitives.ToggleButton
        $tb.Style = $win.FindResource('Card'); $tb.Width = [double]::NaN; $tb.Margin = '0,0,12,8'
        $date = if ($d.Data) { ' · {0:dd/MM/yyyy}' -f $d.Data } else { '' }
        $c = New-CardContent $d.Titulo ("[{0}]{1}" -f $d.Classe, $date) -Wrap
        $tb.Content = $c.Panel; $tb.Tag = $d.UpdateId; $tb.IsChecked = $true
        $tb.Add_Checked({ Update-DrvCount }); $tb.Add_Unchecked({ Update-DrvCount })
        $c.Toggle = $tb
        if ($d.Classe -eq 'Firmware') { Set-Badge $c 'BIOS' 'warn' }
        $script:drvCards[$d.UpdateId] = $c
        [void]$ui.DriversPanel.Children.Add($tb)
    }
    Update-DrvCount
}

function Update-DrvCount {
    $sel = @($script:drvCards.Values | Where-Object { $_.Toggle.IsChecked }).Count
    $ui.DrvCount.Text = if ($script:drvCards.Count) { "// {0} selecionado(s) de {1}" -f $sel, $script:drvCards.Count } else { '' }
    $ui.BtnDrvInstall.IsEnabled = ($sel -gt 0) -and -not $script:job
    $ui.BtnDrvInstall.Content = if ($sel) { "Instalar $sel driver(s)" } else { 'Instalar selecionados' }
}

function Build-BackupList {
    $ui.BackupList.Children.Clear()
    $files = @(Get-ChildItem $BackupDir -Filter *.json -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if (-not $files) {
        [void]$ui.BackupList.Children.Add((New-Text '// nenhum backup ainda' 12 'Muted' -Mono))
        $ui.BtnRestore.IsEnabled = $false
        return
    }
    foreach ($f in $files) {
        $count = try { @((Get-Content $f.FullName -Raw | ConvertFrom-Json).Sources | ForEach-Object { $_.Packages }).Count } catch { '?' }
        $rb = New-Object Windows.Controls.RadioButton
        $rb.Style = $win.FindResource('Card'); $rb.Width = [double]::NaN; $rb.Margin = '0,0,0,8'; $rb.GroupName = 'bk'
        $c = New-CardContent $f.Name ("{0} programas · {1:dd/MM/yyyy HH:mm}" -f $count, $f.LastWriteTime)
        $rb.Content = $c.Panel; $rb.Tag = $f.FullName
        $rb.Add_Checked({ $ui.BtnRestore.IsEnabled = -not $script:job })
        [void]$ui.BackupList.Children.Add($rb)
    }
}

# =====================================================================
#  JANELA
# =====================================================================
try {
    $win = [Windows.Markup.XamlReader]::Parse((Get-Content (Join-Path $Root 'lib\ui.xaml') -Raw -Encoding UTF8))
    $ui = @{}
    foreach ($n in 'Root', 'ThemeDark', 'ThemeLight', 'Version', 'Crumb', 'BtnMin', 'BtnMax', 'BtnClose',
                   'NavProgramas', 'NavDrivers', 'NavBackup', 'NavUpdates',
                   'PageProgramas', 'PageDrivers', 'PageBackup', 'PageUpdates',
                   'AppsPanel', 'BtnSelRec', 'BtnSelAll', 'BtnSelNone', 'BtnInstall', 'SelCount',
                   'GpuPanel', 'BtnNvidia', 'BtnScan', 'DrvHint', 'FirmwareWarn', 'DriversPanel', 'BtnDrvInstall', 'DrvCount',
                   'BtnBackup', 'BackupList', 'BtnRestore', 'BtnOpenBackup', 'BtnUpgrade', 'BtnGoDrivers',
                   'Term', 'TermPara', 'StatusText', 'Progress', 'BtnOpenLog', 'LiveDot',
                   'Overlay', 'DlgChip', 'DlgTitle', 'DlgText', 'DlgOk', 'DlgCancel') {
        $ui[$n] = $win.FindName($n)
    }
    # Fonte da marca (Inter) para a interface; sem os arquivos, fica a Segoe UI
    if (Test-Path (Join-Path $FontsDir 'Inter-Regular.otf')) {
        $win.FontFamily = New-Object Windows.Media.FontFamily ([Uri]($FontsDir.TrimEnd('\') + '\')), './#Inter, Segoe UI Variable Text, Segoe UI'
    }

    # Tema (escuro / claro); sem escolha salva, segue o modo do Windows
    $saved = $null
    if (Test-Path $ConfigFile) { try { $saved = (Get-Content $ConfigFile -Raw | ConvertFrom-Json).tema } catch {} }
    if (-not $saved) { $saved = Get-SystemTheme }
    Set-Theme $saved -NoSave
    $ui.ThemeDark.Add_Checked({ if ($script:theme -ne 'escuro') { Set-Theme 'escuro' } })
    $ui.ThemeLight.Add_Checked({ if ($script:theme -ne 'claro') { Set-Theme 'claro' } })

    # Barra de título
    $ui.BtnMin.Add_Click({ $win.WindowState = 'Minimized' })
    $ui.BtnMax.Add_Click({ $win.WindowState = if ($win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' } })
    $ui.BtnClose.Add_Click({ $win.Close() })
    $win.Add_StateChanged({
        $max = $win.WindowState -eq 'Maximized'
        $ui.Root.Margin = if ($max) { 7 } else { 0 }
        $ui.BtnMax.ToolTip = if ($max) { 'Restaurar' } else { 'Maximizar' }
    })

    # Navegação
    $pages = @{ NavProgramas = 'PageProgramas'; NavDrivers = 'PageDrivers'; NavBackup = 'PageBackup'; NavUpdates = 'PageUpdates' }
    foreach ($nav in $pages.Keys) {
        $ui[$nav].Add_Checked({
            foreach ($k in $pages.Keys) { $ui[$pages[$k]].Visibility = if ($k -eq $this.Name) { 'Visible' } else { 'Collapsed' } }
            $ui.Crumb.Text = "essentials / " + $this.Content.ToString().ToLower()
        })
    }

    # Programas
    $script:apps = @(Get-AppList)
    Build-AppCards
    $ui.BtnSelRec.Add_Click({ Select-Apps 'rec' })
    $ui.BtnSelAll.Add_Click({ Select-Apps 'all' })
    $ui.BtnSelNone.Add_Click({ Select-Apps 'none' })
    $ui.BtnInstall.Add_Click({
        $sel = @($script:cards.Values | Where-Object { $_.Toggle.IsChecked } | ForEach-Object { $_.App })
        if (-not $sel) { Show-Dialog 'apps.json' 'Nada selecionado' 'Clique nos cards dos programas que você quer instalar.' 'Ok' $null $null $null; return }
        foreach ($a in $sel) { Set-AppState $a.Key 'na fila' 'dim' }
        Start-Task { Install-Apps $arg } $sel $null
    })

    # Drivers
    Build-GpuCards
    $ui.BtnScan.Add_Click({
        $ui.DrvHint.Text = '// procurando... (pode levar alguns minutos)'
        Start-Task { Search-Drivers } $null { param($r) Build-DriverCards $r } -NoRebootCheck
    })
    $ui.BtnDrvInstall.Add_Click({
        $ids = @($script:drvCards.Keys | Where-Object { $script:drvCards[$_].Toggle.IsChecked })
        foreach ($id in $ids) { Set-Badge $script:drvCards[$id] 'na fila' 'dim' }
        Start-Task { Install-Drivers $arg } $ids { Build-GpuCards }
    })
    $ui.BtnNvidia.Add_Click({
        $nv = 'C:\Program Files\NVIDIA Corporation\NVIDIA app\CEF\NVIDIA App.exe'
        if (Test-Path $nv) { Start-Process $nv; Write-Log "NVIDIA App aberto: vá em Drivers > Verificar atualizações" 'dim' }
        else { Show-Dialog 'nvidia' 'NVIDIA App não instalado' 'Instale pela tela Programas (categoria Hardware) e tente de novo.' 'Ok' $null $null $null }
    })

    # Backup
    Build-BackupList
    $ui.BtnBackup.Add_Click({ Start-Task { Save-Backup } $null { Build-BackupList } -NoRebootCheck })
    $ui.BtnRestore.Add_Click({
        $f = ($ui.BackupList.Children | Where-Object { $_.IsChecked } | Select-Object -First 1).Tag
        if ($f) { Start-Task { Restore-Backup $arg } $f { Start-Scan } }
    })
    $ui.BtnOpenBackup.Add_Click({ if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory $BackupDir | Out-Null }; Start-Process explorer.exe $BackupDir })

    # Atualizações
    $ui.BtnUpgrade.Add_Click({ Start-Task { Update-AllApps } $null $null })
    $ui.BtnGoDrivers.Add_Click({ $ui.NavDrivers.IsChecked = $true })

    # Terminal / diálogo
    $ui.BtnOpenLog.Add_Click({ if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory $LogDir | Out-Null }; Start-Process explorer.exe $LogDir })
    $ui.DlgOk.Add_Click({ Close-Dialog $true })
    $ui.DlgCancel.Add_Click({ Close-Dialog $false })

    # Fila de mensagens das tarefas
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(120)
    $timer.Add_Tick({
        Read-Queue
        if ($script:job -and $script:job.Handle.IsCompleted) { Complete-Task }
    })
    $timer.Start()

    # Fechar: confirma se há tarefa rodando ou reinício pendente
    $win.Add_Closing({
        param($s, $e)
        if ($script:forceClose) { return }
        if ($script:job) {
            $e.Cancel = $true
            Show-Dialog 'tarefa em andamento' 'Fechar o Essentials?' 'Uma tarefa ainda está rodando. Se fechar agora, ela pode ficar incompleta.' `
                'Fechar mesmo assim' 'Continuar' { $script:forceClose = $true; $win.Close() } $null
            return
        }
        if ($sync.Reboot -or (Test-PendingReboot)) {
            $e.Cancel = $true
            $script:afterReboot = { $script:forceClose = $true; $win.Close() }
            [void](Request-Reboot 'Sair sem reiniciar')
        }
    })

    $win.Add_ContentRendered({
        $wv = (winget --version) 2>$null
        $ui.Version.Text = if ($wv) { "v2.0 · winget $($wv.TrimStart('v'))" } else { 'v2.0' }
        Write-Log '// essentials pronto' 'head'
        Write-Log ("{0} programas na lista · pasta: {1}" -f $script:apps.Count, $Root) 'dim'
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            Show-Dialog 'winget' 'winget não encontrado' 'O Essentials usa o winget, que vem com o "Instalador de Aplicativo" da Microsoft Store. Instale/atualize e abra o Essentials de novo.' `
                'Abrir Microsoft Store' 'Fechar' { Start-Process 'ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1' } $null
            return
        }
        Write-Log 'verificando o que já está instalado...' 'dim'
        $ui.StatusText.Text = 'verificando programas instalados...'
        Start-Scan
    })

    [void]$win.ShowDialog()
} catch {
    $msg = "$($_.Exception.Message)`n`n$($_.ScriptStackTrace)"
    if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory $LogDir | Out-Null }
    Add-Content (Join-Path $LogDir 'erro.log') ("[{0}] {1}" -f (Get-Date), $msg) -Encoding UTF8
    [Windows.MessageBox]::Show($msg, 'Essentials - erro', 'OK', 'Error') | Out-Null
}
