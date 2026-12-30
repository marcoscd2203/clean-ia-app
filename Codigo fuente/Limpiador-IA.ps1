# NitroSweep 2 — interfaz.
# En el .exe, el launcher define $motorScript (Motor.ps1 + Aplicaciones.ps1 + Optimizar.ps1 + Asistente.ps1 + Diagnostico.ps1 + Herramientas.ps1 + Cuidado.ps1 + Utiles.ps1), $newsText, $launcherArgs, $launcherIcon y $launcherPath.
# Para desarrollo se puede ejecutar directo:
#   powershell -File Limpiador-IA.ps1 [--bandeja | --auto | --captura <carpeta> | --informe <archivo> | --analizar <carpeta>]
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
try { [Windows.Forms.Application]::EnableVisualStyles() } catch { }

if (-not (Get-Variable motorScript -ErrorAction SilentlyContinue) -or -not $motorScript) {
    $sourceFolder = $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $sourceFolder 'Ayudantes.cs'), (Join-Path $sourceFolder 'Diagnostico.cs'), (Join-Path $sourceFolder 'Herramientas.cs'), (Join-Path $sourceFolder 'Guardia.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    $motorScript = [IO.File]::ReadAllText((Join-Path $sourceFolder 'Motor.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Aplicaciones.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Optimizar.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Asistente.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Diagnostico.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Herramientas.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Cuidado.ps1')) + "`r`n" + [IO.File]::ReadAllText((Join-Path $sourceFolder 'Utiles.ps1'))
    $newsText = [IO.File]::ReadAllText((Join-Path $sourceFolder 'Novedades.txt'))
    $launcherArgs = $args
    $launcherPath = $null
    $iconFile = Join-Path $sourceFolder 'Limpiador-IA.ico'
    $launcherIcon = if ([IO.File]::Exists($iconFile)) { New-Object Drawing.Icon($iconFile) } else { $null }
    $versionFile = Join-Path $sourceFolder 'version.txt'
    $appVersion = if ([IO.File]::Exists($versionFile)) { [IO.File]::ReadAllText($versionFile).Trim() } else { 'dev' }
} else {
    $v = [Reflection.Assembly]::GetEntryAssembly().GetName().Version
    $appVersion = '{0}.{1}.{2}' -f $v.Major, $v.Minor, $v.Build
}

. ([scriptblock]::Create($motorScript))

$argList = @($launcherArgs | ForEach-Object { [string]$_ })
$modeAuto = $argList -contains '--auto'
$modeTray = $argList -contains '--bandeja'
# La abre el guardián de la bandeja, que espera a que esté lista para irse.
$modeRelay = $argList -contains '--relevo'
$captureDir = $null
$captureIndex = [Array]::FindIndex([string[]]$argList, [Predicate[string]]{ param($a) $a -eq '--captura' })
if ($captureIndex -ge 0 -and $captureIndex + 1 -lt $argList.Count) { $captureDir = $argList[$captureIndex + 1] }
function Get-ArgValue([string]$name) {
    $index = [Array]::FindIndex([string[]]$argList, [Predicate[string]]{ param($a) $a -eq $name })
    if ($index -ge 0 -and $index + 1 -lt $argList.Count) { return $argList[$index + 1] }
    return $null
}
$reportFile = Get-ArgValue '--informe'
$openFolder = Get-ArgValue '--analizar'
$openRequest = Join-Path $dataFolder 'abrir.txt'

# ---------------------------------------------------------------- Modo sin ventana

if ($modeAuto) {
    try { Add-FreeSpaceSample } catch { }
    $settings = Get-Settings
    if ($settings.AutoLimpieza -or ($argList -contains '--forzar')) { [void](Invoke-AutoCleanup $null 'Programada') }
    return
}

# Sin ventana: escribe el informe y termina.
if ($reportFile) {
    $folder = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($reportFile))
    if ($folder) { [void][IO.Directory]::CreateDirectory($folder) }
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($reportFile), (Get-Report $appVersion $null), (New-Object Text.UTF8Encoding($true)))
    return
}

# ---------------------------------------------------------------- Una sola instancia

$App = @{
    Job = $null; Actions = New-Object Collections.Generic.List[object]; CacheRows = @(); Suggestions = @(); Apps = @(); AppsSince = $null; AppSection = 'Programa'; Startup = @(); Tweaks = $null; Security = $null; Tune = $null; Similar = @(); Queue = @(); RemovalLog = @(); AppSort = 'Uso'
    Loaded = $false; Filling = $false; Exiting = $false; ExitAfterJob = $false; TrayHint = $false
    LeakTold = @{}; FrameLink = $null; FrameLinkAt = [DateTime]::MinValue; GeminiAsked = @{}; GeminiReviews = @{}; StartupAdvice = @(); StartupSeen = ''; GameStats = $null; GamePanel = $null; GamePanelId = -1; PanelFree = $false; PanelKeys = @()
    DiskFolder = $null; DiskResult = $null; Page = 'Inicio'; Dark = $false; P = $null; ProgressTotal = -1
}

if ($openFolder -and [IO.Directory]::Exists($openFolder)) { $App.PendingScan = $openFolder }

# Con su propia casilla en Ajustes: no depende de los efectos de Windows, que el optimizador puede haber apagado.
[Motion]::Off = [bool]$captureDir -or -not (Get-Settings).Animaciones

if (-not $captureDir) {
    $App.Instance = New-SharedMutex 'Local\LimpiadorIA.Instancia'
    $owned = $false
    # Al reabrirse como administrador espera a que la anterior termine de cerrarse.
    # Lo mismo la que viene a relevar a otra en la bandeja: antes le avisa que ya está lista.
    $patience = if ($argList -contains '--administrador') { 15000 } else { 0 }
    # En segundo plano se arma primero y releva al final: así el ícono de la bandeja no desaparece mientras carga.
    function Enter-Relay {
        $ready = New-SharedEvent 'Local\LimpiadorIA.Relevo'; [void]$ready.Set(); $ready.Dispose()
        try { return $App.Instance.WaitOne(60000) } catch [Threading.AbandonedMutexException] { return $true }
    }
    $App.RelayLater = $modeRelay -and $modeTray
    if ($App.RelayLater) { $owned = $true } elseif ($modeRelay) { $owned = Enter-Relay }
    else { try { $owned = $App.Instance.WaitOne($patience) } catch [Threading.AbandonedMutexException] { $owned = $true } }
    $App.ShowEvent = New-SharedEvent 'Local\LimpiadorIA.Mostrar'
    if (-not $owned) {
        # Ya está abierto (quizás en la bandeja): se le pide que se muestre, y qué carpeta abrir si vino del Explorador.
        if ($openFolder) { try { [IO.File]::WriteAllText($openRequest, $openFolder) } catch { } }
        if (-not $modeTray) { [void]$App.ShowEvent.Set() }
        return
    }
    # «Abrirme siempre como administrador». En la bandeja no: Windows no deja pedir permiso al iniciar sesión.
    if ($launcherPath -and -not $modeTray -and -not $modeRelay -and $argList -notcontains '--administrador' -and (Get-Settings).Administrador -and (Test-CanElevate) -and -not (Test-Elevated)) {
        $asked = $false
        $App.Instance.ReleaseMutex()
        [Splash]::Close()
        try { Start-Process -FilePath $launcherPath -ArgumentList '--administrador' -Verb RunAs; $asked = $true } catch { }
        if ($asked) { $App.Instance.Dispose(); $App.ShowEvent.Dispose(); return }
        # Dijiste que no: se abre igual, sin permisos.
        try { [void]$App.Instance.WaitOne(0) } catch [Threading.AbandonedMutexException] { }
    }
}

# ---------------------------------------------------------------- Primer análisis

$refreshWork = @'
$settings = Get-Settings
try { Add-FreeSpaceSample } catch { }
$progress.Avance = 0.1
# Al abrir, las cachés se miden en otro hilo mientras acá se buscan las aplicaciones. En segundo plano va de a una cosa.
$side = $null
if ($progress.Rapido) {
    $side = [powershell]::Create()
    [void]$side.AddScript('param($motor) . ([scriptblock]::Create($motor)); Measure-Catalog @(Get-CacheCatalog (Get-Settings)) $null').AddArgument($motor)
    $sideHandle = $side.BeginInvoke()
} else {
    $rows = @(Measure-Catalog @(Get-CacheCatalog $settings) $progress)
    $progress.Total = 0
}
# Si falla el análisis de aplicaciones, la limpieza y las sugerencias siguen igual.
$usage = @{ Apps = @(); Desde = $null }
try { $usage = Get-AppUsage $progress; $script:installedApps = $usage.Apps } catch { }
$progress.Avance = 0.5
$progress.Texto = 'Buscando sugerencias…'
$suggestions = @(Get-Suggestions $settings $progress)
$progress.Avance = 0.88
$progress.Texto = 'Mirando qué se abre con Windows…'
$startup = @(); try { $startup = @(Get-StartupItems $usage.Apps) } catch { }
if ($side) {
    $progress.Texto = 'Terminando de medir las cachés…'
    try { $rows = @($side.EndInvoke($sideHandle)) } finally { $side.Dispose() }
}
$progress.Avance = 1
[pscustomobject]@{ Caches = $rows; Sugerencias = $suggestions; Apps = $usage.Apps; Desde = $usage.Desde; Arranque = $startup }
'@

# Carga el motor en otro PowerShell. Va siempre con el mismo texto y aparte del trabajo: así PowerShell reconoce el que ya interpretó y
# la revisión de seguridad de Windows lo mira una sola vez. Pegado al trabajo, cada tarea lo hacía de nuevo y la ventana la esperaba.
$loadMotor = ". ([scriptblock]::Create(`$motor))`r`n"

# Abre otro PowerShell con el motor y empieza $work. $background: prioridad baja de CPU, disco y memoria.
function New-WorkJob([string]$text, [string]$work, $inputData, [bool]$background) {
    $progress = [hashtable]::Synchronized(@{ Texto = $text; Hecho = 0; Total = 0; Avance = 0.0; Rapido = -not $background })
    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.ApartmentState = 'STA'
    $runspace.Open()
    $runspace.SessionStateProxy.SetVariable('progress', $progress)
    $runspace.SessionStateProxy.SetVariable('entrada', $inputData)
    $runspace.SessionStateProxy.SetVariable('motor', $motorScript)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    $prefix = if ($background) { "try { [void][Frugal]::BeginBackground() } catch { }`r`n" } else { '' }
    [void]$shell.AddScript($prefix + $loadMotor + $work)
    return @{ Shell = $shell; Runspace = $runspace; Handle = $shell.BeginInvoke(); Progress = $progress; Done = $null }
}

# El primer análisis arranca ya, mientras se arma la ventana: las dos cosas terminan casi juntas.
$refreshText = 'Analizando cachés y buscando sugerencias…'
if (-not $modeTray -and -not $captureDir -and -not $App.PendingScan) {
    $App.EarlyJob = New-WorkJob $refreshText $refreshWork $null $false
    [Splash]::Watch($App.EarlyJob.Progress)
}
[Splash]::Report(0.35, 'Preparando la ventana…')

# ---------------------------------------------------------------- Aspecto

$graphics = [Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$App.Scale = $graphics.DpiX / 96.0
$graphics.Dispose()
# Para revisar cómo se ve en otras pantallas: --captura carpeta --escala 1.5. Las letras siguen la escala de Windows y se corrigen acá.
$App.FontScale = 1.0
if ($captureDir -and (Get-ArgValue '--escala')) { $wanted = [double]::Parse((Get-ArgValue '--escala'), [Globalization.CultureInfo]::InvariantCulture); $App.FontScale = $wanted / $App.Scale; $App.Scale = $wanted }
# Encima de la escala de Windows va el tamaño propio (Get-TextZoom). Acá se calcula con la ventana como la dejaste, para armarla ya bien;
# si después cambia de tamaño o de resolución, la reacomoda Set-UiZoom.
$App.ScreenScale = $App.Scale; $App.FontBase = $App.FontScale; $App.Zoom = 1.0
if (-not $captureDir) {
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea; $last = (Get-Settings).Ventana
    $size = if ($last -is [hashtable] -and $last.Maximizada) { $area.Size } elseif ($last -is [hashtable] -and $last.Ancho -and $last.Alto) { New-Object Drawing.Size([int]$last.Ancho, [int]$last.Alto) } else { [UiZoom]::Usual($area.Size, [single]$App.ScreenScale) }
    $App.Zoom = Get-TextZoom (Get-Settings).Letra ($size.Width / $App.ScreenScale) ($size.Height / $App.ScreenScale) ($area.Height / $App.ScreenScale)
    $App.Scale = $App.ScreenScale * $App.Zoom; $App.FontScale = $App.FontBase * $App.Zoom
}
function S([double]$value) { [int][Math]::Round($value * $App.Scale) }
function Pad([double]$l, [double]$t = $l, [double]$r = $l, [double]$b = $t) { New-Object Windows.Forms.Padding((S $l), (S $t), (S $r), (S $b)) }

function C([string]$hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
$Palettes = @{
    Light = @{
        Background = C '#F3F5F4'; Sidebar = C '#EAEFED'; Surface = C '#FFFFFF'; Border = C '#DDE4E2'
        Ink = C '#1B2623'; Muted = C '#5E6B67'; Accent = C '#0A776D'; OnAccent = C '#FFFFFF'
        Hover = C '#E2E9E8'; Selected = C '#D8ECE9'; Track = C '#E3E9E7'; Warn = C '#B25E09'; Danger = C '#C42B1C'
    }
    Dark = @{
        Background = C '#11171A'; Sidebar = C '#161E22'; Surface = C '#1B2428'; Border = C '#2C383D'
        Ink = C '#E8EEEF'; Muted = C '#A1B0B4'; Accent = C '#2FDCC4'; OnAccent = C '#04231F'
        Hover = C '#253136'; Selected = C '#143A3B'; Track = C '#2A363B'; Warn = C '#F0A04B'; Danger = C '#FF8A80'
    }
}

# Cada pieza de la página Rendimiento tiene su color, siempre el mismo. Se distinguen entre vecinos también con daltonismo.
$perfHues = @{
    Light = @{ cpu = C '#0A8F82'; ram = C '#7A4FD8'; gpu = C '#D6409F'; disco = C '#B36B00'; red = C '#2478D0'; vent = C '#5C8A14' }
    Dark = @{ cpu = C '#14A896'; ram = C '#8F6BEB'; gpu = C '#D9519F'; disco = C '#C27F1A'; red = C '#3987E5'; vent = C '#74A82E' }
}

function New-AppFont([string[]]$families, [single]$size, [string]$style = 'Regular') {
    $size = [single]($size * $App.FontScale)
    foreach ($family in $families) {
        $font = New-Object Drawing.Font($family, $size, [Drawing.FontStyle]$style)
        if ($font.Name -eq $family) { return $font }
        $font.Dispose()
    }
    New-Object Drawing.Font('Segoe UI', $size, [Drawing.FontStyle]$style)
}
function New-FontSet { @{
    Body = New-AppFont 'Segoe UI Variable Text', 'Segoe UI' 10
    Strong = New-AppFont 'Segoe UI Variable Text Semibold', 'Segoe UI Semibold' 10
    List = New-AppFont 'Segoe UI Variable Text', 'Segoe UI' 10.5
    Small = New-AppFont 'Segoe UI Variable Small', 'Segoe UI' 9
    Section = New-AppFont 'Segoe UI Variable Text Semibold', 'Segoe UI Semibold' 11.5
    Title = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 21
    Value = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 19
    Hero = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 27
    Brand = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 13
    Icon = New-AppFont 'Segoe Fluent Icons', 'Segoe MDL2 Assets' 11
    IconBig = New-AppFont 'Segoe Fluent Icons', 'Segoe MDL2 Assets' 20
} }
$Fonts = New-FontSet
function Glyph([int]$code) { [string][char]$code }
$G = @{
    Tools = Glyph 0xE90F; Home = Glyph 0xE80F; Search = Glyph 0xE721; Clean = Glyph 0xE74D; Idea = Glyph 0xE82F; Disk = Glyph 0xEDA2; Shield = Glyph 0xEA18
    Settings = Glyph 0xE713; Refresh = Glyph 0xE72C; Folder = Glyph 0xE8B7; Undo = Glyph 0xE7A7; Moon = Glyph 0xE708
    Sun = Glyph 0xE706; Up = Glyph 0xE74A; Check = Glyph 0xE73E; Close = Glyph 0xE711; Add = Glyph 0xE710
    Remove = Glyph 0xE738; Bolt = Glyph 0xE945; Info = Glyph 0xE946; Warning = Glyph 0xE7BA; Recycle = Glyph 0xE74D
    Robot = Glyph 0xE99A; Document = Glyph 0xE8A5; Move = Glyph 0xE8DE; Chart = Glyph 0xE9D2; Save = Glyph 0xE74E
    ViewList = Glyph 0xE8FD; ViewGrid = Glyph 0xE80A; ViewIcons = Glyph 0xF0E2; Store = Glyph 0xE719
    Apps = Glyph 0xE71D; Power = Glyph 0xE7E8; Photo = Glyph 0xE91B; Compare = Glyph 0xE89A; History = Glyph 0xE81C; Gauge = Glyph 0xEC4A; Download = Glyph 0xE896; Game = Glyph 0xE7FC; Pulse = Glyph 0xE9D9; Chat = Glyph 0xE8BD; Send = Glyph 0xE724
    Cpu = Glyph 0xEEA1; Ram = Glyph 0xEEA0; Screen = Glyph 0xE7F4; Net = Glyph 0xE774; Down = Glyph 0xE74B
}

function Get-SystemDark {
    try {
        $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
        return ((Get-ItemProperty -LiteralPath $key -ErrorAction Stop).AppsUseLightTheme -eq 0)
    } catch { return $false }
}

# ---------------------------------------------------------------- Fábrica de controles

function New-Label([string]$text, $font, [string]$role = '', [bool]$auto = $true) {
    $label = New-Object TextLabel
    $label.AutoSize = $auto
    $label.Font = if ($font) { $font } else { $Fonts.Body }
    $label.Text = $text
    $label.Tag = $role
    $label.UseMnemonic = $false
    $label.BackColor = [Drawing.Color]::Transparent
    return $label
}

function New-Button([string]$text, [string]$glyph = '', [bool]$accent = $false, [bool]$action = $true) {
    $button = New-Object ModernButton
    $button.Font = if ($accent) { $Fonts.Strong } else { $Fonts.Body }
    $button.GlyphFont = $Fonts.Icon
    $button.Glyph = $glyph
    $button.Accent = $accent
    $button.Radius = S 8
    $button.Padding = Pad 14 7
    $button.Margin = Pad 8 0 0 0
    $button.Text = $text
    $button.Size = $button.GetPreferredSize([Drawing.Size]::Empty)
    if ($action) { $App.Actions.Add($button) }
    return $button
}

function New-Card([double]$padding = 20, [string]$role = '') {
    $card = New-Object CardPanel
    $card.Radius = S 13
    $card.Padding = Pad $padding
    $card.Tag = $role
    return $card
}

function New-Box([string]$dock = 'Top', [double]$height = 0, [string]$role = '') {
    $panel = New-Object Windows.Forms.Panel
    $panel.Dock = $dock
    if ($height) { $panel.Height = S $height }
    $panel.Tag = $role
    return $panel
}

function New-Flow([string]$dock = 'Right') {
    $flow = New-Object Windows.Forms.FlowLayoutPanel
    $flow.Dock = $dock
    $flow.AutoSize = $true
    $flow.AutoSizeMode = 'GrowAndShrink'
    $flow.WrapContents = $false
    $flow.Margin = Pad 0
    return $flow
}

# Agrega controles acoplados en orden visual: arriba (de arriba hacia abajo), abajo (de abajo hacia arriba) y el de relleno al final.
# Muestra u oculta un bloque acoplado sin que cambie de lugar: al aparecer por primera vez, Windows Forms lo reordena.
function Set-Shown($control, [bool]$visible) {
    $siblings = $control.Parent.Controls
    $order = @($siblings)
    $control.Visible = $visible
    for ($i = 0; $i -lt $order.Count; $i++) { if ($siblings.GetChildIndex($order[$i]) -ne $i) { $siblings.SetChildIndex($order[$i], $i) } }
}

function Add-Stack($parent, [object[]]$controls) {
    foreach ($control in $controls) { $parent.Controls.Add($control); $control.BringToFront() }
}

function New-List([object[]]$columns, [int]$fill, [bool]$checks = $false, [string]$type = 'ModernList') {
    $list = New-Object $type
    $list.Dock = 'Fill'
    $list.CheckBoxes = $checks
    $list.Font = $Fonts.Body
    $list.SmallFont = $Fonts.Small; $list.GlyphFont = $Fonts.IconBig; $list.Zoom = $App.Scale
    $list.ShowItemToolTips = $true
    foreach ($column in $columns) {
        $header = $list.Columns.Add($column[0], (S $column[1]))
        if ($column.Count -gt 2 -and $column[2]) { $header.TextAlign = 'Right' }
    }
    $list.FillColumn = $fill
    $rows = New-Object Windows.Forms.ImageList
    $rows.ImageSize = New-Object Drawing.Size(1, (S 30))
    $list.SmallImageList = $rows
    return $list
}

function New-Check([string]$text, [double]$x = 0, [double]$y = 0) {
    $check = New-Object ModernCheck
    $check.UseMnemonic = $false; $check.Font = $Fonts.Body
    $check.Text = $text; $check.AutoSize = $true
    $check.Location = New-Object Drawing.Point((S $x), (S $y))
    return $check
}

function New-Combo([double]$width) {
    $combo = New-Object ModernCombo
    $combo.Font = $Fonts.Body
    $combo.ItemHeight = S 24
    $combo.Width = S $width
    return $combo
}

# Marco redondeado para una caja de texto o una lista.
function New-Field($inner, [double]$horizontal = 10, [double]$vertical = 8) {
    $field = New-Object CardPanel
    $field.Radius = S 6; $field.Tag = 'field'; $field.Padding = Pad $horizontal $vertical
    $inner.BorderStyle = 'None'; $inner.Dock = 'Fill'
    $field.Controls.Add($inner)
    return $field
}

# Contenido de un aviso o una tarjeta baja: ícono, título, texto y botones. El texto se acomoda al lugar que dejan los botones.
function Set-Banner($card, [string]$glyph, $title, $text, $flow) {
    $card.Padding = Pad 18 10 16 10
    $icon = New-Label $glyph $Fonts.IconBig 'accent' $false
    $icon.Dock = 'Left'; $icon.Width = S 44; $icon.TextAlign = 'MiddleLeft'
    $side = New-Box 'Right'
    $flow.Dock = 'None'; $flow.Padding = Pad 0
    $side.Controls.Add($flow)
    $side.Width = $flow.PreferredSize.Width + (S 8)
    $side.Add_Resize({ if ("$($this.Dock)" -eq 'Bottom') { return }; $inner = $this.Controls[0]; $inner.Location = New-Object Drawing.Point((S 8), [Math]::Max(0, [int](($this.Height - $inner.Height) / 2))) })
    $flow.Add_SizeChanged({ if ("$($this.Parent.Dock)" -ne 'Bottom') { $this.Parent.Width = $this.Width + (S 8) } })
    $side.Name = 'Botones'
    # Al texto le quedan al menos 340. Si ni con los botones chicos llega a 250, los botones pasan abajo.
    $card.Add_Resize({
        $side = $this.Controls['Botones']; $flow = $side.Controls[0]
        Set-Compact $flow ($this.Width - (S 426))
        $below = $this.Width - (S 86) - $flow.PreferredSize.Width -lt (S 250) -and $this.Width -lt (S 560)
        if ($below) { Set-Compact $flow ($this.Width - (S 86)); $side.Height = $flow.PreferredSize.Height + (S 8) }
        $wanted = if ($below) { 'Bottom' } else { 'Right' }
        if ("$($side.Dock)" -ne $wanted) { $side.Dock = $wanted; if (-not $below) { $side.Width = $flow.Width + (S 8) } }
        if ($below) { $flow.Location = New-Object Drawing.Point((S 40), (S 8)) }
    })
    $body = New-Object Windows.Forms.TableLayoutPanel
    $body.Dock = 'Fill'; $body.ColumnCount = 1
    [void]$body.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    $labels = @(@($title, $text) | Where-Object { $_ })
    # Renglones vacíos arriba y abajo: el texto queda centrado a lo alto.
    $body.RowCount = $labels.Count + 2
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 50)))
    for ($i = 0; $i -lt $labels.Count; $i++) {
        [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
        $labels[$i].AutoSize = $true; $labels[$i].Anchor = 'Left, Right'; $labels[$i].Margin = Pad 0 1 0 1
        $body.Controls.Add($labels[$i], 0, ($i + 1))
    }
    [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 50)))
    # Con poco ancho el texto ocupa más renglones: el cartel crece lo que haga falta.
    $body.Tag = $card.Height
    $body.Add_Layout({
        if (-not $this.Parent -or $this.Width -lt 50) { return }
        $need = $this.Parent.Padding.Vertical
        foreach ($label in $this.Controls) { $need += $(if ($label.Name -eq 'Fino' -and -not $label.AutoSize) { $label.Height } else { $label.GetPreferredSize((New-Object Drawing.Size($this.Width, 0))).Height }) + $label.Margin.Vertical }
        $need = [Math]::Max([int]$this.Tag, $need)
        $side = $this.Parent.Controls['Botones']; if ("$($side.Dock)" -eq 'Bottom') { $need += $side.Height }
        # El cartel de versión nueva llena su lugar: el que cambia de alto es el lugar, y después de acomodar.
        if ("$($this.Parent.Dock)" -eq 'Fill') { Request-UpdateRoom $need }
        elseif ($this.Parent.Height -ne $need) { $this.Parent.Height = $need; Request-PageLayout }
    })
    Add-Stack $card @($side, $icon, $body)
}

# El lugar del cartel de versión nueva crece con su texto. Cambiado en medio del acomodo, se le cortaba el borde.
function Request-UpdateRoom([int]$need) {
    $App.UpdateRoom = $need + (S 18)
    if ($UI.UpdateBox.Height -eq $App.UpdateRoom) { return }
    if (-not $form.IsHandleCreated) { $UI.UpdateBox.Height = $App.UpdateRoom; return }
    [void]$form.BeginInvoke([Action]{ if ($UI.UpdateBox.Height -ne $App.UpdateRoom) { $UI.UpdateBox.Height = $App.UpdateRoom } })
}

# Al cambiar el tamaño de la ventana, un cartel cambia el suyo mientras se acomoda la página (los botones recuperan su texto y el
# texto ocupa otros renglones) y queda montado sobre lo de abajo. Una sola vez, apenas termina: se vuelve a acomodar la página.
function Request-PageLayout {
    if ($App.LayoutPending -or -not $form.IsHandleCreated) { return }
    $App.LayoutPending = $true
    [void]$form.BeginInvoke([Action]{
        $App.LayoutPending = $false
        $page = $UI.Pages[$App.Page]
        if (-not $page) { return }
        foreach ($child in @($page.Controls)) { if ($child.Visible -and $child -is [CardPanel]) { $child.PerformLayout() } }
        $page.PerformLayout()
    })
}

# El globito de un renglón: cada parte se traduce sola, porque lo guardado puede estar en el otro idioma.
function Join-Tip($parts, [string]$between = "`n") { @($parts | Where-Object { $_ } | ForEach-Object { [Idioma]::T([string]$_) }) -join $between }

# Si los botones de una barra no entran, los secundarios quedan solo con su ícono (y el texto al pasar el mouse).
# Con $all, si aun así no entran, el principal también.
function Set-Compact($flow, [int]$room, [bool]$all = $false) {
    $buttons = @($flow.Controls | Where-Object { $_ -is [ModernButton] -and $_.Glyph -and -not $_.Accent })
    if (-not $buttons.Count -or $App.Compacting) { return }
    $App.Compacting = $true
    try {
        $wide = 0
        foreach ($control in $flow.Controls) {
            $was = $control -is [ModernButton] -and $control.Compact
            if ($was) { $control.Compact = $false }
            $wide += $control.Width + $control.Margin.Horizontal
            if ($was) { $control.Compact = $true }
        }
        $tight = $wide -gt $room
        foreach ($button in $buttons) {
            if ($button.Compact -ne $tight) { $button.Compact = $tight }
            if (-not $UI.Tips.GetToolTip($button)) { $UI.Tips.SetToolTip($button, $button.Text) }
        }
        if ($all) {
            $wide = 0; $main = @($flow.Controls | Where-Object { $_ -is [ModernButton] -and $_.Glyph -and $_.Accent })
            foreach ($button in $main) { if ($button.Compact) { $button.Compact = $false } }
            foreach ($control in $flow.Controls) { $wide += $control.Width + $control.Margin.Horizontal }
            if ($wide -gt $room) { foreach ($button in $main) { $button.Compact = $true; if (-not $UI.Tips.GetToolTip($button)) { $UI.Tips.SetToolTip($button, $button.Text) } } }
        }
    } finally { $App.Compacting = $false }
}

function Add-Cell($item, [string]$text, $sortKey = $null) {
    $cell = $item.SubItems.Add($text)
    if ($null -ne $sortKey) { $cell.Tag = $sortKey }
    return $cell
}

# La explicación de la página ocupa hasta dos renglones; con más ancho, uno.
function Set-SubtitleRoom($sub) {
    if (-not $sub.Parent -or $sub.Width -lt 50) { return }
    $need = [Windows.Forms.TextRenderer]::MeasureText($sub.Text, $sub.Font, (New-Object Drawing.Size($sub.Width, 0)), [Windows.Forms.TextFormatFlags]'WordBreak, NoPrefix').Height
    # La etiqueta necesita unos píxeles más que esa medida para no cortar el renglón.
    if ($sub.PreferredWidth -gt $sub.Width) { $need = [Math]::Max($need, 2 * $sub.Font.Height) }
    $tall = [Math]::Max((S 24), [Math]::Min(2 * $sub.Font.Height + 2, $need + 2))
    if ($sub.Height -ne $tall) { $sub.Height = $tall; $sub.Parent.Height = (S 68) + $tall }
}

function New-PageHeader([string]$title, [string]$subtitle) {
    $header = New-Box 'Top' 92
    $row = New-Box 'Top' 52
    $actions = New-Flow 'Right'
    $actions.Padding = Pad 0 6 0 0
    $text = New-Box 'Fill'
    $titleLabel = New-Label $title $Fonts.Title
    $titleLabel.Location = New-Object Drawing.Point((S 50), 0)
    $tile = New-Object HeaderTile
    $tile.Font = $Fonts.IconBig; $tile.SetBounds(0, (S 1), (S 42), (S 42))
    if ($UI.Nav[$title]) { $tile.Glyph = $UI.Nav[$title].Glyph; $tile.Hue = $UI.Nav[$title].Hue }
    $text.Controls.AddRange(@($tile, $titleLabel))
    Add-Stack $row @($actions, $text)
    $sub = New-Label $subtitle $Fonts.Body 'muted' $false
    $sub.Dock = 'Top'; $sub.Height = S 24
    $sub.TextAlign = 'TopLeft'
    $sub.AutoEllipsis = $true
    $sub.Add_TextChanged({ if ($UI.Tips) { $UI.Tips.SetToolTip($this, $this.Text) }; Set-SubtitleRoom $this })
    # Si aparece la barra de desplazamiento, queda menos ancho: se vuelve a medir después de acomodar.
    $sub.Add_SizeChanged({
        if ($App.SubWide[$this] -eq $this.Width) { return }
        $App.SubWide[$this] = $this.Width
        if ($form.IsHandleCreated) { [void]$form.BeginInvoke([Action]{ if ($UI.Headers[$App.Page]) { Set-SubtitleRoom $UI.Headers[$App.Page].Subtitle } }) }
    })
    Add-Stack $header @($row, $sub)
    $row.Name = $title
    $row.Add_Resize({
        $flow = $this.Controls | Where-Object { $_ -is [Windows.Forms.FlowLayoutPanel] } | Select-Object -First 1
        # En una ventana angosta el ícono deja su lugar a los botones.
        $mark = $UI.Headers[$this.Name]; $room = $this.Width - [Windows.Forms.TextRenderer]::MeasureText([Idioma]::T($this.Name), $Fonts.Title).Width - (S 12)
        $big = $mark -and $this.Width -ge (S 600)
        Set-Compact $flow $(if ($big) { $room - (S 52) } else { $room }) $true
        if ($big -and $flow.GetPreferredSize([Drawing.Size]::Empty).Width -gt $room - (S 52)) { $big = $false; Set-Compact $flow $room $true }
        if ($mark) { $mark.Tile.Visible = $big; $mark.Title.Left = if ($big) { S 50 } else { S -2 } }
    })
    $UI.Headers[$title] = @{ Panel = $header; Actions = $actions; Subtitle = $sub; Title = $titleLabel; Tile = $tile }
    return $UI.Headers[$title]
}

# Abre el asistente con la pregunta de esa página.
# Lo que Gemini aconsejó solo, arriba de la página. Se oculta hasta que hay algo para mostrar.
function New-GeminiCard([string]$page) {
    $card = New-Card 16 'accent'
    $card.Dock = 'Top'; $card.Height = S 96; $card.Visible = $false
    $gap = New-Box 'Top' 10; $gap.Visible = $false
    $title = New-Label '' $Fonts.Strong
    $text = New-Label '' $Fonts.Body 'muted'
    $flow = New-Flow 'Right'
    $hide = New-Button 'Ocultar' '' $false $false
    $hide.Name = $page; $hide.Add_Click({ Hide-GeminiCard $this.Name })
    $chat = New-Button 'Seguir en el chat' $G.Chat $false $false
    $chat.Name = $page; $chat.Add_Click({ Show-Page 'Asistente' })
    $plan = New-Button 'Ver el plan' $G.Check $true
    $plan.Name = $page; $plan.Add_Click({ Show-GeminiPlan $this.Name })
    $flow.Controls.AddRange(@($hide, $chat, $plan))
    # En Optimizar la lista va primero: una franja de un renglón, que se agranda al tocarla.
    $thin = $page -eq 'Optimizar'
    if ($thin) { $card.Height = S 46; $hide.Text = ''; $hide.Glyph = $G.Close; $hide.Padding = Pad 6 7; $hide.Size = $hide.GetPreferredSize([Drawing.Size]::Empty); $UI.Tips.SetToolTip($hide, [Idioma]::T('Ocultar')) }
    Set-Banner $card $G.Chat $(if ($thin) { $null } else { $title }) $text $flow
    if ($thin) {
        $card.Padding = Pad 14 4 10 4; $text.Font = $Fonts.Small; $text.Name = 'Fino'; $text.AutoSize = $false; $text.AutoEllipsis = $true; $text.Height = S 20; $text.Cursor = [Windows.Forms.Cursors]::Hand
        $UI.Tips.SetToolTip($text, [Idioma]::T('Tocá para leerlo entero'))
        $text.Add_Click({ $this.AutoSize = -not $this.AutoSize; if (-not $this.AutoSize) { $this.Height = S 20 }; $this.Parent.PerformLayout(); Request-PageLayout })
    }
    $UI.Gemini[$page] = @{ Card = $card; Gap = $gap; Title = $title; Text = $text; Plan = $plan; Chat = $chat; Flow = $flow }
    return $card, $gap
}

function New-AskButton([string]$name) {
    $button = New-Button 'Gemini' $G.Chat $false $false
    $button.Name = $name; $button.AccessibleName = 'Preguntale a Gemini'
    $button.Add_Click({ Start-PageQuestion $this.Name })
    return $button
}

# ---------------------------------------------------------------- Colores

function Set-Colors($control) {
    if ($control -is [SlimScroll] -or $control -is [Dissolve]) { return }
    $p = $App.P
    $role = if ($control.Tag -is [string]) { $control.Tag } else { '' }
    $parentBack = if ($control.Parent) { $control.Parent.BackColor } else { $p.Background }
    if ($control -is [CardPanel]) {
        $control.BackColor = $p.Surface
        $control.BorderColor = if ($role -eq 'accent') { $p.Accent } else { $p.Border }
        $control.HoverBorder = if ($role -eq 'tocable') { $p.Accent } else { [Drawing.Color]::Empty }
        if ($role -eq 'field') { $control.BackColor = $p.Background }
    } elseif ($control -is [NavButton]) {
        $control.BackColor = $p.Sidebar; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent; $control.OnAccentColor = $p.OnAccent
        $control.HoverColor = $p.Hover; $control.SelectedColor = $p.Selected; $control.MutedColor = $p.Muted
    } elseif ($control -is [ModernButton]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent
        $control.OnAccentColor = $p.OnAccent; $control.SurfaceColor = $p.Surface; $control.HoverColor = $p.Hover
        $control.BorderColor = $p.Border; $control.MutedColor = $p.Muted
        # Sobre el cartel de Juegos, que es oscuro en los dos temas.
        if ($role -eq 'game') {
            $control.AccentColor = [GameHero]::Violet; $control.OnAccentColor = [Drawing.Color]::White; $control.ForeColor = [Drawing.Color]::White
            $control.SurfaceColor = [Drawing.Color]::FromArgb(0x24, 0x1A, 0x3D); $control.HoverColor = [Drawing.Color]::FromArgb(0x35, 0x28, 0x58); $control.BorderColor = [GameHero]::Violet
        }
    } elseif ($control -is [GameHero]) {
        $control.BackColor = [GameHero]::Night
    } elseif ($control -is [ModernList]) {
        $control.BackColor = $p.Surface; $control.ForeColor = $p.Ink; $control.HeaderBack = $p.Surface
        $control.HeaderFore = $p.Muted; $control.LineColor = $p.Border; $control.MutedColor = $p.Muted
        $control.HoverColor = $p.Hover; $control.SelectedColor = $p.Selected; $control.AccentColor = $p.Accent
        [WindowAppearance]::SetControlTheme($control.Handle, $App.Dark)
    } elseif ($control -is [ScoreRing]) {
        $control.BackColor = $parentBack; $control.TrackColor = $p.Track; $control.InkColor = $p.Ink
        $control.ForeColor = if ($role -eq 'warn') { $p.Warn } else { $p.Accent }
    } elseif ($control -is [UsageBar]) {
        $control.BackColor = $parentBack; $control.TrackColor = $p.Track
        $control.ForeColor = if ($role -eq 'warn') { $p.Warn } else { $p.Accent }
    } elseif ($control -is [TreeMap]) {
        $control.BackColor = $p.Surface; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent; $control.MutedColor = $p.Muted
        $control.Invalidate()
    } elseif ($control -is [PerfTile] -or $control -is [PerfScene] -or $control -is [PerfFans] -or $control -is [PerfChart] -or $control -is [PerfRows]) {
        $control.BackColor = if ($control -is [PerfTile]) { $p.Surface } else { $parentBack }
        $control.ForeColor = $p.Ink; $control.MutedColor = $p.Muted
        $hues = $(if ($App.Dark) { $perfHues.Dark } else { $perfHues.Light })
        $control.Hue = if ($control -is [PerfTile]) { $hues[$control.Name] } elseif ($control -is [PerfFans]) { $hues.vent } else { $hues[$App.PerfPart] }
        if ($control -is [PerfTile]) { $control.BorderColor = $p.Border } else { $control.TrackColor = $p.Track }
        if ($control -is [PerfChart]) { $control.LineColor = $p.Border }
        if ($control -is [PerfScene] -or $control -is [PerfFans]) { $control.WarnColor = $p.Warn }
        $control.Invalidate()
    } elseif ($control -is [PerfHealth] -or $control -is [FanGuide]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink; $control.MutedColor = $p.Muted
        $control.GoodColor = $p.Accent; $control.WarnColor = $p.Warn; $control.BadColor = $p.Danger; if ($control -is [FanGuide]) { $control.PowerColor = $p.Warn }
        $control.Invalidate()
    } elseif ($control -is [FixBoard]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink; $control.MutedColor = $p.Muted; $control.GoodColor = $p.Accent; $control.WarnColor = $p.Warn; $control.LineColor = $p.Border
        $control.Invalidate()
    } elseif ($control -is [HistoryChart]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent
        $control.MutedColor = $p.Muted; $control.LineColor = $p.Border
    } elseif ($control -is [CleanupProgressBar]) {
        $control.BackColor = $parentBack; $control.TrackColor = $p.Track; $control.ForeColor = $p.Accent
    } elseif ($control -is [Windows.Forms.LinkLabel]) {
        $control.BackColor = [Drawing.Color]::Transparent
        $control.LinkColor = $p.Accent; $control.ActiveLinkColor = $p.Accent; $control.VisitedLinkColor = $p.Accent
    } elseif ($control -is [Windows.Forms.Label]) {
        $control.BackColor = [Drawing.Color]::Transparent
        $control.ForeColor = switch ($role) { 'muted' { $p.Muted } 'accent' { $p.Accent } 'warn' { $p.Warn } 'danger' { $p.Danger } default { $p.Ink } }
    } elseif ($control -is [ModernCheck]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent
        $control.BorderColor = $p.Border; $control.MutedColor = $p.Muted
        $control.Invalidate()
    } elseif ($control -is [ModernCombo] -or $control -is [ModernNumber]) {
        $control.BackColor = $p.Background; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent
        $control.BorderColor = $p.Border; $control.HoverColor = $p.Hover; $control.MutedColor = $p.Muted
        $control.Invalidate()
        # Su caja de texto toma los colores sola.
        if ($control -is [ModernNumber]) { return }
    } elseif ($control -is [Windows.Forms.RichTextBox]) {
        $control.BackColor = $p.Surface; $control.ForeColor = $p.Ink
        [WindowAppearance]::SetControlTheme($control.Handle, $App.Dark)
    } elseif ($control -is [Windows.Forms.CheckBox]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink
    } elseif ($control -is [Windows.Forms.ComboBox] -or $control -is [Windows.Forms.NumericUpDown] -or
              $control -is [Windows.Forms.TextBox] -or $control -is [Windows.Forms.ListBox]) {
        $control.BackColor = $p.Background; $control.ForeColor = $p.Ink
        if ($control -is [Windows.Forms.ComboBox]) {
            [WindowAppearance]::SetTheme($control.Handle, $(if ($App.Dark) { 'DarkMode_CFD' } else { 'CFD' }))
        } else {
            [WindowAppearance]::SetControlTheme($control.Handle, $App.Dark)
        }
    } elseif ($control -is [Windows.Forms.PictureBox]) {
        $control.BackColor = [Drawing.Color]::Transparent
    } elseif ($control -is [Windows.Forms.Panel] -or $control -is [Windows.Forms.FlowLayoutPanel] -or $control -is [Windows.Forms.TableLayoutPanel]) {
        $control.BackColor = switch ($role) { 'sidebar' { $p.Sidebar } 'page' { $p.Background } default { $parentBack } }
        if ($control.AutoScroll) { [WindowAppearance]::SetTheme($control.Handle, $(if ($App.Dark) { 'DarkMode_Explorer' } else { 'Explorer' })) }
    }
    if ($control -is [ModernList] -or $control -is [Windows.Forms.RichTextBox] -or ($control -is [Windows.Forms.Panel] -and $control.AutoScroll)) { [SlimScroll]::Attach($control, $p.Muted) }
    # Copia de la lista: la barra de un hijo se agrega mientras se recorre.
    foreach ($child in @($control.Controls)) { Set-Colors $child }
}

function Set-MenuColors($menu) {
    $p = $App.P
    $menu.BackColor = $p.Surface
    $menu.ForeColor = $p.Ink
    $menu.ShowImageMargin = $false
    foreach ($item in $menu.Items) { $item.BackColor = $p.Surface; $item.ForeColor = $p.Ink }
}

function Set-Theme([bool]$dark) {
    $old = [Dissolve]::Take($form)
    try { Switch-Theme $dark } finally { if ($old) { $old.Go() } }
}

function Switch-Theme([bool]$dark) {
    $App.Dark = $dark
    $App.P = if ($dark) { $Palettes.Dark } else { $Palettes.Light }
    $form.SuspendLayout()
    $form.BackColor = $App.P.Background
    Set-Colors $form
    foreach ($menu in $App.Menus) { Set-MenuColors $menu }
    $UI.ThemeButton.Glyph = if ($dark) { $G.Sun } else { $G.Moon }
    $UI.ThemeButton.Text = if ($dark) { 'Tema claro' } else { 'Tema oscuro' }
    $form.ResumeLayout()
    Show-Chat
    if ($form.IsHandleCreated) { [WindowAppearance]::SetDarkTitleBar($form.Handle, $dark) }
    if ($App.Loaded) { Update-Views }
    $form.Invalidate($true)
}

# ---------------------------------------------------------------- Diálogos

# Lo que entra en la pantalla, sin contar la barra de tareas. En una notebook de 768 de alto, o con Windows al 200 %, un diálogo largo
# no entra: primero se achica la lista, que ya se desplaza sola, y si no alcanza se desplaza el diálogo. Los botones quedan siempre a la vista.
function Set-DialogFit($dialog, $body, $buttons, $extra, [Drawing.Size]$wanted, [Drawing.Size]$area) {
    $dialog.ClientSize = New-Object Drawing.Size((S 300), (S 200))
    $width = [Math]::Min($wanted.Width, $area.Width - ($dialog.Width - $dialog.ClientSize.Width))
    $height = [Math]::Min($wanted.Height, $area.Height - ($dialog.Height - $dialog.ClientSize.Height))
    $wide = $wanted.Width - $width; $tall = $wanted.Height - $height
    if ($extra -is [Windows.Forms.ListView]) {
        if ($wide -gt 0) {
            $extra.Width -= $wide
            $last = @($extra.Columns)[-1]; if ($last) { $last.Width = [Math]::Max((S 80), $last.Width - $wide) }
            $wide = 0
        }
    }
    # La lista, sola o como lo último de un panel (el buscador).
    $list = if ($extra -is [Windows.Forms.ListView]) { $extra } elseif ($extra) { @($extra.Controls | Sort-Object Bottom)[-1] }
    if ($tall -gt 0 -and $list -is [Windows.Forms.ListView]) {
        $less = [Math]::Max(0, [Math]::Min($tall, $list.Height - (S 150)))
        $list.Height -= $less; $tall -= $less
        if ($list -ne $extra) { $extra.Height -= $less }
    }
    if ($wide -gt 0 -or $tall -gt 0) { $body.AutoScrollMargin = New-Object Drawing.Size(0, (S 12)); $body.AutoScroll = $true }
    $dialog.ClientSize = New-Object Drawing.Size($width, $height)
}

function Show-Dialog([string]$title, [string]$text, [string]$okText = 'Aceptar', [string]$cancelText = '', [bool]$danger = $false, $extra = $null, [double]$width = 468) {
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'NitroSweep'
    $dialog.AutoScaleMode = 'None'
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.MaximizeBox = $false; $dialog.MinimizeBox = $false; $dialog.ShowInTaskbar = $false
    $dialog.StartPosition = if ($form.Visible) { 'CenterParent' } else { 'CenterScreen' }
    $dialog.Font = $Fonts.Body
    if ($form.Icon) { $dialog.Icon = $form.Icon }
    $body = New-Box 'Fill' 0 ''
    $body.Padding = Pad 24 20 24 12
    $heading = New-Label $title $Fonts.Section
    $heading.Location = New-Object Drawing.Point((S 24), (S 20))
    $message = New-Label $text $Fonts.Body
    $message.MaximumSize = New-Object Drawing.Size((S ($width - 48)), 0)
    $message.Location = New-Object Drawing.Point((S 24), (S 54))
    $body.Controls.Add($heading); $body.Controls.Add($message)
    $bottom = $message
    if ($extra) {
        $extra.Location = New-Object Drawing.Point((S 24), ($message.Bottom + (S 16)))
        $body.Controls.Add($extra)
        $bottom = $extra
    }
    $buttons = New-Object Windows.Forms.FlowLayoutPanel
    $buttons.Dock = 'Bottom'; $buttons.FlowDirection = 'RightToLeft'; $buttons.Height = S 64; $buttons.Padding = Pad 16 14 16 14
    $buttons.Tag = 'page'
    $ok = New-Button $okText '' $true $false
    $ok.DialogResult = 'OK'
    $buttons.Controls.Add($ok)
    $dialog.AcceptButton = $ok
    if ($cancelText) {
        $cancel = New-Button $cancelText '' $false $false
        $cancel.DialogResult = 'Cancel'
        $buttons.Controls.Add($cancel)
        $dialog.CancelButton = $cancel
    }
    Add-Stack $dialog @($buttons, $body)
    $dialog.BackColor = $App.P.Surface
    Set-DialogFit $dialog $body $buttons $extra (New-Object Drawing.Size((S $width), ($bottom.Bottom + (S 28) + $buttons.Height))) ([Windows.Forms.Screen]::FromControl($form).WorkingArea.Size)
    Set-Colors $dialog
    if ($danger) { $ok.AccentColor = $App.P.Danger; $ok.OnAccentColor = [Drawing.Color]::White }
    $dialog.Add_Shown({
        [WindowAppearance]::SetDarkTitleBar($this.Handle, $App.Dark)
        # La lista recrea su ventana al mostrarse y pierde el tema de las barras.
        if ($App.Leftovers) { Set-Colors $App.Leftovers }
    })
    [Flourish]::Rise($dialog)
    $result = if ($form.Visible) { $dialog.ShowDialog($form) } else { $dialog.ShowDialog() }
    # Al destruir el diálogo la lista se vacía: lo marcado se anota antes.
    if ($App.Leftovers) { $App.LeftoverChoice = @($App.Leftovers.CheckedItems | ForEach-Object { $_.Tag }); $App.Leftovers = $null }
    $dialog.Dispose()
    return ($result -eq 'OK')
}

function Show-Error([string]$text) { [void](Show-Dialog 'Algo salió mal' $text 'Entendido') }

# ---------------------------------------------------------------- Trabajo en segundo plano

function Start-Work([string]$text, [string]$work, $inputData, [scriptblock]$done, $early = $null) {
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return $false }
    # Con la ventana cerrada el trabajo corre en modo de fondo.
    $App.Job = if ($early) { $early } else { New-WorkJob $text $work $inputData (-not $form.Visible -and -not $App.Opening) }
    $App.Job.Done = $done
    $App.ProgressTotal = -1
    Set-Busy $true
    Set-Status $text
    $UI.JobTimer.Start()
    return $true
}

function Complete-Work {
    $job = $App.Job
    if (-not $job) { $UI.JobTimer.Stop(); return }
    $p = $job.Progress
    if (-not $job.Handle.IsCompleted) {
        $total = [int]$p.Total
        if ($total -ne $App.ProgressTotal) { $UI.Progress.Begin($total); $App.ProgressTotal = $total }
        if ($total -gt 0) { $UI.Progress.Advance([int]$p.Hecho) }
        if ($UI.StatusText.Text -ne $p.Texto) { Set-Status $p.Texto }
        return
    }
    $UI.JobTimer.Stop()
    $result = @(); $failure = $null
    try { $result = @($job.Shell.EndInvoke($job.Handle) | ForEach-Object { $_ }) }
    catch {
        $failure = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
        Write-ErrorLog "trabajo «$($p.Texto)»" $_.Exception $appVersion
    }
    $job.Shell.Dispose(); $job.Runspace.Dispose()
    $App.Job = $null
    Set-Busy $false
    Set-Status ''
    if ($failure) { Complete-Opening; Show-Error $failure }
    else {
        try { & $job.Done $result } catch { Write-ErrorLog "trabajo «$($p.Texto)», al terminar" $_ $appVersion; Complete-Opening; Show-Error $_.Exception.Message }
    }
    Complete-Opening
    if ($App.ExitAfterJob -and -not $App.Job) { Exit-App; return }
    if ($App.PendingScan -and -not $App.Job) { $folder = $App.PendingScan; $App.PendingScan = $null; Start-DiskScan $folder }
    if ($App.RefreshAfter -and -not $App.Job) { $App.RefreshAfter = $false; if (-not $App.Loaded) { Start-Refresh } }
    if ($App.PendingUpdate -and -not $App.Job) { Install-Update $false; if ($App.Exiting) { return } }
    Request-Trim
}

# Cada tarea carga el motor aparte: al terminar se devuelve esa memoria, también con la ventana abierta. Espero unos segundos para no cortar
# avisos ni animaciones. Lo que PowerShell ya interpretó se guarda a propósito: vaciarlo hacía leer el motor de nuevo en cada tarea y no ahorraba.
function Request-Trim {
    $UI.TrimTimer.Stop()
    $UI.TrimTimer.Start()
}

function Set-Busy([bool]$busy) {
    foreach ($button in $App.Actions) { $button.Enabled = -not $busy }
    if (-not $busy) { Update-AppButtons }
    $UI.Progress.Visible = $busy
    if ($busy) { $UI.Progress.Begin(0) } else { $UI.Progress.End() }
    $form.Cursor = if ($busy) { [Windows.Forms.Cursors]::AppStarting } else { [Windows.Forms.Cursors]::Default }
}

function Set-Status([string]$text, [string]$role = '') {
    $changed = $UI.StatusText.Text -ne $text
    $UI.StatusText.Text = $text
    $UI.StatusText.Tag = if ($role) { $role } else { 'muted' }
    $color = switch ($role) { 'accent' { $App.P.Accent } 'warn' { $App.P.Warn } default { $App.P.Muted } }
    # Un resultado o un aviso nuevo se enciende, para que se note; el progreso de siempre cambia directo.
    if ($changed -and $role) { [Flourish]::Light($UI.StatusText, $color) } else { $UI.StatusText.ForeColor = $color }
}

# ---------------------------------------------------------------- Utilidades

function Get-TagPaths($tag) {
    if ($null -eq $tag) { return @() }
    if ($tag.Entrada) { return @($tag.Entrada.Rutas) }
    if ($tag.Rutas) { return @($tag.Rutas) }
    if ($tag.Elementos) { return @($tag.Elementos | ForEach-Object { if ($_.Guardado) { $_.Guardado } else { $_.Original } }) }
    if ($tag.Path) { return @($tag.Path) }
    return @()
}

# Acorta una ruta por adelante: lo que distingue a dos carpetas casi siempre está al final.
function Format-ShortPath([string]$path, $font, [int]$width) {
    $text = $path
    while ([Windows.Forms.TextRenderer]::MeasureText($text, $font).Width -gt $width) {
        $cut = $text.IndexOf('\', 2)
        if ($cut -lt 0) { break }
        $text = '…' + $text.Substring($cut)
    }
    return $text
}

function Open-Location([string]$path) {
    if (-not $path) { return }
    if ([IO.File]::Exists($path) -or [IO.Directory]::Exists($path)) {
        Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $path)
    } else {
        $parent = [IO.Path]::GetDirectoryName($path)
        if ($parent -and [IO.Directory]::Exists($parent)) { Start-Process explorer.exe -ArgumentList ('"{0}"' -f $parent) }
    }
}

function Get-ListTags($list, [bool]$checkedOnly = $true) {
    $items = if ($checkedOnly -and $list.CheckBoxes) { $list.CheckedItems } else { $list.SelectedItems }
    return @(foreach ($item in $items) { $item.Tag })
}

function Update-Setting([string]$name, $value) {
    $settings = Get-Settings
    $settings[$name] = $value
    Save-Settings $settings
}

function Set-StartWithWindows([bool]$on) {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    try {
        # Una cuenta nueva de Windows puede no tener esta clave todavía.
        if ($on -and -not (Test-Path -LiteralPath $key)) { [void](New-Item -Path $key -Force) }
        if ($on -and $launcherPath) { Set-ItemProperty -LiteralPath $key -Name 'LimpiadorIA' -Value ('"{0}" --bandeja' -f $launcherPath) }
        elseif (-not $on) { Remove-ItemProperty -LiteralPath $key -Name 'LimpiadorIA' -ErrorAction Stop }
    } catch { }
}

function Format-AutoSummary($summary) {
    $total = [long]$summary.Caches + [long]$summary.Papelera + [long]$summary.Cuarentena
    $parts = @()
    if ($summary.Caches) { $parts += "$(Format-Size $summary.Caches) de cachés" }
    if ($summary.Papelera) { $parts += "$(Format-Size $summary.Papelera) de la Papelera" }
    if ($summary.Cuarentena) { $parts += "$(Format-Size $summary.Cuarentena) a la cuarentena" }
    $text = if ($total -gt 0) { "Liberé $(Format-Size $total): $($parts -join ', ')." } else { 'No había nada para limpiar.' }
    $skipped = @($summary.Omitidas).Count
    if ($skipped) { $text += " Omití $skipped $(if ($skipped -eq 1) { 'app abierta' } else { 'apps abiertas' })." }
    if ($summary.Pendientes) { $text += ' Lo que quedó lo limpio solo cuando cierres esos programas o dejes la PC libre.' }
    $left = @($summary.Dejadas).Count
    if ($left -eq 1) { $text += ' Dejé una caché que se llena enseguida: vaciarla solo hace más lento al programa.' }
    elseif ($left) { $text += " Dejé $left cachés que se llenan enseguida: vaciarlas solo hace más lentos a los programas." }
    if ($summary.Vencidos) { $text += " Borré $($summary.Vencidos) elementos vencidos de la cuarentena." }
    return $text
}

# Icon.ToBitmap de .NET Framework no entiende las imágenes PNG dentro del .ico: se leen a mano.
function Get-IconImage($icon, [int]$size) {
    try {
        $stream = New-Object IO.MemoryStream
        $icon.Save($stream)
        $bytes = $stream.ToArray()
        $count = [BitConverter]::ToUInt16($bytes, 4)
        $best = -1; $bestSize = [int]::MaxValue
        for ($i = 0; $i -lt $count; $i++) {
            $width = [int]$bytes[6 + 16 * $i]; if ($width -eq 0) { $width = 256 }
            if ($width -ge $size -and $width -lt $bestSize) { $best = $i; $bestSize = $width }
        }
        if ($best -ge 0) {
            $length = [BitConverter]::ToInt32($bytes, 6 + 16 * $best + 8)
            $offset = [BitConverter]::ToInt32($bytes, 6 + 16 * $best + 12)
            if ($bytes[$offset] -eq 0x89 -and $bytes[$offset + 1] -eq 0x50) {
                return [Drawing.Image]::FromStream((New-Object IO.MemoryStream($bytes, $offset, $length)))
            }
        }
    } catch { }
    return (New-Object Drawing.Icon($icon, $size, $size)).ToBitmap()
}

[Splash]::Report(0.45, '')
# ---------------------------------------------------------------- Ventana

$form = New-Object Windows.Forms.Form
$form.Text = 'NitroSweep PC Optimizer'
$form.AutoScaleMode = 'None'
$form.Font = $Fonts.Body
# Entra en media pantalla de un monitor común: el menú se pliega y las tarjetas se reacomodan (Update-Rail y Update-Shape).
$form.MinimumSize = New-Object Drawing.Size([int](640 * $App.ScreenScale), [int](520 * $App.ScreenScale))
$form.KeyPreview = $true
if ($launcherIcon) { $form.Icon = $launcherIcon }
$App.HadSettings = [IO.File]::Exists($settingsFile)
$startSettings = Get-Settings
# La ventana se abre donde la dejaste, con el mismo tamaño. Si esa pantalla ya no está o el título no se vería, va centrada en la principal.
function Get-WindowPlace($saved, $areas, $least, $usual) {
    $size = $usual; $area = $areas[0]; $at = $null
    if ($saved -is [hashtable] -and $saved.Ancho -and $saved.Alto) {
        $size = New-Object Drawing.Size([int]$saved.Ancho, [int]$saved.Alto)
        if ($null -ne $saved.X -and $null -ne $saved.Y) {
            $title = New-Object Drawing.Rectangle([int]$saved.X, [int]$saved.Y, $size.Width, 30)
            foreach ($one in $areas) {
                $seen = [Drawing.Rectangle]::Intersect($title, $one)
                if ($seen.Width -ge 160 -and $seen.Height -ge 20) { $area = $one; $at = $title.Location; break }
            }
        }
    }
    $size = New-Object Drawing.Size([Math]::Min($area.Width, [Math]::Max($least.Width, $size.Width)), [Math]::Min($area.Height, [Math]::Max($least.Height, $size.Height)))
    if (-not $at) { $at = New-Object Drawing.Point(($area.X + [int](($area.Width - $size.Width) / 2)), ($area.Y + [int](($area.Height - $size.Height) / 2))) }
    return New-Object Drawing.Rectangle($at, $size)
}
function Get-ScreenAreas { @([Windows.Forms.Screen]::PrimaryScreen.WorkingArea) + @([Windows.Forms.Screen]::AllScreens | Where-Object { -not $_.Primary } | ForEach-Object { $_.WorkingArea }) }
$form.StartPosition = 'Manual'
$form.Bounds = Get-WindowPlace $startSettings.Ventana (Get-ScreenAreas) $form.MinimumSize ([UiZoom]::Usual([Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Size, [single]$App.ScreenScale))
if ($startSettings.Ventana -is [hashtable] -and $startSettings.Ventana.Maximizada) { $form.WindowState = 'Maximized' }

$UI = @{}
$UI.Gemini = @{}; $UI.Headers = @{}
$App.Shaped = @{}; $App.CardRows = @{}; $App.PageLeast = @{}; $App.LabelRoom = @{}; $App.SubWide = @{}; $App.NumberRows = @()
$UI.Tips = New-Object Windows.Forms.ToolTip
$App.Menus = New-Object Collections.Generic.List[object]

# ---- Barra lateral

$sidebar = New-Box 'Left' 0 'sidebar'
$sidebar.Width = S 236
$sidebar.Padding = Pad 10 18 10 14

$brand = New-Box 'Top' 64
$brandIcon = New-Object Windows.Forms.PictureBox
$brandIcon.SizeMode = 'Zoom'
$brandIcon.Size = New-Object Drawing.Size((S 30), (S 30))
$brandIcon.Location = New-Object Drawing.Point((S 12), (S 4))
if ($launcherIcon) { $brandIcon.Image = Get-IconImage $launcherIcon (S 32) }
$brandName = New-Label 'NitroSweep' $Fonts.Brand
$brandName.Location = New-Object Drawing.Point((S 50), (S 2))
$brandVersion = New-Label "PC Optimizer · $appVersion" $Fonts.Small 'muted'
$brandVersion.Location = New-Object Drawing.Point((S 51), (S 30))
$brandFind = New-Button '' $G.Search $false $false
$brandFind.AutoSize = $false; $brandFind.Compact = $true; $brandFind.Size = New-Object Drawing.Size((S 32), (S 32))
$brandFind.Location = New-Object Drawing.Point(((S 213) - $brandFind.Width), (S 6)); $brandFind.AccessibleName = 'Buscar'
$UI.Tips.SetToolTip($brandFind, [Idioma]::T('Buscar (Ctrl+K)'))
$brandFind.Add_Click({ Show-Search })
$brand.Controls.AddRange(@($brandIcon, $brandName, $brandVersion, $brandFind))

$UI.Nav = [ordered]@{}
$navItems = @(
    @('Inicio', $G.Home), @('Asistente', $G.Chat), @('Diagnóstico', $G.Pulse),
    @('Limpieza', $G.Clean, 'Liberar espacio'), @('Sugerencias', $G.Idea), @('Aplicaciones', $G.Apps), @('Disco', $G.Disk), @('Cuarentena', $G.Shield),
    @('Arranque', $G.Power, 'Que ande más rápido'), @('Optimizar', $G.Gauge), @('Juegos', $G.Game), @('Rendimiento', $G.Chart), @('Herramientas', $G.Tools),
    @('Historial', $G.History, 'La app'), @('Ajustes', $G.Settings)
)
# Cada página tiene su color, en el menú y en el título. Los de la misma familia se parecen.
$pageHues = @{
    Inicio = '#14A896'; Asistente = '#8F6BEB'; 'Diagnóstico' = '#D9519F'; Limpieza = '#2BA86A'; Sugerencias = '#D99A1F'; Aplicaciones = '#3987E5'; Disco = '#1FA3C4'; Cuarentena = '#74A82E'
    Arranque = '#E0703A'; Optimizar = '#14A896'; Juegos = '#A855F7'; Rendimiento = '#D9519F'; Herramientas = '#3987E5'; Historial = '#6E86A8'; Ajustes = '#7C8A92'
}
$navControls = @(); $navTitles = @()
foreach ($entry in $navItems) {
    if ($entry.Count -gt 2) {
        $title = New-Label $entry[2] $Fonts.Small 'muted' $false
        $title.Dock = 'Top'; $title.Height = S 30; $title.Padding = Pad 14 0 0 4; $title.TextAlign = 'BottomLeft'
        $navControls += $title; $navTitles += $title
    }
    $nav = New-Object NavButton
    $nav.Text = $entry[0]; $nav.Glyph = $entry[1]; $nav.Name = $entry[0]; $nav.Hue = C $pageHues[$entry[0]]
    $nav.Font = $Fonts.Body; $nav.GlyphFont = $Fonts.Icon
    # Con 29 entran las quince páginas en la ventana más chica, achicando el pie del menú.
    $nav.Dock = 'Top'; $nav.Height = S 29
    $nav.Add_Click({ Show-Page $this.Name })
    $UI.Nav[$entry[0]] = $nav
    if ($UI.Nav.Count -le 9) { $UI.Tips.SetToolTip($nav, "Ctrl+$($UI.Nav.Count)") }
    $navControls += $nav
}

$sideBottom = New-Box 'Bottom' 108
$UI.AutoState = New-Label '' $Fonts.Small 'muted' $false
$UI.AutoState.Dock = 'Top'; $UI.AutoState.Height = S 56; $UI.AutoState.Padding = Pad 12 0 8 0
$UI.ThemeButton = New-Object NavButton; $UI.ThemeButton.Hue = C '#D99A1F'
$UI.ThemeButton.Font = $Fonts.Body; $UI.ThemeButton.GlyphFont = $Fonts.Icon
$UI.ThemeButton.Dock = 'Bottom'; $UI.ThemeButton.Height = S 42
$UI.ThemeButton.Add_Click({
    $dark = -not $App.Dark
    Update-Setting 'TemaOscuro' $dark
    Set-Theme $dark
})
Add-Stack $sideBottom @($UI.AutoState, $UI.ThemeButton)

Add-Stack $sidebar (@($brand, (New-Box 'Top' 10)) + $navControls + @($sideBottom))
# Los títulos se muestran si entran con todas las páginas; en la ventana más chica quedan solo las páginas.
function Get-NavNeeds { (S 74) + $sidebar.Padding.Vertical + (S 108) + (S 29) * $navItems.Count + (S 30) * $navTitles.Count }
$App.NavNeeds = Get-NavNeeds
function Update-NavTitles {
    # En una pantalla baja con la escala alta (1080 al 175 % o más) ni la ventana mínima entra: las páginas se aprietan para que estén todas.
    # Primero se achica el aire de abajo, y recién después las páginas.
    $bare = $sidebar.Height - $sidebar.Padding.Vertical - $brand.Height - (S 10)
    $tight = $bare - (S 108) -lt (S 29) * $UI.Nav.Count
    $sideBottom.Height = if ($App.Rail) { S 46 } elseif ($tight) { S 80 } else { S 108 }; $UI.AutoState.Height = if ($tight) { S 36 } else { S 56 }
    $room = $bare - $sideBottom.Height
    $each = [Math]::Max((S 20), [Math]::Min((S 29), [int][Math]::Floor($room / $UI.Nav.Count)))
    if ($App.NavEach -ne $each) { $App.NavEach = $each; foreach ($nav in $UI.Nav.Values) { $nav.Height = $each } }
    $show = -not $App.Rail -and $sidebar.Height -ge $App.NavNeeds
    if ($App.NavTitles -eq $show) { return }
    $App.NavTitles = $show
    foreach ($title in $navTitles) { $title.Height = if ($show) { S 30 } else { 0 } }
}
$sidebar.Add_SizeChanged({ Update-NavTitles })

# En una ventana angosta el menú queda en una tira de íconos, con el nombre al pasar el mouse.
function Update-Rail {
    $room = $form.ClientSize.Width
    if ($room -lt 50) { return }
    $side = if ($room -lt (S 760)) { S 18 } else { S 32 }
    if ($host_.Padding.Left -ne $side) {
        $host_.Padding = New-Object Windows.Forms.Padding($side, (S 22), $side, 0)
        $status.Padding = New-Object Windows.Forms.Padding($side, (S 8), $side, (S 10))
        $UI.UpdateBox.Padding = New-Object Windows.Forms.Padding($side, (S 18), $side, 0)
    }
    $rail = $room -lt (S 930)
    if ([bool]$App.Rail -eq $rail) { return }
    $App.Rail = $rail
    $form.SuspendLayout()
    try {
        $sidebar.Padding = if ($rail) { Pad 8 18 8 14 } else { Pad 10 18 10 14 }
        $brandName.Visible = -not $rail; $brandVersion.Visible = -not $rail; $UI.AutoState.Visible = -not $rail
        $brand.Height = if ($rail) { S 82 } else { S 64 }
        $brandIcon.Left = if ($rail) { S 9 } else { S 12 }
        $brandFind.Location = if ($rail) { New-Object Drawing.Point((S 8), (S 44)) } else { New-Object Drawing.Point(((S 213) - $brandFind.Width), (S 6)) }
        $number = 0
        foreach ($nav in $UI.Nav.Values) {
            $number++; $nav.Rail = $rail; $keys = if ($number -le 9) { "Ctrl+$number" } else { '' }
            $UI.Tips.SetToolTip($nav, $(if (-not $rail) { $keys } elseif ($keys) { "$($nav.Text) ($keys)" } else { $nav.Text }))
        }
        $UI.ThemeButton.Rail = $rail; $UI.Tips.SetToolTip($UI.ThemeButton, $(if ($rail) { $UI.ThemeButton.Text } else { '' }))
        $sidebar.Width = if ($rail) { S 64 } else { S 236 }
    } finally { $form.ResumeLayout() }
    Update-NavTitles
}

# ---- Zona principal

$main = New-Box 'Fill' 0 'page'
$status = New-Box 'Bottom' 46 'page'
$status.Padding = Pad 32 8 32 10
$UI.Progress = New-Object CleanupProgressBar
$UI.Progress.Dock = 'Top'; $UI.Progress.Height = S 4; $UI.Progress.Visible = $false
$UI.StatusText = New-Label '' $Fonts.Small 'muted' $false
$UI.StatusText.Dock = 'Fill'; $UI.StatusText.TextAlign = 'MiddleLeft'; $UI.StatusText.AutoEllipsis = $true
# En todas las páginas, si el guardián trabaja: verde o rojo. Al tocarlo explica por qué, y si está apagado lo enciende.
$UI.GuardSign = New-Box 'Right' 0; $UI.GuardSign.Width = S 150; $UI.GuardSign.Cursor = [Windows.Forms.Cursors]::Hand; $UI.GuardSign.AccessibleName = 'Guardián'; $UI.GuardSign.Font = $Fonts.Small
$UI.GuardSign.Add_Paint({
    $now = $App.GuardNow; if (-not $now) { return }
    $_.Graphics.SmoothingMode = 'AntiAlias'; $side = S 10; $size = [Windows.Forms.TextRenderer]::MeasureText($now.Texto, $this.Font)
    $tone = if (-not $now.Ok) { C $(if ($App.Dark) { '#FF6B5E' } else { '#D13425' }) } else { C $(if ($App.Dark) { '#3DDC84' } else { '#1E9E57' }) }
    $left = $this.Width - $size.Width - $side - (S 4); $brush = New-Object Drawing.SolidBrush($tone)
    $_.Graphics.FillEllipse($brush, [int]$left, [int](($this.Height - $side) / 2), $side, $side); $brush.Dispose()
    [Windows.Forms.TextRenderer]::DrawText($_.Graphics, $now.Texto, $this.Font, (New-Object Drawing.Point(($left + $side + (S 4)), [int](($this.Height - $size.Height) / 2))), $tone)
})
$UI.GuardSign.Add_Resize({ $this.Invalidate() })
$UI.GuardSign.Add_Click({ Show-GuardState })
Add-Stack $status @($UI.Progress, $UI.GuardSign, $UI.StatusText)

$host_ = New-Box 'Fill' 0 'page'
$host_.Padding = Pad 32 22 32 0

# Aviso de versión nueva: se ve en todas las páginas y cuenta los segundos, para que puedas decir «Más tarde».
$UI.UpdateBox = New-Box 'Top' 98 'page'
$UI.UpdateBox.Padding = Pad 32 18 32 0
$UI.UpdateBox.Visible = $false
$updateBanner = New-Card 16 'accent'
$updateBanner.Dock = 'Fill'; $updateBanner.Height = S 80
$UI.UpdateTitle = New-Label '' $Fonts.Strong
$UI.UpdateText = New-Label '' $Fonts.Small 'muted'
$updateButtons = New-Flow 'Right'
$updateNews = New-Button 'Qué trae' $G.Info $false $false
$updateNews.Add_Click({ Show-PendingNotes })
$updateLater = New-Button 'Más tarde' '' $false $false
$updateLater.Add_Click({ Set-UpdateLater })
$updateNow = New-Button 'Actualizar ahora' $G.Download $true $false
$updateNow.Add_Click({ Install-Update $true })
$updateButtons.Controls.AddRange(@($updateNews, $updateLater, $updateNow))
Set-Banner $updateBanner $G.Download $UI.UpdateTitle $UI.UpdateText $updateButtons
$UI.UpdateBox.Controls.Add($updateBanner)
Add-Stack $main @($status, $UI.UpdateBox, $host_)

# Tapa lo que hay y se va aclarando al cambiar de página.
$UI.Fade = New-Object PageFade
$host_.Controls.Add($UI.Fade)

$UI.Pages = @{}
function New-Page([string]$name) {
    $page = New-Box 'Fill' 0 'page'
    $page.Visible = $false
    $host_.Controls.Add($page)
    $UI.Pages[$name] = $page
    return $page
}

# Si la ventana es baja, la página se desplaza en lugar de aplastar o cortar lo de abajo, que conserva al menos ese alto.
function Set-PageScroll($page, [int]$least) {
    $page.AutoScroll = $true
    $App.PageLeast[$page] = S $least
    $page.Add_Layout({
        $used = 0
        # Lo de abajo no se cuenta: Windows ya lo suma, y de más aparecía la barra habiendo lugar.
        foreach ($control in $this.Controls) { if ($control.Visible -and $control.Dock -eq 'Top') { $used += $control.Height } }
        $wanted = $used + [int]$App.PageLeast[$this] + $this.Padding.Vertical
        if ($this.AutoScrollMinSize.Height -ne $wanted) { $this.AutoScrollMinSize = New-Object Drawing.Size(0, $wanted) }
    })
}

# Reparte las tarjetas de una tabla en otra cantidad de columnas. $weights: qué porción le toca a cada una.
function Set-Grid($table, [int]$columns, [double]$height, [int[]]$weights = $null) {
    if ($table.ColumnCount -eq $columns) { return }
    $cards = @($table.Controls); $rows = [int][Math]::Ceiling($cards.Count / $columns)
    $table.SuspendLayout()
    try {
        $table.ColumnStyles.Clear(); $table.RowStyles.Clear()
        # Primero se agranda y después se ubica: con menos lugar que tarjetas, Windows Forms no las deja mover.
        $table.ColumnCount = [Math]::Max($columns, $table.ColumnCount); $table.RowCount = [Math]::Max($rows, $table.RowCount)
        for ($i = 0; $i -lt $cards.Count; $i++) {
            $x = $i % $columns; $y = [int][Math]::Floor($i / $columns)
            $table.SetCellPosition($cards[$i], (New-Object Windows.Forms.TableLayoutPanelCellPosition($x, $y)))
            $cards[$i].Margin = Pad 0 0 $(if ($x -lt $columns - 1) { 12 } else { 0 }) $(if ($y -lt $rows - 1) { 12 } else { 0 })
        }
        $table.ColumnCount = $columns; $table.RowCount = $rows
        for ($i = 0; $i -lt $columns; $i++) { [void]$table.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', $(if ($weights -and $columns -gt 1) { $weights[$i] } else { 100 / $columns })))) }
        for ($i = 0; $i -lt $rows; $i++) { [void]$table.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', (100 / $rows)))) }
        if ($height) { $table.Height = (S $height) * $rows + (S 12) * ($rows - 1) }
    } finally { $table.ResumeLayout() }
}

# La tarjeta de abajo crece si la explicación ocupa más renglones.
# $chosen: el alto que elegiste arrastrando, si lo hay.
function Set-DetailRoom($text, [double]$least, [int]$chosen = 0) {
    if (-not $text.Parent -or $text.Width -lt 50) { return }
    $card = $text.Parent
    $need = [Windows.Forms.TextRenderer]::MeasureText($text.Text, $text.Font, (New-Object Drawing.Size($text.Width, 0)), [Windows.Forms.TextFormatFlags]'WordBreak, NoPrefix').Height + (S 28) + $card.Padding.Vertical
    $tall = if ($chosen) { [Math]::Min((S 320), [Math]::Max((S 44), (S $chosen))) } else { [Math]::Min((S 220), [Math]::Max((S $least), $need)) }
    if ($card.Height -ne $tall) { $card.Height = $tall }
}

# Tarjeta de Ajustes: lo que no entra a lo ancho sigue en otro renglón, y lo de abajo se corre.
function Set-CardFlow($card) {
    $kept = $App.CardRows[$card]
    if (-not $kept) {
        $rows = New-Object Collections.Generic.List[object]; $last = $null
        foreach ($control in @($card.Controls | Sort-Object Top)) {
            if (-not $last -or $control.Top - $last.Top -gt (S 12)) { $last = @{ Top = $control.Top; Items = New-Object Collections.Generic.List[object] }; $rows.Add($last) }
            $last.Items.Add(@{ Control = $control; Shift = $control.Top - $last.Top })
        }
        $kept = $App.CardRows[$card] = @{ Rows = $rows; Height = $card.Height }
    }
    $push = 0
    foreach ($row in $kept.Rows) {
        $grow = 0
        foreach ($entry in $row.Items) {
            $control = $entry.Control
            $control.Top = $row.Top + $entry.Shift + $push
            $most = New-Object Drawing.Size([Math]::Max((S 120), $(if ($App.LabelRoom[$control]) { $App.LabelRoom[$control] } else { $card.Width - $control.Left - (S 22) })), 0)
            if ($control -is [Windows.Forms.FlowLayoutPanel]) {
                $control.WrapContents = $true; $control.MaximumSize = $most
                $one = (@($control.Controls | ForEach-Object { $_.Height + $_.Margin.Vertical }) + 0 | Measure-Object -Maximum).Maximum + $control.Padding.Vertical
                $tall = $control.GetPreferredSize($most).Height
            } elseif (($control -is [Windows.Forms.Label] -and $control.AutoSize) -or $control -is [ModernCheck]) {
                $control.MaximumSize = $most
                $one = [Windows.Forms.TextRenderer]::MeasureText('Ag', $control.Font).Height + $(if ($control -is [ModernCheck]) { 4 } else { 0 })
                $tall = $control.GetPreferredSize($most).Height
            } else { continue }
            if ($tall - $one -gt 4) { $grow = [Math]::Max($grow, $tall - $one) }
        }
        $push += $grow
    }
    $tall = [int]($kept.Height + $push); if ($card.Height -ne $tall) { $card.Height = $tall }
}

# La explicación de Optimizar ocupa dos renglones si en uno no entra, y la tarjeta crece lo mismo.
function Set-TuneRoom {
    $line = [Windows.Forms.TextRenderer]::MeasureText('Ag', $UI.TuneWhy.Font).Height; $extra = 0
    if ($UI.TuneWhy.Width -gt 50 -and [Windows.Forms.TextRenderer]::MeasureText($UI.TuneWhy.Text, $UI.TuneWhy.Font).Width -gt $UI.TuneWhy.Width - 2) { $extra = $line }
    $UI.TuneWhy.Height = (S 20) + $extra
    if ($usesFlow.Width -gt 50) {
        # Si no entra todo en un renglón, el segundo empieza en «Optimizar solo».
        $usesFlow.SetFlowBreak($UI.UseChecks['oficina'], $false); $usesFlow.SetFlowBreak($UI.UseChecks['oficina'], $usesFlow.GetPreferredSize((New-Object Drawing.Size(10000, 0))).Width -gt $usesFlow.Width)
        $usesFlow.Height = $usesFlow.GetPreferredSize((New-Object Drawing.Size($usesFlow.Width, 0))).Height + (S 2)
    }
    $side = if ("$($tuneSide.Dock)" -eq 'Bottom') { S 46 } else { 0 }
    $App.TuneFull = [Math]::Max((S 100), $UI.TuneHead.Height + $UI.TuneWhy.Height + $usesFlow.Height + $tuneCard.Padding.Vertical) + $side
    $saved = [int]$App.Settled.AltoResumen
    $tall = if ($saved) { [Math]::Min($App.TuneFull, [Math]::Max((S 44), (S $saved))) } else { $App.TuneFull }
    if ($tuneCard.Height -ne $tall) { $tuneCard.Height = $tall }
}

# Una franja entre dos tarjetas que se arrastra para darle más lugar a la lista. Doble clic: vuelve a como venía.
# $card: la que cambia de alto. $name: el ajuste donde se guarda, sin la escala de la pantalla.
function New-Grip([string]$dock, $card, [string]$name, [scriptblock]$fit) {
    $grip = New-Box $dock 10; $grip.Cursor = [Windows.Forms.Cursors]::SizeNS
    $grip.Tag = ''; $App.Grips[$grip] = @{ Card = $card; Name = $name; Fit = $fit; From = -1; Sign = $(if ($dock -eq 'Top') { 1 } else { -1 }) }
    $grip.Add_Paint({
        $wide = S 44; $brush = New-Object Drawing.SolidBrush($App.P.Border)
        $_.Graphics.FillRectangle($brush, [int](($this.Width - $wide) / 2), [int](($this.Height - (S 3)) / 2), $wide, (S 3)); $brush.Dispose()
    })
    $grip.Add_Resize({ $this.Invalidate() })
    $grip.Add_MouseDown({ if ("$($_.Button)" -eq 'Left') { $of = $App.Grips[$this]; $of.From = [Windows.Forms.Cursor]::Position.Y; $of.Tall = $of.Card.Height } })
    $grip.Add_MouseMove({
        $of = $App.Grips[$this]; if ($of.From -lt 0) { return }
        $moved = $of.Sign * ([Windows.Forms.Cursor]::Position.Y - $of.From); if (-not $of.Moved -and [Math]::Abs($moved) -lt 4) { return }
        $of.Moved = $true; $App.Settled[$of.Name] = [int][Math]::Max(44, ($of.Tall + $moved) / (S 1000) * 1000); & $of.Fit
    })
    $grip.Add_MouseUp({ $of = $App.Grips[$this]; if ($of.Moved) { Update-Setting $of.Name ([int]$App.Settled[$of.Name]) }; $of.From = -1; $of.Moved = $false })
    $grip.Add_DoubleClick({ $of = $App.Grips[$this]; $App.Settled[$of.Name] = 0; Update-Setting $of.Name 0; & $of.Fit })
    if ($UI.Tips) { $UI.Tips.SetToolTip($grip, [Idioma]::T('Arrastrá para agrandar la lista. Doble clic: como venía.')) }
    return $grip
}

# Acomoda la página al ancho que tiene. Se llama al cambiar el tamaño de la ventana y al abrir cada página.
function Update-Shape([string]$name, [bool]$again = $false) {
    $room = $host_.ClientSize.Width - $host_.Padding.Horizontal
    if ($room -lt 50 -or -not $UI.Pages[$name] -or (-not $again -and $App.Shaped[$name] -eq $room)) { return }
    $App.Shaped[$name] = $room; $narrow = $room -lt (S 650)
    if ($UI.Headers[$name]) { Set-SubtitleRoom $UI.Headers[$name].Subtitle }
    switch ($name) {
        'Inicio' {
            Set-Grid $quick $(if ($narrow) { 2 } else { 4 }) 42
            Set-Grid $stats $(if ($narrow) { 2 } else { 4 }) 106
            Set-Grid $bottom $(if ($narrow) { 1 } else { 2 }) 0 @(42, 58)
            $App.PageLeast[$UI.Pages.Inicio] = if ($narrow) { S 372 } else { S 170 }
            $cleanNote.Visible = -not $narrow
            $heroFlow.FlowDirection = if ($narrow) { 'LeftToRight' } else { 'TopDown' }
            $heroFlow.Padding = if ($narrow) { Pad 0 10 0 0 } else { Pad 16 7 0 0 }
            $UI.PreviewLink.Margin = if ($narrow) { Pad 14 12 0 0 } else { Pad 0 6 0 0 }
            $heroFlow.Dock = if ($narrow) { 'Bottom' } else { 'Right' }
            $hero.Height = if ($narrow) { S 218 } else { S 166 }
        }
        'Aplicaciones' {
            $sortLabel.Visible = -not $narrow
            $tight = $room -lt (S 740)
            if ([bool]$App.Tight -ne $tight) { $App.Tight = $tight; if ($App.Loaded) { Fill-AppList } }
            Set-Compact $toolFlow $(if ($narrow) { 0 } else { S 2000 })
        }
        'Disco' { $UI.DiskDrive.Width = if ($narrow) { S 100 } else { S 150 } }
        'Sugerencias' { if ($photoNote.Visible -eq $narrow -or -not $form.Visible) { Set-Shown $photoNote (-not $narrow) } }
        'Optimizar' {
            $low = $room -lt (S 760)
            $tuneSide.Dock = if ($low) { 'Bottom' } else { 'Right' }
            if ($low) { $tuneSide.Height = S 46 } else { $tuneSide.Width = $tuneWidth + (S 16) }
            $UI.TweakTune.Location = if ($low) { New-Object Drawing.Point(0, (S 8)) } else { New-Object Drawing.Point((S 16), (S 7)) }
            $UI.TweakOff.Location = if ($low) { New-Object Drawing.Point(($tuneWidth + (S 12)), (S 8)) } else { New-Object Drawing.Point((S 16), (S 50)) }
            Set-TuneRoom
            Set-DetailRoom $UI.TweakDetail 58 ([int]$App.Settled.AltoDetalle)
        }
        'Juegos' { $panelCard.Height = if ($room -lt (S 740)) { S 86 } else { S 70 }; $UI.GameHero.Height = if ($narrow) { S 234 } else { S 152 }; Set-GameHeroLayout }
        'Rendimiento' { $UI.PerfScene.Width = if ($narrow) { S 150 } else { S 210 }; $UI.PerfGuide.Compact = $narrow; $UI.Tips.SetToolTip($UI.PerfGuide, $(if ($narrow) { [Idioma]::T('Conectar ventiladores') } else { '' })); Set-PerfRoom }
        'Herramientas' { Set-DetailRoom $UI.ToolDetail 112 }
        'Diagnóstico' {
            $diagCheck.Dock = if ($narrow) { 'Bottom' } else { 'Right' }
            if ($narrow) { $diagCheck.Height = S 30 } else { $diagCheck.Width = $UI.ChkSpikes.PreferredSize.Width + (S 16) }
            $UI.ChkSpikes.Location = if ($narrow) { New-Object Drawing.Point(0, (S 4)) } else { New-Object Drawing.Point((S 12), (S 12)) }
            $diagCard.Height = if ($narrow) { S 108 } else { S 76 }
            Set-DetailRoom $UI.DiagDetail 112
        }
        'Asistente' {
            $most = New-Object Drawing.Size($room, 0)
            $askOffers.Height = [Math]::Max((S 50), $UI.AskOffers.GetPreferredSize($most).Height + (S 4))
        }
        'Ajustes' {
            $UI.SettingsScroll.SuspendLayout()
            try {
                foreach ($line in $App.NumberRows) {
                    # Primero el número y lo que sigue; lo de adelante usa lo que queda y baja de renglón si hace falta.
                    $after = [Math]::Min((S 130), $line.Tail.GetPreferredSize([Drawing.Size]::Empty).Width)
                    $space = [Math]::Max((S 120), $autoCard.Width - (S 60) - $line.Number.Width - $after)
                    $App.LabelRoom[$line.Label] = $space; $line.Label.MaximumSize = New-Object Drawing.Size($space, 0)
                    $line.Number.Left = $line.Label.Left + $line.Label.GetPreferredSize((New-Object Drawing.Size($space, 0))).Width + (S 8); $line.Tail.Left = $line.Number.Right + (S 8)
                }
                foreach ($card in $autoCard, $aiCard, $levelCard, $updateCard, $dataCard) { Set-CardFlow $card }
                foreach ($combo in $UI.LevelCombos.Values) { $combo.Left = [Math]::Min((S 370), $levelCard.Width - $combo.Width - (S 22)); $combo.Tag.Left = $combo.Left - (S 100); $combo.Tag.Visible = $combo.Left -ge (S 365) }
                $folderCard.Height = if ($narrow) { S 506 } else { S 280 }
                Set-FolderHalves
            } finally { $UI.SettingsScroll.ResumeLayout() }
        }
    }
}

# ---------------------------------------------------------------- Inicio

$page = New-Page 'Inicio'
$UI.HomeHeader = New-PageHeader 'Inicio' ''

# Invitación al modo autónomo.
$UI.AutoBanner = New-Card 18 'accent'
$UI.AutoBanner.Dock = 'Top'; $UI.AutoBanner.Height = S 80
$bannerTitle = New-Label 'Dejalo en piloto automático' $Fonts.Section
$bannerText = New-Label 'Me quedo en la bandeja y limpio solo lo seguro. Lo demás te lo sugiero.' $Fonts.Body 'muted'
$bannerFlow = New-Flow 'Right'
$bannerButton = New-Button 'Activar' $G.Bolt $true
$bannerButton.Add_Click({ Set-Autonomy $true })
$bannerFlow.Controls.Add($bannerButton)
Set-Banner $UI.AutoBanner $G.Robot $bannerTitle $bannerText $bannerFlow

# Estado de la PC, a la derecha del título: sale de lo que encontró Diagnóstico.
$UI.ScoreRing = New-Object ScoreRing
$UI.ScoreRing.Size = New-Object Drawing.Size((S 46), (S 46)); $UI.ScoreRing.Font = $Fonts.Strong; $UI.ScoreRing.Margin = Pad 0 0 12 0
$UI.ScoreRing.Score = -1; $UI.ScoreRing.Cursor = [Windows.Forms.Cursors]::Hand
$UI.ScoreRing.Add_Click({ Show-Score })
$scoreSide = New-Object Windows.Forms.FlowLayoutPanel
$scoreSide.FlowDirection = 'TopDown'; $scoreSide.AutoSize = $true; $scoreSide.WrapContents = $false; $scoreSide.Margin = Pad 0 2 0 0
$UI.ScoreText = New-Label 'Revisando tu PC…' $Fonts.Strong
$UI.ScoreText.Margin = Pad 0
$UI.ScoreLink = New-Object Windows.Forms.LinkLabel
$UI.ScoreLink.AutoSize = $true; $UI.ScoreLink.Font = $Fonts.Small; $UI.ScoreLink.UseMnemonic = $false; $UI.ScoreLink.LinkBehavior = 'HoverUnderline'; $UI.ScoreLink.Margin = Pad 0 3 0 0
$UI.ScoreLink.Text = '¿Por qué ese número?'; $UI.ScoreLink.Visible = $false
$UI.ScoreLink.Add_LinkClicked({ Show-Score })
$scoreSide.Controls.AddRange(@($UI.ScoreText, $UI.ScoreLink))
$UI.HomeHeader.Actions.Padding = Pad 0
$UI.HomeHeader.Actions.Controls.AddRange(@($UI.ScoreRing, $scoreSide))

# Un solo aviso de Optimizar a la vez: Defender apagado, o el primer análisis de esta PC.
$UI.TuneBanner = New-Card 18 'accent'
$UI.TuneBanner.Dock = 'Top'; $UI.TuneBanner.Height = S 80
$UI.TuneTitle = New-Label '' $Fonts.Section
$UI.TuneText = New-Label '' $Fonts.Body 'muted'
$tuneFlow = New-Flow 'Right'
$tuneLater = New-Button 'Más tarde' '' $false $false
$tuneLater.Add_Click({ Hide-TuneBanner })
$UI.TuneButton = New-Button 'Ver mejoras' $G.Gauge $true
$UI.TuneButton.Add_Click({ Open-TuneBanner })
$tuneFlow.Controls.AddRange(@($tuneLater, $UI.TuneButton))
Set-Banner $UI.TuneBanner $G.Gauge $UI.TuneTitle $UI.TuneText $tuneFlow
$UI.TuneGap = New-Box 'Top' 14
$UI.TuneBanner.Visible = $false; $UI.TuneGap.Visible = $false

# Tarjeta principal: espacio libre y pronóstico.
$hero = New-Card 24
$hero.Dock = 'Top'; $hero.Height = S 166
$heroFlow = New-Flow 'Right'
$heroFlow.FlowDirection = 'TopDown'
$heroFlow.Padding = Pad 16 7 0 0
$UI.CleanNow = New-Button 'Limpiar ahora' $G.Clean $true
$UI.CleanNow.Padding = Pad 22 10
$UI.CleanNow.Size = $UI.CleanNow.GetPreferredSize([Drawing.Size]::Empty)
$UI.CleanNow.Margin = Pad 0
$UI.CleanNow.Add_Click({ Invoke-CleanNow })
$cleanNote = New-Label 'Cachés, Papelera vieja y cuarentena vencida' $Fonts.Small 'muted'
$cleanNote.Margin = Pad 0 8 0 0
$cleanNote.MaximumSize = New-Object Drawing.Size((S 190), 0)
$UI.PreviewLink = New-Object Windows.Forms.LinkLabel
$UI.PreviewLink.Text = '¿Qué limpiaría?'
$UI.PreviewLink.AutoSize = $true; $UI.PreviewLink.Font = $Fonts.Small; $UI.PreviewLink.UseMnemonic = $false
$UI.PreviewLink.LinkBehavior = 'HoverUnderline'; $UI.PreviewLink.Margin = Pad 0 6 0 0
$UI.PreviewLink.AccessibleName = 'Ver qué limpiaría, sin tocar nada'
$UI.PreviewLink.Add_LinkClicked({ Show-AutoPreview })
$heroFlow.Controls.Add($UI.CleanNow); $heroFlow.Controls.Add($cleanNote); $heroFlow.Controls.Add($UI.PreviewLink)
$heroText = New-Box 'Fill'
$UI.HeroCaption = New-Label 'Disco del sistema' $Fonts.Strong 'muted'
$UI.HeroCaption.Location = New-Object Drawing.Point(0, 0)
$UI.HeroValue = New-Label '' $Fonts.Hero
$UI.HeroValue.Location = New-Object Drawing.Point((S -3), (S 22))
$UI.HeroBar = New-Object UsageBar
$UI.HeroBar.Location = New-Object Drawing.Point(0, (S 76))
$UI.HeroBar.Height = S 10
$UI.HeroBar.Anchor = 'Top, Left, Right'
$UI.HeroForecast = New-Label '' $Fonts.Body 'muted' $false
$UI.HeroForecast.Location = New-Object Drawing.Point(0, (S 92))
$UI.HeroForecast.Height = S 24
$UI.HeroForecast.Anchor = 'Top, Left, Right'
$UI.HeroForecast.AutoEllipsis = $true
$heroText.Controls.AddRange(@($UI.HeroCaption, $UI.HeroValue, $UI.HeroBar, $UI.HeroForecast))
$heroText.Add_Resize({ $UI.HeroBar.Width = $this.Width; $UI.HeroForecast.Width = $this.Width })
Add-Stack $hero @($heroFlow, $heroText)

# Cuatro números.
$stats = New-Object Windows.Forms.TableLayoutPanel
$stats.Dock = 'Top'; $stats.Height = S 106
$stats.ColumnCount = 4; $stats.RowCount = 1
foreach ($i in 0..3) { [void]$stats.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 25))) }
[void]$stats.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
$UI.Stats = @{}
$statDefs = @(
    @('Limpieza', 'Listo para limpiar', $G.Clean), @('Sugerencias', 'Sugerencias', $G.Idea),
    @('Cuarentena', 'En cuarentena', $G.Shield), @('Historial', 'Liberado este mes', $G.Check)
)
$column = 0
foreach ($def in $statDefs) {
    $card = New-Card 16
    $card.Dock = 'Fill'
    $card.Margin = if ($column -eq 3) { Pad 0 } else { Pad 0 0 12 0 }
    $card.Name = $def[0]
    $card.Tag = 'tocable'
    $caption = New-Label $def[1] $Fonts.Small 'muted'
    $caption.Location = New-Object Drawing.Point((S 16), (S 14))
    $icon = New-Label $def[2] $Fonts.Icon 'accent'
    $icon.Anchor = 'Top, Right'
    $value = New-Label '—' $Fonts.Value
    $value.Location = New-Object Drawing.Point((S 14), (S 34))
    $detail = New-Label '' $Fonts.Small 'muted'
    $detail.Location = New-Object Drawing.Point((S 16), (S 74))
    $detail.AutoSize = $false; $detail.AutoEllipsis = $true; $detail.Height = S 20
    $card.Controls.AddRange(@($caption, $icon, $value, $detail))
    $card.Add_Resize({
        $this.Controls[1].Location = New-Object Drawing.Point(($this.Width - (S 34)), (S 14)); $this.Controls[3].Width = $this.Width - (S 24)
        # En una ventana angosta el título ocupa el lugar del ícono: el ícono se va.
        $this.Controls[1].Visible = $this.Controls[0].Right + (S 6) -le $this.Controls[1].Left
    })
    foreach ($target in @($card) + @($card.Controls)) {
        $target.Cursor = [Windows.Forms.Cursors]::Hand
        $target.Add_Click({ $c = $this; while ($c -and $c -isnot [CardPanel]) { $c = $c.Parent }; Show-Page $c.Name })
    }
    $stats.Controls.Add($card, $column, 0)
    $UI.Stats[$def[1]] = @{ Value = $value; Detail = $detail }
    $column++
}

# Lo que más se usa, a un toque.
$quick = New-Object Windows.Forms.TableLayoutPanel
$quick.Dock = 'Top'; $quick.Height = S 42
$quick.ColumnCount = 4; $quick.RowCount = 1
foreach ($i in 0..3) { [void]$quick.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 25))) }
[void]$quick.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
$quickDefs = @(@('Acelerar la PC', $G.Bolt, 'Optimizar'), @('Preparar para jugar', $G.Game, 'Juegos'), @('Quitar programas', $G.Apps, 'Aplicaciones'), @('Preguntar a Gemini', $G.Chat, 'Asistente'))
foreach ($i in 0..3) {
    $go = New-Button $quickDefs[$i][0] $quickDefs[$i][1] $false $false
    $go.AutoSize = $false; $go.Dock = 'Fill'; $go.Name = $quickDefs[$i][2]
    $go.Margin = if ($i -eq 3) { Pad 0 } else { Pad 0 0 12 0 }
    $go.Add_Click({ Show-Page $this.Name })
    $quick.Controls.Add($go, $i, 0)
}

# Unidades y actividad reciente.
$bottom = New-Object Windows.Forms.TableLayoutPanel
$bottom.Dock = 'Fill'
$bottom.ColumnCount = 2; $bottom.RowCount = 1
[void]$bottom.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 42)))
[void]$bottom.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 58)))
[void]$bottom.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))

$drivesCard = New-Card 18
$drivesCard.Dock = 'Fill'; $drivesCard.Margin = Pad 0 0 12 0
$drivesTitle = New-Label 'Unidades' $Fonts.Section
$drivesTitle.Dock = 'Top'; $drivesTitle.AutoSize = $false; $drivesTitle.Height = S 32
$UI.Drives = New-Box 'Fill'
$UI.Drives.AutoScroll = $true
$App.DriveRows = @()
# «Libres de tanto» se acorta cuando no entra al lado del nombre, y vuelve al agrandar.
function Set-DriveTexts {
    $room = $UI.Drives.ClientSize.Width
    foreach ($row in $App.DriveRows) {
        if ($row.Info.IsDisposed) { continue }
        $row.Info.Text = $row.Full
        if ($row.Name.PreferredWidth + $row.Info.PreferredWidth + (S 12) -gt $room) { $row.Info.Text = $row.Short }
        $row.Info.Left = $room - $row.Info.PreferredWidth - (S 4)
    }
}
$UI.Drives.Add_ClientSizeChanged({ Set-DriveTexts })
Add-Stack $drivesCard @($drivesTitle, $UI.Drives)

$activityCard = New-Card 18
$activityCard.Dock = 'Fill'; $activityCard.Margin = Pad 0
$activityTitle = New-Label 'Actividad reciente' $Fonts.Section
$activityTitle.Dock = 'Top'; $activityTitle.AutoSize = $false; $activityTitle.Height = S 34
$UI.Activity = New-List @(@('Qué', 200), @('Cuánto', 90, $true), @('Cuándo', 110, $true)) 0
$UI.Activity.HeaderStyle = 'None'
$UI.Activity.EmptyText = 'Todavía no limpié nada.'
Add-Stack $activityCard @($activityTitle, $UI.Activity)

$bottom.Controls.Add($drivesCard, 0, 0)
$bottom.Controls.Add($activityCard, 1, 0)

$UI.AutoBannerGap = New-Box 'Top' 14
Add-Stack $page @($UI.HomeHeader.Panel, $UI.AutoBanner, $UI.AutoBannerGap, $UI.TuneBanner, $UI.TuneGap, $hero, (New-Box 'Top' 12), $quick, (New-Box 'Top' 12), $stats,
                  (New-Box 'Top' 14), (New-Box 'Bottom' 12), $bottom)
# Unidades y Actividad tienen al menos este alto: si no entran, aparece la barra de desplazamiento.
Set-PageScroll $page 170

# ---------------------------------------------------------------- Limpieza

$page = New-Page 'Limpieza'
$header = New-PageHeader 'Limpieza' 'Cachés que las apps vuelven a generar solas. Marcá lo que quieras limpiar.'
$UI.CleanSummary = $header.Subtitle
$UI.CleanAnalyze = New-Button 'Analizar' $G.Refresh
$UI.CleanAnalyze.Add_Click({ Start-Refresh })
$UI.CleanRun = New-Button 'Limpiar seleccionado' $G.Clean $true
$UI.CleanRun.Add_Click({ Invoke-CleanSelected })
$UI.CleanDetail = New-Button 'Detalle' $G.Document $false $false
$UI.CleanDetail.Add_Click({ Show-CleanDetail })
$UI.CleanDetail.Visible = $false
$header.Actions.Controls.AddRange(@((New-AskButton 'Limpieza'), $UI.CleanDetail, $UI.CleanAnalyze, $UI.CleanRun))
$card = New-Card 6
$card.Dock = 'Fill'
$UI.CacheList = New-List @(@('Origen', 260), @('Tamaño', 110, $true), @('Archivos', 100, $true), @('Estado', 230)) 0 $true
$UI.CacheList.Spare = @(2)
$UI.CacheList.EmptyText = 'Analizando…'
$UI.CacheList.Add_ItemChecked({ if (-not $App.Filling) { Update-CleanSummary } })
$card.Controls.Add($UI.CacheList)
$UI.Deep = New-Card 16
$UI.Deep.Dock = 'Top'; $UI.Deep.Height = S 76
$deepTitle = New-Label 'Limpieza a fondo' $Fonts.Strong
$UI.DeepDetail = New-Label 'Junta todo lo que se puede liberar en un disco; en el de Windows, también lo que Windows guarda. Elegís antes de borrar.' $Fonts.Small 'muted'
$deepFlow = New-Flow 'Right'
$UI.DeepRun = New-Button 'Ver cuánto libero' $G.Disk
$UI.DeepRun.Add_Click({ Start-DeepClean })
$UI.DeepDrive = New-Combo 72; $UI.DeepDrive.AccessibleName = 'Disco para limpiar a fondo'
foreach ($root in @(if ($captureDir) { 'C:\', 'D:\' } else { Get-DeepDrives })) { [void]$UI.DeepDrive.Items.Add($root.TrimEnd('\')) }
$UI.DeepDrive.SelectedIndex = 0; $UI.DeepDrive.Margin = Pad 0 4 8 0
if ($UI.DeepDrive.Items.Count -gt 1) { $deepFlow.Controls.Add($UI.DeepDrive) }
$deepFlow.Controls.Add($UI.DeepRun)
Set-Banner $UI.Deep $G.Clean $deepTitle $UI.DeepDetail $deepFlow
Add-Stack $page @($header.Panel, $UI.Deep, (New-Box 'Top' 12), (New-Box 'Bottom' 12), $card)
Set-PageScroll $page 260

# ---------------------------------------------------------------- Sugerencias

$page = New-Page 'Sugerencias'
$header = New-PageHeader 'Sugerencias' ''
$UI.SuggestSummary = $header.Subtitle
$UI.SuggestAnalyze = New-Button 'Analizar' $G.Refresh
$UI.SuggestAnalyze.Add_Click({ Start-Refresh })
$UI.SuggestDismiss = New-Button 'Descartar' $G.Close
$UI.SuggestDismiss.Add_Click({ Invoke-Dismiss })
$UI.SuggestMove = New-Button 'Mover a la cuarentena' $G.Shield $true
$UI.SuggestMove.Add_Click({ Invoke-QuarantineSelected })
$UI.SuggestWhy = New-Button '¿Por qué?' $G.Info $false $false
$UI.SuggestWhy.Add_Click({ Show-SuggestionDetail })
$header.Actions.Controls.AddRange(@((New-AskButton 'Sugerencias'), $UI.SuggestAnalyze, $UI.SuggestWhy, $UI.SuggestDismiss, $UI.SuggestMove))

$UI.PromoBanner = New-Card 16 'accent'
$UI.PromoBanner.Dock = 'Top'; $UI.PromoBanner.Height = S 88; $UI.PromoBanner.Visible = $false
$UI.PromoText = New-Label '' $Fonts.Body
$promoFlow = New-Flow 'Right'
$promoNo = New-Button 'No, preguntame' '' $false
$promoNo.Add_Click({ Set-PromotionAnswered $UI.PromoBanner.Name; Set-Shown $UI.PromoBanner $false })
$promoYes = New-Button 'Sí, que lo haga solo' $G.Check $true
$promoYes.Add_Click({
    $settings = Get-Settings
    $settings.Niveles[$UI.PromoBanner.Name] = 'Automatico'
    Save-Settings $settings
    Set-PromotionAnswered $UI.PromoBanner.Name
    Set-Shown $UI.PromoBanner $false
    Sync-SettingsPage
    Set-Status "Listo: «$($Categories[$UI.PromoBanner.Name].Nombre)» ahora se maneja solo." 'accent'
})
$promoFlow.Controls.AddRange(@($promoNo, $promoYes))
Set-Banner $UI.PromoBanner $G.Bolt $null $UI.PromoText $promoFlow

$card = New-Card 6
$card.Dock = 'Fill'
$UI.SuggestList = New-List @(@('Nombre', 260), @('Por qué', 300), @('Tamaño', 100, $true), @('Último uso', 120, $true), @('Confianza', 100)) 0 $true
$UI.SuggestList.Spare = 4, 3
$UI.SuggestList.EmptyText = 'Analizando…'; $UI.SuggestList.DetailColumn = 1; $UI.SuggestList.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
$UI.SuggestList.Add_ItemChecked({ if (-not $App.Filling) { Update-SuggestSummary } })
$UI.SuggestList.Add_SelectedIndexChanged({
    $chosen = $UI.SuggestList.SelectedItems | Select-Object -First 1
    $compare = [bool]($chosen -and $chosen.Tag.Categoria -in 'duplicados', 'parecidas', 'videos')
    $UI.SuggestWhy.Text = if ($compare) { 'Comparar' } else { '¿Por qué?' }
    $UI.SuggestWhy.Glyph = if ($compare) { $G.Compare } else { $G.Info }
    $UI.SuggestWhy.Size = $UI.SuggestWhy.GetPreferredSize([Drawing.Size]::Empty)
})
$photoBar = New-Box 'Bottom' 48
$photoFlow = New-Flow 'Right'
$photoFlow.Padding = Pad 0 6 0 0
$UI.SuggestPhotos = New-Button 'Buscar fotos parecidas' $G.Photo
$UI.SuggestPhotos.Add_Click({ Invoke-PhotoSearch })
$UI.SuggestVideos = New-Button 'Buscar videos repetidos' $G.Compare
$UI.SuggestVideos.Add_Click({ Invoke-VideoSearch })
$photoFlow.Controls.AddRange(@($UI.SuggestPhotos, $UI.SuggestVideos))
$photoNote = New-Label 'Lo mismo en otro tamaño o con menos calidad: busco en Imágenes, Videos y tus carpetas vigiladas.' $Fonts.Small 'muted' $false
$photoNote.Dock = 'Fill'; $photoNote.TextAlign = 'MiddleLeft'; $photoNote.AutoEllipsis = $true; $photoNote.Padding = Pad 10 0 8 0
Add-Stack $photoBar @($photoFlow, $photoNote)
Add-Stack $card @($photoBar, $UI.SuggestList)
$UI.PromoGap = New-Box 'Top' 12
Add-Stack $page @($header.Panel, $UI.PromoBanner, $UI.PromoGap, (New-Box 'Bottom' 12), $card)
Set-PageScroll $page 210

# ---------------------------------------------------------------- Aplicaciones

$page = New-Page 'Aplicaciones'
$header = New-PageHeader 'Aplicaciones' ''
$UI.AppSummary = $header.Subtitle
$UI.AppAnalyze = New-Button 'Analizar' $G.Refresh
$UI.AppAnalyze.Add_Click({ Start-AppScan })
$UI.AppIgnore = New-Button 'Ignorar sugerencia' $G.Close
$UI.AppIgnore.Add_Click({ Switch-AppIgnored })
$UI.AppRemove = New-Button 'Desinstalar' $G.Remove $true
$UI.AppRemove.Add_Click({ Invoke-AppRemoval })
$UI.AppForce = New-Button 'Forzar' $G.Bolt
$UI.AppForce.Add_Click({ Invoke-ForcedRemoval })
$UI.Tips.SetToolTip($UI.AppForce, 'Para los programas que no se dejan desinstalar')
$UI.AppUpgrade = New-Button 'Actualizar' $G.Download
$UI.AppUpgrade.Add_Click({ Start-AppUpgrades })
$UI.Tips.SetToolTip($UI.AppUpgrade, 'Busca versiones nuevas de tus aplicaciones con winget y las instala')
$UI.AppUpgrade.AccessibleName = 'Actualizar aplicaciones con winget'
$header.Actions.Controls.AddRange(@((New-AskButton 'Aplicaciones'), $UI.AppUpgrade, $UI.AppAnalyze, $UI.AppIgnore, $UI.AppForce, $UI.AppRemove))
$card = New-Card 6
$card.Dock = 'Fill'
$bar = New-Box 'Top' 46
$sections = New-Flow 'Left'; $views = New-Flow 'Right'
foreach ($flow in $sections, $views) { $flow.Padding = Pad 0 2 0 0 }
$UI.AppSections = [ordered]@{}
foreach ($entry in @(@('Programa', 'Programas', $G.Apps), @('Store', 'Microsoft Store', $G.Store))) {
    $button = New-Button $entry[1] $entry[2] $false $false
    $button.Name = $entry[0]
    $button.Margin = Pad 4 0 4 0
    $button.Add_Click({ Show-AppSection $this.Name })
    $UI.AppSections[$entry[0]] = $button
    $sections.Controls.Add($button)
}
$UI.AppViews = [ordered]@{}
foreach ($entry in @(@('Lista', 'Lista', $G.ViewList), @('Cuadricula', 'Cuadrícula', $G.ViewGrid), @('Iconos', 'Íconos grandes', $G.ViewIcons))) {
    $button = New-Button $entry[1] $entry[2] $false $false
    $button.Name = $entry[0]
    $button.Margin = Pad 4 0 4 0
    $button.Add_Click({ Set-AppView $this.Name; Update-Setting 'VistaAplicaciones' $this.Name })
    $UI.AppViews[$entry[0]] = $button
    $views.Controls.Add($button)
}
$bar.Controls.AddRange(@($sections, $views))
$bar.Add_Resize({ Set-Compact $this.Controls[1] ($this.Width - $this.Controls[0].Width - (S 8)) })
$sections.Add_SizeChanged({ Set-Compact $this.Parent.Controls[1] ($this.Parent.Width - $this.Width - (S 8)) })
$tools = New-Box 'Top' 46
$search = New-Box 'Fill'
$UI.AppSearch = New-Object Windows.Forms.TextBox
$UI.AppSearch.Font = $Fonts.Body
$UI.AppSearch.Add_HandleCreated({ [WindowAppearance]::SetCue($this.Handle, 'Buscar por nombre o empresa') })
$UI.AppSearch.Add_TextChanged({ if (-not $App.Filling) { Fill-AppList } })
$UI.AppSearch.Add_KeyDown({ param($box, $press) if ($press.KeyCode -eq 'Escape') { $UI.AppSearch.Text = ''; $press.SuppressKeyPress = $true } })
$searchField = New-Field $UI.AppSearch 10 6
$searchField.Location = New-Object Drawing.Point((S 4), (S 3)); $searchField.Height = S 31
$search.Controls.Add($searchField)
$search.Add_Resize({ $this.Controls[0].Width = [Math]::Max((S 120), [Math]::Min((S 320), $this.Width - (S 16))) })
$toolFlow = New-Flow 'Right'
$toolFlow.Padding = Pad 0 2 0 0
$sortLabel = New-Label 'Ordenar por' $Fonts.Small 'muted'
$sortLabel.Margin = Pad 0 8 6 0
$UI.AppSort = New-Combo 130
$UI.AppSort.Margin = Pad 0 1 10 0
foreach ($order in 'Uso', 'Nombre', 'Tamaño', 'Último uso', 'Instalada') { [void]$UI.AppSort.Items.Add($order) }
$UI.AppSort.Add_SelectedIndexChanged({
    if ($App.Filling) { return }
    $App.AppSort = [string]$this.SelectedItem
    Update-Setting 'OrdenAplicaciones' $App.AppSort
    Set-AppSort
})
$UI.AppManual = New-Button '¿No está en la lista?' $G.Folder
$UI.AppManual.Margin = Pad 4 0 4 0
$UI.AppManual.Add_Click({ Invoke-ManualRemoval })
$toolFlow.Controls.AddRange(@($sortLabel, $UI.AppSort, $UI.AppManual))
$tools.Controls.AddRange(@($search, $toolFlow))
$search.BringToFront()
$UI.AppList = New-List @(@('Aplicación', 300), @('Uso', 100), @('Último uso', 120, $true), @('Tamaño', 100, $true), @('Qué pienso', 320)) 0 $false 'AppList'
$UI.AppList.Spare = 2, 1
$UI.AppList.Font = $Fonts.List
$UI.AppList.StrongFont = $Fonts.Strong; $UI.AppList.SmallFont = $Fonts.Small; $UI.AppList.Zoom = $App.Scale
$UI.AppList.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 52))
$UI.AppList.MultiSelect = $false
$UI.AppList.EmptyText = 'Analizando…'
$UI.AppList.AllowMarks = $true
$UI.AppList.SubtitleColumn = 5
$UI.AppList.Add_SelectedIndexChanged({ Update-AppButtons })
$UI.AppList.Add_MarkedChanged({ Update-AppButtons })
# Tocar un encabezado también cambia el orden elegido.
$UI.AppList.Add_ColumnClick({
    param($list, $click)
    $name = @('Nombre', 'Uso', 'Último uso', 'Tamaño', '')[$click.Column]
    if (-not $name) { return }
    $App.AppSort = $name
    $App.Filling = $true; $UI.AppSort.SelectedItem = $name; $App.Filling = $false
    Update-Setting 'OrdenAplicaciones' $name
})
Add-Stack $card @($bar, $tools, $UI.AppList)
Add-Stack $page @($header.Panel, (New-Box 'Bottom' 12), $card)

# ---------------------------------------------------------------- Arranque

$page = New-Page 'Arranque'
$header = New-PageHeader 'Arranque' 'Lo que se abre solo cuando prendés la compu. Apagar algo no lo desinstala: lo abrís vos cuando lo necesites.'
$UI.StartupSummary = $header.Subtitle
$UI.StartupAnalyze = New-Button 'Analizar' $G.Refresh
$UI.StartupAnalyze.Add_Click({ Start-StartupScan })
$UI.StartupSwitch = New-Button 'Apagar' $G.Power $true
$UI.StartupSwitch.Add_Click({ Switch-SelectedStartup })
$UI.StartupSpare = New-Button 'Apagar los que sobran' $G.Power $false
$UI.StartupSpare.Add_Click({ Disable-SpareStartup })
$UI.StartupSpare.Visible = $false
$header.Actions.Controls.AddRange(@((New-AskButton 'Arranque'), $UI.StartupSpare, $UI.StartupAnalyze, $UI.StartupSwitch))
$card = New-Card 6
$card.Dock = 'Fill'
$UI.StartupList = New-List @(@('Programa', 280), @('Estado', 92), @('Último uso', 100, $true), @('Para quién', 142), @('Qué pienso', 290)) 0 $false 'AppList'
$UI.StartupList.Spare = 3, 2
$UI.StartupList.Font = $Fonts.List; $UI.StartupList.StrongFont = $Fonts.Strong
$UI.StartupList.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 52))
$UI.StartupList.MultiSelect = $false
$UI.StartupList.EmptyText = 'Analizando…'
$UI.StartupList.Add_SelectedIndexChanged({ Update-StartupButton })
$UI.StartupList.Add_DoubleClick({ Switch-SelectedStartup })
$card.Controls.Add($UI.StartupList)
Add-Stack $page (@($header.Panel) + @(New-GeminiCard 'Arranque') + @((New-Box 'Bottom' 12), $card))

[Splash]::Report(0.7, '')
# ---------------------------------------------------------------- Optimizar

$App.Grips = @{}; $App.Settled = @{ AltoResumen = [int](Get-Settings).AltoResumen; AltoDetalle = [int](Get-Settings).AltoDetalle }
$page = New-Page 'Optimizar'
$header = New-PageHeader 'Optimizar' 'Ajustes de Windows con un efecto conocido. Cambio solo lo que marques, y todo se puede deshacer.'
$UI.TweakSummary = $header.Subtitle
$UI.TweakFilter = New-Combo 130
$UI.TweakFilter.Margin = Pad 0 1 0 0
foreach ($name in 'Todo', 'Juegos', 'Energía', 'Fluidez', 'Segundo plano', 'Menos ruido', 'Privacidad', 'Seguridad', 'Discos', 'Reparar') { [void]$UI.TweakFilter.Items.Add($name) }
$UI.TweakFilter.SelectedIndex = 0
$UI.TweakFilter.Add_SelectedIndexChanged({ if ($null -ne $App.Tweaks) { Fill-TweakList } })
# Un botón que abre un menú: así la barra entra también en la ventana chica.
function New-MenuButton([string]$text, [string]$glyph, [object[]]$entries) {
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $menu.Font = $Fonts.Body
    foreach ($entry in $entries) { $option = $menu.Items.Add([Idioma]::T($entry[0])); $option.Add_Click($entry[1]) }
    $App.Menus.Add($menu)
    $button = New-Button $text $glyph
    $button.Tag = $menu
    $button.Add_Click({ $this.Tag.Show($this, (New-Object Drawing.Point(0, $this.Height))) })
    return $button
}
$UI.TweakTools = New-MenuButton 'Herramientas' $G.Settings @(
    @('Aligerar la PC ahora', { Start-Lighten }), @('Preparar para jugar', { Start-Lighten $true }),
    @('Informe de la semana', { Show-WeekReport }), @('Qué trabaja de fondo', { Show-ProcessReport }), @('Qué usa la memoria', { Show-MemoryUse }), @('Optimizar discos', { Show-DriveOptimize }), @('Prueba de velocidad…', { Open-Tool 'velocidad' }), @('Límite por programa…', { Open-Tool 'limites' }), @('Revisar los ajustes de nuevo', { Start-TweakScan }), @('Volver a activar lo que quité…', { Show-OffPrograms }), @('Apps que vienen con Windows…', { Show-BundledApps }))
$UI.TweakOff = New-Button 'Quitar procesos' $G.Power
$UI.TweakOff.Add_Click({ Show-RemovePrograms })
$UI.TweakSecurity = New-MenuButton 'Seguridad' $G.Shield @(
    @('Defender, actualizaciones y núcleo…', { Show-Security }), @('Excluir una carpeta de Defender…', { Add-DefenderFolder }),
    @('Excluir un archivo de Defender…', { Add-DefenderFile }), @('Ver o quitar exclusiones…', { Start-Process 'windowsdefender://threatsettings' }))
$UI.TweakUndo = New-Button 'Deshacer' $G.Undo
$UI.TweakUndo.Add_Click({ Undo-SelectedTweaks })
$UI.TweakUndo.Visible = $false
$UI.TweakView = New-Button 'Ver todos' $G.ViewGrid $false $false
$UI.TweakView.Add_Click({ $view = if ($App.TweakEasy) { 'Todo' } else { 'Facil' }; Update-Setting 'VistaOptimizar' $view; Set-TweakView $view })
$UI.TweakApply = New-Button 'Aplicar marcados' $G.Check $true
$UI.TweakApply.AutoSize = $false
$UI.TweakApply.Add_Click({ if ($App.TweakEasy) { Switch-SelectedProgram } else { Invoke-SelectedTweaks } })
$header.Actions.Controls.AddRange(@((New-AskButton 'Optimizar'), $UI.TweakFilter, $UI.TweakView, $UI.TweakSecurity, $UI.TweakTools, $UI.TweakUndo))
$card = New-Card 6
$card.Dock = 'Fill'
$UI.TweakList = New-List @(@('Ajuste', 270), @('Ahora', 118), @('Para qué', 128), @('Qué cambia', 420)) 0 $true 'AppList'
$UI.TweakList.IconSide = 30; $UI.TweakList.KeepGroups = $true
$UI.TweakList.Spare = @(2)
$UI.TweakList.Font = $Fonts.List; $UI.TweakList.StrongFont = $Fonts.Strong; $UI.TweakList.DetailColumn = 3
$UI.TweakList.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
$UI.TweakList.MultiSelect = $false
$UI.TweakList.EmptyText = 'Revisando Windows…'
$UI.TweakList.Add_SelectedIndexChanged({ Update-TweakDetail })
$card.Controls.Add($UI.TweakList)
# Arriba, lo importante de un vistazo: cómo está la PC, un botón para mejorarla y si trabaja sola.
$tuneCard = New-Card 12
$tuneCard.Dock = 'Top'; $tuneCard.Height = S 112; $tuneCard.Padding = Pad 16 8 16 8
$ringBox = New-Box 'Left' 0; $ringBox.Width = S 90
$UI.TuneRing = New-Object ScoreRing
$UI.TuneRing.Font = $Fonts.Title; $UI.TuneRing.Size = New-Object Drawing.Size((S 76), (S 76)); $UI.TuneRing.Location = New-Object Drawing.Point(0, (S 10))
$ringBox.Controls.Add($UI.TuneRing)
$tuneSide = New-Box 'Right' 0
$UI.TweakTune = New-Button 'Optimizar ahora' $G.Bolt $true
$UI.TweakTune.Margin = Pad 0
$UI.TweakTune.Add_Click({ Start-SystemAnalysis })
$tuneWidth = [Math]::Max($UI.TweakTune.Width, $UI.TweakOff.Width)
$tuneSide.Width = $tuneWidth + (S 16)
foreach ($entry in @(@($UI.TweakTune, 7), @($UI.TweakOff, 50))) {
    $entry[0].AutoSize = $false; $entry[0].Width = $tuneWidth
    $entry[0].Location = New-Object Drawing.Point((S 16), (S $entry[1])); $tuneSide.Controls.Add($entry[0])
}
$tuneBody = New-Box 'Fill'
$UI.TuneHead = New-Label 'Analizando tu PC…' $Fonts.Section '' $false
$UI.TuneHead.Dock = 'Top'; $UI.TuneHead.Height = S 25; $UI.TuneHead.AutoEllipsis = $true
$UI.TuneWhy = New-Label 'Miro memoria, procesador, discos y programas de fondo. No cambio nada.' $Fonts.Small 'muted' $false
$UI.TuneWhy.Dock = 'Top'; $UI.TuneWhy.Height = S 20; $UI.TuneWhy.AutoEllipsis = $true
$UI.TuneWhy.Add_TextChanged({ Set-TuneRoom }); $UI.TuneWhy.Add_SizeChanged({ if ($this.Width -ne $App.TuneWide) { $App.TuneWide = $this.Width; if ($form.IsHandleCreated) { [void]$form.BeginInvoke([Action]{ Set-TuneRoom }) } else { Set-TuneRoom } } })
$UI.ChkTune = New-Object ModernCheck
$UI.ChkTune.Font = $Fonts.Body; $UI.ChkTune.UseMnemonic = $false; $UI.ChkTune.Text = 'Optimizar solo'
$UI.ChkTune.AutoSize = $true; $UI.ChkTune.Margin = Pad 0 4 16 0
$UI.ChkTune.Add_CheckedChanged({ if (-not $App.Filling) { Set-AutoOptimize $this.Checked } })
# Los tres pueden ir juntos: el análisis suma lo que le sirve a cada uno y no toca lo que alguno necesita.
$usesFlow = New-Object Windows.Forms.FlowLayoutPanel
$usesFlow.Dock = 'Top'; $usesFlow.Height = S 52; $usesFlow.WrapContents = $true; $usesFlow.BackColor = [Drawing.Color]::Transparent
$usesLabel = New-Label 'La uso para:' $Fonts.Small 'muted'
$usesLabel.Margin = Pad 0 6 6 0
$usesFlow.Controls.Add($usesLabel)
$UI.UseChecks = @{}
foreach ($entry in @(@('juegos', 'Juegos'), @('internet', 'Internet'), @('oficina', 'Oficina'))) {
    $check = New-Object ModernCheck
    $check.Font = $Fonts.Small; $check.UseMnemonic = $false; $check.Text = $entry[1]; $check.Name = $entry[0]; $check.AutoSize = $true; $check.Margin = Pad 0 3 12 0
    $check.Add_CheckedChanged({
        if ($App.Filling) { return }
        Update-Setting 'Usos' @(foreach ($name in 'juegos', 'internet', 'oficina') { if ($UI.UseChecks[$name].Checked) { $name } })
        $UI.TuneHead.Text = 'Analizando de nuevo…'; Start-TuneRefresh
    })
    $UI.UseChecks[$entry[0]] = $check; $usesFlow.Controls.Add($check)
}
$UI.ChkSleep = New-Object ModernCheck
$UI.ChkSleep.Font = $Fonts.Body; $UI.ChkSleep.UseMnemonic = $false; $UI.ChkSleep.Text = 'Dormir lo que no uso'
$UI.ChkSleep.AutoSize = $true; $UI.ChkSleep.Margin = Pad 0 4 0 0
$UI.ChkSleep.Add_CheckedChanged({ if (-not $App.Filling) { Set-Sleep $this.Checked } })
$UI.ChkClose = New-Object ModernCheck
$UI.ChkClose.UseMnemonic = $false; $UI.ChkClose.Text = 'Cerrar lo que no uso'; $UI.ChkClose.AutoSize = $true
$UI.ChkClose.Add_CheckedChanged({ if (-not $App.Filling) { Set-CloseUnused $this.Checked } })
# Todo junto: en una ventana ancha entra en un renglón y la lista gana ese lugar.
foreach ($check in $UI.ChkTune, $UI.ChkSleep, $UI.ChkClose) { $check.Font = $Fonts.Small; $check.Margin = Pad 0 3 12 0; $usesFlow.Controls.Add($check) }
Add-Stack $tuneBody @($UI.TuneHead, $UI.TuneWhy, $usesFlow)
Add-Stack $tuneCard @($ringBox, $tuneSide, $tuneBody)
# Lo que se pierde con cada ajuste se ve siempre, antes de marcarlo.
$tweakCard = New-Card 14
$tweakCard.Dock = 'Bottom'; $tweakCard.Height = S 58; $tweakCard.Padding = Pad 18 8 18 6
$UI.TweakTitle = New-Label '' $Fonts.Strong '' $false
$UI.TweakTitle.Dock = 'Top'; $UI.TweakTitle.Height = S 22; $UI.TweakTitle.AutoEllipsis = $true
$UI.TweakDetail = New-Label '' $Fonts.Small 'muted' $false
$UI.TweakDetail.Dock = 'Fill'; $UI.TweakDetail.Add_TextChanged({ Set-DetailRoom $this 58 ([int]$App.Settled.AltoDetalle) })
$UI.TweakApplyBox = New-Box 'Right' 0
$UI.TweakApplyBox.Width = $UI.TweakApply.Width + (S 16)
$UI.TweakApply.Location = New-Object Drawing.Point((S 16), (S 3))
$UI.TweakApplyBox.Controls.Add($UI.TweakApply)
Add-Stack $tweakCard @($UI.TweakApplyBox, $UI.TweakTitle, $UI.TweakDetail)
$gripTop = New-Grip 'Top' $tuneCard 'AltoResumen' { Set-TuneRoom }
$gripLow = New-Grip 'Bottom' $tweakCard 'AltoDetalle' { Set-DetailRoom $UI.TweakDetail 58 ([int]$App.Settled.AltoDetalle) }
Add-Stack $page (@($header.Panel, $tuneCard, $gripTop) + @(New-GeminiCard 'Optimizar') + @((New-Box 'Bottom' 4), $tweakCard, $gripLow, $card))
Set-PageScroll $page 200

# ---------------------------------------------------------------- Juegos

$page = New-Page 'Juegos'
$UI.GameHero = New-Object GameHero
$UI.GameHero.Dock = 'Top'; $UI.GameHero.Height = S 152; $UI.GameHero.Scaling = S 100; $UI.GameHero.Scaling = $UI.GameHero.Scaling / 100
$UI.GameHero.Font = $Fonts.Body; $UI.GameHero.HeadingFont = $Fonts.Title; $UI.GameHero.SmallFont = $Fonts.Strong
$UI.GameSwitch = New-Button 'Activar modo juego' $G.Bolt $true $false
$UI.GameSwitch.Tag = 'game'
$UI.GameSwitch.Add_Click({ Set-GameAuto (-not (Get-Settings).ModoJuego) })
$UI.GameTweaks = New-Button 'Preparar Windows' $G.Settings $false $false
$UI.GameTweaks.Tag = 'game'
$UI.GameTweaks.Add_Click({ Show-GamePreparation })
$UI.GameHero.Controls.AddRange(@($UI.GameSwitch, $UI.GameTweaks))
$UI.GameHero.Add_Resize({ Set-GameHeroLayout })
function Set-GameHeroLayout {
    $wide = [Math]::Max($UI.GameSwitch.Width, $UI.GameTweaks.Width); $left = $UI.GameHero.Width - $wide - (S 22)
    # Angosto: los botones van abajo, uno al lado del otro, y el texto usa todo el ancho.
    if ($UI.GameHero.Height -gt (S 180)) {
        $UI.GameSwitch.SetBounds((S 22), (S 186), $wide, $UI.GameSwitch.Height); $UI.GameTweaks.SetBounds(((S 34) + $wide), (S 186), $wide, $UI.GameTweaks.Height)
        $UI.GameHero.TextWidth = $UI.GameHero.Width - (S 44); $UI.GameHero.Foot = S 52
        return
    }
    $UI.GameHero.Foot = 0
    $UI.GameSwitch.SetBounds($left, (S 34), $wide, $UI.GameSwitch.Height)
    $UI.GameTweaks.SetBounds($left, (S 84), $wide, $UI.GameTweaks.Height)
    $UI.GameHero.TextWidth = $left - (S 40)
}
$meters = New-Object Windows.Forms.TableLayoutPanel
$meters.Dock = 'Top'; $meters.Height = S 72; $meters.ColumnCount = 3; $meters.RowCount = 1
$UI.GameMeters = @{}
$position = 0
foreach ($entry in @(@('Cpu', 'Procesador', [GameHero]::Cyan), @('Memory', 'Memoria', [GameHero]::Violet), @('Quiet', 'Programas frenados', [GameHero]::Pink))) {
    [void]$meters.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 33.33)))
    $meter = New-Object GameMeter
    $meter.Caption = $entry[1]; $meter.Tone = $entry[2]; $meter.Number = '—'; $meter.Font = $Fonts.Small; $meter.NumberFont = $Fonts.Section; $meter.Scaling = $UI.GameHero.Scaling
    $meter.Dock = 'Fill'; $meter.Margin = Pad $(if ($position) { 6 } else { 0 }) 0 $(if ($position -lt 2) { 6 } else { 0 }) 0
    $meters.Controls.Add($meter, $position, 0); $UI.GameMeters[$entry[0]] = $meter; $position++
}
$panelCard = New-Card 10
$panelCard.Dock = 'Top'; $panelCard.Height = S 70
$UI.PanelText = New-Label '' $Fonts.Body 'muted' $false
$panelFlow = New-Flow 'Right'
$UI.PanelOn = New-Check 'Al jugar'
$UI.PanelOn.Margin = Pad 0 7 14 0
$UI.PanelOn.Add_CheckedChanged({ if (-not $App.Filling) { if (-not (Get-Settings).PanelVisto) { Show-PanelDialog; Update-PanelCard } else { Switch-PanelOn } } })
$UI.PanelFps = New-Button 'Activar FPS' $G.Bolt $false $false
$UI.PanelFps.Add_Click({ $ok = Start-FrameLink; Close-GamePanel; Sync-GamePanel; Update-PanelCard; Set-Status $(if ($ok) { 'Listo: ya puedo contar los FPS.' } else { 'Sin el permiso de Windows no puedo contar los FPS.' }) $(if ($ok) { 'accent' } else { 'warn' }) })
$UI.PanelShow = New-Button 'Ver ahora' $G.Photo $false $false
$UI.PanelShow.Add_Click({ Switch-PanelShown })
$UI.PanelSetup = New-Button 'Configurar…' $G.Settings $false $false
$UI.PanelSetup.Add_Click({ Show-PanelDialog })
$panelFlow.Controls.AddRange(@($UI.PanelOn, $UI.PanelFps, $UI.PanelShow, $UI.PanelSetup))
$panelCard.Padding = Pad 18 12 16 10
$panelIcon = New-Label $G.Pulse $Fonts.IconBig 'accent' $false
$panelIcon.Dock = 'Left'; $panelIcon.Width = S 44; $panelIcon.TextAlign = 'MiddleLeft'
$panelTitle = New-Label 'Métricas en pantalla' $Fonts.Strong '' $false
$panelTitle.Dock = 'Top'; $panelTitle.Height = S 22
$UI.PanelText.Dock = 'Fill'; $UI.PanelText.AutoEllipsis = $true; $UI.PanelText.Font = $Fonts.Small
$panelFlow.Padding = Pad 12 4 0 0
Add-Stack $panelCard @($panelIcon, $panelFlow, $panelTitle, $UI.PanelText)
$panelCard.Add_Resize({ Set-Compact $panelFlow ($this.Width - (S 300)) })
$fixCard = New-Card 10
$fixCard.Dock = 'Top'; $fixCard.Height = S 96; $fixCard.Padding = Pad 18 12 16 12
$fixHead = New-Box 'Top' 40
$fixFlow = New-Flow 'Right'
$UI.FixShow = New-Button 'Ver detalle' $G.Document $false $false
$UI.FixShow.Add_Click({ Show-GameFixes })
$fixFlow.Controls.Add($UI.FixShow)
$UI.FixTitle = New-Label 'Qué arreglé y qué falta' $Fonts.Section '' $false
$UI.FixTitle.Dock = 'Fill'; $UI.FixTitle.TextAlign = 'MiddleLeft'; $UI.FixTitle.AutoEllipsis = $true
Add-Stack $fixHead @($fixFlow, $UI.FixTitle)
$UI.FixBoard = New-Object FixBoard
$UI.FixBoard.Dock = 'Fill'; $UI.FixBoard.Font = $Fonts.Body; $UI.FixBoard.SmallFont = $Fonts.Small; $UI.FixBoard.StrongFont = $Fonts.Strong
$UI.FixBoard.DoneTitle = [Idioma]::T('Lo que arreglé'); $UI.FixBoard.LeftTitle = [Idioma]::T('Lo que falta')
$UI.FixBoard.DoneEmpty = [Idioma]::T('Todavía nada: se completa solo con el modo juego.'); $UI.FixBoard.LeftEmpty = [Idioma]::T('Nada: está todo listo para jugar.')
$UI.FixBoard.Notice = [Idioma]::T('Mirando cómo está la PC para jugar…')
$UI.FixBoard.Add_HeightWanted({ $fixCard.Height = $fixCard.Padding.Vertical + $fixHead.Height + $UI.FixBoard.Wanted })
$UI.FixBoard.Add_Click({ if ($UI.FixShow.Enabled) { Show-GameFixes } })
Add-Stack $fixCard @($fixHead, $UI.FixBoard)
$gameBar = New-Box 'Top' 44
$gameActions = New-Flow 'Right'
$UI.GameProfile = New-Button 'Perfil del juego…' $G.Document $false $false
$UI.GameProfile.Add_Click({ Show-GameProfile })
$UI.GameAdd = New-Button 'Agregar un juego' $G.Add $false $false
$UI.GameAdd.Add_Click({ Add-Game })
$UI.GameRemove = New-Button 'Quitar juego' $G.Remove $false $false
$UI.GameRemove.Add_Click({ Remove-Game })
$UI.GameTools = New-MenuButton 'Más' $G.Settings @(
    @('Qué arreglé y qué falta…', { Show-GameFixes }), @('Cerrar al jugar…', { Show-GameClose }), @('¿Mi PC corre este juego?…', { Start-GameCheck }), @('Historial por juego…', { Open-Tool 'historial' }), @('Copia de partidas…', { Open-Tool 'partidas' }), @('Mover juegos entre discos…', { Open-Tool 'mover' }), @('Ping por región…', { Start-RegionTest }), @('Métricas en pantalla…', { Show-PanelDialog }), @('Medir los FPS…', { Show-Page 'Diagnóstico'; Start-FpsTest @(Get-FpsTests) }), @('Medir y mejorar los juegos solo…', { Switch-FpsAuto }), @('Juegos quitados…', { Show-HiddenGames }))
$gameActions.Controls.AddRange(@((New-AskButton 'Juegos'), $UI.GameTools, $UI.GameProfile, $UI.GameAdd, $UI.GameRemove))
$UI.GameNote = New-Label 'Los marcados activan el modo juego.' $Fonts.Body 'muted' $false
$UI.GameNote.Dock = 'Fill'; $UI.GameNote.TextAlign = 'MiddleLeft'; $UI.GameNote.AutoEllipsis = $true
Add-Stack $gameBar @($gameActions, $UI.GameNote)
$gameBar.Add_Resize({ Set-Compact $gameActions ($this.Width - (S 100)) })
$card = New-Card 6
$card.Dock = 'Fill'
$UI.GameList = New-List @(@('Juego', 330), @('De dónde es', 170), @('Última vez', 130, $true), @('Con modo juego', 130, $true)) 0 $true
$UI.GameList.MultiSelect = $false
$UI.GameList.EmptyText = 'Todavía no encontré juegos. Los voy sumando cuando los abras.'
$UI.GameList.Add_ItemChecked({ if (-not $App.Filling -and $_.Item.Tag) { Set-GameChoice $_.Item.Tag $_.Item.Checked } })
$UI.GameList.Add_KeyDown({ if ($_.KeyCode -eq 'Delete') { $_.Handled = $true; Remove-Game } })
$card.Controls.Add($UI.GameList)
Add-Stack $page (@($UI.GameHero, (New-Box 'Top' 12)) + @(New-GeminiCard 'Juegos') + @($meters, (New-Box 'Top' 10), $fixCard, (New-Box 'Top' 8), $panelCard, (New-Box 'Top' 8), $gameBar, (New-Box 'Top' 6), (New-Box 'Bottom' 12), $card))
Set-PageScroll $page 110

# ---------------------------------------------------------------- Herramientas

$page = New-Page 'Herramientas'
$header = New-PageHeader 'Herramientas' 'Cosas que hacés vos cuando las necesitás. Elegí una y abajo te cuento qué hace.'
$card = New-Card 6
$card.Dock = 'Fill'
$UI.ToolList = New-List @(@('Herramienta', 290), @('Para', 120), @('Ahora', 390)) 2
$UI.ToolList.Font = $Fonts.List; $UI.ToolList.StrongFont = $Fonts.Strong
$UI.ToolList.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 40))
$UI.ToolList.MultiSelect = $false
$UI.ToolList.Add_SelectedIndexChanged({ Update-ToolDetail })
$UI.ToolList.Add_DoubleClick({ Invoke-Tool (Get-SelectedTool).Id })
$card.Controls.Add($UI.ToolList)
$toolCard = New-Card 14
$toolCard.Dock = 'Bottom'; $toolCard.Height = S 112; $toolCard.Padding = Pad 18 12 18 10
$UI.ToolTitle = New-Label '' $Fonts.Strong '' $false
$UI.ToolTitle.Dock = 'Top'; $UI.ToolTitle.Height = S 24; $UI.ToolTitle.AutoEllipsis = $true
$UI.ToolDetail = New-Label '' $Fonts.Small 'muted' $false
$UI.ToolDetail.Dock = 'Fill'; $UI.ToolDetail.Add_TextChanged({ Set-DetailRoom $this 112 })
$toolSide = New-Box 'Right' 0; $toolSide.Width = S 216
$UI.ToolAction = New-Button 'Abrir' '' $true $false
$UI.ToolAction.AutoSize = $false; $UI.ToolAction.Width = S 200; $UI.ToolAction.Location = New-Object Drawing.Point((S 16), (S 24))
$UI.ToolAction.Add_Click({ $tool = Get-SelectedTool; if ($tool) { Invoke-Tool $tool.Id } })
$toolSide.Controls.Add($UI.ToolAction)
Add-Stack $toolCard @($toolSide, $UI.ToolTitle, $UI.ToolDetail)
Add-Stack $page @($header.Panel, (New-Box 'Bottom' 8), $toolCard, (New-Box 'Bottom' 10), $card)
Set-PageScroll $page 170

# ---------------------------------------------------------------- Rendimiento

$perfParts = [ordered]@{
    cpu = @('Procesador', $G.Cpu); ram = @('Memoria', $G.Ram); gpu = @('Video', $G.Screen); disco = @('Disco', $G.Disk); red = @('Red', $G.Net); vent = @('Ventiladores', 'ventilador')
}
$App.PerfPart = 'cpu'; $App.PerfSeen = -1; $App.PerfNames = @{}
if (-not $launcherPath) { [PerfFans]::Folder = Join-Path $sourceFolder 'Icono' }

$page = New-Page 'Rendimiento'
$header = New-PageHeader 'Rendimiento' 'Cómo está trabajando tu PC en este momento. Tocá una pieza para verla en detalle.'
$perfTest = New-Button 'Prueba de velocidad' $G.Gauge $false $false
$perfTest.Add_Click({ Open-Tool 'velocidad' })
$perfPanel = New-Button 'Verlo mientras juego' $G.Game $false $false
$UI.Tips.SetToolTip($perfPanel, [Idioma]::T('Muestra FPS, temperatura y uso arriba del juego'))
$perfPanel.Add_Click({ Show-PanelDialog })
$perfBoost = New-MenuButton 'Aligerar' $G.Bolt @(
    @('Aligerar la PC ahora', { Start-Lighten }), @('Preparar para jugar', { Start-Lighten $true }), @('Qué trabaja de fondo', { Show-ProcessReport }), @('Qué usa la memoria', { Show-MemoryUse }))
$UI.Tips.SetToolTip($perfBoost, [Idioma]::T('Duerme lo que no usás, recupera memoria y te muestra la diferencia'))
$header.Actions.Controls.AddRange(@((New-AskButton 'Rendimiento'), $perfBoost, $perfTest, $perfPanel))

$perfTiles = New-Object Windows.Forms.TableLayoutPanel
$perfTiles.Dock = 'Top'; $perfTiles.Height = S 106; $perfTiles.Tag = 'page'; $perfTiles.ColumnCount = $perfParts.Count; $perfTiles.RowCount = 1
[void]$perfTiles.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 100)))
$UI.PerfTiles = [ordered]@{}
foreach ($id in $perfParts.Keys) {
    $tile = New-Object PerfTile
    $tile.Name = $id; $tile.Text = $perfParts[$id][0]; $tile.Glyph = $perfParts[$id][1]; $tile.Order = $UI.PerfTiles.Count; $tile.Zoom = $App.Scale
    $tile.Font = $Fonts.Section; $tile.ValueFont = $Fonts.Value; $tile.SmallFont = $Fonts.Small; $tile.GlyphFont = $Fonts.Icon
    if ($id -eq 'red') { $tile.Unit = 'red' } elseif ($id -eq 'vent') { $tile.Unit = 'rpm' }
    $tile.Dock = 'Fill'; $tile.Chosen = $id -eq $App.PerfPart
    $tile.Margin = Pad 0 0 $(if ($UI.PerfTiles.Count -lt $perfParts.Count - 1) { 10 } else { 0 }) 0
    $tile.Add_Click({ Select-PerfPart $this.Name })
    [void]$perfTiles.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', (100 / $perfParts.Count))))
    $perfTiles.Controls.Add($tile, $UI.PerfTiles.Count, 0); $UI.PerfTiles[$id] = $tile
}

$perfCard = New-Card 18
$perfCard.Dock = 'Fill'; $perfCard.Padding = Pad 14 14 20 10
$UI.PerfScene = New-Object PerfScene
$UI.PerfScene.Dock = 'Left'; $UI.PerfScene.Width = S 210; $UI.PerfScene.Zoom = $App.Scale
$UI.PerfScene.Font = $Fonts.Section; $UI.PerfScene.ValueFont = $Fonts.Hero; $UI.PerfScene.SmallFont = $Fonts.Small
$UI.PerfFans = New-Object PerfFans
$UI.PerfFans.Dock = 'Fill'; $UI.PerfFans.Zoom = $App.Scale; $UI.PerfFans.Visible = $false; $UI.PerfFans.EmptyText = [Idioma]::T('Midiendo…')
$UI.PerfFans.Font = $Fonts.Body; $UI.PerfFans.ValueFont = $Fonts.Value; $UI.PerfFans.SmallFont = $Fonts.Small; $UI.PerfFans.StrongFont = $Fonts.Strong
$UI.PerfChart = New-Object PerfChart
$UI.PerfChart.Dock = 'Fill'; $UI.PerfChart.Zoom = $App.Scale; $UI.PerfChart.EmptyText = [Idioma]::T('Midiendo…')
$UI.PerfChart.Font = $Fonts.Body; $UI.PerfChart.HeadingFont = $Fonts.Section; $UI.PerfChart.StrongFont = $Fonts.Strong; $UI.PerfChart.SmallFont = $Fonts.Small
$perfSpace = New-Box 'Left' 0; $perfSpace.Width = S 18
$UI.PerfMain = New-Box 'Fill' 0
Add-Stack $UI.PerfMain @($UI.PerfScene, $perfSpace, $UI.PerfChart)
Add-Stack $perfCard @($UI.PerfMain, $UI.PerfFans)

$perfUse = New-Card 16
$perfUse.Dock = 'Bottom'; $perfUse.Height = S 196; $perfUse.Padding = Pad 18 10 18 6
$perfUseTop = New-Box 'Top' 38
$UI.PerfUseTitle = New-Label '' $Fonts.Strong '' $false
$UI.PerfUseTitle.Dock = 'Fill'; $UI.PerfUseTitle.TextAlign = 'MiddleLeft'; $UI.PerfUseTitle.AutoEllipsis = $true
$perfLimit = New-Button 'Limitar un programa' $G.Down $false $false
$perfLimit.Dock = 'Right'; $perfLimit.Add_Click({ Show-ProgramLimits })
# Con los ventiladores: el lector de la placa madre, que se instala una vez, y qué refrigeración tiene.
$UI.PerfReader = New-Button 'Ver los de la placa madre' $G.Download $true $false
$UI.PerfReader.Dock = 'Right'; $UI.PerfReader.Visible = $false; $UI.PerfReader.Add_Click({ Install-FanReader })
$UI.ChkLiquid = New-Check 'Tengo refrigeración líquida'
$UI.PerfLiquid = New-Box 'Right' 0; $UI.PerfLiquid.Width = $UI.ChkLiquid.PreferredSize.Width + (S 14); $UI.PerfLiquid.Visible = $false
$UI.ChkLiquid.Location = New-Object Drawing.Point((S 4), (S 9)); $UI.PerfLiquid.Controls.Add($UI.ChkLiquid)
$UI.ChkLiquid.Checked = [bool](Get-Settings).RefriLiquida
$UI.ChkLiquid.Add_CheckedChanged({ if (-not $captureDir) { Update-Setting 'RefriLiquida' $this.Checked }; Update-PerfPage $false $false })
$UI.PerfSpeed = New-Button 'Cambiar velocidad' $G.Gauge $true $false
$UI.PerfSpeed.Dock = 'Right'; $UI.PerfSpeed.Visible = $false; $UI.PerfSpeed.Add_Click({ Show-FanSpeed })
$UI.PerfGuide = New-Button 'Conectar ventiladores' $G.Info $false $false
$UI.PerfGuide.Dock = 'Right'; $UI.PerfGuide.Visible = $false; $UI.PerfGuide.Add_Click({ Show-FanGuide })
$perfGap = New-Box 'Right' 0; $perfGap.Width = S 8
Add-Stack $perfUseTop @($perfLimit, $UI.PerfSpeed, $perfGap, $UI.PerfReader, $UI.PerfGuide, $UI.PerfLiquid, $UI.PerfUseTitle)
$UI.PerfRows = New-Object PerfRows
$UI.PerfRows.Dock = 'Fill'; $UI.PerfRows.Zoom = $App.Scale; $UI.PerfRows.Font = $Fonts.Body; $UI.PerfRows.SmallFont = $Fonts.Strong
$UI.PerfHealth = New-Object PerfHealth
$UI.PerfHealth.Dock = 'Fill'; $UI.PerfHealth.Zoom = $App.Scale; $UI.PerfHealth.Visible = $false; $UI.PerfHealth.Font = $Fonts.Body; $UI.PerfHealth.TitleFont = $Fonts.Section
# Los ventiladores girando, a la vista en todas las piezas. Al tocarlos se abre el detalle.
$UI.PerfCoolers = New-Object PerfFans
$UI.PerfCoolers.Dock = 'Right'; $UI.PerfCoolers.Width = S 400; $UI.PerfCoolers.Zoom = $App.Scale; $UI.PerfCoolers.Visible = $false; $UI.PerfCoolers.Cursor = [Windows.Forms.Cursors]::Hand
$UI.PerfCoolers.Font = $Fonts.Body; $UI.PerfCoolers.ValueFont = $Fonts.Value; $UI.PerfCoolers.SmallFont = $Fonts.Small; $UI.PerfCoolers.StrongFont = $Fonts.Strong
$UI.PerfCoolers.Add_Click({ Select-PerfPart 'vent' }); $UI.Tips.SetToolTip($UI.PerfCoolers, [Idioma]::T('Tus ventiladores ahora. Tocá para ver el detalle y cambiar la velocidad.'))
$UI.PerfRoom = New-Box 'Right' 24; $UI.PerfRoom.Width = S 24; $UI.PerfRoom.Visible = $false
Add-Stack $perfUse @($perfUseTop, $UI.PerfCoolers, $UI.PerfRoom, $UI.PerfRows, $UI.PerfHealth)
Add-Stack $page @($header.Panel, $perfTiles, (New-Box 'Top' 12), (New-Box 'Bottom' 8), $perfUse, (New-Box 'Bottom' 12), $perfCard)
Set-PageScroll $page 226

# ---------------------------------------------------------------- Diagnóstico

$page = New-Page 'Diagnóstico'
$header = New-PageHeader 'Diagnóstico' 'Qué le pasa a tu PC y qué podés hacer. Solo miro: no cambio nada.'
$UI.RestoreAll = New-Button 'Volver todo como estaba' $G.Undo $false $false
$UI.RestoreAll.Add_Click({ Show-RestoreAll })
$UI.DiagRun = New-Button 'Revisar de nuevo' $G.Refresh $true $false
$UI.DiagRun.Add_Click({ Start-Diagnosis })
$diagShare = New-MenuButton 'Compartir' $G.Photo @(@('Imagen con lo que ganó mi PC…', { Show-Share }), @('Informe para pedir ayuda…', { Save-HelpReport }))
$header.Actions.Controls.AddRange(@((New-AskButton 'Diagnóstico'), $diagShare, $UI.RestoreAll, $UI.DiagRun))
$diagCard = New-Card 14
$diagCard.Dock = 'Top'; $diagCard.Height = S 76; $diagCard.Padding = Pad 18 13 16 10
$UI.DiagHead = New-Label 'Revisando tu PC…' $Fonts.Section '' $false
$UI.DiagHead.Dock = 'Top'; $UI.DiagHead.Height = S 26; $UI.DiagHead.AutoEllipsis = $true
$UI.DiagText = New-Label 'Miro los momentos lentos, el arranque, la temperatura, el video y los cuelgues.' $Fonts.Body 'muted' $false
$UI.DiagText.Dock = 'Top'; $UI.DiagText.Height = S 24; $UI.DiagText.AutoEllipsis = $true
$UI.ChkSpikes = New-Check 'Anotar los momentos lentos' 12 12
$UI.ChkSpikes.Add_CheckedChanged({
    if ($App.Filling) { return }
    Update-Setting 'MirarPicos' $this.Checked
    if ($this.Checked) { [SlowWatch]::Start(); [LeakWatch]::Start(); $UI.SpikeTimer.Start() } else { [SlowWatch]::Stop(); [LeakWatch]::Stop(); $UI.SpikeTimer.Stop() }
})
$diagIcon = New-Label $G.Pulse $Fonts.IconBig 'accent' $false
$diagIcon.Dock = 'Left'; $diagIcon.Width = S 44; $diagIcon.TextAlign = 'MiddleLeft'
$diagCheck = New-Box 'Right' 0; $diagCheck.Width = $UI.ChkSpikes.PreferredSize.Width + (S 16)
$diagCheck.Controls.Add($UI.ChkSpikes)
$diagBody = New-Box 'Fill'
Add-Stack $diagBody @($UI.DiagHead, $UI.DiagText)
Add-Stack $diagCard @($diagIcon, $diagCheck, $diagBody)
$card = New-Card 6
$card.Dock = 'Fill'
$UI.DiagList = New-List @(@('Qué miré', 250), @('Estado', 110), @('Resultado', 440)) 2
$UI.DiagList.Font = $Fonts.List; $UI.DiagList.StrongFont = $Fonts.Strong
$UI.DiagList.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 40))
$UI.DiagList.MultiSelect = $false
$UI.DiagList.EmptyText = 'Revisando…'
$UI.DiagList.Add_SelectedIndexChanged({ Update-DiagDetail })
$UI.DiagList.Add_DoubleClick({ if ($UI.DiagAction.Parent.Visible) { Invoke-DiagAction } })
$card.Controls.Add($UI.DiagList)
$diagDetail = New-Card 14
$diagDetail.Dock = 'Bottom'; $diagDetail.Height = S 112; $diagDetail.Padding = Pad 18 12 18 10
$UI.DiagTitle = New-Label '' $Fonts.Strong '' $false
$UI.DiagTitle.Dock = 'Top'; $UI.DiagTitle.Height = S 24; $UI.DiagTitle.AutoEllipsis = $true
$UI.DiagDetail = New-Label '' $Fonts.Small 'muted' $false
$UI.DiagDetail.Dock = 'Fill'; $UI.DiagDetail.Add_TextChanged({ Set-DetailRoom $this 112 })
$diagSide = New-Box 'Right' 0; $diagSide.Width = S 216
$UI.DiagAction = New-Button 'Ver el detalle' '' $true $false
$UI.DiagAction.AutoSize = $false; $UI.DiagAction.Width = S 200; $UI.DiagAction.Location = New-Object Drawing.Point((S 16), (S 24))
$UI.DiagAction.Add_Click({ Invoke-DiagAction })
$diagSide.Controls.Add($UI.DiagAction)
Add-Stack $diagDetail @($diagSide, $UI.DiagTitle, $UI.DiagDetail)
Add-Stack $page @($header.Panel, $diagCard, (New-Box 'Top' 10), (New-Box 'Bottom' 8), $diagDetail, (New-Box 'Bottom' 10), $card)
Set-PageScroll $page 170

# ---------------------------------------------------------------- Asistente

$page = New-Page 'Asistente'
$header = New-PageHeader 'Asistente' 'Preguntame por tu PC o pedime que la limpie y la optimice. Contesta Gemini, de Google.'
$UI.AskData = New-Button 'Qué ve' $G.Info $false $false
$UI.AskData.Add_Click({ Show-AssistantData })
$UI.AskNew = New-Button 'Charla nueva' $G.Add $false $false
$UI.AskNew.Add_Click({ Reset-Chat })
$header.Actions.Controls.AddRange(@($UI.AskData, $UI.AskNew))

# Antes de la primera pregunta: qué se manda y a quién.
$UI.AskSetup = New-Card 18 'accent'
$UI.AskSetup.Dock = 'Top'; $UI.AskSetup.Height = S 96
$UI.AskSetupTitle = New-Label 'Antes de empezar' $Fonts.Section
$UI.AskSetupText = New-Label 'Contesta Gemini, por internet. Mirá qué se manda y, si estás de acuerdo, empezá.' $Fonts.Body 'muted'
$askFlow = New-Flow 'Right'
$UI.AskAgree = New-Button 'Ver y aceptar' '' $true $false
$UI.AskAgree.Add_Click({ Show-AssistantTerms })
$askFlow.Controls.Add($UI.AskAgree)
Set-Banner $UI.AskSetup $G.Chat $UI.AskSetupTitle $UI.AskSetupText $askFlow
$UI.AskSetupGap = New-Box 'Top' 12
$UI.AskSetup.Visible = $false; $UI.AskSetupGap.Visible = $false

$askCard = New-Card 18
$askCard.Dock = 'Fill'
$UI.Chat = New-Object Windows.Forms.RichTextBox
$UI.Chat.Dock = 'Fill'; $UI.Chat.ReadOnly = $true; $UI.Chat.BorderStyle = 'None'; $UI.Chat.DetectUrls = $false
$UI.Chat.ScrollBars = 'Vertical'; $UI.Chat.Font = $Fonts.Body; $UI.Chat.AccessibleName = 'Charla con el asistente'
$askCard.Controls.Add($UI.Chat)

# Debajo de la charla: preguntas para empezar o lo que propone la última respuesta.
$askOffers = New-Box 'Bottom' 50
$UI.AskOffers = New-Flow 'Fill'
$UI.AskOffers.AutoSize = $false; $UI.AskOffers.WrapContents = $true
$UI.AskOffers.Padding = Pad 0 8 0 0
$askOffers.Controls.Add($UI.AskOffers)

$askBar = New-Box 'Bottom' 58
$UI.AskText = New-Object Windows.Forms.TextBox
$UI.AskText.Multiline = $true; $UI.AskText.MaxLength = 1000; $UI.AskText.Font = $Fonts.Body; $UI.AskText.AccessibleName = 'Tu pregunta'
$UI.AskText.Add_KeyDown({ if ($_.KeyCode -eq 'Enter' -and -not $_.Shift) { $_.SuppressKeyPress = $true; if ($UI.AskSend.Enabled -and -not $App.Assist.Job) { Send-Question $UI.AskText.Text } } })
$askField = New-Field $UI.AskText 12 9
$askField.Dock = 'Fill'
$askSide = New-Box 'Right' 0
$UI.AskSend = New-Button 'Preguntar' $G.Send $true $false
$UI.AskSend.Margin = Pad 0
$UI.AskSend.Add_Click({ if ($App.Assist.Job) { Stop-Assistant } else { Send-Question $UI.AskText.Text } })
$askSide.Width = $UI.AskSend.Width + (S 10)
$askSide.Controls.Add($UI.AskSend)
$UI.AskSend.Location = New-Object Drawing.Point((S 10), (S 12))
Add-Stack $askBar @($askSide, $askField)
$App.Assist = @{ Estado = $null; Charla = New-Object Collections.Generic.List[object]; Job = $null; Tipo = ''; Desde = 0; Tuya = $false }
Add-Stack $page @($header.Panel, $UI.AskSetup, $UI.AskSetupGap, (New-Box 'Bottom' 12), $askBar, $askOffers, $askCard)
Set-PageScroll $page 60

# ---------------------------------------------------------------- Disco

$page = New-Page 'Disco'
$header = New-PageHeader 'Disco' 'Elegí una unidad o una carpeta para ver qué ocupa espacio. Doble clic para entrar en una carpeta.'
$UI.DiskSummary = $header.Subtitle
$UI.DiskDrive = New-Combo 150
$UI.DiskDrive.Margin = Pad 0 1 0 0
$UI.DiskUp = New-Button 'Subir' $G.Up
$UI.DiskUp.Add_Click({
    if (-not $App.DiskFolder) { return }
    $parent = [IO.Path]::GetDirectoryName($App.DiskFolder.TrimEnd('\'))
    if (-not $parent) { $parent = [IO.Path]::GetPathRoot($App.DiskFolder) }
    if ($parent -and $parent -ne $App.DiskFolder) { Start-DiskScan $parent }
})
$UI.DiskPick = New-Button 'Elegir carpeta' $G.Folder
$UI.DiskPick.Add_Click({
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Elegí la carpeta que querés analizar'
    if ($dialog.ShowDialog($form) -eq 'OK') { Start-DiskScan $dialog.SelectedPath }
})
$UI.DiskScan = New-Button 'Analizar unidad' $G.Refresh $true
$UI.DiskScan.Add_Click({ Start-DiskScan ($App.DiskRoots[[Math]::Max(0, $UI.DiskDrive.SelectedIndex)]) })
$UI.DiskHealth = New-MenuButton 'Más' $G.Disk @(@('Optimizar discos (SSD y rígidos)…', { Show-DriveOptimize }), @('Salud de los discos', { Show-DiskHealth }), @('Archivos grandes de todas las unidades…', { Start-BigFiles }))
$UI.Tips.SetToolTip($UI.DiskHealth, 'Optimizar discos, ver su salud y archivos grandes')
$UI.DiskView = New-Button 'Mapa' $G.ViewGrid $false $false
$UI.DiskView.Add_Click({ $view = if ($App.DiskMap) { 'Lista' } else { 'Mapa' }; Set-DiskView $view; Update-Setting 'VistaDisco' $view })
$header.Actions.Controls.AddRange(@((New-AskButton 'Disco'), $UI.DiskDrive, $UI.DiskHealth, $UI.DiskView, $UI.DiskUp, $UI.DiskPick, $UI.DiskScan))
$UI.DiskDrive.Add_SelectedIndexChanged({ Update-RecycleCard })

$recycle = New-Card 16
$recycle.Dock = 'Top'; $recycle.Height = S 76
$UI.RecycleTitle = New-Label 'Papelera' $Fonts.Strong
$UI.RecycleDetail = New-Label '' $Fonts.Small 'muted'
$recycleFlow = New-Flow 'Right'
$UI.RecycleOld = New-Button 'Vaciar lo viejo' $G.Clean
$UI.RecycleOld.Add_Click({ Invoke-RecyclePurge })
$UI.RecycleAll = New-Button 'Vaciar todo' $G.Remove
$UI.RecycleAll.Add_Click({ Invoke-RecycleEmpty })
$recycleFlow.Controls.AddRange(@($UI.RecycleOld, $UI.RecycleAll))
Set-Banner $recycle $G.Recycle $UI.RecycleTitle $UI.RecycleDetail $recycleFlow

$UI.VDisk = New-Card 16
$UI.VDisk.Dock = 'Top'; $UI.VDisk.Height = S 76; $UI.VDisk.Visible = $false
$vdiskTitle = New-Label 'Discos de WSL y Docker' $Fonts.Strong
$UI.VDiskDetail = New-Label '' $Fonts.Small 'muted'
$vdiskFlow = New-Flow 'Right'
$UI.VDiskCompact = New-Button 'Compactar' $G.Clean
$UI.VDiskCompact.Add_Click({ Invoke-CompactDisks })
$vdiskFlow.Controls.Add($UI.VDiskCompact)
Set-Banner $UI.VDisk $G.Disk $vdiskTitle $UI.VDiskDetail $vdiskFlow
$UI.VDiskGap = New-Box 'Top' 12
$UI.VDiskGap.Visible = $false

$UI.Moved = New-Card 16
$UI.Moved.Dock = 'Top'; $UI.Moved.Height = S 76; $UI.Moved.Visible = $false
$movedTitle = New-Label 'Carpetas llevadas a otro disco' $Fonts.Strong
$UI.MovedDetail = New-Label '' $Fonts.Small 'muted'
$movedFlow = New-Flow 'Right'
$UI.MovedShow = New-Button 'Ver y traer de vuelta' $G.Undo
$UI.MovedShow.Add_Click({ Show-MovedFolders })
$movedFlow.Controls.Add($UI.MovedShow)
Set-Banner $UI.Moved $G.Move $movedTitle $UI.MovedDetail $movedFlow
$UI.MovedGap = New-Box 'Top' 12
$UI.MovedGap.Visible = $false

$UI.AIFolders = New-Card 16
$UI.AIFolders.Dock = 'Top'; $UI.AIFolders.Height = S 76; $UI.AIFolders.Visible = $false
$aiFoldersTitle = New-Label 'Carpetas de IA' $Fonts.Strong
$UI.AIFoldersDetail = New-Label '' $Fonts.Small 'muted'
$aiFoldersFlow = New-Flow 'Right'
$UI.AIFoldersShow = New-Button 'Llevar a otro disco' $G.Move
$UI.AIFoldersShow.Add_Click({ Show-AIFolders })
$aiFoldersFlow.Controls.Add($UI.AIFoldersShow)
Set-Banner $UI.AIFolders $G.Robot $aiFoldersTitle $UI.AIFoldersDetail $aiFoldersFlow
$UI.AIFoldersGap = New-Box 'Top' 12
$UI.AIFoldersGap.Visible = $false

$UI.WinSpace = New-Card 16
$UI.WinSpace.Dock = 'Top'; $UI.WinSpace.Height = S 76
$winSpaceTitle = New-Label 'Espacio que guarda Windows' $Fonts.Strong
$UI.WinSpaceDetail = New-Label 'Versión anterior, hibernación, puntos de restauración y compresión.' $Fonts.Small 'muted'
$winSpaceFlow = New-Flow 'Right'
$UI.WinSpaceShow = New-Button 'Revisar' $G.Shield
$UI.WinSpaceShow.Add_Click({ Show-WindowsSpace })
$winSpaceFlow.Controls.Add($UI.WinSpaceShow)
Set-Banner $UI.WinSpace $G.Settings $winSpaceTitle $UI.WinSpaceDetail $winSpaceFlow
$UI.WinSpaceGap = New-Box 'Top' 12

$UI.Health = New-Card 16
$UI.Health.Dock = 'Top'; $UI.Health.Height = S 76
$healthTitle = New-Label 'Salud de los discos' $Fonts.Strong
$UI.HealthDetail = New-Label 'Preguntándole a Windows…' $Fonts.Small 'muted'
$healthFlow = New-Flow 'Right'
$healthButton = New-Button 'Ver discos' $G.Info
$healthButton.Add_Click({ Show-DiskHealth })
$healthFlow.Controls.Add($healthButton)
Set-Banner $UI.Health $G.Check $healthTitle $UI.HealthDetail $healthFlow
$UI.HealthIcon = @($UI.Health.Controls | Where-Object { $_ -is [Windows.Forms.Label] -and $_.Dock -eq 'Left' })[0]
$UI.HealthGap = New-Box 'Top' 12
$UI.Health.Visible = $false; $UI.HealthGap.Visible = $false

$card = New-Card 6
$card.Dock = 'Fill'
$UI.DiskList = New-List @(@('Nombre', 300), @('Tamaño', 110, $true), @('Del total', 90, $true), @('Archivos', 100, $true), @('Tipo', 90)) 0
$UI.DiskList.Spare = 4, 3
$UI.DiskList.EmptyText = 'Tocá «Analizar unidad» o elegí una carpeta.'
$UI.DiskList.Add_DoubleClick({
    $item = $UI.DiskList.SelectedItems | Select-Object -First 1
    if ($item -and $item.Tag.Directory) { Start-DiskScan $item.Tag.Path }
})
$UI.DiskMap = New-Object TreeMap
$UI.DiskMap.Dock = 'Fill'; $UI.DiskMap.Visible = $false
$UI.DiskMap.Font = $Fonts.Body; $UI.DiskMap.SmallFont = $Fonts.Small
$UI.DiskMap.EmptyText = $UI.DiskList.EmptyText
# La lista sigue siendo la que manda: el mapa elige en ella, y así los menús y las acciones son los mismos.
$UI.DiskMap.Add_SelectionChanged({
    $key = $this.SelectedKey
    foreach ($row in $UI.DiskList.Items) { $row.Selected = ($null -ne $key -and $row.Tag.Path -eq $key) }
})
$UI.DiskMap.Add_ItemActivate({
    $item = $UI.DiskList.SelectedItems | Select-Object -First 1
    if ($item -and $item.Tag.Directory) { Start-DiskScan $item.Tag.Path }
})
$UI.DiskMap.Add_MouseUp({
    param($origin, $mouse)
    if ($mouse.Button -eq 'Right' -and $this.SelectedKey) { $UI.DiskList.ContextMenuStrip.Show($UI.DiskList, $UI.DiskList.PointToClient($this.PointToScreen($mouse.Location))) }
})
$card.Controls.Add($UI.DiskList); $card.Controls.Add($UI.DiskMap)
Add-Stack $page @($header.Panel, $recycle, $UI.HealthGap, $UI.Health, $UI.AIFoldersGap, $UI.AIFolders, $UI.WinSpaceGap, $UI.WinSpace, $UI.VDiskGap, $UI.VDisk, $UI.MovedGap, $UI.Moved, (New-Box 'Top' 12), (New-Box 'Bottom' 12), $card)
# Con muchas tarjetas arriba, la lista conserva al menos este alto y la página se desplaza.
Set-PageScroll $page 260

# ---------------------------------------------------------------- Cuarentena

$page = New-Page 'Cuarentena'
$header = New-PageHeader 'Cuarentena' ''
$UI.QuarantineSummary = $header.Subtitle
$UI.QuarantineRestore = New-Button 'Restaurar' $G.Undo
$UI.QuarantineRestore.Add_Click({ Invoke-Restore })
$UI.QuarantineDelete = New-Button 'Eliminar ahora' $G.Remove
$UI.QuarantineDelete.Add_Click({ Invoke-QuarantineDelete $false })
$UI.QuarantineEmpty = New-Button 'Vaciar cuarentena' $G.Clean $true
$UI.QuarantineEmpty.Add_Click({ Invoke-QuarantineDelete $true })
$header.Actions.Controls.AddRange(@($UI.QuarantineRestore, $UI.QuarantineDelete, $UI.QuarantineEmpty))
$card = New-Card 6
$card.Dock = 'Fill'
$UI.QuarantineList = New-List @(@('Nombre', 260), @('Por qué', 280), @('Tamaño', 100, $true), @('Movido', 120, $true), @('Se borra', 110, $true)) 0 $true
$UI.QuarantineList.Spare = 3, 1
$UI.QuarantineList.EmptyText = 'La cuarentena está vacía'; $UI.QuarantineList.EmptyGlyph = $G.Shield; $UI.QuarantineList.StrongFont = $Fonts.Strong
$UI.QuarantineList.EmptyHint = 'Lo que quites desde Sugerencias o Disco espera acá antes de borrarse, por si te arrepentís.'
$card.Controls.Add($UI.QuarantineList)
Add-Stack $page @($header.Panel, (New-Box 'Bottom' 12), $card)

# ---------------------------------------------------------------- Historial

$page = New-Page 'Historial'
$header = New-PageHeader 'Historial' ''
$UI.HistorySummary = $header.Subtitle
$UI.HistoryDrive = New-Combo 80
$UI.HistoryDrive.Margin = Pad 0 1 8 0
$UI.HistoryRange = New-Combo 160
$UI.HistoryRange.Margin = Pad 0 1 0 0
foreach ($range in 'Últimos 30 días', 'Últimos 90 días', 'Último año') { [void]$UI.HistoryRange.Items.Add($range) }
$UI.HistoryRange.SelectedIndex = 0
foreach ($combo in $UI.HistoryDrive, $UI.HistoryRange) { $combo.Add_SelectedIndexChanged({ if (-not $App.Filling) { Update-HistoryPage } }) }
$historyGrowth = New-Button 'Qué creció' $G.Chart $false $false
$historyGrowth.Margin = Pad 8 0 0 0
$historyGrowth.Add_Click({ Show-Growth })
$historyShare = New-Button 'Compartir' $G.Photo $false $false
$historyShare.Add_Click({ Show-Share })
$historyLog = New-Button 'Ver registro' $G.Document $false $false
$historyLog.Margin = Pad 8 0 0 0
$historyLog.Add_Click({ Show-CleanupLog })
$header.Actions.Controls.AddRange(@($UI.HistoryDrive, $UI.HistoryRange, $historyShare, $historyGrowth, $historyLog))

function New-ChartCard([string]$title, [bool]$bars, [string]$empty) {
    $card = New-Card 18
    $card.Dock = 'Fill'
    $heading = New-Label $title $Fonts.Section
    $heading.Dock = 'Top'; $heading.AutoSize = $false; $heading.Height = S 34
    $chart = New-Object HistoryChart
    $chart.Dock = 'Fill'; $chart.Bars = $bars; $chart.Font = $Fonts.Body; $chart.SmallFont = $Fonts.Small
    $chart.EmptyText = $empty
    Add-Stack $card @($heading, $chart)
    return @{ Card = $card; Chart = $chart; Heading = $heading }
}
$freeCard = New-ChartCard 'Espacio libre' $false 'Todavía no hay mediciones suficientes. Con el piloto automático mido el disco cada media hora.'
$UI.FreeChart = $freeCard.Chart; $UI.FreeHeading = $freeCard.Heading
$freedCard = New-ChartCard 'Lo que liberé por mes' $true 'Todavía no liberé espacio en estos meses.'
$UI.FreedChart = $freedCard.Chart
$charts = New-Object Windows.Forms.TableLayoutPanel
$charts.Dock = 'Fill'; $charts.ColumnCount = 1; $charts.RowCount = 2
[void]$charts.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
foreach ($i in 0..1) { [void]$charts.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent', 50))) }
$freeCard.Card.Margin = Pad 0 0 0 14; $freedCard.Card.Margin = Pad 0
$charts.Controls.Add($freeCard.Card, 0, 0); $charts.Controls.Add($freedCard.Card, 0, 1)
Add-Stack $page @($header.Panel, (New-Box 'Bottom' 12), $charts)

# ---------------------------------------------------------------- Ajustes

$page = New-Page 'Ajustes'
$header = New-PageHeader 'Ajustes' 'Todo se guarda al instante.'
$scroll = New-Object SmoothScrollPanel
$scroll.Dock = 'Fill'; $scroll.Tag = ''
$UI.SettingsScroll = $scroll
$scroll.Padding = Pad 0 0 12 16

function New-SettingsCard([string]$title, [string]$subtitle, [double]$height) {
    $card = New-Card 22
    $card.Dock = 'Top'; $card.Height = S $height
    $heading = New-Label $title $Fonts.Section
    $heading.Location = New-Object Drawing.Point((S 22), (S 18))
    $card.Controls.Add($heading)
    if ($subtitle) {
        $sub = New-Label $subtitle $Fonts.Small 'muted'
        $sub.Location = New-Object Drawing.Point((S 22), (S 44))
        $card.Controls.Add($sub)
    }
    return $card
}

function New-NumberRow($card, [double]$y, [string]$before, [string]$after, [string]$setting, [int]$min, [int]$max) {
    $label = New-Label $before $Fonts.Body
    $label.Location = New-Object Drawing.Point((S 22), (S ($y + 4)))
    $number = New-Object ModernNumber
    $number.Maximum = $max; $number.Minimum = $min
    $number.Font = $Fonts.Body
    $number.Size = New-Object Drawing.Size((S 112), (S 29))
    $number.Name = $setting
    $card.Controls.Add($label)
    $number.Location = New-Object Drawing.Point(($label.Left + $label.PreferredWidth + (S 8)), (S $y))
    $tail = New-Label $after $Fonts.Body 'muted'
    $tail.Location = New-Object Drawing.Point(($number.Right + (S 8)), (S ($y + 4)))
    $card.Controls.Add($number); $card.Controls.Add($tail)
    $number.Add_ValueChanged({ if (-not $App.Filling) { Update-Setting $this.Name ([int]$this.Value) } })
    $UI["Num$setting"] = $number
    $App.NumberRows += @{ Label = $label; Number = $number; Tail = $tail }
}

# Modo autónomo.
$autoCard = New-SettingsCard 'Modo autónomo' 'Qué hago solo, sin preguntarte.' 768
$UI.ChkAuto = New-Check 'Limpiar solo lo que está en nivel Automático, sin preguntar' 22 80
$UI.ChkAuto.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'AutoLimpieza' $this.Checked; Update-Home } })
$UI.ChkTray = New-Check 'Quedarme en la bandeja y arrancar con Windows' 22 112
$UI.ChkTray.Add_CheckedChanged({ if (-not $App.Filling) { Set-Autonomy $this.Checked } })
$trayNote = New-Label 'Mido el espacio libre cada 30 minutos, limpio cuando hace falta y te aviso con una notificación.' $Fonts.Small 'muted'
$trayNote.Location = New-Object Drawing.Point((S 42), (S 138))
$autoCard.Controls.AddRange(@($UI.ChkAuto, $UI.ChkTray, $trayNote))
New-NumberRow $autoCard 174 'Limpiar también cuando queden menos de' 'GB en el disco del sistema' 'UmbralGB' 1 2000
New-NumberRow $autoCard 212 'Vaciar de la Papelera lo que tenga más de' 'días (0 = nunca)' 'DiasPapelera' 0 365
New-NumberRow $autoCard 250 'Borrar definitivamente de la cuarentena después de' 'días' 'DiasCuarentena' 1 365
New-NumberRow $autoCard 288 'Sugerir archivos que no usás hace más de' 'días' 'DiasSinUso' 7 3650
$UI.ChkQuiet = New-Check 'No molestar mientras jugás, presentás o usás algo en pantalla completa' 22 330
$UI.ChkQuiet.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'NoMolestar' $this.Checked } })
$UI.ChkHotkey = New-Check 'Abrirme con Ctrl+Alt+L desde cualquier lado' 22 362
$UI.ChkHotkey.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'AtajoGlobal' $this.Checked; Set-HotKey $this.Checked } })
$UI.ChkAdmin = New-Check 'Abrirme siempre como administrador' 22 394
$UI.ChkAdmin.Add_CheckedChanged({ if (-not $App.Filling) { Set-AdminMode $this.Checked } })
$adminNote = New-Label 'Windows te pregunta una vez al abrirme, y no de nuevo por cada cosa. Desde la bandeja arranco sin ese permiso.' $Fonts.Small 'muted'
$adminNote.Location = New-Object Drawing.Point((S 42), (S 420))
$UI.ChkWeekly = New-Check 'Mandarme un resumen cada semana: lo que liberé, cómo viene el disco y qué creció' 22 464
$UI.ChkWeekly.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'ResumenSemanal' $this.Checked } })
$UI.ChkExplorer = New-Check 'Agregar «Analizar con NitroSweep» al clic derecho de las carpetas' 22 496
$UI.ChkExplorer.Add_CheckedChanged({
    if ($App.Filling) { return }
    if (-not $launcherPath) { Set-Status 'Esto funciona solo desde el programa compilado.' 'warn'; return }
    try { Set-ExplorerMenu $this.Checked $launcherPath; Set-Status $(if ($this.Checked) { 'Listo: hacé clic derecho en una carpeta y elegí «Analizar con NitroSweep». En Windows 11 está en «Mostrar más opciones».' } else { 'Listo: lo quité del clic derecho.' }) 'accent' }
    catch { Show-Error $_.Exception.Message }
})
$UI.ChkGemini = New-Check 'Que Gemini me ayude solo: al analizar, al abrir Arranque o Juegos y al terminar una partida' 22 528
$UI.ChkGemini.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'GeminiAyuda' $this.Checked; if ($this.Checked -and -not (Test-AssistantAlone (Get-Settings))) { Show-AssistantTerms; Sync-SettingsPage } } })
$UI.ChkMotion = New-Check 'Animaciones de la interfaz' 22 560
$UI.ChkMotion.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'Animaciones' $this.Checked; [Motion]::Off = -not $this.Checked } })
$UI.ChkPoint = New-Check 'Crear un punto de restauración de Windows antes de varios cambios que piden permiso' 22 592
$UI.ChkPoint.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'PuntoRestauracion' $this.Checked } })
$UI.ChkInstalls = New-Check 'Anotar qué deja cada programa que instalo, para quitarlo completo' 22 624
$UI.ChkInstalls.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'VigilarInstalaciones' $this.Checked; Set-InstallWatch $this.Checked } })
$languageLabel = New-Label $(if ([Idioma]::English) { 'Language' } else { 'Idioma · Language' }) $Fonts.Body
$languageLabel.Location = New-Object Drawing.Point((S 22), (S 664))
$UI.LanguageCombo = New-Combo 200
$UI.LanguageCombo.Location = New-Object Drawing.Point((S 170), (S 658)); $UI.LanguageCombo.AccessibleName = 'Idioma · Language'
foreach ($name in 'El de Windows', 'Español', 'English') { [void]$UI.LanguageCombo.Items.Add($name) }
$UI.LanguageCombo.Add_SelectedIndexChanged({
    if ($App.Filling) { return }
    Update-Setting 'Idioma' @('auto', 'es', 'en')[$this.SelectedIndex]
    Set-Status 'Listo: cambio de idioma la próxima vez que me abras. Para que sea ahora, tocá Salir en el ícono de la bandeja y abrime de nuevo.' 'accent'
})
$letterLabel = New-Label 'Tamaño de la letra' $Fonts.Body
$letterLabel.Location = New-Object Drawing.Point((S 22), (S 704))
$UI.LetterCombo = New-Combo 200
$UI.LetterCombo.Location = New-Object Drawing.Point((S 170), (S 698)); $UI.LetterCombo.AccessibleName = 'Tamaño de la letra'
foreach ($name in 'Pequeña', 'Mediana', 'Grande') { [void]$UI.LetterCombo.Items.Add($name) }
$UI.LetterCombo.Add_SelectedIndexChanged({
    if ($App.Filling) { return }
    Update-Setting 'Letra' @('Pequena', 'Mediana', 'Grande')[$this.SelectedIndex]
    $UI.ZoomTimer.Stop(); $UI.ZoomTimer.Start()
})
$letterNote = New-Label 'Además se adapta sola: en una ventana o pantalla más grande, crece todo junto.' $Fonts.Small 'muted'
$letterNote.Location = New-Object Drawing.Point((S 22), (S 734))
$autoCard.Controls.AddRange(@($letterLabel, $UI.LetterCombo, $letterNote))
$autoCard.Controls.AddRange(@($UI.ChkQuiet, $UI.ChkHotkey, $UI.ChkAdmin, $adminNote, $UI.ChkWeekly, $UI.ChkExplorer, $UI.ChkGemini, $UI.ChkMotion, $UI.ChkPoint, $UI.ChkInstalls, $languageLabel, $UI.LanguageCombo))

# Niveles por categoría.
$levelCard = New-SettingsCard 'Qué hacer con cada categoría' 'Automático: lo hago solo.  Sugerido: te lo muestro y decidís vos.  Nunca: no lo toco.' (84 + 38 * @($Categories.Keys | Where-Object { -not $Categories[$_].APedido }).Count)
$UI.LevelCombos = @{}
$y = 80
foreach ($key in $Categories.Keys) {
    $info = $Categories[$key]
    if ($info.APedido) { continue }
    $name = New-Label $info.Nombre $Fonts.Body
    $name.Location = New-Object Drawing.Point((S 22), (S ($y + 4)))
    $kind = New-Label $(if ($info.Tipo -eq 'cache') { 'caché' } else { 'sugerencia' }) $Fonts.Small 'muted'
    $kind.Location = New-Object Drawing.Point((S 270), (S ($y + 6)))
    $combo = New-Combo 150
    $combo.Name = $key; $combo.Tag = $kind
    foreach ($level in $LevelNames.Keys) { if ($level -ne 'Automatico' -or -not $info.SoloPreguntar) { [void]$combo.Items.Add($LevelNames[$level]) } }
    $combo.Location = New-Object Drawing.Point((S 370), (S $y))
    $combo.Add_SelectedIndexChanged({
        if ($App.Filling) { return }
        $settings = Get-Settings
        $chosen = [string]$this.SelectedItem
        $settings.Niveles[$this.Name] = @($LevelNames.Keys | Where-Object { $LevelNames[$_] -eq $chosen })[0]
        Save-Settings $settings
        if ($App.Loaded) { Fill-CacheList }
    })
    $levelCard.Controls.AddRange(@($name, $kind, $combo))
    $UI.LevelCombos[$key] = $combo
    $y += 38
}

# Carpetas.
$folderCard = New-SettingsCard 'Carpetas' '' 280
function New-FolderBox($card, [int]$column, [string]$title, [string]$note, [string]$setting) {
    $half = New-Box 'None'
    $half.Name = "Mitad$column"
    $half.Location = New-Object Drawing.Point((S 22), (S 50)); $half.Height = S 212
    $heading = New-Label $title $Fonts.Strong '' $false
    $heading.Dock = 'Top'; $heading.Height = S 22
    $sub = New-Label $note $Fonts.Small 'muted' $false
    $sub.Dock = 'Top'; $sub.Height = S 38; $sub.AutoEllipsis = $true
    $box = New-Object Windows.Forms.ListBox
    $box.Font = $Fonts.Body
    $box.IntegralHeight = $false
    $box.Name = $setting
    $field = New-Field $box 8 8
    $field.Dock = 'Fill'
    $flow = New-Flow 'Bottom'
    $flow.Padding = Pad 0 8 0 0
    $add = New-Button 'Agregar' $G.Add $false $false
    $add.Name = $setting
    $add.Add_Click({
        $dialog = New-Object Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Elegí una carpeta'
        if ($dialog.ShowDialog($form) -ne 'OK') { return }
        $settings = Get-Settings
        $current = @($settings[$this.Name])
        if ($current -notcontains $dialog.SelectedPath) { $settings[$this.Name] = @($current + $dialog.SelectedPath) }
        Save-Settings $settings
        Sync-SettingsPage
    })
    $remove = New-Button 'Quitar' $G.Remove $false $false
    $remove.Name = $setting
    $remove.Add_Click({
        $box = $UI["Box$($this.Name)"]
        if ($box.SelectedIndex -lt 0) { return }
        $settings = Get-Settings
        $settings[$this.Name] = @($settings[$this.Name] | Where-Object { $_ -ne $box.SelectedItem })
        Save-Settings $settings
        Sync-SettingsPage
    })
    $add.Margin = Pad 0
    $flow.Controls.AddRange(@($add, $remove))
    Add-Stack $half @($heading, $sub, $flow, $field)
    $card.Controls.Add($half)
    $UI["Box$setting"] = $box
}
New-FolderBox $folderCard 0 'Carpetas vigiladas' 'Ahí busco instaladores viejos, duplicados y archivos grandes.' 'CarpetasVigiladas'
New-FolderBox $folderCard 1 'Nunca tocar' 'Nada dentro de estas carpetas se limpia ni se sugiere.' 'Exclusiones'

# Una al lado de la otra o, si la tarjeta es angosta, una debajo de la otra.
function Set-FolderHalves {
    $stacked = $folderCard.Height -gt (S 400)
    $width = if ($stacked) { $folderCard.Width - (S 44) } else { [int](($folderCard.Width - (S 68)) / 2) }
    foreach ($half in @($folderCard.Controls | Where-Object { $_.Name -like 'Mitad*' })) {
        $half.Width = $width
        if ($half.Name -eq 'Mitad1') { $half.Location = if ($stacked) { New-Object Drawing.Point((S 22), (S 276)) } else { New-Object Drawing.Point(((S 46) + $width), (S 50)) } }
    }
}
$folderCard.Add_Resize({ Set-FolderHalves })

# Datos.
$dataCard = New-SettingsCard 'Datos y registro' "NitroSweep $appVersion · los datos se guardan en $dataFolder" 186
$dataFlow = New-Flow 'None'
$dataFlow.Location = New-Object Drawing.Point((S 14), (S 80))
$openLog = New-Button 'Abrir registro' $G.Document $false $false
$openLog.Add_Click({ if ([IO.File]::Exists($logFile)) { Start-AsUser "$env:SystemRoot\notepad.exe" ('"{0}"' -f $logFile) } else { Set-Status 'Todavía no hay registro.' } })
$openData = New-Button 'Abrir carpeta de datos' $G.Folder $false $false
$openData.Add_Click({ Start-Process explorer.exe -ArgumentList ('"{0}"' -f $dataFolder) })
$forget = New-Button 'Olvidar lo aprendido' $G.Undo $false $false
$forget.Add_Click({
    if (Show-Dialog 'Olvidar lo aprendido' 'Vuelvo a sugerirte lo que descartaste y olvido qué categorías aceptás siempre. Tus ajustes no cambian.' 'Olvidar' 'Cancelar') {
        Reset-Learning
        Sync-SettingsPage
        Set-Status 'Listo. Empiezo a aprender de cero.' 'accent'
    }
})
$dataFlow.Controls.AddRange(@($openLog, $openData, $forget))
$dataFlow2 = New-Flow 'None'
$dataFlow2.Location = New-Object Drawing.Point((S 14), (S 128))
$monthly = New-Button 'Ver el historial' $G.Chart $false $false
$monthly.Add_Click({ Show-Page 'Historial' })
$export = New-Button 'Exportar ajustes' $G.Save $false $false
$export.Add_Click({
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter = 'Ajustes de NitroSweep (*.json)|*.json'
    $dialog.FileName = 'NitroSweep - ajustes.json'
    if ($dialog.ShowDialog($form) -ne 'OK') { return }
    try { Export-AppSettings $dialog.FileName; Set-Status 'Guardé tus ajustes y lo aprendido.' 'accent' } catch { Show-Error $_.Exception.Message }
})
$import = New-Button 'Importar ajustes' $G.Folder $false $false
$import.Add_Click({
    $dialog = New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter = 'Ajustes de NitroSweep (*.json)|*.json'
    if ($dialog.ShowDialog($form) -ne 'OK') { return }
    if (-not (Show-Dialog 'Importar ajustes' 'Reemplazo tus ajustes y lo aprendido por los del archivo. Las rutas que no existan en esta computadora se ignoran.' 'Importar' 'Cancelar')) { return }
    try {
        $settings = Import-AppSettings $dialog.FileName
        Sync-SettingsPage
        Set-Autonomy ([bool]$settings.Bandeja)
        Set-HotKey ([bool]$settings.AtajoGlobal)
        Set-Status 'Listo, importé los ajustes.' 'accent'
        Start-ImportedTweaks $dialog.FileName
    } catch { Show-Error $_.Exception.Message }
})
$dataFlow2.Controls.AddRange(@($monthly, $export, $import))
$dataCard.Controls.AddRange(@($dataFlow, $dataFlow2))

# IA local: opcional, se instala y desinstala desde acá.
$aiCard = New-SettingsCard 'IA local' 'Opcional. Aprende qué sugerencias aceptás y elige el mejor momento para limpiar. Funciona sin internet.' 196
$UI.ModelStatus = New-Label '' $Fonts.Body
$UI.ModelStatus.Location = New-Object Drawing.Point((S 22), (S 84))
$UI.ModelDetail = New-Label '' $Fonts.Small 'muted'
$UI.ModelDetail.Location = New-Object Drawing.Point((S 22), (S 108))
$aiFlow = New-Flow 'None'
$aiFlow.Location = New-Object Drawing.Point((S 14), (S 147))
$UI.AiInstall = New-Button 'Instalar la IA' $G.Robot $true
$UI.AiInstall.Add_Click({
    try { Install-AIEngine } catch { Show-Error $_.Exception.Message; return }
    Sync-SettingsPage
    Set-Status 'IA local instalada. Aprende de cada sugerencia que aceptes o descartes.' 'accent'
})
$UI.AiUninstall = New-Button 'Desinstalar la IA' $G.Remove $false
$UI.AiUninstall.Add_Click({
    if (-not (Show-Dialog 'Desinstalar la IA' 'Borro el modelo y todo lo que aprendió. Las sugerencias vuelven a ordenarse solo con reglas y la limpieza automática pasa a ser una vez por semana.' 'Desinstalar' 'Cancelar')) { return }
    try { Uninstall-AIEngine } catch { Show-Error $_.Exception.Message; return }
    Sync-SettingsPage
    Set-Status 'Listo, desinstalé la IA local.' 'accent'
})
$aiFlow.Controls.AddRange(@($UI.AiInstall, $UI.AiUninstall))
$aiCard.Controls.AddRange(@($UI.ModelStatus, $UI.ModelDetail, $aiFlow))

# Actualizaciones y proyecto.
$App.ForAll = [bool]$captureDir
if ($launcherPath -and -not $captureDir) { $kind = Get-InstallKind $launcherPath; $App.ForAll = $kind.Tipo -eq 'Inno' -and $kind.Todos }
$updateCard = New-SettingsCard 'Actualizaciones' "Tenés la versión $appVersion. Las versiones nuevas se publican en GitHub." 250
$UI.ChkUpdate = New-Check 'Actualizarme sola cuando salga una versión nueva' 22 80
$UI.ChkUpdate.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'ActualizarSolo' $this.Checked } })
$updateNote = New-Label 'Me fijo al abrirme y cada 5 minutos. Espero a quedar libre y la instalo sola. Si lo apagás, te aviso igual y la instalás vos.' $Fonts.Small 'muted'
$updateNote.Location = New-Object Drawing.Point((S 42), (S 106))
$updateFlow = New-Flow 'None'
$updateFlow.Location = New-Object Drawing.Point((S 14), (S 152))
$checkNow = New-Button 'Buscar ahora' $G.Refresh $false $false
$checkNow.Add_Click({
    if (-not $launcherPath) { Set-Status 'Las actualizaciones funcionan solo desde el programa compilado.' 'warn'; return }
    Start-UpdateCheck $true
})
$repoLink = New-Object Windows.Forms.LinkLabel
$repoLink.Text = ($repoUrl -replace '^https://', '')
$repoLink.AutoSize = $true; $repoLink.Font = $Fonts.Body; $repoLink.UseMnemonic = $false
$repoLink.LinkBehavior = 'HoverUnderline'
$repoLink.Margin = Pad 14 9 0 0
$repoLink.Add_LinkClicked({ Start-AsUser $repoUrl })
$newsButton = New-Button 'Novedades' $G.Info $false $false
$newsButton.Add_Click({ Show-News '' })
$backButton = New-Button 'Volver a la anterior' $G.Undo $false $false
$backButton.Add_Click({ Start-Rollback })
$updateFlow.Controls.AddRange(@($checkNow, $newsButton, $repoLink))
$moveFlow = New-Flow 'None'
$moveFlow.Location = New-Object Drawing.Point((S 14), (S 196))
$moveFlow.Controls.Add($backButton)
if ($App.ForAll) {
    # En Archivos de programa Windows pide permiso en cada versión; en la carpeta del usuario, nunca.
    $moveButton = New-Button 'Actualizarme sin pedir permiso' $G.Bolt $false $false
    $moveButton.Add_Click({ Start-InstallMove })
    $moveFlow.Controls.Add($moveButton)
}
$updateCard.Controls.AddRange(@($UI.ChkUpdate, $updateNote, $updateFlow, $moveFlow))

Add-Stack $scroll @($autoCard, (New-Box 'Top' 14), $aiCard, (New-Box 'Top' 14), $levelCard, (New-Box 'Top' 14), $folderCard, (New-Box 'Top' 14), $updateCard, (New-Box 'Top' 14), $dataCard)
Add-Stack $page @($header.Panel, $scroll)

[Splash]::Report(0.85, '')
# ---------------------------------------------------------------- Menús contextuales

function New-ContextMenu($list, [bool]$quarantine, [bool]$exclude) {
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $menu.Font = $Fonts.Body
    $open = $menu.Items.Add('Abrir ubicación')
    $open.Add_Click({ $item = $this.Owner.SourceControl.SelectedItems | Select-Object -First 1; if ($item) { Open-Location (Get-TagPaths $item.Tag | Select-Object -First 1) } })
    $copy = $menu.Items.Add('Copiar ruta')
    $copy.Add_Click({
        $item = $this.Owner.SourceControl.SelectedItems | Select-Object -First 1
        if ($item) { [Windows.Forms.Clipboard]::SetText(((Get-TagPaths $item.Tag) -join "`r`n")) }
    })
    if ($quarantine) {
        $move = $menu.Items.Add('Mover a la cuarentena')
        $move.Add_Click({ Invoke-DiskQuarantine })
        $elsewhere = $menu.Items.Add('Llevar a otro disco…')
        $elsewhere.Add_Click({ Invoke-MoveToDrive })
        [void]$menu.Items.Add('-')
        $what = $menu.Items.Add('¿Qué es esto?')
        $what.Add_Click({ $item = $this.Owner.SourceControl.SelectedItems | Select-Object -First 1; if ($item) { Show-PathExplanation (Get-TagPaths $item.Tag | Select-Object -First 1) } })
    }
    if ($exclude) {
        [void]$menu.Items.Add('-')
        $never = $menu.Items.Add('No tocar nunca')
        $never.Add_Click({
            $item = $this.Owner.SourceControl.SelectedItems | Select-Object -First 1
            if (-not $item) { return }
            $settings = Get-Settings
            $settings.Exclusiones = @(@($settings.Exclusiones) + (Get-TagPaths $item.Tag) | Select-Object -Unique)
            Save-Settings $settings
            $this.Owner.SourceControl.Items.Remove($item)
            Sync-SettingsPage
            Set-Status 'Listo: no lo voy a tocar más. Lo podés quitar en Ajustes.' 'accent'
        })
    }
    $list.ContextMenuStrip = $menu
    $App.Menus.Add($menu)
}
New-ContextMenu $UI.CacheList $false $true
New-ContextMenu $UI.SuggestList $false $true
New-ContextMenu $UI.DiskList $true $false
$UI.SuggestList.Add_DoubleClick({ Show-SuggestionDetail })
$appMenu = New-Object Windows.Forms.ContextMenuStrip
$appMenu.Font = $Fonts.Body
$appOpen = $appMenu.Items.Add('Abrir su carpeta')
$appOpen.Add_Click({ $program = Get-SelectedApp; if ($program -and $program.Carpeta) { Open-Location $program.Carpeta } else { Set-Status 'No sé en qué carpeta está.' 'warn' } })
$UI.AppMenuIgnore = $appMenu.Items.Add('Ignorar sugerencia')
$UI.AppMenuIgnore.Add_Click({ Switch-AppIgnored })
$appUninstall = $appMenu.Items.Add('Desinstalar')
$appUninstall.Add_Click({ Invoke-AppRemoval })
$appForce = $appMenu.Items.Add('Forzar desinstalación…')
$appForce.Add_Click({ Invoke-ForcedRemoval })
[void]$appMenu.Items.Add('-')
$appMark = $appMenu.Items.Add('Marcar o desmarcar')
$appMark.Add_Click({ $program = Get-SelectedApp; if ($program) { $UI.AppList.SetMarked($program.Id, ($UI.AppList.Marked -notcontains $program.Id)) } })
$appClear = $appMenu.Items.Add('Desmarcar todas')
$appClear.Add_Click({ foreach ($id in $UI.AppList.Marked) { $UI.AppList.SetMarked($id, $false) } })
$UI.AppList.ContextMenuStrip = $appMenu
$App.Menus.Add($appMenu)
New-ContextMenu $UI.QuarantineList $false $false
$startupMenu = New-Object Windows.Forms.ContextMenuStrip
$startupMenu.Font = $Fonts.Body
$UI.StartupMenuSwitch = $startupMenu.Items.Add('Apagar')
$UI.StartupMenuSwitch.Add_Click({ Switch-SelectedStartup })
$startupOpen = $startupMenu.Items.Add('Abrir ubicación')
$startupOpen.Add_Click({ $entry = Get-SelectedStartup; if ($entry -and $entry.Programa) { Open-Location $entry.Programa } else { Set-Status 'No sé en qué carpeta está.' 'warn' } })
$UI.StartupList.ContextMenuStrip = $startupMenu
$App.Menus.Add($startupMenu)
$tweakMenu = New-Object Windows.Forms.ContextMenuStrip
$tweakMenu.Font = $Fonts.Body
$tweakAdvised = $tweakMenu.Items.Add('Marcar los que convienen')
$tweakAdvised.Add_Click({ foreach ($item in $UI.TweakList.Items) { if ($item.Tag.Estado -eq 'Recomendado') { $item.Checked = $true } } })
$tweakClear = $tweakMenu.Items.Add('Desmarcar todo')
$tweakClear.Add_Click({ foreach ($item in $UI.TweakList.Items) { $item.Checked = $false } })
$UI.TweakList.ContextMenuStrip = $tweakMenu
$App.Menus.Add($tweakMenu)
$gameMenu = New-Object Windows.Forms.ContextMenuStrip
$gameMenu.Font = $Fonts.Body
$gameMenuProfile = $gameMenu.Items.Add('Perfil del juego…')
$gameMenuProfile.Add_Click({ Show-GameProfile })
$gameMenuOpen = $gameMenu.Items.Add('Abrir su carpeta')
$gameMenuOpen.Add_Click({ $game = @($UI.GameList.SelectedItems | ForEach-Object { $_.Tag })[0]; if ($game) { Open-Location $game.Ruta } else { Set-Status 'Tocá primero un juego de la lista.' 'warn' } })
[void]$gameMenu.Items.Add('-')
$gameMenuRemove = $gameMenu.Items.Add('Quitar de la lista')
$gameMenuRemove.Add_Click({ Remove-Game })
$UI.GameList.ContextMenuStrip = $gameMenu
$App.Menus.Add($gameMenu)

# ---------------------------------------------------------------- Armado final

Add-Stack $form @($sidebar, $main)
$UI.TrimTimer = New-Object Windows.Forms.Timer
$UI.TrimTimer.Interval = 10 * 1000
$UI.TrimTimer.Add_Tick({
    # Con algo en marcha no: al terminar se vuelve a pedir.
    if ($App.Job -or $App.Quiet.Count) { $UI.TrimTimer.Stop(); return }
    # Con la ventana a la vista espera una pausa: juntar la memoria la frena un instante.
    if ($form.Visible -and [Presence]::IdleSeconds() -lt 2) { return }
    $UI.TrimTimer.Stop()
    try { if ($form.Visible) { [Frugal]::Collect() } else { [void][Frugal]::Trim() } } catch { }
})
$UI.OpenTimer = New-Object Windows.Forms.Timer
$UI.OpenTimer.Add_Tick({ Complete-Opening })
$UI.JobTimer = New-Object Windows.Forms.Timer
$UI.JobTimer.Interval = 120
$UI.JobTimer.Add_Tick({ Complete-Work })

# ---------------------------------------------------------------- Navegación y vistas

function Show-Page([string]$name) {
    if (-not $UI.Pages.Contains($name)) { return }
    $changed = $App.Page -ne $name
    $App.Page = $name
    # Se cambia con el dibujo frenado: la página aparece entera y no por partes.
    $hold = $form.Visible -and -not $captureDir
    if ($hold) { [WindowAppearance]::HoldPainting($host_.Handle); if ($changed) { $UI.Fade.Cover() } }
    try { Switch-Page $name } finally { if ($hold) { [WindowAppearance]::ReleasePainting($host_.Handle); $UI.Fade.Reveal() } }
}

function Switch-Page([string]$name) {
    foreach ($key in $UI.Pages.Keys) { $UI.Pages[$key].Visible = ($key -eq $name) }
    foreach ($key in $UI.Nav.Keys) { $UI.Nav[$key].Selected = ($key -eq $name) }
    if ($name -eq 'Cuarentena') { Fill-QuarantineList }
    if ($name -eq 'Disco') { Update-DriveCombo; Update-RecycleCard; Update-VDiskCard; Update-MovedCard; Update-WinSpaceCard; Update-HealthCard; Update-AIFoldersCard }
    if ($name -eq 'Inicio') { Update-Home }
    if ($name -eq 'Historial') { Update-HistoryPage }
    if ($name -eq 'Aplicaciones') { Update-AppIcons }
    if ($name -eq 'Arranque') { Update-StartupIcons; if (-not $captureDir) { Watch-StartupPage; $UI.StartupTimer.Start() }; if (@($App.Startup | Where-Object { $_.Encendido }).Count) { [void](Start-GeminiReview 'arranque') } }
    if ($name -eq 'Optimizar') { Open-TweakPage; [void](Start-GeminiReview 'optimizar') }
    if ($name -eq 'Juegos') { Open-GamePage; [void](Start-GeminiReview 'juegos') }
    if ($name -eq 'Rendimiento') { Open-PerfPage }
    if ($name -eq 'Herramientas') { Fill-ToolList }
    if ($name -eq 'Diagnóstico') { Open-DiagPage }
    if ($name -eq 'Asistente') { Open-AssistantPage }
    Update-Shape $name
    Request-PageLayout
}

function Update-Views {
    Fill-CacheList
    Fill-SuggestionList
    Fill-AppList
    Fill-StartupList
    if ($null -ne $App.Tweaks) { Fill-TweakList }
    Fill-QuarantineList
    if ($App.Page -eq 'Historial') { Update-HistoryPage }
    if ($App.Page -eq 'Herramientas') { Fill-ToolList }
    Update-Home
}

# Lo que Diagnóstico encontró la última vez que miró.
function Update-DiagBadge {
    $watch = @($App.Diagnosis | Where-Object { $_ -and $_.Estado -in 'Mal', 'Mirar' }).Count
    $UI.Nav['Diagnóstico'].Badge = if ($watch) { [string]$watch } else { '' }
    $UI.Nav['Diagnóstico'].Invalidate()
}

function Update-Badges {
    $count = @($App.Suggestions).Count
    $UI.Nav['Sugerencias'].Badge = if ($count) { [string]$count } else { '' }
    $unused = @($App.Apps | Where-Object { $_.Recomendada -and -not $_.Ignorada }).Count
    $UI.Nav['Aplicaciones'].Badge = if ($unused) { [string]$unused } else { '' }
    $UI.Nav['Aplicaciones'].Invalidate()
    $quarantined = @(Get-Quarantine).Count
    $UI.Nav['Cuarentena'].Badge = if ($quarantined) { [string]$quarantined } else { '' }
    $UI.Nav['Sugerencias'].Invalidate(); $UI.Nav['Cuarentena'].Invalidate()
    Update-DiagBadge
}

function Set-HomeHeight([bool]$banner) {
    $need = S $(if ($banner) { 624 } else { 530 })
    if ($UI.Pages['Inicio'].AutoScrollMinSize.Height -ne $need) { $UI.Pages['Inicio'].AutoScrollMinSize = New-Object Drawing.Size(0, $need) }
}

function Update-Home {
    $settings = Get-Settings
    $p = $App.P

    # Estado del modo autónomo.
    $autonomous = [bool]$settings.Bandeja
    Set-Shown $UI.AutoBanner (-not $autonomous)
    Set-Shown $UI.AutoBannerGap (-not $autonomous)
    Set-HomeHeight (-not $autonomous)
    $last = if ($settings.UltimaAutoLimpieza) { Format-Age ([DateTime]::Parse($settings.UltimaAutoLimpieza)) } else { [Idioma]::T('nunca') }
    $UI.HomeHeader.Subtitle.Text = if ($autonomous -and $settings.AutoLimpieza) { "Modo autónomo activo · última limpieza automática: $last" }
                                   elseif ($autonomous) { 'Modo autónomo activo, pero la limpieza automática está apagada en Ajustes.' }
                                   else { "Modo autónomo apagado · última limpieza completa: $last" }
    $UI.AutoState.Text = if ($autonomous -and -not $settings.AutoLimpieza) { "Limpieza automática apagada`nÚltima limpieza: $last" } elseif ($autonomous) { "Piloto automático activo`nÚltima limpieza: $last" } else { 'Piloto automático apagado' }
    $UI.AutoState.Font = $Fonts.Small

    # Disco del sistema.
    $drive = New-Object IO.DriveInfo($systemRoot)
    $free = $drive.AvailableFreeSpace; $total = $drive.TotalSize
    $UI.HeroCaption.Text = "Disco del sistema ($($systemRoot.TrimEnd('\')))"
    [Flourish]::Count($UI.HeroValue, $free, "$(Format-Size $free) libres de $(Format-Size $total)", (Format-Size $free))
    $UI.HeroBar.Value = 1 - $free / [double]$total
    $low = $free -lt [long]$settings.UmbralGB * 1GB
    $UI.HeroBar.Tag = if ($low) { 'warn' } else { '' }
    $UI.HeroBar.ForeColor = if ($low) { $p.Warn } else { $p.Accent }
    $forecast = $null
    try { $forecast = Get-Forecast $systemRoot } catch { }
    $UI.HeroForecast.Tag = 'muted'
    if (-not $forecast) {
        $UI.HeroForecast.Text = if ($autonomous) { 'Midiendo: en unos días te digo a qué ritmo se llena.' }
                                else { 'Con el modo autónomo te aviso antes de que se llene.' }
    } elseif ($forecast.DiasHastaLleno) {
        $UI.HeroForecast.Text = "A este ritmo ($(Format-Size (-$forecast.BytesPorDia)) por día) el disco se llena en $($forecast.DiasHastaLleno) días."
        if ($forecast.DiasHastaLleno -lt 30) { $UI.HeroForecast.Tag = 'warn' }
    } elseif ($forecast.BytesPorDia -gt 1MB) {
        $UI.HeroForecast.Text = "Tu espacio libre crece $(Format-Size $forecast.BytesPorDia) por día. Vas bien."
    } else {
        $UI.HeroForecast.Text = 'Tu espacio libre se mantiene estable.'
    }
    if ($low) { $UI.HeroForecast.Text = "Quedan menos de $($settings.UmbralGB) GB libres. " + $UI.HeroForecast.Text; $UI.HeroForecast.Tag = 'warn' }
    $UI.HeroForecast.ForeColor = if ($UI.HeroForecast.Tag -eq 'warn') { $p.Warn } else { $p.Muted }

    # Números.
    if ($App.Loaded) {
        $ready = @($App.CacheRows | Where-Object { -not $_.Abierta -and $_.Bytes -gt 0 -and -not $_.Entrada.Admin -and -not $Categories[$_.Categoria].SoloPreguntar })
        [Flourish]::Count($UI.Stats['Listo para limpiar'].Value, ($n = [long]([long](($ready | Measure-Object Bytes -Sum).Sum))), (Format-Size $n), (Format-Size $n))
        $UI.Stats['Listo para limpiar'].Detail.Text = "en $($ready.Count) orígenes"
        $suggestions = @($App.Suggestions)
        [Flourish]::Count($UI.Stats['Sugerencias'].Value, ($n = [long]([long](($suggestions | Measure-Object Bytes -Sum).Sum))), (Format-Size $n), (Format-Size $n))
        $UI.Stats['Sugerencias'].Detail.Text = if ($suggestions.Count -eq 1) { '1 para revisar' } else { "$($suggestions.Count) para revisar" }
    } else {
        [Flourish]::Put($UI.Stats['Listo para limpiar'].Value, '…'); $UI.Stats['Listo para limpiar'].Detail.Text = 'analizando'
        [Flourish]::Put($UI.Stats['Sugerencias'].Value, '…'); $UI.Stats['Sugerencias'].Detail.Text = 'analizando'
    }
    $quarantine = @(Get-Quarantine)
    [Flourish]::Count($UI.Stats['En cuarentena'].Value, ($n = [long]([long](($quarantine | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum))), (Format-Size $n), (Format-Size $n))
    $UI.Stats['En cuarentena'].Detail.Text = if ($quarantine.Count) { "$($quarantine.Count) elementos · se borran solos" } else { 'vacía' }
    [Flourish]::Count($UI.Stats['Liberado este mes'].Value, ($n = [long](Get-FreedThisMonth)), (Format-Size $n), (Format-Size $n))
    $UI.Stats['Liberado este mes'].Detail.Text = (Get-Culture).DateTimeFormat.GetMonthName((Get-Date).Month)

    Update-DrivesCard
    Fill-ActivityList
    Update-Badges
    Update-Score
}

function Update-Score {
    if (-not $App.Diagnosis) { return }
    $drive = New-Object IO.DriveInfo($systemRoot)
    $App.Score = Get-PcScore $App.Diagnosis $drive.AvailableFreeSpace $drive.TotalSize ([long](Get-Settings).UmbralGB * 1GB)
    $UI.ScoreRing.Score = $App.Score.Puntaje
    $UI.ScoreRing.Tag = if ($App.Score.Puntaje -lt 55) { 'warn' } else { '' }
    $UI.ScoreRing.ForeColor = if ($App.Score.Puntaje -lt 55) { $App.P.Warn } else { $App.P.Accent }
    $UI.ScoreText.Text = $App.Score.Texto
    $UI.ScoreLink.Visible = $true
}

# Qué baja el número, de lo que más resta a lo que menos, y un botón para ir a lo primero o a lo que elijas.
function Show-Score {
    if (-not $App.Score) { Show-Page 'Diagnóstico'; return }
    $reasons = @($App.Score.Motivos)
    if (-not $reasons.Count) { [void](Show-Dialog "$($App.Score.Texto): $($App.Score.Puntaje) de 100" 'No encontré nada para mirar. El número sale de Diagnóstico y del espacio en el disco.' 'Entendido'); return }
    $list = New-DialogList @(@('Qué', 230), @('Qué encontré', 300), @('Resta', 80, $true)) 1 $reasons.Count 660
    $list.MultiSelect = $false
    foreach ($reason in $reasons) {
        $row = New-Object Windows.Forms.ListViewItem([string]$reason.Nombre); $row.Tag = $reason; $row.ToolTipText = $reason.Resultado
        [void](Add-Cell $row $reason.Resultado); [void](Add-Cell $row "−$($reason.Resta)" ([int]$reason.Resta)); [void]$list.Items.Add($row)
    }
    $App.Chosen = $reasons[0]
    $list.Add_SelectedIndexChanged({ if ($this.SelectedItems.Count) { $App.Chosen = $this.SelectedItems[0].Tag } })
    $list.Add_DoubleClick({ if ($this.SelectedItems.Count) { $this.FindForm().DialogResult = 'OK' } })
    $list.Items[0].Selected = $true
    if (Show-Dialog "$($App.Score.Texto): $($App.Score.Puntaje) de 100" 'Empiezo en 100 y resto por cada cosa para mirar. Elegí una para ver qué hacer.' 'Ver qué hacer' 'Cerrar' $false $list 710) {
        if ($App.Chosen.Pagina -eq 'Diagnóstico') { Open-DiagRow $App.Chosen.Id } else { Show-Page $App.Chosen.Pagina }
    }
}

function Open-DiagRow([string]$id) {
    Show-Page 'Diagnóstico'
    foreach ($item in $UI.DiagList.Items) { if ($item.Tag.Id -eq $id) { $item.Selected = $true; $item.EnsureVisible(); break } }
}

function Update-DrivesCard {
    $UI.Drives.SuspendLayout()
    foreach ($old in @($UI.Drives.Controls)) { $old.Dispose() }
    $UI.Drives.Controls.Clear()
    $App.DriveRows = @()
    $y = 0
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if (-not $drive.IsReady -or $drive.DriveType -notin 'Fixed', 'Removable') { continue }
        $label = if ($drive.VolumeLabel) { "$($drive.Name.TrimEnd('\'))  $($drive.VolumeLabel)" } else { $drive.Name.TrimEnd('\') }
        $name = New-Label $label $Fonts.Strong
        $name.Location = New-Object Drawing.Point(0, $y)
        $info = New-Label "$(Format-Size $drive.AvailableFreeSpace) libres de $(Format-Size $drive.TotalSize)" $Fonts.Small 'muted'
        $App.DriveRows += @{ Name = $name; Info = $info; Full = $info.Text; Short = "$(Format-Size $drive.AvailableFreeSpace) libres" }
        $info.Anchor = 'Top, Right'
        $bar = New-Object UsageBar
        $bar.Location = New-Object Drawing.Point(0, ($y + (S 24)))
        $bar.Size = New-Object Drawing.Size(($UI.Drives.ClientSize.Width - (S 4)), (S 6))
        $bar.Anchor = 'Top, Left, Right'
        $bar.Value = 1 - $drive.AvailableFreeSpace / [double]$drive.TotalSize
        if ($drive.AvailableFreeSpace / [double]$drive.TotalSize -lt 0.1) { $bar.Tag = 'warn' }
        $UI.Drives.Controls.AddRange(@($name, $info, $bar))
        $info.Location = New-Object Drawing.Point(($UI.Drives.ClientSize.Width - $info.PreferredWidth - (S 4)), ($y + (S 2)))
        $y += S 42
    }
    Set-Colors $UI.Drives
    $UI.Drives.ResumeLayout()
    Set-DriveTexts
}

function Fill-ActivityList {
    $list = $UI.Activity
    $list.BeginUpdate()
    $list.Items.Clear()
    if ([IO.File]::Exists($logFile)) {
        $lines = @()
        try {
            $stream = New-Object IO.FileStream($logFile, 'Open', 'Read', 'ReadWrite')
            $reader = New-Object IO.StreamReader($stream)
            $lines = $reader.ReadToEnd() -split "`r?`n" | Where-Object { $_ }
            $reader.Dispose()
        } catch { }
        foreach ($line in @($lines | Select-Object -Last 30)[-1..-30]) {
            if (-not $line) { continue }
            $parts = $line -split ' \| '
            if ($parts.Count -lt 4) { continue }
            $date = [DateTime]::MinValue
            if (-not [DateTime]::TryParse($parts[0], [ref]$date)) { continue }
            $bytes = [long]($parts[3] -replace '[^\d-]', '')
            $what = "$($parts[2]) · $($parts[1])"
            $item = New-Object Windows.Forms.ListViewItem($what)
            $item.ToolTipText = $line
            [void](Add-Cell $item $(if ($bytes) { Format-Size $bytes } else { '' }) $bytes)
            [void](Add-Cell $item (Format-Age $date) $date)
            [void]$list.Items.Add($item)
        }
    }
    $list.EndUpdate()
    $list.FitColumns()
}

function Fill-CacheList {
    $App.Filling = $true
    $list = $UI.CacheList
    $settings = Get-Settings
    $list.BeginUpdate()
    $list.Items.Clear(); $list.Groups.Clear()
    $groups = @{}
    foreach ($key in $Categories.Keys) {
        if ($Categories[$key].Tipo -ne 'cache') { continue }
        $groups[$key] = New-Object Windows.Forms.ListViewGroup($key, $Categories[$key].Nombre)
        [void]$list.Groups.Add($groups[$key])
    }
    foreach ($row in @($App.CacheRows)) {
        if ($row.Bytes -le 0 -and -not $row.SinMedir) { continue }
        $level = Get-CategoryLevel $settings $row.Categoria
        $item = New-Object Windows.Forms.ListViewItem($row.Nombre)
        $item.UseItemStyleForSubItems = $false
        $item.Group = $groups[$row.Categoria]
        $item.Tag = $row
        $item.ToolTipText = ($row.Entrada.Rutas -join "`n")
        [void](Add-Cell $item $(if ($row.SinMedir) { 'a medir' } else { Format-Size $row.Bytes }) ([long]$row.Bytes))
        [void](Add-Cell $item $(if ($row.SinMedir) { '' } else { '{0:N0}' -f $row.Archivos }) ([long]$row.Archivos))
        $state = if ($row.Abierta) { if (Test-Closable $row.Entrada) { 'Abierta · marcala y la cierro' } else { 'Abierta · se omite' } } elseif ($row.Entrada.Admin -and $level -ne 'Nunca') { 'Pide permiso' } elseif ($level -eq 'Automatico') { 'Automático' } elseif ($level -eq 'Sugerido') { 'Manual' } else { 'Nunca' }
        $cell = Add-Cell $item $state
        $cell.ForeColor = if ($row.Abierta) { $App.P.Warn } elseif ($level -eq 'Automatico') { $App.P.Accent } else { $App.P.Muted }
        $item.Checked = (-not $row.Abierta) -and $level -ne 'Nunca' -and -not $row.Entrada.Admin -and -not $Categories[$row.Categoria].SoloPreguntar
        [void]$list.Items.Add($item)
    }
    $list.EmptyText = if ($App.Loaded) { 'No hay cachés para limpiar. Todo en orden.' } else { 'Analizando…' }; $list.EmptyGlyph = $G.Clean
    $list.SortBy(1, $true)
    $list.EndUpdate()
    $list.FitColumns()
    $App.Filling = $false
    Update-CleanSummary
}

function Update-CleanSummary {
    $rows = @(Get-ListTags $UI.CacheList)
    $bytes = [long](($rows | Measure-Object Bytes -Sum).Sum)
    $UI.CleanSummary.Text = if ($rows.Count) { "Seleccionado: $(Format-Size $bytes) en $($rows.Count) orígenes.$(if (@($rows | Where-Object { $_.Abierta -and (Test-Closable $_.Entrada) }).Count) { ' Lo que está abierto lo cierro, lo limpio y lo vuelvo a abrir.' })" }
                            else { 'Cachés que las apps vuelven a generar solas. Marcá lo que quieras limpiar.' }
}

function Fill-SuggestionList {
    $App.Filling = $true
    $list = $UI.SuggestList
    $list.BeginUpdate()
    $list.Items.Clear(); $list.Groups.Clear()
    $groups = @{}
    foreach ($key in $Categories.Keys) {
        if ($Categories[$key].Tipo -ne 'sugerencia') { continue }
        $groups[$key] = New-Object Windows.Forms.ListViewGroup($key, $Categories[$key].Nombre)
        [void]$list.Groups.Add($groups[$key])
    }
    foreach ($suggestion in @($App.Suggestions)) {
        $item = New-Object Windows.Forms.ListViewItem($suggestion.Nombre)
        $item.UseItemStyleForSubItems = $false
        $item.ForeColor = $App.P.Ink
        if ($groups.Contains($suggestion.Categoria)) { $item.Group = $groups[$suggestion.Categoria] }
        $item.Tag = $suggestion
        $item.ToolTipText = "$($suggestion.Motivo).`n$(@($suggestion.Rutas | Select-Object -First 5) -join "`n")$(if (@($suggestion.Rutas).Count -gt 5) { "`n…y $(@($suggestion.Rutas).Count - 5) más" })"
        [void](Add-Cell $item $suggestion.Motivo)
        [void](Add-Cell $item (Format-Size $suggestion.Bytes) ([long]$suggestion.Bytes))
        [void](Add-Cell $item (Format-Age $suggestion.UltimoUso) ([int]$suggestion.Dias))
        $cell = Add-Cell $item $suggestion.Confianza ([int]$suggestion.Puntaje)
        $cell.ForeColor = switch ($suggestion.Confianza) { 'Alta' { $App.P.Accent } 'Media' { $App.P.Ink } default { $App.P.Muted } }
        $item.Checked = $suggestion.Confianza -eq 'Alta'
        [void]$list.Items.Add($item)
    }
    $list.EmptyText = if ($App.Loaded) { 'No encontré nada para sugerirte. Volvé en unos días.' } else { 'Analizando…' }; $list.EmptyGlyph = $G.Idea
    $list.SortBy(2, $true)
    $list.EndUpdate()
    $list.FitColumns()
    $App.Filling = $false
    Update-SuggestSummary
    Update-PromoBanner
}

function Update-SuggestSummary {
    $settings = Get-Settings
    $checked = @(Get-ListTags $UI.SuggestList)
    $days = [int]$settings.DiasCuarentena
    $UI.SuggestSummary.Text = if ($checked.Count) {
        "Seleccionado: $(Format-Size ([long](($checked | Measure-Object Bytes -Sum).Sum))). Va a la cuarentena por $days días: lo podés restaurar."
    } else { "Cosas que probablemente ya no uses. Nada se borra enseguida: queda $days días en la cuarentena." }
}

function Update-PromoBanner {
    $category = $null
    try { $category = Get-PromotionOffer (Get-Settings) } catch { }
    if ($category) {
        $UI.PromoBanner.Name = $category
        $UI.PromoText.Text = "Aceptaste varias veces «$($Categories[$category].Nombre)». ¿Querés que lo mueva a la cuarentena solo, sin preguntarte? Solo lo de confianza alta."
    }
    Set-Shown $UI.PromoBanner ([bool]$category)
    Set-Shown $UI.PromoGap ([bool]$category)
}

function Fill-QuarantineList {
    $list = $UI.QuarantineList
    $list.BeginUpdate()
    $list.Items.Clear()
    $items = @(Get-Quarantine)
    foreach ($entry in $items) {
        $item = New-Object Windows.Forms.ListViewItem([string]$entry.Nombre)
        $item.Tag = $entry
        $item.ToolTipText = (@($entry.Elementos | ForEach-Object { $_.Original }) -join "`n")
        [void](Add-Cell $item ([string]$entry.Motivo))
        [void](Add-Cell $item (Format-Size ([long]$entry.Bytes)) ([long]$entry.Bytes))
        $moved = [DateTime]::Parse($entry.Fecha)
        [void](Add-Cell $item (Format-Age $moved) $moved)
        $expires = [DateTime]::Parse($entry.Vence)
        $days = [Math]::Ceiling(($expires - (Get-Date)).TotalDays)
        [void](Add-Cell $item $(if ($days -le 0) { 'hoy' } elseif ($days -eq 1) { 'mañana' } else { "en $days días" }) $expires)
        [void]$list.Items.Add($item)
    }
    $list.SortBy(3, $true)
    $list.EndUpdate()
    $list.FitColumns()
    $total = [long](($items | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum)
    $UI.QuarantineSummary.Text = if ($items.Count) { "$($items.Count) elementos, $(Format-Size $total). Se borran solos cuando vencen; hasta entonces los podés restaurar." }
                                 else { 'Lo que muevas acá se borra solo cuando vence. Hasta entonces lo podés restaurar.' }
    # Sin nada adentro no hay qué restaurar ni borrar: los botones no se muestran.
    foreach ($button in $UI.QuarantineRestore, $UI.QuarantineDelete, $UI.QuarantineEmpty) { $button.Visible = [bool]$items.Count }
    Update-Badges
}

# ---------------------------------------------------------------- Acciones

function Start-Refresh([bool]$notify = $false) {
    $App.NotifyAfterRefresh = $notify
    $early = $App.EarlyJob; $App.EarlyJob = $null
    [void](Start-Work $refreshText $refreshWork $null {
        param($result)
        $data = $result | Select-Object -Last 1
        $App.CacheRows = @($data.Caches)
        $App.Suggestions = @(@($data.Sugerencias) + (Get-KnownSimilar $data.Sugerencias) | Where-Object { $_ })
        $App.Startup = @($data.Arranque | Where-Object { $_ })
        $App.Apps = @($data.Apps); $App.AppsSince = $data.Desde
        $App.Loaded = $true
        Update-Views
        Start-FirstAnalysis
        Update-Diagnosis
        if ($App.AfterRefreshStatus) { Set-Status $App.AfterRefreshStatus 'accent'; $App.AfterRefreshStatus = $null }
        if ($App.NotifyAfterRefresh) { Send-SuggestionNotice }
    } $early)
}

# Después de limpiar cachés cambió solo eso: se miden de nuevo esas y nada más. Buscar otra vez programas y sugerencias costaba el triple.
function Start-CacheRefresh([object[]]$rows) {
    if (-not $App.Loaded -or -not @($rows).Count) { Start-Refresh; return }
    [void](Start-Work 'Midiendo cómo quedaron las cachés…' '@(Measure-Catalog @($entrada) $progress)' @($rows | ForEach-Object { $_.Entrada }) {
        param($result)
        $App.CacheRows = @(Merge-CacheRows $App.CacheRows $result)
        Fill-CacheList; Update-Home
        if ($App.AfterRefreshStatus) { Set-Status $App.AfterRefreshStatus 'accent'; $App.AfterRefreshStatus = $null }
    })
}

# Una lista dentro de un diálogo, para resultados y registros.
function New-DialogList([object[]]$columns, [int]$fill, [int]$rows, [double]$width, [int]$icons = 0) {
    $list = New-List $columns $fill $false $(if ($icons) { 'AppList' } else { 'ModernList' })
    if ($icons) { $list.IconSide = $icons; $list.KeepGroups = $true; $list.DetailColumn = -1 }
    $list.Dock = 'None'
    $list.Size = New-Object Drawing.Size((S $width), (S ([Math]::Min(380, 40 + 31 * [Math]::Max(1, $rows)))))
    return $list
}

# El ícono de cada fila. $sources: de dónde sale el de cada Name. Se leen aparte y van apareciendo.
function Set-RowIcons($list, [hashtable]$sources) {
    if ($sources.Count) { $list.LoadIcons([string[]]@($sources.Keys), [string[]]@($sources.Keys | ForEach-Object { [string]$sources[$_] }), [bool]$captureDir) }
}

function Show-AutoPreview {
    [void](Start-Work 'Mirando qué limpiaría, sin tocar nada…' 'Get-AutoCleanupPreview $progress' $null {
        param($r)
        $preview = @($r)[-1]
        $lines = @($preview.Lineas)
        if (-not $lines.Count) { Show-Dialog 'Qué limpiaría' 'Ahora mismo no hay nada para limpiar en automático.' 'Entendido' | Out-Null; return }
        $list = New-DialogList @(@('Qué', 150), @('Origen', 260), @('Tamaño', 90, $true), @('Detalle', 260)) 3 $lines.Count 800
        foreach ($line in $lines) {
            $row = New-Object Windows.Forms.ListViewItem([string]$line.Grupo)
            [void](Add-Cell $row ([string]$line.Nombre))
            [void](Add-Cell $row $(if ($line.Bytes) { Format-Size $line.Bytes } else { '—' }) ([long]$line.Bytes))
            [void](Add-Cell $row ([string]$line.Nota))
            $row.ToolTipText = "$($line.Nombre): $($line.Nota)"
            [void]$list.Items.Add($row)
        }
        $state = if ($preview.Activa) { 'La limpieza automática está activa: esto es lo que haría la próxima vez.' } else { 'La limpieza automática está apagada: esto es lo que haría «Limpiar ahora».' }
        $text = "Liberaría $(Format-Size $preview.Total). No toqué nada. $state"
        if (Show-Dialog 'Qué limpiaría' $text 'Limpiar ahora' 'Cerrar' $false $list 850) { Invoke-CleanNow }
    })
}

function Show-CleanDetail {
    $results = @($App.LastClean)
    if (-not $results.Count) { return }
    $list = New-DialogList @(@('Origen', 260), @('Liberado', 100, $true), @('Resultado', 380)) 2 $results.Count 780
    foreach ($result in $results) {
        $row = New-Object Windows.Forms.ListViewItem([string]$result.Nombre)
        [void](Add-Cell $row (Format-Size ([long]$result.Bytes)) ([long]$result.Bytes))
        $state = if ($result.Omitida) { "No lo toqué: $($result.Motivo)" }
                 elseif ($result.Fallidos) { "Quedaron $($result.Fallidos) archivos en uso$(if ($result.Error) { " ($($result.Error))" })" }
                 elseif ($result.Archivos) { "Listo: $(Get-FilesText $result.Archivos)$(if ($result.Cerrada) { '; la cerré y la volví a abrir' })" }
                 else { 'No había nada' }
        if ($result.SinAbrir) { $state += '. No pude volver a abrirla' }
        [void](Add-Cell $row $state)
        $row.ToolTipText = "$($result.Nombre): $state"
        [void]$list.Items.Add($row)
    }
    [void](Show-Dialog 'Detalle de la última limpieza' 'Lo que quedó suele estar en uso: se limpia la próxima vez que el programa esté cerrado.' 'Cerrar' '' $false $list 830)
}

function Show-CleanupLog {
    $entries = @(Get-CleanupLog 500)
    if (-not $entries.Count) { Set-Status 'Todavía no hay nada en el registro.'; return }
    $list = New-DialogList @(@('Fecha', 140), @('Qué', 190), @('Origen', 280), @('Tamaño', 90, $true), @('Detalle', 240)) 4 $entries.Count 960
    $list.BeginUpdate()
    foreach ($entry in $entries) {
        $row = New-Object Windows.Forms.ListViewItem($entry.Fecha.ToString('d/M/yyyy HH:mm'))
        $row.SubItems[0].Tag = $entry.Fecha
        [void](Add-Cell $row ([string]$entry.Accion))
        [void](Add-Cell $row ([string]$entry.Origen))
        [void](Add-Cell $row $(if ($entry.Bytes) { Format-Size $entry.Bytes } else { '' }) ([long]$entry.Bytes))
        [void](Add-Cell $row ([string]$entry.Detalle))
        $row.ToolTipText = "$($entry.Accion) · $($entry.Origen) · $($entry.Detalle)"
        [void]$list.Items.Add($row)
    }
    $list.EndUpdate()
    $text = "Las últimas $($entries.Count) cosas que hice: limpiezas, la cuarentena, desinstalaciones y actualizaciones. El archivo completo está en $logFile."
    if (Show-Dialog 'Registro' $text 'Abrir el archivo' 'Cerrar' $false $list 1010) { Start-AsUser "$env:SystemRoot\notepad.exe" ('"{0}"' -f $logFile) }
}

function Invoke-CleanNow {
    [void](Start-Work 'Limpiando…' 'Invoke-AutoCleanup $progress ''Manual''' $null {
        param($result)
        $summary = $result | Select-Object -Last 1
        $App.AfterRefreshStatus = Format-AutoSummary $summary
        Start-Refresh
    })
}

function Invoke-CleanSelected {
    $rows = @(Get-ListTags $UI.CacheList)
    if (-not $rows.Count) { Set-Status 'Marcá al menos un origen.' 'warn'; return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    # Se mira de nuevo qué está abierto: puede haber cambiado desde el análisis.
    $running = Get-RunningNames
    $open = @($rows | Where-Object { (Test-Closable $_.Entrada) -and (Test-Running $_.Entrada.Proceso $running) } | ForEach-Object { $_.Nombre } | Select-Object -Unique)
    if ($open.Count) {
        $text = "$(@($open | ForEach-Object { "•  $_" }) -join "`n")`n`nGuardá lo que tengas a medio hacer. $(if ($open.Count -eq 1) { 'La cierro, la limpio y la vuelvo a abrir' } else { 'Las cierro de a una, las limpio y las vuelvo a abrir' }). Las descargas en curso y las ventanas de incógnito no se recuperan. Si una app pregunta algo al cerrarse, la dejo como está."
        if (-not (Show-Dialog $(if ($open.Count -eq 1) { "Cerrar $($open[0]) para limpiarla" } else { "Cerrar $($open.Count) apps para limpiarlas" }) $text 'Cerrar y limpiar' 'Cancelar' $false $null 500)) { return }
    }
    $system = @($rows | Where-Object { $_.Entrada.Admin })
    if ($system.Count) {
        $text = (@($system | ForEach-Object { "•  $($_.Nombre). $($_.Entrada.Rutas[0])" }) -join "`n") + "`n`nEsto no pasa por la cuarentena: no se puede deshacer. Windows te va a pedir permiso."
        if (@($system | Where-Object { $_.Entrada.Admin -eq 'componentes' }).Count) { $text += ' No apagues la compu hasta que termine.' }
        if (-not (Show-Dialog 'Limpiar Windows' $text 'Limpiar' 'Cancelar' $false $null 520)) { return }
    }
    $App.CleanedRows = $rows
    # Solo se cierra lo que se acaba de aceptar: si otra se abrió mientras tanto, se omite.
    [void](Start-Work 'Limpiando cachés…' '$yes = @($entrada.Cerrar); @(Invoke-CacheClean @($entrada.Filas | Where-Object { $_.Nombre -notin $yes }) $progress ''Manual'') + @(if ($yes.Count) { Invoke-CacheClean @($entrada.Filas | Where-Object { $_.Nombre -in $yes }) $progress ''Manual'' $true })' @{ Filas = $rows; Cerrar = $open } {
        param($results)
        $App.LastClean = @($results)
        Set-Shown $UI.CleanDetail $true
        $freed = [long](($results | Measure-Object Bytes -Sum).Sum)
        $failed = [int](($results | Measure-Object Fallidos -Sum).Sum)
        $text = "Liberé $(Format-Size $freed)."
        $reopened = @($results | Where-Object { $_.Cerrada -and -not $_.SinAbrir }).Count
        if ($reopened) { $text += " Cerré y volví a abrir $reopened $(if ($reopened -eq 1) { 'app' } else { 'apps' })." }
        foreach ($group in @($results | Where-Object Omitida | Group-Object Motivo)) { $text += " Omití $(@($group.Group | ForEach-Object Nombre) -join ', '): $($group.Name)." }
        $stuck = @($results | Where-Object SinAbrir | ForEach-Object Nombre)
        if ($stuck.Count) { $text += " No pude volver a abrir $($stuck -join ', '): abrila vos." }
        if ($failed) { $text += " $failed archivos estaban en uso y quedaron." }
        if ($failed -or @($results | Where-Object Omitida).Count) { $text += ' Tocá «Detalle» para ver cada uno.' }
        $App.AfterRefreshStatus = $text
        Start-CacheRefresh $App.CleanedRows
    })
}

$quarantineWork = @'
$settings = Get-Settings
$accepted = @()
$index = 0
foreach ($suggestion in @($entrada.Items)) {
    $index++
    $progress.Texto = "Moviendo $($suggestion.Nombre)…"; $progress.Hecho = $index; $progress.Total = @($entrada.Items).Count
    try {
        $moved = Invoke-Suggestion $suggestion $settings 'Manual'
        $accepted += $suggestion
        [pscustomobject]@{ Ok = $true; Id = $suggestion.Id; Nombre = $suggestion.Nombre; Bytes = [long]$moved.Bytes; Error = $null; Unificado = ($suggestion.Accion -eq 'Unificar') }
    } catch {
        [pscustomobject]@{ Ok = $false; Id = $suggestion.Id; Nombre = $suggestion.Nombre; Bytes = 0L; Error = $_.Exception.Message }
    }
}
if ($entrada.Learn -and $accepted.Count) { Register-Decision $accepted $true }
'@

function Complete-Quarantine($results) {
    $ok = @($results | Where-Object Ok)
    $bad = @($results | Where-Object { -not $_.Ok })
    $ids = @($ok | ForEach-Object Id)
    $App.Suggestions = @($App.Suggestions | Where-Object { $ids -notcontains $_.Id })
    Fill-SuggestionList
    Update-Home
    $days = (Get-Settings).DiasCuarentena
    $joined = @($ok | Where-Object Unificado)
    $moved = @($ok | Where-Object { -not $_.Unificado })
    $parts = @()
    if ($moved.Count) { $parts += "Moví $($moved.Count) a la cuarentena ($(Format-Size ([long](($moved | Measure-Object Bytes -Sum).Sum)))). Lo podés restaurar durante $days días." }
    if ($joined.Count) { $parts += "Unifiqué $($joined.Count) modelos repetidos y liberé $(Format-Size ([long](($joined | Measure-Object Bytes -Sum).Sum)))." }
    if ($parts.Count) { Set-Status ($parts -join ' ') 'accent' }
    if ($bad.Count) {
        Show-Error (("No pude mover:`n") + (($bad | ForEach-Object { "• $($_.Nombre): $($_.Error)" }) -join "`n"))
    }
}

function Invoke-QuarantineSelected {
    $items = @(Get-ListTags $UI.SuggestList)
    if (-not $items.Count) { Set-Status 'Marcá al menos una sugerencia.' 'warn'; return }
    [void](Start-Work 'Moviendo a la cuarentena…' $quarantineWork @{ Items = $items; Learn = $true } { param($r) Complete-Quarantine $r })
}

function Invoke-DiskQuarantine {
    $item = $UI.DiskList.SelectedItems | Select-Object -First 1
    if (-not $item) { return }
    $path = $item.Tag.Path
    $name = [IO.Path]::GetFileName($path)
    $question = "Voy a mover «$name» ($(Format-Size $item.Tag.Bytes)) a la cuarentena. Lo podés restaurar durante $((Get-Settings).DiasCuarentena) días."
    if (-not (Show-Dialog 'Mover a la cuarentena' $question 'Mover' 'Cancelar')) { return }
    $suggestion = [pscustomobject]@{
        Id = $path.ToLowerInvariant(); Categoria = 'manual'; Nombre = $name; Rutas = @($path); Bytes = [long]$item.Tag.Bytes
        Motivo = 'Elegido a mano en Disco'; Puntaje = 100; Confianza = 'Alta'
    }
    [void](Start-Work 'Moviendo a la cuarentena…' $quarantineWork @{ Items = @($suggestion); Learn = $false } {
        param($r)
        Complete-Quarantine $r
        if ($App.DiskFolder) { Start-DiskScan $App.DiskFolder }
    })
}

function Invoke-Dismiss {
    $items = @(Get-ListTags $UI.SuggestList $false)
    if (-not $items.Count) { $items = @(Get-ListTags $UI.SuggestList) }
    if (-not $items.Count) { Set-Status 'Elegí una sugerencia para descartar.' 'warn'; return }
    Register-Decision $items $false
    $ids = @($items | ForEach-Object Id)
    $App.Suggestions = @($App.Suggestions | Where-Object { $ids -notcontains $_.Id })
    $App.Similar = @($App.Similar | Where-Object { $ids -notcontains $_.Id })
    Fill-SuggestionList
    Update-Home
    Set-Status 'Descartado. Si lo descartás otra vez, no te lo vuelvo a sugerir.' 'accent'
}

function Invoke-Restore {
    $items = @(Get-ListTags $UI.QuarantineList)
    if (-not $items.Count) { $items = @(Get-ListTags $UI.QuarantineList $false) }
    if (-not $items.Count) { Set-Status 'Marcá lo que querés restaurar.' 'warn'; return }
    $work = @'
foreach ($entry in @($entrada)) {
    $progress.Texto = "Restaurando $($entry.Nombre)…"
    try { Restore-Quarantine $entry.Id } catch { "• $($entry.Nombre): $($_.Exception.Message)" }
}
'@
    $App.RestoreCount = $items.Count
    $App.RestoreNames = @($items | ForEach-Object { Get-ReinstallName $_ } | Where-Object { $_ } | Select-Object -Unique)
    $App.RestoreRegistry = [bool]@($items | Where-Object { @($_.Registro | Where-Object { $_ }).Count }).Count
    [void](Start-Work 'Restaurando…' $work @($items | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } }) {
        param($r)
        $errors = @($r | Where-Object { $_ -is [string] })
        Fill-QuarantineList
        Update-Home
        if ($errors.Count) { Show-Error ("No pude restaurar todo:`n" + ($errors -join "`n")); return }
        $text = "Restauré $($App.RestoreCount) $(if ($App.RestoreCount -eq 1) { 'elemento' } else { 'elementos' }) a su lugar."
        if ($App.RestoreRegistry) { $text += ' También volvió lo que tenía en el registro.' }
        Set-Status $text 'accent'
        Start-Reinstall $App.RestoreNames
    })
}

# Restaurar devuelve los archivos y el registro, pero no el programa: si ya no está instalado, se ofrece buscarlo en winget.
function Start-Reinstall([string[]]$names) {
    $installed = @($App.Apps | ForEach-Object { ConvertTo-AppToken $_.Corto })
    $names = @($names | Where-Object { $_ -and (ConvertTo-AppToken $_) -notin $installed })
    if (-not $names.Count -or -not (Get-WingetPath)) { return }
    $what = if ($names.Count -eq 1) { "«$($names[0])»" } else { (@($names | ForEach-Object { "«$_»" }) -join ', ') }
    $text = "Volvió lo que había dejado $what, pero el programa no está instalado. ¿Lo busco en winget para volver a instalarlo? Antes de instalar te muestro qué encontré."
    if (-not (Show-Dialog 'Volver a instalar' $text 'Buscar' 'No hace falta')) { return }
    $App.ReinstallNames = $names
    [void](Start-Work 'Buscando en winget…' 'Find-WingetPackages $entrada.Nombres $progress' @{ Nombres = [string[]]$names } {
        param($r)
        $packages = @($r | Where-Object { $_.Id })
        if (-not $packages.Count) { [void](Show-Dialog 'Volver a instalar' "winget no tiene $($App.ReinstallNames -join ', '). Bajalo de su página oficial: tus datos ya están en su lugar." 'Entendido'); return }
        Show-Reinstall $packages
    })
}

function Show-Reinstall($packages) {
    $list = New-DialogList @(@('Programa', 270), @('Versión', 130), @('Id', 300)) 0 $packages.Count 760
    $list.CheckBoxes = $true
    $seen = @{}
    foreach ($package in $packages) {
        $row = New-Object Windows.Forms.ListViewItem([string]$package.Nombre)
        [void](Add-Cell $row ([string]$package.Version))
        [void](Add-Cell $row ([string]$package.Id))
        $row.Tag = $package
        # Solo viene marcado el que se llama igual, y uno por programa.
        if ($package.Exacta -and -not $seen[$package.Programa]) { $row.Checked = $true; $seen[$package.Programa] = $true }
        [void]$list.Items.Add($row)
    }
    $App.ReinstallChoice = @($list.Items | Where-Object Checked | ForEach-Object Tag)
    $list.Add_ItemChecked({ $App.ReinstallChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    $text = 'Marcá el que tenías. Fijate en el Id, que dice de quién es: si ninguno es el tuyo, cancelá. Si se instala para todos los usuarios, Windows te pide permiso.'
    if (-not (Show-Dialog 'Volver a instalar' $text 'Instalar lo marcado' 'Cancelar' $false $list 810)) { return }
    $chosen = @($App.ReinstallChoice)
    if (-not $chosen.Count) { Set-Status 'No marcaste ninguno.'; return }
    [void](Start-Work 'Instalando…' 'Install-WingetPackages $entrada.Paquetes $progress' @{ Paquetes = $chosen } {
        param($r)
        $failed = @($r | Where-Object { -not $_.Ok })
        $App.AfterAppScan = "Instalé $(@($r | Where-Object Ok).Count) de $(@($r).Count)."
        if ($failed.Count) { $App.AfterAppScan += ' ' + (@($failed | ForEach-Object { "$($_.Nombre): $($_.Motivo)" }) -join '; ') + '.' }
        Start-AppScan
    })
}

function Invoke-QuarantineDelete([bool]$all) {
    $items = @(if ($all) { Get-Quarantine } else { Get-ListTags $UI.QuarantineList })
    if (-not $all -and -not $items.Count) { $items = @(Get-ListTags $UI.QuarantineList $false) }
    if (-not $items.Count) { Set-Status $(if ($all) { 'La cuarentena ya está vacía.' } else { 'Marcá lo que querés eliminar.' }) 'warn'; return }
    $bytes = [long](($items | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum)
    $text = "Se van a borrar para siempre $(Get-ItemsText $items.Count) ($(Format-Size $bytes)). Esto no se puede deshacer."
    if (-not (Show-Dialog 'Eliminar definitivamente' $text 'Eliminar' 'Cancelar' $true)) { return }
    $ids = @($items | ForEach-Object { @{ Id = $_.Id; Nombre = $_.Nombre } })
    [void](Start-Work 'Eliminando de la cuarentena…' 'foreach ($one in $entrada) { $progress.Texto = "Eliminando $($one.Nombre)…"; try { Remove-Quarantine $one.Id } catch { "• $($one.Nombre): $($_.Exception.Message)" } }' $ids {
        param($r)
        $errors = @($r | Where-Object { $_ -is [string] })
        Fill-QuarantineList
        Update-Home
        if ($errors.Count) { Show-Error ("No pude eliminar todo. Cerrá lo que lo esté usando y probá de nuevo:`n" + ($errors -join "`n")); return }
        Set-Status 'Listo, eliminado.' 'accent'
    })
}

# ---- Disco

function Update-DriveCombo {
    $selected = $UI.DiskDrive.SelectedIndex
    $App.DiskRoots = @()
    $UI.DiskDrive.Items.Clear()
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if (-not $drive.IsReady -or $drive.DriveType -notin 'Fixed', 'Removable') { continue }
        $App.DiskRoots += $drive.Name
        [void]$UI.DiskDrive.Items.Add("$($drive.Name.TrimEnd('\')) · $(Format-Size $drive.AvailableFreeSpace) libres / $(Format-Size $drive.TotalSize)")
    }
    if ($UI.DiskDrive.Items.Count) { $UI.DiskDrive.SelectedIndex = [Math]::Max(0, [Math]::Min($selected, $UI.DiskDrive.Items.Count - 1)) }
}

function Get-SelectedRoot {
    if ($UI.DiskDrive.SelectedIndex -lt 0) { return $systemRoot }
    return $App.DiskRoots[$UI.DiskDrive.SelectedIndex]
}

function Update-RecycleCard {
    $root = Get-SelectedRoot
    $days = [int](Get-Settings).DiasPapelera
    if ($days -le 0) { $days = 30 }
    $App.RecycleDays = $days
    $UI.RecycleOld.Text = "Vaciar lo de más de $days días"
    $UI.RecycleOld.Size = $UI.RecycleOld.GetPreferredSize([Drawing.Size]::Empty)
    $UI.RecycleTitle.Text = "Papelera de $($root.TrimEnd('\'))"
    try {
        $usage = [DriveRecycleBin]::Query($root)
        $UI.RecycleDetail.Text = if ($usage.Items) { "$(Format-Size $usage.Bytes) en $('{0:N0}' -f $usage.Items) elementos" } else { 'Vacía' }
    } catch { $UI.RecycleDetail.Text = 'No se pudo leer' }
}

function Invoke-RecyclePurge {
    $root = Get-SelectedRoot
    $work = @'
$purged = [DriveRecycleBin]::PurgeOlderThan($entrada.Root, $entrada.Days)
if ($purged.Items) {
    Write-CleanupLog 'Papelera (Manual)' $entrada.Root $purged.Bytes (Get-OldItemsText $purged.Items $entrada.Days)
    Add-FreedRecord $purged.Bytes 'Papelera (Manual)'
}
$purged
'@
    [void](Start-Work 'Vaciando lo viejo de la Papelera…' $work @{ Root = $root; Days = $App.RecycleDays } {
        param($r)
        $purged = $r | Select-Object -Last 1
        Update-RecycleCard
        Set-Status $(if ($purged.Items) { "Borré $($purged.Items) elementos viejos de la Papelera ($(Format-Size $purged.Bytes))." } else { 'No había nada tan viejo en la Papelera.' }) 'accent'
    })
}

function Invoke-RecycleEmpty {
    $root = Get-SelectedRoot
    $usage = [DriveRecycleBin]::Query($root)
    if (-not $usage.Items) { Set-Status 'La Papelera ya está vacía.'; return }
    $text = "Se van a borrar para siempre $(Get-ItemsText ('{0:N0}' -f $usage.Items)) ($(Format-Size $usage.Bytes)) de la Papelera de $($root.TrimEnd('\'))."
    if (-not (Show-Dialog 'Vaciar la Papelera' $text 'Vaciar' 'Cancelar' $true)) { return }
    try {
        [DriveRecycleBin]::Empty($form.Handle, $root)
        Write-CleanupLog 'Papelera (Manual)' $root $usage.Bytes (Get-ItemsText $usage.Items)
        Add-FreedRecord $usage.Bytes 'Papelera (Manual)'
        Set-Status "Vacié la Papelera: $(Format-Size $usage.Bytes)." 'accent'
    } catch { Show-Error $_.Exception.Message }
    Update-RecycleCard
    Update-Home
}

function Start-DiskScan([string]$folder) {
    if (-not $folder -or -not [IO.Directory]::Exists($folder)) { return }
    [void](Start-Work "Midiendo $folder…" '[DriveUsage]::ScanAsync($entrada).GetAwaiter().GetResult()' $folder {
        param($r)
        $App.DiskResult = $r | Select-Object -Last 1
        $App.DiskFolder = $App.DiskResult.Folder
        Fill-DiskList
    })
}

function Fill-DiskList {
    $result = $App.DiskResult
    if (-not $result) { return }
    $list = $UI.DiskList
    $list.BeginUpdate()
    $list.Items.Clear()
    $total = [Math]::Max([long]1, [long]$result.Used)
    foreach ($entry in $result.Entries) {
        $name = [IO.Path]::GetFileName($entry.Path)
        if (-not $name) { $name = $entry.Path }
        $item = New-Object Windows.Forms.ListViewItem($name)
        $item.Tag = $entry
        $item.ToolTipText = $entry.Path
        [void](Add-Cell $item (Format-Size $entry.Bytes) ([long]$entry.Bytes))
        [void](Add-Cell $item ('{0:N1} %' -f (100.0 * $entry.Bytes / $total)) ([long]$entry.Bytes))
        [void](Add-Cell $item ('{0:N0}' -f $entry.Files) ([int]$entry.Files))
        [void](Add-Cell $item $(if ($entry.Directory) { 'Carpeta' } else { 'Archivo' }))
        [void]$list.Items.Add($item)
    }
    $list.SortBy(1, $true)
    $list.EndUpdate()
    $list.FitColumns()
    $UI.DiskMap.SetItems([TreeMapItem[]]@(foreach ($entry in $result.Entries) {
        $name = [IO.Path]::GetFileName($entry.Path); if (-not $name) { $name = $entry.Path }
        New-Object TreeMapItem -Property @{ Key = $entry.Path; Label = $name; Value = [long]$entry.Bytes; Folder = [bool]$entry.Directory
            Detail = "$(Format-Size $entry.Bytes) · $('{0:N1} %' -f (100.0 * $entry.Bytes / $total))" }
    }), 60)
    $text = "$($result.Folder)  ·  $(Format-Size $result.Used) en $(Get-ItemsText $result.Entries.Count)"
    if ($result.Skipped) { $text += "  ·  $($result.Skipped) sin acceso" }
    $UI.DiskSummary.Text = $text
}

function Set-DiskView([string]$view) {
    $App.DiskMap = $view -eq 'Mapa'
    # La lista necesita su ventana creada para recordar lo elegido aunque no se vea.
    [void]$UI.DiskList.Handle
    $UI.DiskList.Visible = -not $App.DiskMap
    $UI.DiskMap.Visible = $App.DiskMap
    $UI.DiskView.Text = if ($App.DiskMap) { 'Lista' } else { 'Mapa' }
    $UI.DiskView.Glyph = if ($App.DiskMap) { $G.ViewList } else { $G.ViewGrid }
    $UI.Tips.SetToolTip($UI.DiskView, $(if ($App.DiskMap) { 'Ver como lista' } else { 'Ver como mapa: cuanto más grande el rectángulo, más ocupa' }))
}

# ---- Discos de WSL y Docker

function Update-VDiskCard {
    $disks = @()
    try { $disks = @(Get-VirtualDisks) } catch { }
    $App.VirtualDisks = $disks
    Set-Shown $UI.VDisk ([bool]$disks.Count)
    Set-Shown $UI.VDiskGap ([bool]$disks.Count)
    if (-not $disks.Count) { return }
    $total = [long](($disks | Measure-Object Bytes -Sum).Sum)
    $names = ($disks | ForEach-Object Nombre) -join ', '
    $UI.VDiskDetail.Text = "$(Format-Size $total) en $names. No se achican solos cuando borrás cosas adentro."
}

# ---- Trabajos callados: corren aparte, no bloquean la ventana ni muestran progreso, y si fallan no dicen nada.

$UI.QuietTimer = New-Object Windows.Forms.Timer
$UI.QuietTimer.Interval = 700
$UI.QuietTimer.Add_Tick({ Complete-QuietWork })
$App.Quiet = @{}
# En la bandeja nadie espera estos: van de a uno. Así el pico de memoria y de procesador es más bajo que con tres motores a la vez.
$App.QuietWait = New-Object Collections.Generic.List[object]
$quietInTurn = 'actualizado', 'crecimiento', 'basura', 'salud', 'quitados', 'analisis', 'carpetas-ia'

function Start-QuietWork([string]$name, [string]$work, [scriptblock]$done, $inputData = $null) {
    if ($App.Quiet[$name]) { return }
    if ($name -in $quietInTurn -and -not (Test-QuietTurn ([bool]$form.Visible) @($App.Quiet.Values))) {
        if (-not @($App.QuietWait | Where-Object { $_.Name -eq $name }).Count) { $App.QuietWait.Add(@{ Name = $name; Work = $work; Done = $done; Input = $inputData }) }
        return
    }
    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.Open()
    $runspace.SessionStateProxy.SetVariable('progress', $null)
    $runspace.SessionStateProxy.SetVariable('motor', $motorScript)
    $runspace.SessionStateProxy.SetVariable('entrada', $inputData)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    $prefix = "try { [void][Frugal]::BeginBackground() } catch { }`r`n"
    [void]$shell.AddScript($prefix + $loadMotor + $work)
    $App.Quiet[$name] = @{ Shell = $shell; Runspace = $runspace; Handle = $shell.BeginInvoke(); Done = $done; Since = Get-Date }
    $UI.QuietTimer.Start()
}

function Complete-QuietWork {
    foreach ($name in @($App.Quiet.Keys)) {
        $job = $App.Quiet[$name]
        if (-not $job.Handle.IsCompleted) { continue }
        $App.Quiet.Remove($name)
        $result = $null
        try { $result = @($job.Shell.EndInvoke($job.Handle) | ForEach-Object { $_ }) } catch { Write-ErrorLog "tarea $name" $_.Exception $appVersion }
        $job.Shell.Dispose(); $job.Runspace.Dispose()
        if ($null -ne $result) { try { & $job.Done $result } catch { Write-ErrorLog "tarea $name, al terminar" $_ $appVersion } }
    }
    # El que sigue en la fila; con la ventana abierta, todos.
    while ($App.QuietWait.Count -and -not $App.Exiting -and (Test-QuietTurn ([bool]$form.Visible) @($App.Quiet.Values))) {
        $next = $App.QuietWait[0]; $App.QuietWait.RemoveAt(0)
        Start-QuietWork $next.Name $next.Work $next.Done $next.Input
    }
    # Cada tarea carga el motor aparte: al terminar la última, esa memoria vuelve a Windows.
    if (-not $App.Quiet.Count) { $UI.QuietTimer.Stop(); Request-Trim }
}

# ---- ¿Qué es esto?

function Show-PathExplanation([string]$path) {
    if (-not $path) { return }
    $info = $null
    try { $info = Get-PathExplanation $path } catch { }
    $name = [IO.Path]::GetFileName($path.TrimEnd('\')); if (-not $name) { $name = $path }
    $text = if ($info) {
        $verdict = switch ($info.Veredicto) { 'Sí' { 'Se puede borrar.' } 'No' { 'Mejor no tocarlo a mano.' } default { 'Depende de vos.' } }
        "$($info.Que)`n`n$verdict $($info.Consejo)`n`n$path"
    } else {
        $when = try { (Get-Item -LiteralPath $path -Force -ErrorAction Stop).LastWriteTime.ToString('d/M/yyyy') } catch { $null }
        "No la conozco: no tengo una regla para esto.$(if ($when) { " Se modificó por última vez el $when." })`n`nAbrí la ubicación para ver qué hay adentro, o buscá el nombre en internet. Si no sabés qué es, mejor mandalo a la cuarentena que borrarlo: ahí lo podés devolver.`n`n$path"
    }
    [void](Show-Dialog "¿Qué es «$name»?" $text 'Entendido' '' $false $null 560)
}

# ---- Salud de los discos

function Update-HealthCard([bool]$fresh = $false) {
    if ($fresh -or -not $App.Health -or ((Get-Date) - $App.HealthTime).TotalMinutes -ge 30) {
        Start-QuietWork 'salud' 'Update-DiskHealth' { param($r) $App.Health = @($r)[-1]; $App.HealthTime = Get-Date; Show-HealthCard; Send-HealthWarning }
    }
    Show-HealthCard
}

function Show-HealthCard {
    $health = $App.Health
    if (-not $health) { return }
    $disks = @($health.Discos)
    $bad = @($disks | Where-Object { $_.Estado -in 'Atención', 'Mal' })
    if (-not $disks.Count) { $UI.HealthDetail.Text = 'Windows no me dio datos de los discos.' }
    elseif ($bad.Count) {
        $UI.HealthDetail.Text = (@($bad | ForEach-Object { "$($_.Nombre)$(if ($_.Letras) { " ($($_.Letras -join ' '))" }): $([Idioma]::T($_.Estado).ToLower())" }) -join '; ') + '. Hacé una copia de lo importante.'
    } else {
        $UI.HealthDetail.Text = if ($disks.Count -eq 1) { 'El disco está bien, según Windows.' } else { "Los $($disks.Count) discos están bien, según Windows." }
    }
    # Si todo está bien no ocupa lugar: se consulta con «Salud», arriba.
    Set-Shown $UI.Health ([bool]$bad.Count); Set-Shown $UI.HealthGap ([bool]$bad.Count)
    $UI.DiskHealth.Glyph = if ($bad.Count) { $G.Warning } else { $G.Disk }
    if ($UI.HealthIcon) {
        $UI.HealthIcon.Text = if ($bad.Count) { $G.Warning } else { $G.Check }
        $UI.HealthIcon.Tag = if ($bad.Count) { 'danger' } else { 'accent' }; Set-Colors $UI.HealthIcon
    }
}

function Show-DiskHealth {
    $disks = @($App.Health.Discos)
    if (-not $disks.Count) { Update-HealthCard $true; Set-Status 'Le estoy preguntando a Windows por los discos…'; return }
    $list = New-DialogList @(@('Disco', 240), @('Unidades', 80), @('Tipo', 110), @('Tamaño', 90, $true), @('Estado', 90), @('Detalle', 240)) 5 $disks.Count 880
    foreach ($disk in $disks) {
        $row = New-Object Windows.Forms.ListViewItem([string]$disk.Nombre)
        [void](Add-Cell $row (@($disk.Letras) -join ' '))
        [void](Add-Cell $row ([string]$disk.Tipo))
        [void](Add-Cell $row (Format-Size $disk.Bytes) ([long]$disk.Bytes))
        [void](Add-Cell $row ([string]$disk.Estado))
        $notes = @($disk.Notas)
        if ($null -ne $disk.Desgaste) { $notes += "desgaste $($disk.Desgaste) %" }
        if ($disk.Temperatura) { $notes += "$($disk.Temperatura) °C" }
        [void](Add-Cell $row ($notes -join '; '))
        $row.ToolTipText = "$($disk.Nombre): $([Idioma]::T($disk.Estado)). $($notes -join '; ')"
        [void]$list.Items.Add($row)
    }
    $text = 'Lo que Windows sabe de cada disco. Si uno dice «Atención» o «Mal», copiá lo importante a otro lado cuanto antes. El desgaste y la temperatura solo aparecen si me abrís como administrador.'
    [void](Show-Dialog 'Salud de los discos' $text 'Cerrar' '' $false $list 930)
}

# Una vez por día; avisa solo si un disco empeoró.
function Send-HealthWarning {
    foreach ($disk in @($App.Health.Empeoraron)) {
        Show-Balloon "Revisá el disco $(@($disk.Letras) -join ' ')" "Windows dice que $($disk.Nombre) está $(if ($disk.Estado -eq 'Mal') { 'fallando' } else { 'con problemas' }). Copiá lo importante a otro lado." 'Disco'
    }
    $App.Health.Empeoraron = @()
}

# ---- Qué creció

function Show-Growth {
    $growth = $null
    try { $growth = Get-Growth } catch { }
    if (-not $growth) {
        $text = 'Todavía no tengo dos mediciones para comparar. Mido tu perfil, AppData y ProgramData una vez por semana; ¿hago la primera ahora? Tarda unos segundos.'
        if (Show-Dialog 'Qué creció' $text 'Medir ahora' 'Cancelar') {
            [void](Start-Work 'Midiendo qué creció…' 'Save-GrowthSnapshot $progress' $null { param($r) Set-Status 'Listo. En una semana te puedo decir qué creció.' 'accent' })
        }
        return
    }
    $folders = @($growth.Carpetas)
    $span = "del $($growth.Desde.ToString('d/M')) al $($growth.Hasta.ToString('d/M'))"
    if (-not $folders.Count) { [void](Show-Dialog 'Qué creció' "Nada creció más de 200 MB $span." 'Entendido'); return }
    $list = New-DialogList @(@('Carpeta', 220), @('Creció', 90, $true), @('Ahora', 90, $true), @('Dónde', 360)) 3 $folders.Count 820
    foreach ($folder in $folders) {
        $row = New-Object Windows.Forms.ListViewItem([string]$folder.Nombre)
        [void](Add-Cell $row "+$(Format-Size $folder.Creció)" ([long]$folder.Creció))
        [void](Add-Cell $row (Format-Size $folder.Tamaño) ([long]$folder.Tamaño))
        [void](Add-Cell $row $(if ($folder.Nueva) { "$($folder.Ruta) (nueva)" } else { [string]$folder.Ruta }))
        $row.Tag = [string]$folder.Ruta
        $row.ToolTipText = [string]$folder.Ruta
        [void]$list.Items.Add($row)
    }
    $App.GrowthChoice = $null
    $list.Add_SelectedIndexChanged({ $App.GrowthChoice = if ($this.SelectedItems.Count) { [string]$this.SelectedItems[0].Tag } else { $null } })
    $total = [long](($folders | Measure-Object Creció -Sum).Sum)
    $text = "Lo que más creció $span, en total $(Format-Size $total). Elegí una y tocá «Ver en Disco» para mirar adentro."
    if (Show-Dialog 'Qué creció' $text 'Ver en Disco' 'Cerrar' $false $list 870) {
        if ($App.GrowthChoice) { Show-Page 'Disco'; Start-DiskScan $App.GrowthChoice }
    }
}

function Get-WeeklySummaryText {
    $history = Get-History
    $week = (Get-Date).AddDays(-7)
    $freed = [long](($history.Liberado | Where-Object { [DateTime]::Parse($_.Fecha) -ge $week } | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum)
    $parts = @()
    # Primero lo que más cargó: el globo corta los textos largos.
    $heavy = try { @((Get-WeekReport $(if ($App.LoadDiary) { $App.LoadDiary } else { Get-LoadDiary })).Programas)[0] } catch { }
    if ($heavy) { $parts += "Lo que más cargó de fondo: $($heavy.Nombre)." }
    $parts += if ($freed -gt 0) { "Liberé $(Format-Size $freed)." } else { 'Esta semana no hizo falta liberar espacio.' }
    $forecast = $null; try { $forecast = Get-Forecast } catch { }
    if ($forecast -and $forecast.DiasHastaLleno) { $parts += "A este ritmo $($systemRoot.TrimEnd('')) se llena en $($forecast.DiasHastaLleno) días." }
    $growth = $null; try { $growth = Get-Growth } catch { }
    $top = @($growth.Carpetas) | Select-Object -First 1
    if ($top) { $parts += "Lo que más creció: $($top.Nombre) (+$(Format-Size $top.Creció))." }
    return $parts -join ' '
}

function Send-WeeklySummary($settings) {
    if (-not $settings.ResumenSemanal) { return }
    $last = $settings.UltimoResumenSemanal
    if ($last -and ((Get-Date) - [DateTime]::Parse($last)).TotalDays -lt 7) { return }
    Update-Setting 'UltimoResumenSemanal' (Get-Date).ToString('o')
    Show-Balloon 'Tu semana' (Get-WeeklySummaryText) 'semana'
}

function Send-FullDiskWarning($settings) {
    $forecast = $null
    try { $forecast = Get-Forecast } catch { return }
    if (-not (Test-FullDiskWarning $settings $forecast)) { return }
    Update-Setting 'UltimoAvisoDisco' (Get-Date).ToString('o')
    $drive = $systemRoot.TrimEnd('')
    Show-Balloon "El disco $drive se llena en $($forecast.DiasHastaLleno) días" "Viene perdiendo $(Format-Size (-$forecast.BytesPorDia)) por día. Tocá para ver qué creció y qué se puede liberar." 'Inicio'
}

# Una vez cada vez que se abre la app: solo cambia al reiniciar la PC.
function Start-BarCheck {
    if ($captureDir -or $App.BarSeen) { return }
    $App.BarSeen = $true
    Start-QuietWork 'resizable-bar' 'Get-BarNotice @(Get-HiddenLimits) (Get-Settings).UltimoAvisoBar' {
        param($r)
        $note = @($r | Where-Object { $_ })[-1]; if (-not $note) { return }
        Update-Setting 'UltimoAvisoBar' $(if ($note.Listo) { $null } else { (Get-Date).ToString('o') })
        Send-UpdateNote @{ Titulo = [Idioma]::T($note.Titulo); Texto = [Idioma]::T($note.Texto); Etiqueta = 'resizable-bar' }
    }
}

function Send-DefenderReminder($settings) {
    $hours = 0
    try { $hours = Test-DefenderReminder $settings } catch { return }
    if (-not $hours) { return }
    Update-Setting 'UltimoAvisoDefender' (Get-Date).ToString('o')
    Show-Balloon 'Defender sigue apagado' "Lo apagaste hace $hours $(if ($hours -eq 1) { 'hora' } else { 'horas' }) y la PC está sin antivirus. Tocá para encenderlo." 'Optimizar'
}

# ---- Limpieza a fondo

function Start-DeepClean {
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $App.DeepRoot = "$($UI.DeepDrive.SelectedItem)\"
    [void](Start-Work 'Buscando todo lo que se puede liberar…' '$settings = Get-Settings; $root = $entrada.Disco; $rows = @(Measure-Catalog @(Select-DriveCatalog @(Get-CacheCatalog $settings (Test-LowSpace $settings (New-Object IO.DriveInfo($root)))) $root $settings) $progress); $space = @(if ($root -eq $systemRoot) { $progress.Texto = ''Mirando lo que guarda Windows…''; Get-WindowsSpaceInfo }); $bin = try { [long][DriveRecycleBin]::Query($root).Bytes } catch { 0L }; Get-DeepCleanPlan $rows $space $bin $settings $root' @{ Disco = $App.DeepRoot } {
        param($r)
        Set-Status ''; Show-DeepClean @($r | Where-Object { $_ })
    })
}

function Format-DeepTotal { "Marcado: $(Format-Size (Get-DeepCleanTotal $App.DeepPlan))$(if (@($App.DeepPlan | Where-Object { $_.Marcado -and $_.SinMedir }).Count) { ' y lo que Windows encuentre de más' })." }

function Show-DeepClean($plan) {
    $plan = @($plan | Where-Object { $_ }); $drive = if ($App.DeepRoot) { $App.DeepRoot.TrimEnd('\') } else { $env:SystemDrive }
    # Archivos tuyos que quizás sobran: no son caché, así que van por Sugerencias, con cuarentena.
    $loose = [long](@($App.Suggestions | Where-Object { $_ -and @($_.Rutas | Where-Object { ([string]$_).StartsWith("$drive\", [StringComparison]::OrdinalIgnoreCase) }).Count }) | Measure-Object Bytes -Sum).Sum
    $more = if ($loose -ge 100MB) { " En Sugerencias hay $(Format-Size $loose) de este disco para revisar." }
    if (-not @($plan | Where-Object { $_.Id -ne 'abiertas' }).Count) { [void](Show-Dialog 'Limpieza a fondo' "No encontré nada para liberar en $($drive): está limpio.$more" 'Entendido'); return }
    $list = New-DialogList @(@('Qué', 250), @('Tamaño', 85, $true), @('Mi consejo', 115), @('Qué pasa', 450)) 0 ([Math]::Min(8, $plan.Count) + 2) 900
    $list.CheckBoxes = $true; $list.DetailColumn = 3; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($item in $plan) {
        $advice = Get-DeepAdvice $item $item.Marcado
        $row = New-Object Windows.Forms.ListViewItem($item.Nombre)
        [void](Add-Cell $row $(if ($item.Bytes) { Format-Size $item.Bytes } elseif ($item.SinMedir) { 'a medir' } else { '—' }) $item.Bytes)
        $row.UseItemStyleForSubItems = $false; $cell = Add-Cell $row $advice; $cell.ForeColor = if ($advice -eq 'Conviene') { $App.P.Accent } elseif ($advice -eq 'Elegís vos') { $App.P.Warn } else { $App.P.Muted }
        [void](Add-Cell $row $item.Texto)
        $row.ToolTipText = "$($item.Nombre): $($item.Texto)"; $row.Tag = $item; $row.Checked = $item.Marcado
        if ($item.Id -eq 'abiertas') { $row.ForeColor = $App.P.Muted }
        [void]$list.Items.Add($row)
    }
    $App.DeepPlan = $plan
    $list.Add_ItemChecked({
        param($origin, $change)
        # Lo abierto se muestra para que se sepa, pero no se puede elegir.
        if ($change.Item.Tag.Id -eq 'abiertas' -and $change.Item.Checked) { $change.Item.Checked = $false; return }
        $change.Item.Tag.Marcado = $change.Item.Checked
        if ($App.DeepNote -and -not $App.DeepNote.IsDisposed) { $App.DeepNote.Text = Format-DeepTotal }
    })
    $panel = New-Box 'None' 0 ''; $panel.Size = New-Object Drawing.Size($list.Width, ($list.Height + (S 34)))
    $App.DeepNote = New-Label (Format-DeepTotal) $Fonts.Strong 'accent'; $App.DeepNote.Location = New-Object Drawing.Point(0, ($list.Height + (S 12)))
    $panel.Controls.Add($list); $panel.Controls.Add($App.DeepNote)
    $text = 'Acá está solo lo que se puede borrar sin afectar a tus programas ni a Windows. Viene marcado lo que se vuelve a crear solo; lo demás lo elegís vos. Esto no pasa por la cuarentena.'
    if (@($plan | Where-Object { $_.Id -match '^(windows|espacio)\|' }).Count) { $text += ' Para lo de Windows hace falta permiso de administrador.' }
    $yes = Show-Dialog "Limpieza a fondo de $drive" "$text$more" 'Limpiar lo marcado' 'Cancelar' $false $panel 950
    $chosen = @($plan | Where-Object { $_.Marcado -and $_.Id -ne 'abiertas' })
    if (-not $yes -or $captureDir) { return }
    if (-not $chosen.Count) { Set-Status 'No marcaste nada.'; return }
    if (@($chosen | Where-Object { $_.Id -eq 'espacio|anterior' }).Count -and -not (Show-Dialog 'Borrar la versión anterior de Windows' 'Después de esto no vas a poder volver a la versión anterior de Windows desde Configuración. ¿Seguro?' 'Borrar' 'Cancelar' $true)) { return }
    [void](Start-Work 'Limpiando a fondo…' 'Invoke-DeepClean $entrada.Plan $progress $entrada.Disco' @{ Plan = $chosen; Disco = "$drive\" } {
        param($r)
        $answer = @($r | Where-Object { $_ })[-1]; if (-not $answer) { return }
        $App.LastClean = @($answer.Limpieza); Set-Shown $UI.CleanDetail ([bool]$App.LastClean.Count)
        $App.AfterRefreshStatus = Format-DeepResult $answer
        Start-Refresh
    })
}

function Format-DeepResult($answer) {
    $text = "Liberé $(Format-Size $answer.Bytes). $($answer.Disco) tenía $(Format-Size $answer.Antes) libres y ahora tiene $(Format-Size $answer.Ahora)."
    foreach ($item in @($answer.Espacio | Where-Object { $_.Motivo })) { $text += " $($item.Nombre): $($item.Motivo)." }
    foreach ($group in @($answer.Limpieza | Where-Object Omitida | Group-Object Motivo)) { $text += " Omití $(@($group.Group | ForEach-Object Nombre) -join ', '): $($group.Name)." }
    $text
}

# ---- Espacio que guarda Windows

function Update-WinSpaceCard {
    $items = @()
    try { $items = @(Get-WindowsSpaceInfo) } catch { }
    $App.WinSpace = $items
    $parts = @(foreach ($item in $items) {
        switch ($item.Parte) {
            'anterior' { if ($item.Desde) { "versión anterior de Windows (del $($item.Desde.ToString('d/M/yyyy')))" } else { 'versión anterior de Windows' } }
            'sobras' { "restos de una actualización ($(Format-Size $item.Bytes))" }
            'hibernacion' { if ($item.Bytes) { "hibernación ($(Format-Size $item.Bytes))" } else { 'hibernación' } }
            'restauracion' { 'puntos de restauración' }
            'compactar' { 'compresión' }
        }
    })
    $text = ($parts -join ', ')
    if ($text) { $text = $text.Substring(0, 1).ToUpper() + $text.Substring(1) + '. Siempre te pregunto y Windows te pide permiso.' }
    $UI.WinSpaceDetail.Text = $text
    Set-Shown $UI.WinSpace ([bool]$items.Count)
    Set-Shown $UI.WinSpaceGap ([bool]$items.Count)
}

function Show-WindowsSpace {
    $items = @($App.WinSpace)
    if (-not $items.Count) { return }
    $panel = New-Box 'None' 0 ''
    $panel.Width = S 560
    $y = 0
    $checks = @()
    foreach ($item in $items) {
        $title = $item.Nombre
        if ($item.Bytes) { $title += " · $(Format-Size $item.Bytes)" }
        elseif ($item.Parte -eq 'anterior' -and $item.Desde) { $title += " · del $($item.Desde.ToString('d/M/yyyy'))" }
        $check = New-Check $title 0 $y
        $check.Tag = $item.Parte
        $note = New-Label $item.Texto $Fonts.Small 'muted'
        $note.MaximumSize = New-Object Drawing.Size((S 530), 0)
        $panel.Controls.Add($check); $panel.Controls.Add($note)
        $check.Height = $check.PreferredSize.Height
        $note.Size = $note.PreferredSize
        $note.Location = New-Object Drawing.Point((S 26), ($check.Bottom + (S 2)))
        $checks += $check
        $y = ($note.Bottom + (S 14)) / $App.Scale
    }
    $panel.Height = S $y
    $App.WinSpaceChecks = $checks
    $text = 'Marcá lo que quieras achicar. Nada viene marcado: cada cosa tiene su costo, y lo explico abajo.'
    if (-not (Show-Dialog 'Espacio que guarda Windows' $text 'Achicar lo marcado' 'Cancelar' $false $panel 620)) { return }
    $parts = @($App.WinSpaceChecks | Where-Object Checked | ForEach-Object Tag)
    if (-not $parts.Count) { Set-Status 'No marcaste nada.'; return }
    if ($parts -contains 'anterior' -and -not (Show-Dialog 'Borrar la versión anterior de Windows' 'Después de esto no vas a poder volver a la versión anterior de Windows desde Configuración. ¿Seguro?' 'Borrar' 'Cancelar' $true)) { return }
    [void](Start-Work 'Esperando el permiso de Windows…' 'Invoke-WindowsSpace $entrada.Partes $progress' @{ Partes = $parts } {
        param($r)
        $results = @($r)
        $total = [long](($results | Measure-Object Bytes -Sum).Sum)
        $problems = @($results | Where-Object Motivo | ForEach-Object { "$($_.Nombre): $($_.Motivo)" })
        $text = if ($total -gt 0) { "Listo: liberé $(Format-Size $total)." } else { 'No se liberó espacio.' }
        if ($problems.Count) { $text += ' ' + ($problems -join '; ') + '.' }
        Set-Status $text $(if ($problems.Count) { 'warn' } else { 'accent' })
        Update-WinSpaceCard
        Update-Home
    })
}

# ---- Llevar a otro disco

function Update-MovedCard {
    $moved = @()
    try { $moved = @(Get-MovedFolders) } catch { }
    Set-Shown $UI.Moved ([bool]$moved.Count)
    Set-Shown $UI.MovedGap ([bool]$moved.Count)
    if (-not $moved.Count) { return }
    $total = [long](($moved | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum)
    $drives = (@($moved | ForEach-Object { [IO.Path]::GetPathRoot([string]$_.Destino).TrimEnd('\') } | Select-Object -Unique) -join ', ')
    $count = if ($moved.Count -eq 1) { '1 carpeta' } else { "$($moved.Count) carpetas" }
    $UI.MovedDetail.Text = "$count, $(Format-Size $total), en $drives. Siguen funcionando donde estaban: en su lugar hay un enlace."
}

function Invoke-MoveToDrive {
    $item = $UI.DiskList.SelectedItems | Select-Object -First 1
    if (-not $item) { return }
    if (-not $item.Tag.Directory) { Set-Status 'Se pueden llevar carpetas, no archivos sueltos.' 'warn'; return }
    Start-FolderMove ([string]$item.Tag.Path) ([long]$item.Tag.Bytes)
}

function Start-FolderMove([string]$path, [long]$bytes) {
    if (-not (Test-MovableFolder $path)) { Show-Error "«$([IO.Path]::GetFileName($path))» no se puede mover: Windows o algún programa la necesitan en su lugar. Probá con una carpeta de adentro."; return }
    $here = [IO.Path]::GetPathRoot($path)
    $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' -and $_.Name -ne $here -and $_.AvailableFreeSpace -gt $bytes + 1GB })
    if (-not $drives.Count) { Show-Error "No hay otra unidad con lugar para $(Format-Size $bytes)."; return }
    $combo = New-Combo 300
    foreach ($drive in $drives) {
        $label = if ($drive.VolumeLabel) { "$($drive.Name.TrimEnd('\'))  $($drive.VolumeLabel)" } else { $drive.Name.TrimEnd('\') }
        [void]$combo.Items.Add("$label · $(Format-Size $drive.AvailableFreeSpace) libres")
    }
    $combo.SelectedIndex = 0
    $name = [IO.Path]::GetFileName($path)
    $text = "Copio «$name» ($(Format-Size $bytes)) a la unidad que elijas, compruebo que llegó todo y recién ahí borro el original. En su lugar dejo un enlace: los programas la siguen encontrando donde estaba.`n`nSi algo la tiene abierta no cambio nada. Lo deshacés con «Traer de vuelta»."
    if (-not (Show-Dialog 'Llevar a otro disco' $text 'Llevar' 'Cancelar' $false $combo 540)) { return }
    $target = $drives[[Math]::Max(0, $combo.SelectedIndex)].Name
    $App.MoveFrom = $here.TrimEnd('\')
    [void](Start-Work "Llevando «$name» a $($target.TrimEnd('\'))…" 'Move-FolderToDrive $entrada.Ruta $entrada.Destino $progress' @{ Ruta = $path; Destino = $target } {
        param($r)
        $result = @($r)[-1]
        $note = if ($result.Restos) { ' Quedaron algunos archivos del original que no se pudieron borrar.' } else { '' }
        Set-Status "Listo: liberé $(Format-Size $result.Bytes) en $($App.MoveFrom). Ahora está en $($result.Destino).$note" 'accent'
        Update-MovedCard
        $App.AIFolders = $null; Update-AIFoldersCard
        if ($App.DiskFolder) { Start-DiskScan $App.DiskFolder }
    })
}

# ---- Carpetas de IA

function Update-AIFoldersCard {
    if ($null -eq $App.AIFolders -or ((Get-Date) - $App.AIFoldersTime).TotalMinutes -ge 30) {
        Start-QuietWork 'carpetas-ia' '@{ Carpetas = @(Get-AIFolders (Get-Settings)) }' { param($r) $App.AIFolders = @(@($r)[-1].Carpetas); $App.AIFoldersTime = Get-Date; Show-AIFoldersCard }
    }
    Show-AIFoldersCard
}

function Show-AIFoldersCard {
    # Solo las que tienen adónde ir: otra unidad fija con lugar.
    $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' })
    $folders = @($App.AIFolders | Where-Object { $_ } | Where-Object { $folder = $_; @($drives | Where-Object { $_.Name -ne [IO.Path]::GetPathRoot($folder.Ruta) -and $_.AvailableFreeSpace -gt $folder.Bytes + 1GB }).Count })
    $App.AIMovable = $folders
    Set-Shown $UI.AIFolders ([bool]$folders.Count); Set-Shown $UI.AIFoldersGap ([bool]$folders.Count)
    if (-not $folders.Count) { return }
    $total = [long](($folders | Measure-Object Bytes -Sum).Sum)
    $UI.AIFoldersDetail.Text = "$(Format-Size $total) en modelos y descargas: $((@($folders | Select-Object -First 3 | ForEach-Object Nombre)) -join ', ')$(if ($folders.Count -gt 3) { ' y más' })."
}

function Show-AIFolders {
    $folders = @($App.AIMovable)
    if (-not $folders.Count) { return }
    $list = New-DialogList @(@('Qué', 220), @('Dónde', 370), @('Tamaño', 100, $true)) 1 $folders.Count 720
    foreach ($folder in $folders) {
        $row = New-Object Windows.Forms.ListViewItem([string]$folder.Nombre)
        [void](Add-Cell $row ([string]$folder.Ruta))
        [void](Add-Cell $row (Format-Size $folder.Bytes) ([long]$folder.Bytes))
        $row.Tag = $folder; $row.ToolTipText = [string]$folder.Ruta
        [void]$list.Items.Add($row)
    }
    $App.AIChoice = $folders[0]
    $list.Add_SelectedIndexChanged({ $row = $this.SelectedItems | Select-Object -First 1; if ($row) { $App.AIChoice = $row.Tag } })
    $list.Items[0].Selected = $true
    $text = 'Elegí una para llevarla a otra unidad. El programa la sigue encontrando donde estaba, y lo que bajes después también va a la otra unidad. Cerrá antes el programa que la usa.'
    if (-not (Show-Dialog 'Carpetas de IA' $text 'Elegir unidad' 'Cancelar' $false $list 770)) { return }
    Start-FolderMove ([string]$App.AIChoice.Ruta) ([long]$App.AIChoice.Bytes)
}

function Show-MovedFolders {
    $moved = @(Get-MovedFolders)
    if (-not $moved.Count) { Update-MovedCard; return }
    $list = New-List @(@('Carpeta', 330), @('Ahora en', 260), @('Tamaño', 90, $true)) 0
    $list.Dock = 'None'
    $list.Size = New-Object Drawing.Size((S 700), (S ([Math]::Min(300, 46 + 31 * $moved.Count))))
    foreach ($entry in $moved) {
        $row = New-Object Windows.Forms.ListViewItem([string]$entry.Origen)
        [void](Add-Cell $row ([string]$entry.Destino))
        [void](Add-Cell $row (Format-Size ([long]$entry.Bytes)) ([long]$entry.Bytes))
        $row.Tag = $entry
        if (-not [IO.Directory]::Exists([string]$entry.Destino)) { $row.ToolTipText = 'La copia ya no está en esa unidad.' }
        [void]$list.Items.Add($row)
    }
    $App.MovedChoice = $moved[0]
    $list.Add_SelectedIndexChanged({ $row = $this.SelectedItems | Select-Object -First 1; if ($row) { $App.MovedChoice = $row.Tag } })
    $list.Items[0].Selected = $true
    $text = 'Elegí una para traerla de vuelta a su lugar. La copio, compruebo que llegó todo, y recién ahí borro la de la otra unidad.'
    if (-not (Show-Dialog 'Carpetas llevadas a otro disco' $text 'Traer de vuelta' 'Cerrar' $false $list 750)) { return }
    $chosen = $App.MovedChoice
    if (-not $chosen) { return }
    [void](Start-Work 'Trayendo la carpeta de vuelta…' 'Restore-MovedFolder $entrada.Id $progress' @{ Id = [string]$chosen.Id } {
        param($r)
        Set-Status "Listo: «$([IO.Path]::GetFileName([string]$App.MovedChoice.Origen))» volvió a $([string]$App.MovedChoice.Origen)." 'accent'
        Update-MovedCard
        $App.AIFolders = $null; Update-AIFoldersCard
        if ($App.DiskFolder) { Start-DiskScan $App.DiskFolder }
    })
}

function Invoke-CompactDisks {
    $disks = @($App.VirtualDisks)
    if (-not $disks.Count) { return }
    $text = 'Apago WSL (se cierran las terminales de Linux abiertas) y compacto los discos para devolverle a Windows el espacio que ya no usan. Windows te va a pedir permiso de administrador. Puede tardar unos minutos.'
    if (-not (Show-Dialog 'Compactar discos de WSL y Docker' $text 'Compactar' 'Cancelar')) { return }
    [void](Start-Work 'Compactando los discos de WSL y Docker…' 'Invoke-CompactVirtualDisks $entrada' $disks {
        param($r)
        $results = @($r | Where-Object { $_.PSObject.Properties['Despues'] })
        $freed = [long](($results | Measure-Object Bytes -Sum).Sum)
        Update-VDiskCard
        Set-Status $(if ($freed -gt 0) { "Compacté los discos y recuperé $(Format-Size $freed)." } else { 'Los discos ya estaban compactos: no había espacio para recuperar.' }) 'accent'
    })
}

# ---- Historial

function Update-HistoryPage {
    $history = Get-History
    $App.Filling = $true
    $selected = [string]$UI.HistoryDrive.SelectedItem
    $drives = @($history.Muestras | Select-Object -Last 1 | ForEach-Object { $_.Libre.Keys } | Sort-Object)
    if (-not $drives.Count) { $drives = @($systemRoot) }
    $UI.HistoryDrive.Items.Clear()
    foreach ($drive in $drives) { [void]$UI.HistoryDrive.Items.Add($drive.TrimEnd('\')) }
    $index = $UI.HistoryDrive.Items.IndexOf($(if ($selected) { $selected } else { $systemRoot.TrimEnd('\') }))
    $UI.HistoryDrive.SelectedIndex = [Math]::Max(0, $index)
    $App.Filling = $false

    $drive = "$($UI.HistoryDrive.SelectedItem)\"
    $days = @(30, 90, 365)[[Math]::Max(0, $UI.HistoryRange.SelectedIndex)]
    $culture = [Globalization.CultureInfo]::GetCultureInfo('es-AR')
    $series = @(Get-FreeSeries $drive $days)
    $UI.FreeHeading.Text = "Espacio libre en $($drive.TrimEnd('\'))"
    if ($series.Count -ge 2) {
        $first = $series[0].Fecha
        $span = [Math]::Max(1, ($series[-1].Fecha - $first).TotalSeconds)
        $labels = New-Object string[] $series.Count
        # Una fecha cada tanto: seis alcanzan para ubicarse.
        $shown = ''
        foreach ($n in 0..5) {
            $at = $first.AddSeconds($span * $n / 5)
            $near = 0; $gap = [double]::MaxValue
            for ($i = 0; $i -lt $series.Count; $i++) {
                $distance = [Math]::Abs(($series[$i].Fecha - $at).TotalSeconds)
                if ($distance -lt $gap) { $gap = $distance; $near = $i }
            }
            $text = $series[$near].Fecha.ToString('d MMM', $culture)
            if ($text -ne $shown) { $labels[$near] = $text; $shown = $text }
        }
        $UI.FreeChart.SetData([double[]]@($series | ForEach-Object Libre), $labels,
            [string[]]@($series | ForEach-Object { "$($_.Fecha.ToString('d MMM, HH:mm', $culture)): $(Format-Size ([long]$_.Libre)) libres" }),
            [double[]]@($series | ForEach-Object { ($_.Fecha - $first).TotalSeconds / $span }))
    } else { $UI.FreeChart.SetData($null, $null, $null, $null) }

    $months = @(Get-MonthlyFreed $(if ($days -gt 90) { 12 } else { 6 }))
    $UI.FreedChart.SetData([double[]]@($months | ForEach-Object { [double]$_.Bytes }), [string[]]@($months | ForEach-Object { $_.Mes.ToString('MMM', $culture) }),
        [string[]]@($months | ForEach-Object { "$($_.Nombre) de $($_.Mes.Year): $(Format-Size $_.Bytes)" }), $null)
    $total = [long](($months | Measure-Object Bytes -Sum).Sum)
    $parts = @()
    if ($series.Count -ge 2) {
        $change = [long]($series[-1].Libre - $series[0].Libre)
        $since = $series[0].Fecha.ToString('d/M')
        $parts += if ([Math]::Abs($change) -lt 100MB) { "$($drive.TrimEnd('\')) se mantiene igual desde el $since." }
                  else { "$($drive.TrimEnd('\')) tiene $(Format-Size ([Math]::Abs($change))) libres $(if ($change -gt 0) { 'más' } else { 'menos' }) que el $since." }
    }
    $parts += if ($total -gt 0) { "Liberé $(Format-Size $total) en $($months.Count) meses." } else { 'Todavía no liberé espacio en estos meses.' }
    $UI.HistorySummary.Text = $parts -join ' '
}

# ---- Por qué y comparación de duplicados

function Show-SuggestionDetail {
    $item = $UI.SuggestList.SelectedItems | Select-Object -First 1
    if (-not $item) { Set-Status 'Elegí una sugerencia de la lista y te cuento por qué aparece.' 'warn'; return }
    $suggestion = $item.Tag
    if ($suggestion.Categoria -in 'duplicados', 'parecidas', 'videos') { Show-Comparison $suggestion; return }
    $lines = @(if ($suggestion.PSObject.Properties['Detalle']) { $suggestion.Detalle } else { "$($suggestion.Motivo)." })
    $lines += "Confianza $($suggestion.Confianza.ToLower()): $($suggestion.Puntaje) de 100. $(if ($suggestion.Confianza -eq 'Alta') { 'Por eso viene marcada.' } else { 'Por eso no viene marcada: decidís vos.' })"
    $paths = @($suggestion.Rutas)
    $where = ($paths | Select-Object -First 3) -join "`n"
    if ($paths.Count -gt 3) { $where += "`n…y $($paths.Count - 3) más" }
    $text = (($lines | ForEach-Object { "•  $_" }) -join "`n`n") + "`n`nOcupa $(Format-Size $suggestion.Bytes) en:`n$where"
    if (Show-Dialog "Por qué te sugiero «$($suggestion.Nombre)»" $text 'Abrir ubicación' 'Cerrar' $false $null 560) { Open-Location $paths[0] }
}

function Get-MediaDetail([IO.FileInfo]$file) {
    $parts = @((Format-Size $file.Length), "creado el $($file.CreationTime.ToString('d/M/yyyy'))")
    try {
        $shell = New-Object -ComObject Shell.Application
        $entry = $shell.NameSpace($file.DirectoryName).ParseName($file.Name)
        $width = $entry.ExtendedProperty('System.Image.HorizontalSize'); $height = $entry.ExtendedProperty('System.Image.VerticalSize')
        if (-not $width) { $width = $entry.ExtendedProperty('System.Video.FrameWidth'); $height = $entry.ExtendedProperty('System.Video.FrameHeight') }
        if ($width -and $height) { $parts += "$width × $height" }
        $length = $entry.ExtendedProperty('System.Media.Duration')
        if ($length) { $parts += [TimeSpan]::FromTicks([long]$length).ToString('h\:mm\:ss') }
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell)
    } catch { }
    return $parts -join '  ·  '
}

# Los dos archivos lado a lado. Se elige cuál conservar; el otro va a la cuarentena.
function Show-Comparison($suggestion) {
    $video = $suggestion.Categoria -eq 'videos'; $similar = $video -or $suggestion.Categoria -eq 'parecidas'
    $original = [string]$(if ($similar) { $suggestion.Parecida } else { $suggestion.Original }); $copy = [string]$suggestion.Rutas[0]
    foreach ($path in $original, $copy) { if (-not [IO.File]::Exists($path)) { Show-Error "Ya no existe:`n$path`n`nTocá «Analizar» para actualizar la lista."; return } }
    $panel = New-Object Windows.Forms.Panel
    $panel.Size = New-Object Drawing.Size((S 752), (S 386))
    $App.Keep = ''
    $images = @()
    $x = 0
    foreach ($side in @(@($(if ($video) { 'El de más calidad' } elseif ($similar) { 'La de más calidad' } else { 'El más antiguo' }), $original), @($(if ($video) { 'El repetido' } elseif ($similar) { 'La parecida' } else { 'La copia' }), $copy))) {
        $file = [IO.FileInfo]$side[1]
        $caption = New-Label $side[0] $Fonts.Strong 'accent'
        $caption.Location = New-Object Drawing.Point((S $x), 0)
        $box = New-Object Windows.Forms.PictureBox
        $box.SizeMode = 'Zoom'; $box.BorderStyle = 'FixedSingle'; $box.Cursor = [Windows.Forms.Cursors]::Hand
        $box.Location = New-Object Drawing.Point((S $x), (S 26)); $box.Size = New-Object Drawing.Size((S 366), (S 230))
        $box.Name = $file.FullName
        $thumb = [ShellThumbnail]::Get($file.FullName, (S 732), (S 460))
        if ($thumb) { $box.Image = $thumb; $images += $thumb }
        $box.Add_Click({ Open-Media $this.Name })
        $name = New-Label $file.Name $Fonts.Strong '' $false
        $name.AutoEllipsis = $true
        $name.Location = New-Object Drawing.Point((S $x), (S 264)); $name.Size = New-Object Drawing.Size((S 366), (S 22))
        $folder = New-Label (Format-ShortPath $file.DirectoryName $Fonts.Small (S 360)) $Fonts.Small 'muted' $false
        $folder.AutoEllipsis = $true
        $folder.Location = New-Object Drawing.Point((S $x), (S 288)); $folder.Size = New-Object Drawing.Size((S 366), (S 20))
        $detail = New-Label (Get-MediaDetail $file) $Fonts.Small 'muted' $false
        $detail.Location = New-Object Drawing.Point((S $x), (S 310)); $detail.Size = New-Object Drawing.Size((S 366), (S 20))
        $open = New-Button 'Abrir' $G.Folder $false $false
        $open.Location = New-Object Drawing.Point((S $x), (S 342)); $open.Name = $file.FullName
        $open.Add_Click({ Open-Media $this.Name })
        $keep = New-Button $(if ($video) { 'Quedarme con este' } else { 'Quedarme con esta' }) $G.Check $false $false
        $keep.Location = New-Object Drawing.Point(($open.Right + (S 8)), (S 342)); $keep.Name = $file.FullName
        $keep.Add_Click({ $App.Keep = $this.Name; $this.FindForm().DialogResult = 'OK' })
        $panel.Controls.AddRange(@($caption, $box, $name, $folder, $detail, $open, $keep))
        $x += 386
    }
    $text = 'Tienen el mismo contenido. Elegí con cuál te quedás: la otra va a la cuarentena y la podés restaurar. Antes de moverla las comparo byte por byte.'
    if ($similar) { $text = 'Parecen la misma foto, pero no son archivos iguales. Miralas bien y elegí con cuál te quedás: la otra va a la cuarentena y la podés restaurar.' }
    if ($video) { $text = 'Duran lo mismo y coinciden en los momentos que comparé, pero no los vi enteros. Abrilos y elegí con cuál te quedás: el otro va a la cuarentena y lo podés restaurar.' }
    [void](Show-Dialog $(if ($video) { 'Comparar videos repetidos' } elseif ($similar) { 'Comparar fotos parecidas' } else { 'Comparar duplicados' }) $text 'Cerrar' '' $false $panel 800)
    foreach ($image in $images) { $image.Dispose() }
    if (-not $App.Keep) { return }
    $drop = if ($App.Keep -eq $original) { $copy } else { $original }
    $choice = [pscustomobject]@{
        Id = $suggestion.Id; Categoria = 'duplicados'; Nombre = [IO.Path]::GetFileName($drop); Rutas = @($drop); Original = $App.Keep
        Bytes = [long]$suggestion.Bytes; Motivo = "Copia idéntica de $($App.Keep)"; Puntaje = $suggestion.Puntaje; Confianza = $suggestion.Confianza; Dias = $suggestion.Dias
    }
    if ($similar) {
        $choice.Categoria = $suggestion.Categoria; $choice.Original = $null; $choice.Bytes = [long](New-Object IO.FileInfo($drop)).Length
        $choice.Motivo = $(if ($video) { "Repetido de $($App.Keep), el que elegiste conservar" } else { "Parecida a $($App.Keep), la que elegiste conservar" })
        $choice | Add-Member NoteProperty Parecida $App.Keep
    }
    [void](Start-Work 'Comparando y moviendo a la cuarentena…' $quarantineWork @{ Items = @($choice); Learn = $true } {
        param($r)
        # Si había más copias del archivo que se fue, sus sugerencias ya no sirven.
        $App.Suggestions = @($App.Suggestions | Where-Object { (-not $_.Original -or [IO.File]::Exists([string]$_.Original)) -and (-not $_.Parecida -or [IO.File]::Exists([string]$_.Parecida)) })
        Complete-Quarantine $r
    })
}

# Las fotos parecidas se buscan a pedido: entre un análisis y otro quedan las que siguen en su lugar.
function Get-KnownSimilar($current) {
    $ids = @($current | ForEach-Object { $_.Id })
    return @($App.Similar | Where-Object { $_ -and $ids -notcontains $_.Id -and [IO.File]::Exists($_.Rutas[0]) -and [IO.File]::Exists($_.Parecida) })
}

function Invoke-PhotoSearch {
    [void](Start-Work 'Buscando fotos…' 'Get-SimilarPhotos $progress' $null {
        param($r)
        $data = $r | Select-Object -Last 1
        $found = @($data.Lista | Where-Object { $_ })
        $App.Similar = @(@($App.Similar | Where-Object { $_ -and $_.Categoria -ne 'parecidas' }) + $found)
        $others = @($App.Suggestions | Where-Object { $_.Categoria -notin 'parecidas', 'videos' })
        $App.Suggestions = @($others + (Get-KnownSimilar $others) | Where-Object { $_ })
        Fill-SuggestionList
        Update-Home
        Update-Badges
        $count = $found.Count
        Set-Status $(if ($count) { "Comparé $($data.Fotos) fotos y encontré $count $(if ($count -eq 1) { 'parecida' } else { 'parecidas' }) a otra mejor. No las marqué: elegí una y tocá «Comparar»." }
                     else { "Comparé $($data.Fotos) fotos y no encontré ninguna repetida en otro tamaño." }) 'accent'
        $first = @($UI.SuggestList.Items | Where-Object { $_.Tag.Categoria -eq 'parecidas' }) | Select-Object -First 1
        if ($first) { $first.EnsureVisible() }
    })
}

function Invoke-VideoSearch {
    [void](Start-Work 'Buscando videos…' 'Get-SimilarVideos $progress' $null {
        param($r)
        $data = $r | Select-Object -Last 1
        $found = @($data.Lista | Where-Object { $_ })
        $App.Similar = @(@($App.Similar | Where-Object { $_ -and $_.Categoria -ne 'videos' }) + $found)
        $others = @($App.Suggestions | Where-Object { $_.Categoria -notin 'parecidas', 'videos' })
        $App.Suggestions = @($others + (Get-KnownSimilar $others) | Where-Object { $_ })
        Fill-SuggestionList
        Update-Home
        Update-Badges
        $text = if ($found.Count) { "Comparé $($data.Videos) videos y encontré $($found.Count) $(if ($found.Count -eq 1) { 'repetido' } else { 'repetidos' }) con menos calidad. No los marqué: elegí uno y tocá «Comparar»." } else { "Comparé $($data.Videos) videos y no encontré ninguno repetido." }
        if ($data.SinLeer) { $text += " No pude leer $($data.SinLeer): a Windows le falta el códec o están dañados." }
        Set-Status $text 'accent'
        $first = @($UI.SuggestList.Items | Where-Object { $_.Tag.Categoria -eq 'videos' }) | Select-Object -First 1
        if ($first) { $first.EnsureVisible() }
    })
}

# Solo abre fotos y videos; cualquier otra cosa se muestra en su carpeta, para no ejecutar nada.
function Open-Media([string]$path) {
    if ($mediaExtensions -contains [IO.Path]::GetExtension($path)) { try { Start-AsUser $path; return } catch { } }
    Open-Location $path
}

# ---- Aplicaciones
# Ojo: PowerShell no distingue mayúsculas, así que acá ninguna variable se puede llamar $app: taparía a $App.

$UsageNames = @{ Mucho = 'Mucho'; Normal = 'Seguido'; Poco = 'Poco'; SinDatos = 'Sin datos'; Componente = '—' }
$UsageOrder = @{ Mucho = 4; Normal = 3; Poco = 2; SinDatos = 1; Componente = 0 }

function Start-AppScan {
    [void](Start-Work 'Mirando tus aplicaciones…' 'Get-AppUsage $progress' $null {
        param($result)
        $data = $result | Select-Object -Last 1
        $App.Apps = @($data.Apps); $App.AppsSince = $data.Desde
        $there = @($App.Apps | ForEach-Object { $_.Id })
        foreach ($id in $UI.AppList.Marked) { if ($there -notcontains $id) { $UI.AppList.SetMarked($id, $false) } }
        Fill-AppList
        Update-Badges
        if ($App.AfterAppScan) { Set-Status $App.AfterAppScan 'accent'; $App.AfterAppScan = $null }
    })
}

# Los dibujos se leen recién cuando se abre la página y quedan guardados mientras la app esté abierta.
function Update-AppIcons {
    if ($App.Page -ne 'Aplicaciones' -or -not $UI.AppList.Items.Count) { return }
    $shown = @($UI.AppList.Items | ForEach-Object { $_.Tag })
    $UI.AppList.LoadIcons([string[]]@($shown | ForEach-Object { $_.Id }), [string[]]@($shown | ForEach-Object { [string]$_.Icono }), [bool]$captureDir)
}

function Set-AppView([string]$view) {
    $UI.AppList.LayoutName = $view
    foreach ($key in $UI.AppViews.Keys) { $UI.AppViews[$key].Selected = ($key -eq $view) }
}

function Show-AppSection([string]$kind) {
    $App.AppSection = $kind
    Fill-AppList
}

function Update-AppSections {
    foreach ($key in $UI.AppSections.Keys) {
        $button = $UI.AppSections[$key]
        $mine = @($App.Apps | Where-Object { $_.Tipo -eq $key })
        $advised = @($mine | Where-Object { $_.Recomendada -and -not $_.Ignorada }).Count
        $button.Selected = ($key -eq $App.AppSection)
        $button.Text = "$(if ($key -eq 'Store') { 'Microsoft Store' } else { 'Programas' })$(if ($mine.Count) { " ($($mine.Count))" })$(if ($advised -and -not $App.Tight) { " · $advised para revisar" })"
        $button.Size = $button.GetPreferredSize([Drawing.Size]::Empty)
    }
}

function Fill-AppList {
    $list = $UI.AppList
    $list.BeginUpdate()
    $list.Items.Clear(); $list.Groups.Clear()
    $groups = [ordered]@{}
    foreach ($entry in @(@('Rec', 'Te recomiendo desinstalarlas'), @('Mucho', 'Las que más usás'), @('Normal', 'Las que usás seguido'), @('Poco', 'Las que menos usás'),
                         @('SinDatos', 'Sin datos de uso'), @('Componente', 'Componentes y herramientas: otras cosas los necesitan'))) {
        $groups[$entry[0]] = New-Object Windows.Forms.ListViewGroup($entry[0], $entry[1])
        [void]$list.Groups.Add($groups[$entry[0]])
    }
    $wanted = $UI.AppSearch.Text.Trim()
    $compare = [Globalization.CultureInfo]::CurrentCulture.CompareInfo
    $shown = @($App.Apps | Where-Object { $_.Tipo -eq $App.AppSection } | Where-Object {
        # Sin distinguir mayúsculas ni acentos.
        -not $wanted -or $compare.IndexOf("$($_.Nombre) $($_.Editor) $($_.Empresa)", $wanted, [Globalization.CompareOptions]'IgnoreCase, IgnoreNonSpace') -ge 0
    })
    foreach ($program in $shown) {
        $advise = $program.Recomendada -and -not $program.Ignorada
        $item = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        $item.UseItemStyleForSubItems = $false
        $item.ForeColor = $App.P.Ink
        $item.Tag = $program
        $item.Name = $program.Id
        $item.Group = $groups[$(if ($advise) { 'Rec' } else { $program.Nivel })]
        $item.ToolTipText = (@($program.Nombre, $program.Editor, $(if ($program.Version) { "Versión $($program.Version)" }),
            $(if ($program.Instalada) { "Instalada el $($program.Instalada.ToString('d/M/yyyy'))" }),
            $(if ([int]$program.Veces -eq 1) { 'La trajiste al frente una vez' } elseif ($program.Veces) { "La trajiste al frente $($program.Veces) veces" }), $program.Carpeta) | Where-Object { $_ }) -join "`n"
        $cell = Add-Cell $item $UsageNames[$program.Nivel] (100000 * $UsageOrder[$program.Nivel] + [Math]::Min(99999, [int]$program.Veces))
        $cell.ForeColor = switch ($program.Nivel) { 'Mucho' { $App.P.Accent } 'Poco' { $App.P.Warn } 'Normal' { $App.P.Ink } default { $App.P.Muted } }
        $last = if ($program.EnUso) { Get-Date } elseif ($program.UltimoUso) { [DateTime]$program.UltimoUso } else { [DateTime]::MinValue }
        [void](Add-Cell $item $(if ($program.EnUso) { 'ahora' } else { Format-Age $program.UltimoUso }) $last)
        [void](Add-Cell $item $(if ($program.Bytes) { Format-Size $program.Bytes } else { '—' }) ([long]$program.Bytes))
        $cell = Add-Cell $item $(if ($program.Recomendada -and $program.Ignorada) { "Ignorás la sugerencia. $($program.Motivo)" } else { $program.Motivo })
        $cell.ForeColor = if ($advise) { $App.P.Ink } else { $App.P.Muted }
        # Sin columna propia: la empresa va debajo del nombre, y el valor sirve para ordenar por fecha de instalación.
        $company = if ($program.Empresa) { $program.Empresa } elseif ($program.Editor -notmatch '^[0-9A-Fa-f]{8}-') { $program.Editor } else { '' }
        [void](Add-Cell $item ([string]$company) $(if ($program.Instalada) { [DateTime]$program.Instalada } else { [DateTime]::MinValue }))
        [void]$list.Items.Add($item)
    }
    $list.EmptyText = if ($wanted -and $App.Loaded) { 'No encontré ninguna con ese nombre en esta sección.' } elseif ($App.Loaded -and $App.Apps.Count) { 'No encontré aplicaciones de este tipo.' } elseif ($App.Loaded) { 'No pude leer tus aplicaciones. Tocá «Analizar» para probar de nuevo.' } else { 'Analizando…' }
    Set-AppSort
    $list.EndUpdate()
    if ($list.LayoutName -eq 'Lista') { $list.FitColumns() }
    Update-AppSections
    Update-AppIcons
    $advised = @($App.Apps | Where-Object { $_.Recomendada -and -not $_.Ignorada })
    $bytes = [long](($advised | Measure-Object Bytes -Sum).Sum)
    $since = if ($App.AppsSince) { "Windows anota el uso desde el $(([DateTime]$App.AppsSince).ToString('d/M/yyyy'))." } else { '' }
    $UI.AppSummary.Text = if (-not $App.Loaded) { 'Analizando…' }
        elseif ($advised.Count) { "Te recomiendo desinstalar $($advised.Count)$(if ($bytes) { " ($(Format-Size $bytes))" }). Si no querés, ignorá la sugerencia." }
        else { 'No hay nada para recomendarte.' }
    if ($since) { $UI.Tips.SetToolTip($UI.AppSummary, "$($UI.AppSummary.Text) $since") }
    Update-AppButtons
}

# Por uso se ven los grupos; con cualquier otro orden, una sola lista.
function Set-AppSort {
    $order = @{ 'Uso' = @(1, $true); 'Nombre' = @(0, $false); 'Tamaño' = @(3, $true); 'Último uso' = @(2, $true); 'Instalada' = @(5, $true) }[$App.AppSort]
    $UI.AppList.ShowGroups = $App.AppSort -eq 'Uso'
    $UI.AppList.SortBy($order[0], $order[1])
}

function Get-MarkedApps {
    $ids = $UI.AppList.Marked
    return @($App.Apps | Where-Object { $ids -contains $_.Id })
}

function Get-SelectedApp {
    $item = $UI.AppList.SelectedItems | Select-Object -First 1
    if ($item) { return $item.Tag }
}

function Update-AppButtons {
    $program = Get-SelectedApp
    $text = if ($program -and $program.Ignorada) { 'Volver a sugerir' } else { 'Ignorar sugerencia' }
    $UI.AppIgnore.Text = $text; $UI.AppMenuIgnore.Text = $text
    $UI.AppIgnore.Size = $UI.AppIgnore.GetPreferredSize([Drawing.Size]::Empty)
    $can = [bool]($program -and ($program.Recomendada -or $program.Ignorada))
    $UI.AppMenuIgnore.Enabled = $can
    $UI.AppIgnore.Enabled = $can -and -not $App.Job
    $count = @(Get-MarkedApps).Count
    $UI.AppRemove.Text = if ($count) { "Desinstalar ($count)" } else { 'Desinstalar' }
    $UI.AppRemove.Size = $UI.AppRemove.GetPreferredSize([Drawing.Size]::Empty)
}

function Switch-AppIgnored {
    $program = Get-SelectedApp
    if (-not $program -or -not ($program.Recomendada -or $program.Ignorada)) { Set-Status 'Elegí una de las aplicaciones que te recomiendo desinstalar.' 'warn'; return }
    $program.Ignorada = -not $program.Ignorada
    Set-AppIgnored $program.Id $program.Ignorada
    Fill-AppList
    Update-Badges
    Set-Status $(if ($program.Ignorada) { "Listo: no te sugiero más desinstalar $($program.Corto)." } else { "Listo: vuelvo a opinar sobre $($program.Corto)." }) 'accent'
}

$removalWork = @'
$state = ''; $message = ''; $saved = $null; $left = @()
try {
    if ($entrada.Programa.Tipo -eq 'Manual') { $state = 'Manual' }
    elseif ($entrada.Forzar) {
        Stop-FolderProcesses $entrada.Programa.Carpeta $progress $entrada.Programa.Corto
        $state = 'Forzada'
        if ($entrada.Programa.Tipo -eq 'Store') {
            if ($entrada.Guardar) { $saved = Backup-StoreData $entrada.Programa $progress }
            try { $state = Invoke-AppUninstall $entrada.Programa $progress }
            finally { if ($saved -and $state -ne 'Desinstalada') { Remove-Quarantine $saved.Id; $saved = $null } }
        }
    }
    elseif ($entrada.Revisar) { $state = if (Test-AppInstalled $entrada.Programa) { 'Cancelada' } else { 'Desinstalada' } }
    else {
        if ($entrada.Guardar -and $entrada.Programa.Tipo -eq 'Store') { $saved = Backup-StoreData $entrada.Programa $progress }
        try { $state = Invoke-AppUninstall $entrada.Programa $progress }
        finally {
            # Si al final no se desinstaló, la copia sobra.
            if ($saved -and $state -ne 'Desinstalada') { Remove-Quarantine $saved.Id; $saved = $null }
        }
    }
    if ($state -ne 'Cancelada') { $left = @(Find-AppLeftovers $entrada.Programa $entrada.Otras $progress) }
} catch { if ($state -ne 'Desinstalada') { $state = 'Error' }; $message = $_.Exception.Message }
[pscustomobject]@{ Estado = $state; Restos = $left; Mensaje = $message; Copia = $saved }
'@

# Las marcadas o, si no hay ninguna, la elegida. Con varias, van una atrás de otra.
function Invoke-AppRemoval {
    $programs = @(Get-MarkedApps)
    if (-not $programs.Count) { $programs = @(Get-SelectedApp | Where-Object { $_ }) }
    if (-not $programs.Count) { Set-Status 'Elegí una aplicación de la lista o marcá varias.' 'warn'; return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $store = @($programs | Where-Object { $_.Tipo -eq 'Store' }); $classic = @($programs | Where-Object { $_.Tipo -ne 'Store' })
    $parts = @()
    $risky = @($programs | Where-Object { $_.Componente }); $open = @($programs | Where-Object { $_.EnUso -and -not $_.Componente })
    if ($programs.Count -gt 1) {
        $names = @($programs | Select-Object -First 10 | ForEach-Object { "•  $($_.Corto)" })
        if ($programs.Count -gt 10) { $names += "…y $($programs.Count - 10) más" }
        $parts += $names -join "`n"
    }
    if ($risky.Count) { $parts += "Ojo: $(@($risky | ForEach-Object { $_.Corto }) -join ', ') $(if ($risky.Count -eq 1) { 'es un componente o una herramienta' } else { 'son componentes o herramientas' }), y otras aplicaciones pueden dejar de andar." }
    if ($open.Count) { $parts += "$(if ($open.Count -eq 1) { 'Está abierta' } else { 'Están abiertas' }): $(@($open | ForEach-Object { $_.Corto }) -join ', '). Guardá lo que estés haciendo y cerrá antes de seguir." }
    if ($classic.Count) { $parts += "Abro $(if ($programs.Count -gt 1) { 'el desinstalador de cada una, de a una por vez' } else { 'su propio desinstalador' }): seguí los pasos en su ventana. Cuando termine, busco lo que haya dejado y te lo muestro antes de quitarlo." }
    if ($store.Count) { $parts += "$(if ($classic.Count) { 'Las de la Store las quita Windows' } else { 'Windows la quita' }) junto con sus datos. $(if ($store.Count -eq 1) { 'La podés' } else { 'Las podés' }) volver a instalar desde la Store." }
    $keep = $null
    if ($store.Count) {
        $keep = New-Check "Guardar una copia de sus datos en la cuarentena ($((Get-Settings).DiasCuarentena) días)"
        $keep.Checked = $true
        $App.KeepStoreData = $true
        $keep.Add_CheckedChanged({ $App.KeepStoreData = $this.Checked })
    }
    $title = if ($programs.Count -gt 1) { "Desinstalar $($programs.Count) aplicaciones" } else { "Desinstalar $($programs[0].Corto)" }
    if (-not (Show-Dialog $title ($parts -join "`n`n") 'Desinstalar' 'Cancelar' $true $keep $(if ($programs.Count -gt 1) { 540 } else { 500 }))) { return }
    $App.Queue = @($programs | Select-Object -Skip 1)
    $App.RemovalLog = @()
    Start-AppRemoval $programs[0] $false
}

# Un programa que Windows no tiene anotado: se elige su carpeta y busco todo lo suyo.
function Invoke-ManualRemoval {
    if (-not $App.Loaded) { Set-Status 'Esperá a que termine de analizar.' 'warn'; return }
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Elegí la carpeta del programa que querés quitar'
    $dialog.ShowNewFolderButton = $false
    if ($dialog.ShowDialog($form) -ne 'OK') { return }
    try { $program = New-ManualProgram $dialog.SelectedPath $App.Apps }
    catch { [void](Show-Dialog 'Esa carpeta no' $_.Exception.Message 'Entendido'); return }
    $App.Queue = @(); $App.RemovalLog = @()
    Start-AppRemoval $program $false
}

# Para lo que no se deja desinstalar: sin su desinstalador, quito yo sus archivos y su registro. Va de a una.
function Invoke-ForcedRemoval {
    $programs = @(Get-MarkedApps)
    if (-not $programs.Count) { $programs = @(Get-SelectedApp | Where-Object { $_ }) }
    if (-not $programs.Count) { Set-Status 'Elegí una aplicación de la lista.' 'warn'; return }
    if ($programs.Count -gt 1) { Set-Status 'A la fuerza va de a una: dejá marcada una sola.' 'warn'; return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $App.KeepStoreData = $true
    if (-not (Confirm-ForcedRemoval $programs[0])) { return }
    $App.Queue = @(); $App.RemovalLog = @()
    Start-AppRemoval $programs[0] $false $true
}

function Confirm-ForcedRemoval($program) {
    $block = Get-ForceBlock $program
    if ($block) { [void](Show-Dialog "No conviene forzar $($program.Corto)" $block 'Entendido'); return $false }
    $parts = if ($program.Tipo -eq 'Store') { @('La cierro y le pido a Windows que la quite. Guardo una copia de sus datos en la cuarentena.') }
             else { @('Usalo solo si no se deja desinstalar de la forma normal. No abro su desinstalador: la cierro, busco sus archivos, servicios y registro, y te los muestro antes de quitarlos.',
                      "Si te arrepentís, Restaurar en Cuarentena la devuelve durante $((Get-Settings).DiasCuarentena) días.") }
    $parts += 'Guardá lo que tengas abierto en ella: la voy a cerrar.'
    return Show-Dialog "Forzar la desinstalación de $($program.Corto)" ($parts -join "`n`n") 'Forzar' 'Cancelar' $true $null 520
}

# Botón que ofrece forzar adentro de otro diálogo.
function New-ForceOffer($program) {
    $App.ForceNow = $false
    if ($program.Componente) { return $null }
    $button = New-Button 'Forzar desinstalación' $G.Bolt
    $button.Add_Click({ $App.ForceNow = $true; $this.FindForm().DialogResult = 'Cancel' })
    return $button
}

function Start-AppRemoval($program, [bool]$check, [bool]$force = $false) {
    $App.Removing = $program; $App.Forcing = $force
    $others = @($App.Apps | Where-Object { $_.Id -ne $program.Id })
    $text = if ($program.Tipo -eq 'Manual' -or $force) { "Buscando lo que es de $($program.Corto)…" } else { "Desinstalando $($program.Corto)…" }
    [void](Start-Work $text $removalWork @{ Programa = $program; Otras = $others; Revisar = $check; Forzar = $force; Guardar = [bool]$App.KeepStoreData } {
        param($r)
        Complete-AppRemoval ($r | Select-Object -Last 1)
    })
}

# Cierra una desinstalación y sigue con la próxima de la cola.
function Step-AppRemoval([string]$text) {
    $App.RemovalLog = @($App.RemovalLog) + $text
    $program = $App.Removing
    $UI.AppList.SetMarked($program.Id, $false)
    $next = @($App.Queue) | Select-Object -First 1
    if ($next) {
        $App.Queue = @($App.Queue | Select-Object -Skip 1)
        Start-AppRemoval $next $false
        return
    }
    if ($App.RemovalLog.Count -gt 1) {
        [void](Show-Dialog 'Terminé' (($App.RemovalLog | ForEach-Object { "•  $_" }) -join "`n`n") 'Entendido' '' $false $null 560)
        $App.AfterAppScan = "Terminé con las $($App.RemovalLog.Count) aplicaciones."
    } else { $App.AfterAppScan = $text }
    $App.RemovalLog = @()
    Start-AppScan
}

function Complete-AppRemoval($result) {
    $program = $App.Removing
    $state = $result.Estado
    if ($state -eq 'Error') {
        $offer = if (-not $App.Forcing) { New-ForceOffer $program } else { $null }
        [void](Show-Dialog "No pude desinstalar $($program.Corto)" $result.Mensaje 'Entendido' '' $false $offer)
        if ($offer -and $App.ForceNow -and (Confirm-ForcedRemoval $program)) { Start-AppRemoval $program $false $true }
        else { Step-AppRemoval "No pude desinstalar $($program.Corto)." }
        return
    }
    if ($state -eq 'Cancelada') {
        $text = "$($program.Corto) sigue en la lista de programas, así que no toqué nada. Si su desinstalador todavía está trabajando, esperá a que termine y tocá «Ya terminó»."
        if (Show-Dialog 'No se desinstaló' $text 'Ya terminó' $(if ($App.Queue.Count) { 'Seguir con la próxima' } else { 'Dejarla' }) $false $(if (-not $App.Forcing) { New-ForceOffer $program })) { Start-AppRemoval $program $true }
        elseif (-not $App.Forcing -and $App.ForceNow -and (Confirm-ForcedRemoval $program)) { Start-AppRemoval $program $false $true }
        else { Step-AppRemoval "No desinstalé $($program.Corto)." }
        return
    }
    $kept = if ($result.Copia) { " Guardé una copia de sus datos ($(Format-Size ([long]$result.Copia.Bytes)))$(if ($result.Copia.Saltados) { ", menos $($result.Copia.Saltados) archivos que estaban en uso" })." } else { '' }
    if ($state -eq 'Desinstalada') {
        Write-CleanupLog 'Desinstalada' $program.Nombre 0 $program.Version
        # Ya no está: lo que comparta su nombre no la protege más.
        $App.Apps = @($App.Apps | Where-Object { $_.Id -ne $program.Id })
        if ($kept) { Fill-QuarantineList }
    }
    $left = @($result.Restos | Where-Object { $_ })
    if (-not $left.Count) {
        Step-AppRemoval $(switch ($state) {
            'Rota' { "El desinstalador de $($program.Corto) ya no existe y no encontré nada suyo." }
            'Forzada' { "No encontré nada de $($program.Corto) que pueda quitar sin riesgo." }
            'Manual' { "No encontré nada de $($program.Corto) que pueda quitar sin riesgo." }
            default { "Desinstalé $($program.Corto) y no encontré restos.$kept" }
        })
        return
    }
    $chosen = @(Show-Leftovers $program $left $state | Where-Object { $_ })
    if (-not $chosen.Count) {
        Step-AppRemoval $(if ($state -eq 'Desinstalada') { "Desinstalé $($program.Corto) y dejé sus restos como estaban." } else { "No toqué nada de $($program.Corto)." })
        return
    }
    [void](Start-Work "Quitando lo que dejó $($program.Corto)…" 'try { Remove-AppLeftovers $entrada.Programa $entrada.Restos $progress $entrada.Forzar } catch { [pscustomobject]@{ Fallo = $_.Exception.Message } }' @{ Programa = $program; Restos = $chosen; Forzar = ($state -eq 'Forzada') } {
        param($r)
        $done = $r | Select-Object -Last 1
        $name = $App.Removing.Corto
        if ($done.Fallo) { Show-Error $done.Fallo; Step-AppRemoval "No quité los restos de $name."; return }
        $text = "Quité $($done.Quitados) $(if ($done.Quitados -eq 1) { 'resto' } else { 'restos' }) de $name"
        if ($done.Bytes) { $text += " ($(Format-Size $done.Bytes))" }
        $text += ". Si te arrepentís, restauralos desde Cuarentena: tenés $((Get-Settings).DiasCuarentena) días."
        Fill-QuarantineList
        Update-Home
        $errors = @($done.Errores | Where-Object { $_ })
        if ($errors.Count) {
            $shown = ($errors | Select-Object -First 6 | ForEach-Object { "• $_" }) -join "`n"
            if ($errors.Count -gt 6) { $shown += "`n…y $($errors.Count - 6) más" }
            Show-Error "Quité $($done.Quitados), pero esto no pude:`n$shown`n`nSuele pasar cuando algo sigue en uso. $(if ($App.Forcing) { 'Reiniciá la compu y volvé a forzarla antes de abrir nada.' } else { 'Reiniciá la compu y borralo desde Disco.' })"
        }
        Step-AppRemoval $text
    })
}

# Muestra los restos agrupados y devuelve los que el usuario dejó marcados.
function Show-Leftovers($program, $items, [string]$state) {
    $panel = New-Object Windows.Forms.Panel
    $panel.Size = New-Object Drawing.Size((S 852), (S 360))
    $list = New-List @(@('Qué', 380), @('Por qué creo que es suyo', 350), @('Tamaño', 90, $true)) 0 $true
    $sure = New-Object Windows.Forms.ListViewGroup('Seguro', 'Son de esta aplicación')
    $maybe = New-Object Windows.Forms.ListViewGroup('Probable', 'Pueden ser suyos: fijate antes de marcarlos')
    [void]$list.Groups.Add($sure); [void]$list.Groups.Add($maybe)
    # Cada carpeta va en su fila. Lo del registro se junta por motivo: VLC sola deja más de cien asociaciones.
    $single = 'Carpeta', 'Archivo', 'Tarea', 'Servicio'
    $rows = New-Object Collections.Generic.List[object]
    foreach ($entry in @($items | Where-Object { $_.Tipo -in $single })) { $rows.Add(@($entry)) }
    foreach ($bundle in @($items | Where-Object { $_.Tipo -notin $single } | Group-Object { "$($_.Motivo)|$($_.Seguro)" })) { $rows.Add(@($bundle.Group)) }
    foreach ($group in $rows) {
        $group = @($group)
        $first = $group[0]
        $title = if ($group.Count -gt 1) { "$($group.Count) entradas del registro" }
                 else {
                     switch ($first.Tipo) {
                         'Tarea' { "Tarea programada: $($first.Ruta)" } 'Servicio' { "Servicio: $($first.Ruta)" }
                         'Valor' { "Registro: $($first.Valor)" } 'Path' { "PATH: $($first.Valor)" } default { Format-ShortPath $first.Ruta $Fonts.Body (S 340) }
                     }
                 }
        $item = New-Object Windows.Forms.ListViewItem([string]$title)
        $item.Tag = $group
        $item.Group = if ($first.Seguro) { $sure } else { $maybe }
        $item.Checked = [bool]$first.Seguro
        $tip = @($group | Select-Object -First 15 | ForEach-Object { "$($_.Ruta)$(if ($_.Valor) { " → $($_.Valor)" })" })
        if ($group.Count -gt 15) { $tip += "…y $($group.Count - 15) más" }
        $item.ToolTipText = $tip -join "`n"
        [void](Add-Cell $item $first.Motivo)
        $bytes = [long](($group | Measure-Object Bytes -Sum).Sum)
        [void](Add-Cell $item $(if ($bytes) { Format-Size $bytes } else { '' }) $bytes)
        [void]$list.Items.Add($item)
    }
    $panel.Controls.Add($list)
    $App.Leftovers = $list
    $App.LeftoverChoice = @()
    $folders = @($items | Where-Object { $_.Tipo -eq 'Carpeta' }).Count
    $broken = $state -in 'Rota', 'Manual', 'Forzada'
    $text = if ($state -eq 'Manual') { "Esto es lo que encontré de $($program.Corto). Fijate que no haya archivos tuyos antes de quitarlo." }
            elseif ($state -eq 'Forzada') { "Esto es todo lo que encontré de $($program.Corto). Lo que está sin marcar puede ser de otro programa: fijate antes." }
            elseif ($broken) { "El desinstalador de $($program.Corto) ya no existe, pero la puedo quitar igual. Esto es todo lo suyo que encontré." }
            else { "$($program.Corto) ya se desinstaló. Esto es lo que dejó$(if ($folders) { ', incluidos sus datos y tu configuración' })." }
    $text += ' Los archivos van a la cuarentena y del registro guardo una copia, así que se puede volver atrás.'
    if (@($items | Where-Object Admin).Count) { $text += ' Windows te va a pedir permiso.' }
    $title = if ($broken) { "Quitar $($program.Corto)" } else { "Lo que dejó $($program.Corto)" }
    if (Show-Dialog $title $text 'Quitar lo marcado' 'Dejar todo' $false $panel 900) { return $App.LeftoverChoice }
}

# ---- Arranque

function Start-StartupScan {
    try { $App.StartupSeen = [StartupState]::Read() } catch { }
    [void](Start-Work 'Mirando qué arranca con Windows…' '$items = @(Get-StartupItems $entrada); Sync-StartupChoices $items; $items' $App.Apps {
        param($r)
        $App.Startup = @($r | Where-Object { $_ })
        Fill-StartupList
    })
}

# Con la página a la vista, lo que se cambie en el Administrador de tareas aparece acá en unos segundos. Al revés ya pasa: es el mismo lugar.
function Watch-StartupPage {
    if ($App.Job -or $App.Quiet['arranque'] -or -not $App.Loaded) { return }
    try { $now = [StartupState]::Read() } catch { return }
    if ($now -ceq $App.StartupSeen) { return }
    $App.StartupSeen = $now
    Start-QuietWork 'arranque' '$items = @(Get-StartupItems $entrada); Sync-StartupChoices $items; $items' {
        param($r)
        # Si mientras tanto la app cambió algo, esta lista ya es vieja: se lee de nuevo.
        if ($App.Job) { $App.StartupSeen = ''; return }
        $was = @{}; foreach ($entry in @($App.Startup)) { $was[[string]$entry.Id] = [bool]$entry.Encendido }
        $App.Startup = @($r | Where-Object { $_ })
        $moved = @($App.Startup | Where-Object { $was.ContainsKey([string]$_.Id) -and $was[[string]$_.Id] -ne $_.Encendido })
        Fill-StartupList
        if ($moved.Count -eq 1) { Set-Status $(if ($moved[0].Encendido) { "$($moved[0].Nombre) se encendió desde Windows: ya lo ves acá." } else { "$($moved[0].Nombre) se apagó desde Windows: ya lo ves acá." }) }
        elseif ($moved.Count) { Set-Status "Cambiaron $($moved.Count) programas del arranque desde Windows: ya los ves acá." }
    } $App.Apps
}
$UI.StartupTimer = New-Object Windows.Forms.Timer
$UI.StartupTimer.Interval = 2000
$UI.StartupTimer.Add_Tick({ if ($form.Visible -and $UI.Pages['Arranque'].Visible) { if ($form.WindowState -ne 'Minimized') { Watch-StartupPage } } else { $this.Stop() } })

function Update-StartupIcons {
    if ($App.Page -ne 'Arranque' -or -not $UI.StartupList.Items.Count) { return }
    $shown = @($UI.StartupList.Items | ForEach-Object { $_.Tag })
    $UI.StartupList.LoadIcons([string[]]@($shown | ForEach-Object { $_.Id }), [string[]]@($shown | ForEach-Object { [string]$_.Icono }), [bool]$captureDir)
}

function Fill-StartupList {
    $list = $UI.StartupList
    $chosen = Get-SelectedStartup
    $list.BeginUpdate()
    $list.Items.Clear(); $list.Groups.Clear()
    $groups = @{}
    foreach ($entry in @(@('Rec', 'Te conviene apagarlas'), @('Si', 'Se abren solas'), @('No', 'Apagadas'))) {
        $groups[$entry[0]] = New-Object Windows.Forms.ListViewGroup($entry[0], $entry[1])
        [void]$list.Groups.Add($groups[$entry[0]])
    }
    foreach ($entry in @($App.Startup)) {
        $item = New-Object Windows.Forms.ListViewItem([string]$entry.Nombre)
        $item.UseItemStyleForSubItems = $false
        $item.ForeColor = $App.P.Ink
        $item.Tag = $entry; $item.Name = $entry.Id
        $item.Group = $groups[$(if ($entry.Sobra) { 'Rec' } elseif ($entry.Encendido) { 'Si' } else { 'No' })]
        $item.ToolTipText = (@($entry.Nombre, $entry.Editor, $entry.Comando) | Where-Object { $_ }) -join "`n"
        $cell = Add-Cell $item $(if ($entry.Encendido) { 'Encendida' } else { 'Apagada' }) ([int]$entry.Encendido)
        $cell.ForeColor = if ($entry.Sobra) { $App.P.Warn } elseif ($entry.Encendido) { $App.P.Accent } else { $App.P.Muted }
        $last = if ($entry.EnUso) { Get-Date } elseif ($entry.UltimoUso) { [DateTime]$entry.UltimoUso } else { [DateTime]::MinValue }
        $cell = Add-Cell $item $(if ($entry.EnUso) { 'ahora' } elseif ($entry.UltimoUso) { Format-Age $entry.UltimoUso } else { '—' }) $last
        $cell.ForeColor = $App.P.Muted
        $cell = Add-Cell $item $entry.Origen
        $cell.ForeColor = $App.P.Muted
        $advised = $entry.Encendido -and $entry.Id -in $App.StartupAdvice
        $cell = Add-Cell $item $(if (-not $advised) { $entry.Motivo } elseif ($entry.Sobra) { "Gemini: conviene apagarla. $($entry.Motivo)" } elseif ($entry.Demora -ge 2) { "Gemini: conviene apagarla. Al prender usa $('{0:0.#}' -f $entry.Demora) s de procesador." } else { 'Gemini: conviene apagarla.' })
        $cell.ForeColor = if ($advised) { $App.P.Accent } elseif ($entry.Sobra) { $App.P.Ink } else { $App.P.Muted }
        [void]$list.Items.Add($item)
        if ($chosen -and $chosen.Id -eq $entry.Id) { $item.Selected = $true }
    }
    $list.EmptyText = if ($App.Loaded) { 'Nada se abre solo con Windows.' } else { 'Analizando…' }
    $list.SortBy(0, $false)
    $list.EndUpdate()
    $list.FitColumns()
    Update-StartupIcons
    $on = @($App.Startup | Where-Object { $_.Encendido }).Count; $spare = @($App.Startup | Where-Object { $_.Sobra }).Count
    $UI.StartupSummary.Text = if (-not $App.Loaded) { 'Analizando…' }
        else { "$(if ($on -eq 1) { 'Se abre 1 aplicación sola' } else { "Se abren $on aplicaciones solas" }) al prender la compu$(if ($spare) { "; te conviene apagar $spare" }). Apagar algo no lo desinstala." }
    Set-Shown $UI.StartupSpare ([bool]$spare)
    Update-StartupButton
}

function Get-SelectedStartup {
    $item = $UI.StartupList.SelectedItems | Select-Object -First 1
    if ($item) { return $item.Tag }
}

function Update-StartupButton {
    $entry = Get-SelectedStartup
    $text = if ($entry -and -not $entry.Encendido) { 'Encender' } else { 'Apagar' }
    $UI.StartupSwitch.Text = $text; $UI.StartupMenuSwitch.Text = $text
    $UI.StartupSwitch.Size = $UI.StartupSwitch.GetPreferredSize([Drawing.Size]::Empty)
}

# ---- Actualizar aplicaciones con winget

function Start-AppUpgrades {
    [void](Start-Work 'Preguntándole a winget qué hay para actualizar…' 'Get-WingetUpgrades' $null {
        param($r)
        $apps = @($r | Where-Object { $_ })
        if (-not $apps.Count) { Show-Dialog 'Actualizar aplicaciones' 'Todas tus aplicaciones que conoce winget están al día.' 'Entendido' | Out-Null; return }
        $list = New-DialogList @(@('Aplicación', 260), @('Tenés', 130), @('Nueva', 130), @('Id', 240)) 0 $apps.Count 820
        $list.CheckBoxes = $true
        foreach ($found in $apps) {
            $row = New-Object Windows.Forms.ListViewItem([string]$found.Nombre)
            [void](Add-Cell $row $(if ($found.Version -match '^(Unknown|Desconocid)') { 'no se sabe' } else { [string]$found.Version }))
            [void](Add-Cell $row ([string]$found.Nueva))
            [void](Add-Cell $row ([string]$found.Id))
            $row.Tag = $found; $row.Checked = $true
            [void]$list.Items.Add($row)
        }
        $App.UpgradeChoice = @($apps)
        $list.Add_ItemChecked({ $App.UpgradeChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
        $text = "Hay $(if ($apps.Count -eq 1) { '1 actualización' } else { "$($apps.Count) actualizaciones" }). Las instalo de a una, sin ventanas. Si alguna está abierta, quizás haya que cerrarla; y las que se instalaron para todos los usuarios piden permiso."
        if (-not (Show-Dialog 'Actualizar aplicaciones' $text 'Actualizar las marcadas' 'Cancelar' $false $list 870)) { return }
        $chosen = @($App.UpgradeChoice)
        if (-not $chosen.Count) { Set-Status 'No marcaste ninguna.'; return }
        [void](Start-Work 'Actualizando…' 'Update-WingetApps $entrada.Apps $progress' @{ Apps = $chosen } {
            param($results)
            $ok = @($results | Where-Object Ok)
            $failed = @($results | Where-Object { -not $_.Ok })
            $text = "Actualicé $($ok.Count) de $(@($results).Count)."
            if ($failed.Count) { $text += ' ' + ((@($failed | ForEach-Object { "$($_.Nombre): $($_.Motivo)" })) -join '; ') + '.' }
            Set-Status $text $(if ($failed.Count) { 'warn' } else { 'accent' })
        })
    })
}

function Disable-SpareStartup {
    $spare = @($App.Startup | Where-Object { $_.Sobra -and $_.Encendido })
    if (-not $spare.Count) { return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $text = (@($spare | ForEach-Object { "•  $($_.Nombre): $($_.Motivo)" }) -join "`n") + "`n`nSiguen instaladas: solo dejan de abrirse solas. Las volvés a encender desde esta lista."
    if (@($spare | Where-Object Admin).Count) { $text += ' Algunas son de todos los usuarios: Windows te pide permiso una vez.' }
    if (-not (Show-Dialog $(if ($spare.Count -eq 1) { 'Apagar 1 que sobra' } else { "Apagar $($spare.Count) que sobran" }) $text 'Apagar' 'Cancelar' $false $null 560)) { return }
    [void](Start-Work 'Apagando lo que sobra…' 'Disable-StartupItems $entrada.Items; Get-StartupItems $entrada.Apps' @{ Items = $spare; Apps = $App.Apps } {
        param($r)
        $results = @($r | Where-Object { $_ -and $null -ne $_.PSObject.Properties['Ok'] })
        $App.Startup = @($r | Where-Object { $_ -and $null -eq $_.PSObject.Properties['Ok'] })
        Fill-StartupList
        $ok = @($results | Where-Object Ok).Count
        $failed = @($results | Where-Object { -not $_.Ok })
        $text = "Listo: apagué $ok."
        if ($failed.Count) { $text += ' No pude con ' + ((@($failed | ForEach-Object { "$($_.Nombre) ($($_.Error))" })) -join ', ') + '.' }
        Set-Status $text $(if ($failed.Count) { 'warn' } else { 'accent' })
    })
}

function Switch-SelectedStartup {
    $entry = Get-SelectedStartup
    if (-not $entry) { Set-Status 'Elegí una de la lista.' 'warn'; return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $on = -not $entry.Encendido
    if (-not $on -and $entry.Cuidado) {
        $text = "$($entry.Nombre) es de Windows, de la seguridad o del sonido. Si la apagás, algo puede dejar de andar hasta que la vuelvas a encender."
        if (-not (Show-Dialog "Apagar $($entry.Nombre)" $text 'Apagar igual' 'Cancelar' $true)) { return }
    }
    $App.Switched = @{ Nombre = $entry.Nombre; On = $on }
    [void](Start-Work $(if ($entry.Admin) { 'Windows te va a pedir permiso…' } else { 'Cambiando el arranque…' }) 'Switch-StartupItem $entrada.Item $entrada.On; Get-StartupItems $entrada.Apps' @{ Item = $entry; On = $on; Apps = $App.Apps } {
        param($r)
        $App.Startup = @($r | Where-Object { $_ })
        Fill-StartupList
        Set-Status $(if ($App.Switched.On) { "Listo: $($App.Switched.Nombre) se abre sola la próxima vez que prendas la compu." } else { "Listo: $($App.Switched.Nombre) ya no se abre sola." }) 'accent'
    })
}

# ---- Optimizar Windows

# Revisa en otro hilo, sin trabar los botones: la primera vez que se abre la página y después de cada cambio.
$tuneWork = 'try { @{ Analisis = Get-SystemAnalysis; Seguridad = Get-SecurityState; Estado = Get-OptimizerState } } catch { @{ Error = $_.Exception.Message } }'
# Vista fácil: solo lo que hace «Optimizar ahora» y lo que ya se cambió. La otra muestra todos los ajustes, para elegir uno por uno.
function Set-TweakView([string]$view) {
    $App.TweakEasy = $view -ne 'Todo'
    $UI.TweakList.HideChecks = $App.TweakEasy
    $UI.TweakView.Text = if ($App.TweakEasy) { 'Ver todos' } else { 'Vista fácil' }
    $UI.TweakView.Glyph = if ($App.TweakEasy) { $G.ViewGrid } else { $G.Bolt }
    $UI.TweakView.Size = $UI.TweakView.GetPreferredSize([Drawing.Size]::Empty)
    $UI.Tips.SetToolTip($UI.TweakView, $(if ($App.TweakEasy) { 'Ver todos los ajustes y elegir uno por uno' } else { 'Ver solo lo que te conviene' }))
    # El filtro sale de la barra, no se esconde: así los demás botones tienen lugar para su texto.
    $flow = $UI.TweakView.Parent
    if ($App.TweakEasy) { $flow.Controls.Remove($UI.TweakFilter) } elseif (-not $UI.TweakFilter.Parent) { $flow.Controls.Add($UI.TweakFilter); $flow.Controls.SetChildIndex($UI.TweakFilter, 1); Set-Colors $UI.TweakFilter }
    Set-Compact $flow ($flow.Parent.Width - [Windows.Forms.TextRenderer]::MeasureText([Idioma]::T($flow.Parent.Name), $Fonts.Title).Width - (S 12) - $(if ($flow.Parent.Width -ge (S 600)) { S 52 } else { 0 })) $true
    Set-Shown $UI.TweakApplyBox (-not $App.TweakEasy)
    if ($null -ne $App.Tweaks) { Fill-TweakList }
}

# Las filas de la vista fácil: el plan, en el mismo orden que en «Optimizar ahora», y lo que se puede deshacer.
function Get-EasyTweaks {
    $plan = @($App.Tune.Plan | Where-Object { $_ })
    foreach ($item in $plan) {
        $tweak = @($App.Tweaks | Where-Object { $_.Id -eq $item.Id })[0]
        if ($item.Tipo -eq 'Ajuste') { if (-not $tweak -or $tweak.Estado -eq 'Bien') { continue } }
        else { $tweak = [pscustomobject]@{ Id = $item.Id; Nombre = $item.Nombre; Grupo = $item.Grupo; Que = $item.Costo; Costo = ''; Estado = 'Opcional'; Ahora = $(switch ($item.Tipo) { 'Arranque' { 'Se abre solo' } 'Limite' { 'Sin límite' } default { 'Apagado' } }); Admin = $item.Admin; Cambiado = $false; Reinicio = '' } }
        [pscustomobject]@{ Grupo = $(if ($item.Marcado) { 'Recomendado' } else { 'Opcional' }); Ajuste = $tweak }
    }
    foreach ($limit in @($App.Limits | Where-Object { $_ })) {
        [pscustomobject]@{ Grupo = 'Vos'; Ajuste = [pscustomobject]@{ Id = "vos|$($limit.Id)"; Nombre = $limit.Nombre; Grupo = 'Rendimiento'; Que = $limit.Que; Costo = $limit.Arreglo; Estado = 'Vos'; Ahora = 'Mirar'; Admin = $false; Cambiado = $false; Reinicio = '' } }
    }
    foreach ($program in @($App.Programs | Where-Object { $_ } | Sort-Object @{ Expression = { $_.Grupo -ne 'SinUso' } }, @{ Expression = { $_.Grupo -eq 'Windows' } }, @{ Expression = 'Bytes'; Descending = $true }, Nombre)) {
        $now = if ($program.Bytes) { Format-Size $program.Bytes } elseif ($program.Andando) { 'Andando' } else { 'Se abre solo' }
        [pscustomobject]@{ Grupo = 'Proceso'; Ajuste = (New-ProgramRow $program.Id $program.Nombre $program.Costo $now $program.Como $program.Admin $program $program.Icono) }
    }
    Get-LiveRows
    foreach ($tweak in @($App.Tweaks | Where-Object { $_.Cambiado -and $_.Estado -eq 'Bien' })) { [pscustomobject]@{ Grupo = 'Cambiado'; Ajuste = $tweak } }
    # Los que se volvieron a activar ya están arriba, con los que trabajan.
    if ($null -ne $App.Programs) {
        foreach ($program in @(Get-OffPrograms | Where-Object { $_.Id -notin @($App.Programs | ForEach-Object { $_.Id }) } | Sort-Object { $_.Nombre })) {
            [pscustomobject]@{ Grupo = 'Quitado'; Ajuste = (New-ProgramRow $program.Id $program.Nombre $program.Costo 'Quitado' 'Proceso' ([bool]@($program.Piezas | Where-Object { $_.Admin }).Count) $null (Get-ProgramIcon @($program.Piezas | ForEach-Object { $_.Programa } | Select-Object -Unique))) }
        }
    }
}

# Lo que está abierto o trabajando ahora mismo. Lo de Windows se ve en «Qué trabaja de fondo». Los que más pesan, y siempre en el mismo orden.
function Get-LiveRows {
    $asleep = @([Sleeper]::Names)
    foreach ($kind in 'Abierto', 'Fondo') {
        foreach ($program in @($App.Board | Where-Object { $_ -and $_.Kind -eq $kind } | Sort-Object { -($_.Memory + 200MB * $_.Cpu) } | Select-Object -First 12 | Sort-Object Title)) {
            $row = New-ProgramRow $program.Name $program.Title "Procesador $('{0:0.0}' -f $program.Cpu) % · Disco $([PerfMonitor]::Bytes($program.Disk)) · $($program.Count) $(if ($program.Count -eq 1) { 'proceso' } else { 'procesos' })" (Format-Size $program.Memory) $(if ($program.Name -in $asleep) { 'Dormido' } elseif ($kind -eq 'Abierto') { 'Con ventana' } elseif (-not $program.Mine) { 'Servicio' } else { 'De fondo' }) $false $null $program.Icon
            $row.Id = "vivo|$($program.Name)"; $row.Estado = 'Vivo'
            [pscustomobject]@{ Grupo = $kind; Ajuste = $row }
        }
    }
}

# Cambia los números de las filas que ya están; solo agrega o saca las que cambiaron. Así la lista no salta mientras la mirás.
function Update-LiveRows {
    if ($null -eq $App.Tweaks -or -not $App.TweakEasy) { return }
    $list = $UI.TweakList; $rows = @{}; $order = @(Get-LiveRows); foreach ($entry in $order) { $rows[$entry.Ajuste.Id] = $entry }
    $gone = @(); $kept = @{}
    foreach ($item in $list.Items) {
        if ($item.Tag.Estado -ne 'Vivo') { continue }
        $entry = $rows[$item.Tag.Id]
        if (-not $entry -or $item.Group -ne $App.TweakGroups[$entry.Grupo]) { $gone += $item; continue }
        $kept[$item.Tag.Id] = $true; $item.Tag = $entry.Ajuste; $at = 1
        foreach ($text in $entry.Ajuste.Ahora, $entry.Ajuste.Grupo, $entry.Ajuste.Que) { if ($item.SubItems[$at].Text -ne $text) { $item.SubItems[$at].Text = $text }; $at++ }
    }
    $new = @($order | Where-Object { -not $kept[$_.Ajuste.Id] })
    if ($gone.Count -or $new.Count) {
        $list.BeginUpdate()
        try { foreach ($item in $gone) { $list.Items.Remove($item) }; foreach ($entry in $new) { [void]$list.Items.Add((New-TweakItem $entry $App.TweakGroups)) } } finally { $list.EndUpdate() }
        $list.FitColumns(); Update-TweakIcons
    }
    $chosen = Get-SelectedTweak; if ($chosen -and $chosen.Estado -eq 'Vivo') { Update-TweakDetail }
}

function Update-TweakIcons {
    $sources = @{}
    foreach ($item in $UI.TweakList.Items) { if ($item.Name) { $sources[$item.Name] = $item.Tag.Icono } }
    Set-RowIcons $UI.TweakList $sources
}

# Mientras la página está a la vista: cada lectura cuesta un milisegundo y se hace aparte.
$UI.BoardTimer = New-Object Windows.Forms.Timer
$UI.BoardTimer.Interval = 1500; $App.BoardTurn = -1
$UI.BoardTimer.Add_Tick({
    if (-not $form.Visible -or -not $UI.Pages['Optimizar'].Visible) { $this.Stop(); return }
    if ($form.WindowState -eq 'Minimized' -or -not $App.TweakEasy) { return }
    if ([ProcessBoard]::Turn -ne $App.BoardTurn) { $App.BoardTurn = [ProcessBoard]::Turn; $App.Board = [ProcessBoard]::Last; $this.Interval = 4000; Update-LiveRows }
    [ProcessBoard]::RefreshAsync()
})

function New-ProgramRow($id, $name, $cost, $now, $how, $admin, $program, $icon = '') {
    [pscustomobject]@{ Id = "proceso|$id"; Proceso = [string]$id; Nombre = $name; Grupo = $how; Que = $cost; Costo = ''; Estado = 'Proceso'; Ahora = $now; Admin = $admin; Cambiado = $false; Reinicio = ''; Programa = $program; Icono = [string]$icon }
}

# Los procesos que se abren solos se ven en la misma página. Si no cambió nada, la lista no se mueve.
function Start-ProgramRefresh {
    Start-QuietWork 'procesos' '@{ Programas = @(Get-RemovablePrograms $entrada); Frenos = @(Get-HiddenLimits | Where-Object { $_.Estado -eq ''Mirar'' }) }' {
        param($r)
        $before = @($App.Limits | ForEach-Object { $_.Id }) -join '|'; $App.Limits = @(@($r)[-1].Frenos | Where-Object { $_ })
        $moved = $before -ne (@($App.Limits | ForEach-Object { $_.Id }) -join '|')
        $old = @($App.Programs | ForEach-Object { $_.Id }) -join '|'; $first = $null -eq $App.Programs
        $App.Programs = @(@($r)[-1].Programas | Where-Object { $_ })
        if ($null -ne $App.Tweaks -and $App.TweakEasy -and ($first -or $moved -or $old -ne (@($App.Programs | ForEach-Object { $_.Id }) -join '|'))) { Fill-TweakList }
    } @($App.Apps)
}

# El botón de abajo, con un proceso elegido: lo quita o lo vuelve a activar.
function Switch-SelectedProgram {
    $row = Get-SelectedTweak
    if ($row -and $row.Estado -eq 'Vivo') { Show-ProcessReport; return }
    if ($row -and $row.Estado -eq 'Vos') { $door = Get-LimitDoor $row.Id; if ($door.Hace) { & $door.Hace } elseif ($door) { Start-Process $door.Abre }; return }
    if (-not $row -or $row.Estado -ne 'Proceso') { return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    if (-not $row.Programa) { Start-ProgramRestore @($row.Proceso); return }
    if (Show-Dialog "Quitar $($row.Nombre)" "$($row.Que)`n`nLo cierro y no se vuelve a abrir solo hasta que vos quieras. No lo desinstalo: queda en esta misma lista para volver a activarlo.$(if ($row.Admin) { ' Windows te pide permiso.' })" 'Quitar' 'Cancelar') { Start-ProgramRemoval @($row.Programa) }
}

# ---- Buscar en toda la app (Ctrl+K)

# Lo que se puede hacer, dónde está y otras palabras con las que alguien lo buscaría.
$searchActions = @(
    @('Limpiar ahora', 'Inicio', 'liberar espacio basura temporales cache clean junk', { Invoke-CleanNow }), @('Qué limpiaría', 'Inicio', 'previa preview', { Show-AutoPreview }), @('Limpieza a fondo', 'Limpieza', 'disco c lleno liberar espacio controladores viejos go deep clean', { Show-Page 'Limpieza'; Start-DeepClean })
    @('Registro de limpiezas', 'Historial', 'log borrado', { Show-CleanupLog }), @('Qué creció en el disco', 'Historial', 'lleno espacio carpetas growth', { Show-Growth })
    @('Archivos grandes de todas las unidades', 'Disco', 'pesados ocupan big large files', { Show-Page 'Disco'; Start-BigFiles }), @('Salud de los discos', 'Disco', 'smart ssd desgaste health', { Show-DiskHealth })
    @('Espacio que guarda Windows', 'Disco', 'restauracion hibernacion windows.old compresion', { Show-Page 'Disco'; Show-WindowsSpace }), @('Vaciar la Papelera', 'Disco', 'recycle bin basura', { Show-Page 'Disco' })
    @('Fotos parecidas', 'Sugerencias', 'imagenes repetidas duplicadas photos', { Show-Page 'Sugerencias'; Invoke-PhotoSearch }), @('Videos repetidos', 'Sugerencias', 'duplicados', { Show-Page 'Sugerencias'; Invoke-VideoSearch })
    @('Actualizar programas', 'Aplicaciones', 'winget versiones update upgrade', { Show-Page 'Aplicaciones'; Start-AppUpgrades }), @('Quitar apps que vienen con Windows', 'Optimizar', 'bloatware preinstaladas', { Show-BundledApps })
    @('Quitar procesos', 'Optimizar', 'segundo plano fondo cerrar', { Show-RemovePrograms }), @('Volver a activar programas', 'Optimizar', 'restaurar procesos', { Show-OffPrograms })
    @('Qué trabaja de fondo', 'Optimizar', 'procesos cpu administrador de tareas', { Show-ProcessReport }), @('Qué usa la memoria', 'Optimizar', 'ram lenta', { Show-MemoryUse })
    @('Optimizar discos', 'Optimizar', 'desfragmentar trim ssd hdd disco rigido', { Show-DriveOptimize }), @('Defender y actualizaciones de Windows', 'Optimizar', 'antivirus seguridad windows update', { Show-Security })
    @('Excluir una carpeta de Defender', 'Optimizar', 'antivirus exclusion', { Add-DefenderFolder }), @('Preparar Windows para jugar', 'Juegos', 'fps rendimiento modo juego', { Show-GamePreparation })
    @('Métricas en pantalla', 'Juegos', 'fps temperatura overlay panel', { Show-PanelDialog }), @('¿Mi PC corre este juego?', 'Juegos', 'requisitos steam', { Start-GameCheck })
    @('Ping por región', 'Juegos', 'lag latencia servidores', { Start-RegionTest }), @('Cerrar programas al jugar', 'Juegos', '', { Show-GameClose }), @('Juegos quitados', 'Juegos', 'recuperar volver mostrar ocultos lista hidden', { Show-Page 'Juegos'; Show-HiddenGames })
    @('Probar la conexión a internet', 'Diagnóstico', 'wifi lenta dns cortes velocidad', { Open-DiagRow 'internet'; Start-InternetTest }), @('Copia de tus carpetas', 'Diagnóstico', 'backup respaldo seguridad', { Show-Copies })
    @('Volver todo como estaba', 'Diagnóstico', 'deshacer restaurar undo', { Show-RestoreAll }), @('Informe para pedir ayuda', 'Diagnóstico', 'reporte soporte', { Show-Page 'Diagnóstico'; Save-HelpReport })
    @('Conectar los ventiladores del gabinete', 'Rendimiento', 'tutorial modulo hub placa madre cables fan argb', { Show-FanGuide }), @('Cambiar la velocidad de los ventiladores', 'Rendimiento', 'fan rpm rapida lenta silenciosa maxima automatica curva control bios', { Select-PerfPart 'vent' }), @('Ventiladores y refrigeración del procesador', 'Rendimiento', 'fan cooler rpm vueltas bomba liquida watercooler temperatura cooling pump', { Show-Page 'Rendimiento'; Select-PerfPart 'vent' }), @('Uso en vivo del procesador, la placa y la memoria', 'Rendimiento', 'cpu gpu ram red disco grafico temperatura monitor task manager performance', { Show-Page 'Rendimiento' }), @('Compartir lo que ganó mi PC', 'Historial', 'imagen resultados', { Show-Share }), @('Por qué ese puntaje', 'Inicio', 'estado numero score', { Show-Score })
    # La coma: un renglón con una sola se desarma y sus partes quedan sueltas.
    , @('Novedades de esta versión', 'Ajustes', 'changelog version', { Show-News '' })
)

function Get-SearchIndex {
    foreach ($name in $UI.Nav.Keys) { @{ Nombre = $name; Donde = 'Página'; Claves = ''; Dato = $name; Hacer = { param($d) Show-Page $d } } }
    foreach ($tool in $toolCatalog) { @{ Nombre = $tool.Nombre; Donde = 'Herramientas'; Claves = $tool.Claves; Dato = $tool.Id; Hacer = { param($d) Open-Tool $d } } }
    foreach ($action in $searchActions) { @{ Nombre = $action[0]; Donde = $action[1]; Claves = $action[2]; Hacer = $action[3] } }
    foreach ($row in @($App.Diagnosis | Where-Object { $_ })) { @{ Nombre = $row.Nombre; Donde = 'Diagnóstico'; Claves = $row.Resultado; Dato = $row.Id; Hacer = { param($d) Open-DiagRow $d } } }
    foreach ($tweak in @($App.Tweaks | Where-Object { $_ })) { @{ Nombre = $tweak.Nombre; Donde = 'Ajuste de Windows'; Claves = $tweak.Que; Dato = $tweak.Id; Hacer = { param($d) Open-Tweak $d } } }
    foreach ($program in @($App.Apps | Where-Object { $_ })) { @{ Nombre = $program.Nombre; Donde = 'Aplicaciones'; Claves = $program.Editor; Dato = $program; Hacer = { param($d) Open-AppRow $d } } }
    foreach ($program in @($App.Startup | Where-Object { $_ })) { @{ Nombre = $program.Nombre; Donde = 'Arranque'; Claves = ''; Dato = $program.Nombre; Hacer = { param($d) Open-StartupRow $d } } }
    # Cada casilla de Ajustes, sin anotarlas una por una.
    $boxes = { param($parent) foreach ($child in $parent.Controls) { if ($child -is [ModernCheck]) { $child } else { & $boxes $child } } }
    foreach ($check in @(& $boxes $UI.Pages['Ajustes'])) { if ($check.Text) { @{ Nombre = $check.Text; Donde = 'Ajustes'; Claves = ''; Dato = $check; Hacer = { param($d) Open-Setting $d } } } }
}

function Select-ListRow($list, [scriptblock]$match) {
    foreach ($item in $list.Items) { if (& $match $item.Tag) { $list.SelectedItems.Clear(); $item.Selected = $true; $item.Focused = $true; $item.EnsureVisible(); [void]$list.Focus(); return } }
}
function Open-Tweak($id) { Show-Page 'Optimizar'; if ($App.TweakEasy) { Set-TweakView 'Todo' }; if ($UI.TweakFilter.SelectedIndex -gt 0) { $UI.TweakFilter.SelectedIndex = 0 }; Select-ListRow $UI.TweakList { param($tag) $tag.Id -eq $id } }
function Open-AppRow($program) { $App.Filling = $true; $UI.AppSearch.Text = ''; $App.Filling = $false; Show-Page 'Aplicaciones'; Show-AppSection $program.Tipo; Select-ListRow $UI.AppList { param($tag) $tag.Id -eq $program.Id } }
function Open-Setting($check) {
    Show-Page 'Ajustes'
    # Lo que se desplaza es un panel de adentro de la página.
    $box = $check.Parent
    while ($box -and -not ($box -is [Windows.Forms.ScrollableControl] -and $box.AutoScroll)) { $box = $box.Parent }
    if ($box) { $top = $box.PointToClient($check.PointToScreen((New-Object Drawing.Point(0, 0)))).Y; $box.AutoScrollPosition = New-Object Drawing.Point(0, [Math]::Max(0, $top - $box.AutoScrollPosition.Y - (S 80))) }
    [void]$check.Focus()
}
function Open-StartupRow([string]$name) { Show-Page 'Arranque'; Select-ListRow $UI.StartupList { param($tag) $tag.Nombre -eq $name } }

function Fill-SearchList {
    $list = $App.Search.List
    $list.BeginUpdate(); $list.Items.Clear()
    foreach ($entry in @(Find-Entries $App.Search.Index $App.Search.Box.Text)) {
        $row = New-Object Windows.Forms.ListViewItem([string]$entry.Nombre); $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink; $row.Tag = $entry
        (Add-Cell $row $entry.Donde).ForeColor = $App.P.Muted
        [void]$list.Items.Add($row)
    }
    $App.Search.Chosen = $null
    if ($list.Items.Count) { $list.Items[0].Selected = $true }
    $list.EndUpdate(); $list.FitColumns()
}

function Show-Search([string]$text = '') {
    if ($App.Search) { return }
    $box = New-Object Windows.Forms.TextBox
    $box.Font = $Fonts.Body; $box.Text = $text; $box.AccessibleName = 'Buscar'
    $list = New-DialogList @(@('Qué', 380), @('Dónde', 180)) 0 10 600
    $list.HeaderStyle = 'None'; $list.MultiSelect = $false; $list.HideSelection = $false; $list.EmptyText = 'No encontré nada con esas palabras.'
    $App.Search = @{ Box = $box; List = $list; Index = @(Get-SearchIndex); Chosen = $null }
    try {
        $field = New-Field $box 10 8
        $field.Dock = 'None'; $field.Size = New-Object Drawing.Size((S 600), (S 38)); $field.Location = New-Object Drawing.Point(0, 0)
        $list.Location = New-Object Drawing.Point(0, (S 50))
        $holder = New-Box 'None'; $holder.Size = New-Object Drawing.Size((S 600), ($list.Bottom))
        $holder.Controls.AddRange(@($field, $list))
        $box.Add_HandleCreated({ [WindowAppearance]::SetCue($this.Handle, [Idioma]::T('Una función, un ajuste o un programa')); [void]$this.BeginInvoke([Action]{ if ($App.Search) { [void]$App.Search.Box.Focus(); $App.Search.Box.SelectionStart = 999 } }) })
        $box.Add_TextChanged({ if ($App.Search) { Fill-SearchList } })
        # Las flechas mueven la lista sin salir de la caja.
        $box.Add_KeyDown({
            $step = switch ([string]$_.KeyCode) { 'Down' { 1 } 'Up' { -1 } default { 0 } }
            if (-not $step -or -not $App.Search.List.Items.Count) { return }
            $_.SuppressKeyPress = $true; $rows = $App.Search.List
            $at = if ($rows.SelectedIndices.Count) { $rows.SelectedIndices[0] } else { 0 }
            $at = [Math]::Max(0, [Math]::Min($rows.Items.Count - 1, $at + $step))
            $rows.Items[$at].Selected = $true; $rows.EnsureVisible($at)
        })
        $list.Add_SelectedIndexChanged({ if ($App.Search -and $this.SelectedItems.Count) { $App.Search.Chosen = $this.SelectedItems[0].Tag } })
        $list.Add_DoubleClick({ if ($this.SelectedItems.Count) { $this.FindForm().DialogResult = 'OK' } })
        Fill-SearchList
        $go = Show-Dialog 'Buscar en NitroSweep' 'Escribí qué querés hacer o encontrar.' 'Ir' 'Cerrar' $false $holder 648
        $chosen = $App.Search.Chosen
    } finally { $App.Search = $null }
    if ($go -and $chosen) { & $chosen.Hacer $chosen.Dato }
}

function Open-TweakPage {
    $UI.TweakList.FitColumns()
    Update-TweakDetail; Update-TuneCard
    if (-not $captureDir -and $null -eq $App.Tune) { Start-TuneRefresh }
    if (-not $captureDir) { Start-ProgramRefresh; [ProcessBoard]::RefreshAsync(); $UI.BoardTimer.Interval = 1500; $UI.BoardTimer.Start() }
}

function Start-TuneRefresh {
    Start-QuietWork 'ajustes' $tuneWork {
        param($r)
        $answer = @($r)[-1]
        if ($answer.Error) {
            $UI.TuneHead.Text = 'No pude analizar la PC'; $UI.TuneWhy.Text = 'Tocá «Optimizar ahora» para probar de nuevo.'
            $UI.TweakList.EmptyText = 'No pude revisar Windows. Está en Herramientas, «Revisar los ajustes de nuevo».'; $UI.TweakList.Invalidate(); return
        }
        $App.Tune = $answer.Analisis; $App.Tweaks = @($App.Tune.Ajustes); $App.Security = $answer.Seguridad; $App.OptimizerState = $answer.Estado
        Fill-TweakList; Update-TuneCard; Update-TuneBanner
    }
}

function Update-TuneCard {
    $App.Filling = $true; $settings = Get-Settings; $UI.ChkTune.Checked = [bool]$settings.OptimizarSolo; $UI.ChkSleep.Checked = [bool]$settings.DormirFondo; $UI.ChkClose.Checked = [bool]($settings.DormirFondo -and $settings.CerrarSinUso)
    foreach ($name in @($UI.UseChecks.Keys)) { $UI.UseChecks[$name].Checked = $name -in $settings.Usos }
    $App.Filling = $false
    $tune = $App.Tune
    if (-not $tune) { return }
    $missing = @($tune.Plan | Where-Object { $_.Marcado }).Count
    $UI.TuneRing.Score = $tune.Puntaje
    $UI.TuneRing.Tag = if ($tune.Puntaje -lt 60) { 'warn' } else { '' }
    $UI.TuneRing.ForeColor = if ($tune.Puntaje -lt 60) { $App.P.Warn } else { $App.P.Accent }
    $UI.TuneHead.Text = if ($missing) { "Tu PC está $($tune.Carga.Nombre): $missing $(if ($missing -eq 1) { 'mejora' } else { 'mejoras' }) para hacer" } else { "Tu PC está $($tune.Carga.Nombre) y bien ajustada" }
    $state = $App.OptimizerState
    $why = if (@($tune.Carga.Motivos).Count) { $reason = @($tune.Carga.Motivos) -join ', '; "$($reason.Substring(0, 1).ToUpper())$($reason.Substring(1))." } else { 'Memoria, procesador y disco con buen margen.' }
    if ($UI.ChkTune.Checked -and $state -and $state.Fecha) {
        $count = @($state.Ultimos | Where-Object { $_ }).Count
        $why = "Trabajé sola $(Format-Age ([DateTime]::Parse($state.Fecha))): $(if ($count) { "hice $count $(if ($count -eq 1) { 'mejora' } else { 'mejoras' })" } else { 'no hizo falta cambiar nada' }). $why"
    }
    if ($settings.OptimizarSolo -and $App.Guard -and $App.Guard.Veces) { $why = "Hoy revisé la carga $($App.Guard.Veces) $(if ($App.Guard.Veces -eq 1) { 'vez' } else { 'veces' })$(if ($App.Guard.Liberada -ge 50MB) { " y liberé $(Format-Size $App.Guard.Liberada) de memoria" }). $why" }
    if ($settings.DormirFondo -and [Sleeper]::Count) { $asleep = @([Sleeper]::Names).Count; $why = "$(if ($asleep -eq 1) { '1 programa duerme' } else { "$asleep programas duermen" }). $why" }
    $yields = @([Sleeper]::Yielding).Count; if ($settings.OptimizarSolo -and $yields) { $why = "$(if ($yields -eq 1) { '1 trabaja fuerte y te cede el paso' } else { "$yields trabajan fuerte y te ceden el paso" }). $why" }
    $UI.TuneWhy.Text = $why
    $UI.Tips.SetToolTip($UI.TuneWhy, $why)
    $UI.Tips.SetToolTip($UI.ChkTune, 'Una vez por día, cuando no usás la compu, analizo y aplico lo que no quita funciones.')
    $UI.Tips.SetToolTip($UI.ChkSleep, 'La IA elige qué programas sin ventana a la vista conviene dormir: trabajan al mínimo y se despiertan al abrirlos. Funciona mientras esté abierta o en la bandeja.')
    $UI.Tips.SetToolTip($UI.ChkClose, 'Cierro los programas sin ninguna ventana que no usás hace una semana. Nunca impresoras, la nube, descargas, juegos ni nada que tengas abierto.')
    $UI.Tips.SetToolTip($UI.TuneRing, 'Baja por lo que pesa en esta PC y por lo que falta ajustar. No es una medida de velocidad.')
}

# Encenderlo explica qué va a hacer. Necesita el piloto automático, que es quien mira si la compu está libre.
function Set-AutoOptimize([bool]$on, [bool]$asked = $false) {
    if ($on) {
        $text = "Una vez por día, con la compu enchufada y sin usar hace diez minutos, analizo memoria, procesos, arranque y ajustes, con prioridad baja.`n`nAplico sola nada más lo que no quita funciones: publicidad y sugerencias de Windows, grabación de juegos de fondo, trabajos y esperas de Windows que frenan la PC, y programas de arranque que ya no existen. Mientras tanto, duermo los programas que no estás usando: no se cierran, y se despiertan al abrirlos.`n`nCada dos minutos miro cómo está la carga. Si abrís algo pesado o queda poca memoria, aprieto más a lo que no usás; y si un programa de fondo carga la PC varios días seguidos, le pongo un límite que queda. Nunca toco Defender, las actualizaciones, la Microsoft Store ni cómo se ve Windows. Lo que necesita tu permiso te lo dejo anotado, salvo que tu Windows lo dé sin preguntar.`n`nTodo se puede deshacer, y lo que deshagas no lo vuelvo a poner."
        if (-not (Get-Settings).Bandeja) { $text += "`n`nTambién activo el piloto automático: me quedo en la bandeja y limpio lo seguro." }
        if (-not $asked -and -not (Show-Dialog 'Optimizar solo' $text 'Activar' 'Cancelar' $false $null 580)) { Update-TuneCard; return }
        if (-not (Test-AIInstalled)) { Install-AIEngine }
        Update-Setting 'OptimizarSolo' $true
        if (-not (Get-Settings).DormirFondo) { Set-Sleep $true }
        Sync-SleepTimer
        if (-not (Get-Settings).Bandeja) { Set-Autonomy $true } else { Sync-SettingsPage }
        Set-Status 'Listo: optimizo sola cuando no uses la compu.' 'accent'
    } else { Update-Setting 'OptimizarSolo' $false; Add-TweakRejection @('solo'); Sync-SleepTimer; Set-Status 'Ya no optimizo sola. Lo que cambié sigue igual: lo podés deshacer.' }
    Update-TuneCard
}

# ---- Dormir lo que no se usa

$UI.SleepTimer = New-Object Windows.Forms.Timer
$UI.SleepTimer.Interval = 2 * 60 * 1000
# Primero mide, aparte, y un momento después decide con lo que acaba de leer. En una partida manda el modo juego.
$UI.SleepTimer.Add_Tick({ if (-not $App.Game -and -not $App.Quiet['juego']) { [ProcessBoard]::RefreshAsync(); $UI.GuardTimer.Start() } })
$UI.GuardTimer = New-Object Windows.Forms.Timer
$UI.GuardTimer.Interval = 2500
$UI.GuardTimer.Add_Tick({ $this.Stop(); if (-not $App.Game -and -not $App.Exiting) { try { Invoke-LoadGuard } catch { Write-ErrorLog 'revisar la carga' $_ $appVersion } } })

function Invoke-LoadGuard {
    $settings = Get-Settings; $all = [ProcessBoard]::Last; $today = (Get-Date).Date
    if (-not $App.Guard -or $App.Guard.Dia -ne $today) { $App.Guard = @{ Dia = $today; Veces = 0; Liberada = 0L } }
    $freed = [Sleeper]::TakeReleased(); $App.Guard.Veces++; $App.Guard.Liberada += $freed
    $closed = @([Sleeper]::TakeClosed()); if ($closed.Count) { Start-QuietWork 'cerrados' 'Register-ClosedPrograms $entrada' { param($r) if (-not $form.Visible) { Send-ClosedNotice $r } } $closed }
    if (-not $App.UseSaved -or ((Get-Date) - $App.UseSaved).TotalMinutes -ge 30) { $App.UseSaved = Get-Date; [UseWatch]::Save($useFile) }
    if ($settings.OptimizarSolo) {
        if (-not $App.LoadDiary) { $App.LoadDiary = Get-LoadDiary; $App.LoadSaved = Get-Date }
        $idle = $false; try { $idle = [Presence]::IdleSeconds() -ge 300 } catch { }
        Add-LoadSample $App.LoadDiary $all $idle ([IO.Path]::GetFileNameWithoutExtension([GameBooster]::Foreground().Path)) (Get-Date) ([GameBooster]::Memory()) ([Sleeper]::Count)
        Add-WeekReleased $App.LoadDiary $freed
        if (((Get-Date) - $App.LoadSaved).TotalMinutes -ge 30) { Save-LoadDiary }
    }
    if ($settings.OptimizarSolo) { Start-ModelRelease $all }
    if (-not $settings.DormirFondo) { return }
    try { Update-SleepPlan } catch { }
    $asleep = @([Sleeper]::Names); $background = [double](@($all | Where-Object { $_.Kind -eq 'Fondo' -and $_.Name -notin $asleep }) | Measure-Object Cpu -Sum).Sum
    $plan = Get-SweepPlan ([bool]$settings.OptimizarSolo) ([ProcessBoard]::HeavyFront($all)) ([GameBooster]::Memory()) $background
    [Sleeper]::NoClose([string[]]@(Get-NeverClose)); [Sleeper]::Courtesy($(if ($settings.OptimizarSolo) { $yieldNever } else { '' }))
    [void][Sleeper]::SweepAsync($plan.Minutos, $plan.Apretar, [bool]$settings.CerrarSinUso)
}

# Un modelo de IA cargado y sin usar puede ocupar más memoria que todo lo demás junto. Si hace falta lugar, se le pide al programa que lo suelte.
function Start-ModelRelease($all) {
    if (-not $App.ModelSeen) { $App.ModelSeen = @{} }
    $idle = @(Find-IdleModels $App.ModelSeen)
    if (-not $idle.Count -or ([GameBooster]::Memory() -lt 70 -and -not [ProcessBoard]::HeavyFront($all))) { return }
    if ($App.ModelAsked -and ((Get-Date) - $App.ModelAsked).TotalMinutes -lt 30) { return }
    $App.ModelAsked = Get-Date
    Start-QuietWork 'soltar-modelos' '$before = [GameBooster]::FreeMemory(); $asked = @($entrada.Lista | Where-Object { try { Request-VideoRelease $_.Id $_.Nombre } catch { $false } }); if ($asked.Count) { Start-Sleep -Seconds 4; @{ Nombres = @($asked | ForEach-Object { $_.Nombre }); Liberada = [Math]::Max(0L, [GameBooster]::FreeMemory() - $before) } }' {
        param($r)
        $answer = @($r | Where-Object { $_ })[-1]; if (-not $answer -or $answer.Liberada -lt 200MB) { return }
        if ($App.Guard) { $App.Guard.Liberada += [long]$answer.Liberada }
        if ($App.LoadDiary) { Add-WeekReleased $App.LoadDiary $answer.Liberada }
        Set-Status "Un programa de IA tenía un modelo cargado sin usar. Le pedí que lo soltara y quedaron $(Format-Size $answer.Liberada) más de memoria." 'accent'
    } @{ Lista = $idle }
}

function Save-LoadDiary { if ($App.LoadDiary -and -not $captureDir) { Write-Json $loadFile $App.LoadDiary; $App.LoadSaved = Get-Date } }
# Con cualquiera de las dos opciones hay algo que mirar.
function Sync-SleepTimer { $settings = Get-Settings; if (-not $captureDir -and ($settings.DormirFondo -or $settings.OptimizarSolo)) { $UI.SleepTimer.Start() } else { $UI.SleepTimer.Stop() } }

# Un límite que queda: vale también después de reiniciar, hasta que lo saques en Herramientas.
function Add-ProgramLimits([object[]]$programs) {
    $programs = @($programs | Where-Object { $_ -and $_.Ruta }); if (-not $programs.Count) { return }
    $have = @((Get-Settings).Limitados)
    Update-Setting 'Limitados' @($have + @($programs | Where-Object { $_.Ruta -notin @($have | ForEach-Object { $_.Ruta }) }))
    Invoke-LimitTick; Sync-ToolTimer
}

# Aprende de lo que pasó desde la última vez y le dice a Sleeper a quiénes dejar despiertos.
function Update-SleepPlan([switch]$Again) {
    $notes = @([Sleeper]::TakeNotes())
    if ($notes.Count) { Register-SleepNotes $notes }
    $band = [int][Math]::Floor((Get-Date).Hour / 6)
    if ($Again -or $notes.Count -or -not $App.SleepPlan -or $App.SleepBand -ne $band) { $App.SleepPlan = @{}; $App.SleepBand = $band }
    $new = @([Sleeper]::Candidates() | Where-Object { -not $App.SleepPlan.ContainsKey($_.Split([char[]]'|')[0]) })
    if ($new.Count) {
        $model = Get-SleepModel; $settings = Get-Settings
        foreach ($entry in $new) { $name, $path = $entry.Split([char[]]'|', 2); $App.SleepPlan[$name] = (Get-SleepDecision $name $path $model $settings).Dormir }
    }
    [Sleeper]::Avoid([string[]]@(@($App.SleepPlan.Keys | Where-Object { -not $App.SleepPlan[$_] }) + @(try { Get-ModelFamily } catch { })))
}

function Start-Sleeper {
    [Sleeper]::Configure($sleepKeep, $windowsHelpers, $windowsPrefix, $sleepFile)
    [Sleeper]::Repair()
    Sync-SleepTimer
    if (-not (Get-Settings).DormirFondo) { return }
    [Sleeper]::Watch($true)
    Update-SleepPlan -Again
    [void][Sleeper]::SweepAsync(5, 25)
    $UI.SleepTimer.Start()
}

function Stop-Sleeper { $UI.SleepTimer.Stop(); [Sleeper]::Watch($false); [Sleeper]::WakeAll() }

# Va un paso más allá de dormir: por eso se elige aparte y se explica antes.
function Set-CloseUnused([bool]$on, [bool]$asked = $false) {
    if ($on) {
        $text = "Mido qué programas usás de verdad. Si uno no tiene ninguna ventana, duerme hace media hora y no lo usás hace una semana, lo cierro y te aviso.`n`nNunca cierro impresoras, escáneres, la nube, descargas, copias, juegos, chats, el antivirus ni nada con una ventana abierta, aunque esté minimizada. Si alguno vuelve a abrirse solo dos veces en el día, lo dejo dormido; si pasa tres días, lo saco del arranque y lo podés volver a poner.`n`nTodo queda anotado en el registro, y en «Qué trabaja de fondo» elegís los que no se tocan."
        if (-not $asked -and -not (Show-Dialog 'Cerrar lo que no uso' $text 'Activar' 'Cancelar' $false $null 580)) { Update-TuneCard; return }
        Update-Setting 'CerrarSinUso' $true
        if (-not (Get-Settings).DormirFondo) { Set-Sleep $true }
        $left = 7 - [int]((Get-Date) - [UseWatch]::Since).TotalDays
        Set-Status $(if ($left -gt 0) { "Listo: sigo midiendo qué usás. En $left $(if ($left -eq 1) { 'día' } else { 'días' }) empiezo a cerrar lo que no." } else { 'Listo: cierro lo que no usás hace una semana y te aviso.' }) 'accent'
    } else { Update-Setting 'CerrarSinUso' $false; Add-TweakRejection @('cerrar'); Set-Status 'Ya no cierro programas: los que no usás solo duermen.' }
    Update-TuneCard
}

# Aligerar en el momento: duerme ya todo lo que no está a la vista, recupera su memoria y muestra la diferencia medida.
function Start-Lighten([bool]$game = $false) {
    $App.LightenGame = $game
    [Sleeper]::Configure($sleepKeep, $windowsHelpers, $windowsPrefix, $sleepFile); [Sleeper]::Watch($true); Update-SleepPlan -Again; [Sleeper]::NoClose([string[]]@(Get-NeverClose))
    if (-not $App.ModelSeen) { $App.ModelSeen = @{} }
    $data = @{ Cerrar = [bool](Get-Settings).CerrarSinUso; Modelos = @(Find-IdleModels $App.ModelSeen) }
    [void](Start-Work 'Aligerando la PC…' '$before = Get-PcLoad @(Get-ProcessReport 2); $progress.Texto = ''Durmiendo lo que no usás…''; [void][Sleeper]::Sweep(0, 100); if ($entrada.Cerrar) { [void][Sleeper]::CloseUnused([Sleeper]::CloseDays, 0) }; foreach ($one in $entrada.Modelos) { try { [void](Request-VideoRelease $one.Id $one.Nombre) } catch { } }; $progress.Texto = ''Midiendo la diferencia…''; Start-Sleep -Seconds 2; @{ Antes = $before; Despues = Get-PcLoad @(Get-ProcessReport 2) }' $data {
        param($r)
        $answer = @($r)[-1]; $was = $answer.Antes; $now = $answer.Despues; $names = @([Sleeper]::Names)
        $closed = @([Sleeper]::TakeClosed()); if ($closed.Count) { $closed = @(Register-ClosedPrograms $closed) }
        # Sin «Dormir lo que no uso» esto vale una sola vez: se quedan así hasta que los abras o cierres la app.
        if ((Get-Settings).DormirFondo) { Sync-SleepTimer }
        Update-TuneCard
        $free = [long]$now.Libre - [long]$was.Libre
        $text = "Memoria disponible: de $(Format-Size $was.Libre) a $(Format-Size $now.Libre)$(if ($free -ge 50MB) { ", $(Format-Size $free) más" }).`nProcesador: de $('{0:0.0}' -f $was.Cpu) a $('{0:0.0}' -f $now.Cpu) %.`n`nDuermen $($names.Count) $(if ($names.Count -eq 1) { 'programa' } else { 'programas' }) y se despiertan al abrirlos."
        if ($closed.Count) { $text += " Cerré $(@($closed | ForEach-Object { $_.Nombre }) -join ', '), que no usabas hace días." }
        if ($free -lt 50MB -and $was.Cpu - $now.Cpu -lt 1) { $text += "`n`nTu PC ya estaba liviana: no había mucho más para sacar." }
        if ($App.LightenGame) {
            if (Show-Dialog 'Lista para jugar' "$text`n`nAl abrir el juego, el modo juego frena el resto y le da prioridad." 'Preparar Windows' 'Cerrar' $false $null 560) { Show-GamePreparation }
        } else { [void](Show-Dialog 'PC más liviana' $text 'Entendido' '' $false $null 560) }
    })
}

function Set-Sleep([bool]$on) {
    Update-Setting 'DormirFondo' $on
    if ($on) {
        # En el momento: lo que no tiene ventana a la vista hace un minuto ya se puede dormir.
        [Sleeper]::Configure($sleepKeep, $windowsHelpers, $windowsPrefix, $sleepFile)
        [Sleeper]::Watch($true); Update-SleepPlan -Again; [void][Sleeper]::Sweep(1, 25); $UI.SleepTimer.Start()
        $count = @([Sleeper]::Names).Count
        Set-Status $(if ($count) { "Listo: dormí $count $(if ($count -eq 1) { 'programa' } else { 'programas' }) que no estabas usando. Se despiertan al abrirlos." } else { 'Listo: cuando un programa quede sin usar, lo duermo.' }) 'accent'
    } else { Stop-Sleeper; Sync-SleepTimer; Add-TweakRejection @('dormir'); Set-Status 'Desperté a todos los programas.' }
    Update-TuneCard
}

function Show-ProcessReport {
    [void](Start-Work 'Mirando qué trabaja de fondo…' '$found = @(Get-ProcessReport 3 $true); @{ Programas = $found; Carga = Get-PcLoad $found }' $null { param($r) $answer = @($r)[-1]; Show-ProcessDialog @($answer.Programas | Where-Object { $_ }) $answer.Carga })
}

function Show-ProcessDialog([object[]]$programs, $load) {
    $list = New-DialogList @(@('Programa', 250), @('Estado', 160), @('Por qué', 190), @('Procesador', 92, $true), @('Memoria', 86, $true), @('Disco', 92, $true), @('Placa', 74, $true)) 0 11 960 22
    $list.CheckBoxes = $true; $icons = @{}; $groups = @{}
    foreach ($entry in @(@('Abierto', 'Programas abiertos'), @('Fondo', 'En segundo plano'), @('Windows', 'De Windows'))) { $groups[$entry[0]] = New-Object Windows.Forms.ListViewGroup($entry[0], $entry[1]); [void]$list.Groups.Add($groups[$entry[0]]) }
    $choices = @($programs | Where-Object { $_.Decision })
    foreach ($program in @($choices) + @($programs | Where-Object { -not $_.Decision })) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        $row.Tag = $program; $row.Checked = [bool]$program.Decision.Dormir
        $row.Name = [string]$program.Proceso; $icons[$row.Name] = $program.Icono; $row.Group = $groups[[string]$program.Clase]
        [void](Add-Cell $row $program.Estado)
        $why = if ($program.Decision) { $program.Decision.Motivo } elseif ($program.Estado -eq 'Lo dejo trabajar') { 'Trabaja aunque no lo mires' } else { '' }
        [void](Add-Cell $row $why)
        [void](Add-Cell $row ('{0:0.0} %' -f $program.Cpu) ([double]$program.Cpu))
        [void](Add-Cell $row (Format-Size $program.Bytes) ([long]$program.Bytes))
        [void](Add-Cell $row ([PerfMonitor]::Bytes($program.Disco)) ([double]$program.Disco)); [void](Add-Cell $row ('{0:0.0} %' -f $program.Placa) ([double]$program.Placa))
        $row.ToolTipText = if ($program.Decision) { "$($program.Proceso) · conviene dormirlo: $($program.Decision.Puntaje) de 100" } else { $program.Proceso }
        [void]$list.Items.Add($row)
    }
    Set-RowIcons $list $icons
    # Lo que no se puede dormir no se deja marcar.
    $list.Add_ItemCheck({ if (-not $this.Items[$_.Index].Tag.Decision) { $_.NewValue = $_.CurrentValue } })
    $App.SleepChoice = @{}
    $list.Add_ItemChecked({ if ($_.Item.Tag.Decision -and $_.Item.ListView) { $App.SleepChoice[[string]$_.Item.Tag.Proceso] = $_.Item.Checked } })
    $on = [bool](Get-Settings).DormirFondo
    $asleep = @($programs | Where-Object { $_.Estado -eq 'Dormido' }).Count
    if (-not $choices.Count) { [void](Show-Dialog 'Qué trabaja de fondo' "Hay $($programs.Count) programas en marcha y ninguno se puede dormir: los necesita Windows o trabajan a propósito." 'Entendido' '' $false $list 1010); return }
    $who = if (Test-AIInstalled) { 'La IA de la app elige y va aprendiendo de cómo los usás, sin mandar nada afuera.' } else { 'Si instalás la IA local en Ajustes, aprende de cómo los usás.' }
    $text = "Marcados, los que conviene dormir cuando no los usás$(if ($on) { ": ahora duermen $asleep" }). $who Si cambiás uno, se respeta tu elección. Los de Windows y los que trabajan a propósito (descargas, copias, llamadas) no se tocan."
    $text = "Windows usa $('{0:0.0}' -f $load.WindowsCpu) % del procesador y $(Format-Size $load.WindowsBytes) de memoria. Tus programas, $('{0:0.0}' -f $load.TuyosCpu) % y $(Format-Size $load.TuyosBytes). Quedan $(Format-Size $load.Libre) disponibles.`n$text"
    if (-not (Show-Dialog 'Qué trabaja de fondo' $text $(if ($on) { 'Aligerar ahora' } else { 'Dormir los marcados' }) 'Cerrar' $false $list 1010)) { return }
    $settings = Get-Settings
    foreach ($program in $choices) {
        $name = [string]$program.Proceso
        if (-not $App.SleepChoice.ContainsKey($name) -or $App.SleepChoice[$name] -eq $program.Decision.Dormir) { continue }
        $settings.DormirSi = @($settings.DormirSi | Where-Object { $_ -ne $name }); $settings.DormirNo = @($settings.DormirNo | Where-Object { $_ -ne $name })
        if ($App.SleepChoice[$name]) { $settings.DormirSi = @($settings.DormirSi) + $name } else { $settings.DormirNo = @($settings.DormirNo) + $name }
    }
    Save-Settings $settings
    $before = [Sleeper]::Count
    Set-Sleep $true
    # Si durmió algo nuevo, se mide de nuevo: que el resultado se vea en números, no en una promesa.
    if ([Sleeper]::Count -gt $before) { Start-LoadCheck $load }
}

function Start-LoadCheck($before) {
    Start-QuietWork 'carga' 'Get-PcLoad @(Get-ProcessReport 3)' {
        param($r)
        $now = @($r | Where-Object { $_ })[-1]; $was = $App.LoadBefore; if (-not $now -or -not $was) { return }
        $count = @([Sleeper]::Names).Count
        Set-Status "Duermen $count $(if ($count -eq 1) { 'programa' } else { 'programas' }). Procesador: de $('{0:0.0}' -f $was.Cpu) a $('{0:0.0}' -f $now.Cpu) %. Memoria disponible: de $(Format-Size $was.Libre) a $(Format-Size $now.Libre)." 'accent'
    }
    $App.LoadBefore = $before
}

# Quita de en medio lo que trabaja sin que lo uses: lo cierra y apaga todo lo que lo vuelve a abrir.
function Show-RemovePrograms {
    [void](Start-Work 'Buscando qué se abre solo…' '@(Get-RemovablePrograms $entrada.Apps)' @{ Apps = @($App.Apps) } {
        param($r)
        Show-RemoveDialog @($r | Where-Object { $_ })
    })
}

function Show-RemoveDialog([object[]]$programs) {
    if (-not $programs.Count) { [void](Show-Dialog 'Quitar procesos que no uso' 'No encontré nada para quitar: lo que trabaja solo lo necesita Windows, tu antivirus o algún aparato de la PC.' 'Entendido'); return }
    $back = @(Get-OffPrograms | Where-Object { $_.Volvio } | ForEach-Object { $_.Id })
    $list = New-DialogList @(@('Programa', 280), @('Cómo se abre', 170), @('Memoria', 90, $true), @('Si lo quitás', 340)) 3 12 920 28
    $icons = @{}
    $list.CheckBoxes = $true; $list.DetailColumn = 3; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    $groups = @{}
    foreach ($entry in @(@('Volvio', 'Los quitaste y se volvieron a activar'), @('SinUso', 'Parece que no los usás'), @('Programa', 'Programas que trabajan solos'), @('Windows', 'Funciones de Windows que se pueden apagar'))) {
        $groups[$entry[0]] = New-Object Windows.Forms.ListViewGroup($entry[0], $entry[1]); [void]$list.Groups.Add($groups[$entry[0]])
    }
    foreach ($program in $programs) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        [void](Add-Cell $row $program.Como)
        [void](Add-Cell $row $(if ($program.Bytes) { Format-Size $program.Bytes } else { '–' }) ([long]$program.Bytes))
        [void](Add-Cell $row $program.Costo)
        $row.Tag = $program; $row.ToolTipText = Join-Tip (@($program.Costo) + @($program.Piezas | ForEach-Object { $_.Programa } | Select-Object -Unique))
        $row.Name = [string]$program.Id; $icons[$row.Name] = $program.Icono
        $row.Group = $groups[$(if ($program.Id -in $back) { 'Volvio' } else { $program.Grupo })]
        $row.Checked = $program.Id -in $back
        [void]$list.Items.Add($row)
    }
    Set-RowIcons $list $icons
    $App.OffChoice = @($programs | Where-Object { $_.Id -in $back })
    $list.Add_ItemChecked({ $App.OffChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    $text = 'Marcá los que no usás. Los cierro y no se vuelven a abrir solos hasta que vos quieras. No desinstalo nada y los recuperás desde la lista de Optimizar.'
    if (-not (Show-Dialog 'Quitar procesos que no uso' $text 'Quitar los marcados' 'Cancelar' $false $list 970)) { return }
    $chosen = @($App.OffChoice)
    if (-not $chosen.Count) { Set-Status 'No marcaste nada, así que no cambié nada.' 'warn'; return }
    Start-ProgramRemoval $chosen
}

function Start-ProgramRemoval([object[]]$chosen) {
    [void](Start-Work 'Quitando lo que elegiste…' 'Disable-Programs $entrada.Programas $progress' @{ Programas = $chosen } {
        param($r)
        $results = @($r | Where-Object { $_ }); $good = @($results | Where-Object { $_.Ok }); $bad = @($results | Where-Object { -not $_.Ok }); $open = @($good | Where-Object { $_.Abierto })
        $bytes = [long]($good | Measure-Object Bytes -Sum).Sum
        $App.Tune = $null; Start-ProgramRefresh
        $text = if ($good.Count) { "Quité $(@($good | ForEach-Object { $_.Nombre }) -join ', ')$(if ($bytes -ge 10MB) { " y liberé $(Format-Size $bytes) de memoria" })." } else { 'No pude quitar nada.' }
        if ($open.Count) { $text += " $(@($open | ForEach-Object { $_.Nombre }) -join ', '): sigue abierto hasta que lo cierres o reinicies." }
        if ($bad.Count) { $text += " No pude con $(@($bad | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ')." }
        $point = Get-PointText ([string]@($results | ForEach-Object { $_.Punto } | Where-Object { $_ })[0]); if ($point) { $text += " $point" }
        $App.AfterRefreshStatus = $text
        Start-Refresh $true
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'ok' })
    })
}

function Show-OffPrograms {
    $programs = @(Get-OffPrograms | Sort-Object { $_.Nombre })
    if (-not $programs.Count) { [void](Show-Dialog 'Volver a activar' 'No quitaste ningún proceso todavía.' 'Entendido'); return }
    $list = New-DialogList @(@('Programa', 280), @('Cuándo lo quité', 170), @('Sin él', 340)) 2 ([Math]::Min(8, $programs.Count) + 2) 820 28
    $icons = @{}; $list.CheckBoxes = $true; $list.DetailColumn = 2; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($program in $programs) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        [void](Add-Cell $row $(if ($program.Volvio) { 'Se volvió a activar' } else { Format-Age ([DateTime]::Parse($program.Fecha)) })); [void](Add-Cell $row ([string]$program.Costo))
        $row.Name = [string]$program.Id; $icons[$row.Name] = Get-ProgramIcon @($program.Piezas | ForEach-Object { $_.Programa } | Select-Object -Unique)
        $row.Tag = [string]$program.Id; [void]$list.Items.Add($row)
    }
    Set-RowIcons $list $icons
    $App.OffChoice = @()
    $list.Add_ItemChecked({ $App.OffChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    if (-not (Show-Dialog 'Volver a activar' 'Marcá los que querés de vuelta. Quedan como estaban antes de quitarlos.' 'Volver a activar' 'Cancelar' $false $list 870)) { return }
    $ids = @($App.OffChoice)
    if (-not $ids.Count) { Set-Status 'No marcaste nada, así que no cambié nada.' 'warn'; return }
    Start-ProgramRestore $ids
}

function Start-ProgramRestore([string[]]$ids) {
    [void](Start-Work 'Volviendo a activar lo que elegiste…' 'Enable-Programs $entrada.Ids $progress' @{ Ids = $ids } {
        param($r)
        $good = @($r | Where-Object { $_ -and $_.Ok }); $bad = @($r | Where-Object { $_ -and -not $_.Ok })
        $text = if ($good.Count) { "Volví a activar $(@($good | ForEach-Object { $_.Nombre }) -join ', '). Si no abre ahora, abre al reiniciar." } else { 'No pude volver a activar nada.' }
        if ($bad.Count) { $text += " No pude con $(@($bad | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ')." }
        $App.Tune = $null; $App.AfterRefreshStatus = $text
        Start-ProgramRefresh
        Start-Refresh $true
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'ok' })
    })
}

# Cada tanto mira que lo que quitaste siga quitado. Nunca pide permiso sola: si hace falta, avisa.
function Start-OffWatch {
    if (-not @(Get-OffPrograms).Count) { return }
    Start-QuietWork 'quitados' 'Watch-OffPrograms' {
        param($r)
        $watch = @($r | Where-Object { $_ })[-1]
        if (-not $watch) { return }
        if (@($watch.Esperan).Count) { Show-Balloon 'Algo que quitaste se volvió a activar' "$(@($watch.Esperan) -join ', '). Para quitarlo otra vez, entrá a Optimizar, «Quitar procesos»." 'Optimizar' }
        elseif (@($watch.DeNuevo).Count) { Show-Balloon 'Lo mantuve apagado' "$(@($watch.DeNuevo) -join ', ') quiso volver a abrirse solo." 'Optimizar' }
    }
}

function Start-AutoOptimize {
    Start-QuietWork 'optimizar' 'Invoke-AutoOptimize' {
        param($r)
        $summary = @($r | Where-Object { $_ })[-1]
        if (-not $summary) { return }
        $App.Tune = $null
        if (@($summary.Limitar).Count) { Add-ProgramLimits @($summary.Limitar) }
        if ($form.Visible -and $UI.Pages['Optimizar'].Visible) { Start-TuneRefresh }
        $count = @($summary.Hechos).Count
        if ($count) { Show-Balloon 'Optimicé tu PC' "$(if ($count -eq 1) { 'Hice 1 mejora' } else { "Hice $count mejoras" }): $(@($summary.Hechos | Select-Object -First 3) -join ', '). Tocá para verlas o deshacerlas." 'Optimizar'; return }
        $last = (Get-Settings).UltimoAvisoOptimizar
        if ($summary.Esperan -and (-not $last -or ((Get-Date) - [DateTime]::Parse($last)).TotalDays -ge 14)) {
            Update-Setting 'UltimoAvisoOptimizar' (Get-Date).ToString('o')
            Show-Balloon 'Hay mejoras que esperan tu visto bueno' "Son $($summary.Esperan). Tocá para revisarlas." 'Optimizar'
        }
    }
}

function Start-TweakScan {
    [void](Start-Work 'Revisando los ajustes de Windows…' '@{ Ajustes = @(Get-Tweaks); Seguridad = Get-SecurityState }' $null { param($r) $App.Tweaks = @(@($r)[-1].Ajustes); $App.Security = @($r)[-1].Seguridad; Fill-TweakList })
}

function New-TweakItem($entry, $groups) {
    $tweak = $entry.Ajuste
    $item = New-Object Windows.Forms.ListViewItem([string]$tweak.Nombre)
    $item.UseItemStyleForSubItems = $false
    $item.ForeColor = $App.P.Ink; $item.Tag = $tweak
    $item.Group = $groups[$entry.Grupo]
    # Con Name lleva ícono: solo los programas.
    if ($tweak.Icono) { $item.Name = [string]$tweak.Id }
    $item.ToolTipText = Join-Tip @($tweak.Nombre, $tweak.Que, $tweak.Costo)
    $cell = Add-Cell $item $tweak.Ahora
    $cell.ForeColor = if ($entry.Grupo -in 'Recomendado', 'Vos') { $App.P.Warn } elseif ($tweak.Estado -eq 'Bien') { $App.P.Accent } else { $App.P.Muted }
    (Add-Cell $item $tweak.Grupo).ForeColor = $App.P.Muted
    (Add-Cell $item $tweak.Que).ForeColor = if ($tweak.Estado -in 'Bien', 'Vivo') { $App.P.Muted } else { $App.P.Ink }
    return $item
}

function Fill-TweakList {
    $list = $UI.TweakList
    $easy = $App.TweakEasy
    $marked = @(Get-ListTags $list | ForEach-Object { $_.Id })
    $chosen = Get-SelectedTweak
    $list.BeginUpdate()
    $list.Items.Clear(); $list.Groups.Clear()
    $groups = @{}
    foreach ($entry in @(@('Recomendado', $(if ($easy) { 'Te conviene: lo hago con «Optimizar ahora»' } else { 'Te conviene cambiarlos' })), @('Vos', 'Sugerencias para mejorar el rendimiento: esto lo hacés vos'), @('Proceso', 'Se abren solos: tocá uno para quitarlo'), @('Abierto', 'Programas abiertos ahora'), @('Fondo', 'Trabajando en segundo plano ahora'), @('Opcional', $(if ($easy) { 'Para pensarlo: no vienen marcados' } else { 'A gusto tuyo' })), @('Cambiado', 'Los cambié yo: se pueden deshacer'), @('Quitado', 'Los quitaste vos: tocá uno para volver a activarlo'), @('Bien', 'Ya están bien'))) {
        $groups[$entry[0]] = New-Object Windows.Forms.ListViewGroup($entry[0], $entry[1])
        [void]$list.Groups.Add($groups[$entry[0]])
    }
    $filter = [string]$UI.TweakFilter.SelectedItem
    $rows = if ($easy) { @(Get-EasyTweaks) } else {
        @($App.Tweaks | Where-Object { $filter -eq 'Todo' -or $_.Grupo -eq $filter } | ForEach-Object { [pscustomobject]@{ Ajuste = $_; Grupo = $(if ($_.Estado -ne 'Bien') { $_.Estado } elseif ($_.Cambiado) { 'Cambiado' } else { 'Bien' }) } })
    }
    $App.TweakGroups = $groups; $order = @($list.Groups | ForEach-Object { $_.Name }); $turn = 0
    $rows = @($rows | ForEach-Object { [pscustomobject]@{ Fila = $_; Grupo = [Array]::IndexOf($order, [string]$_.Grupo); Turno = $turn++ } } | Sort-Object Grupo, Turno | ForEach-Object { $_.Fila })
    foreach ($entry in $rows) {
        $tweak = $entry.Ajuste; $item = New-TweakItem $entry $groups
        if ($tweak.Id -in $marked -and ($tweak.Estado -ne 'Bien' -or $tweak.Cambiado)) { $item.Checked = $true }
        [void]$list.Items.Add($item)
        if ($chosen -and $chosen.Id -eq $tweak.Id) { $item.Selected = $true }
    }
    Update-TweakIcons
    $list.EmptyText = if ($easy) { 'No hay nada que cambiar: tu PC ya está bien ajustada.' } else { 'No hay ajustes de este tipo.' }
    $list.EndUpdate()
    $list.FitColumns()
    $advised = @($App.Tweaks | Where-Object { $_.Estado -eq 'Recomendado' }).Count; $fine = @($App.Tweaks | Where-Object { $_.Estado -eq 'Bien' }).Count
    $UI.TweakSummary.Text = "$(if ($advised -eq 1) { 'Te conviene cambiar 1 ajuste' } elseif ($advised) { "Te conviene cambiar $advised ajustes" } else { 'No hay nada que te convenga cambiar' }); $fine de $(@($App.Tweaks).Count) ya están bien. Cambio solo lo que marques."
    if ($easy) { $UI.TweakSummary.Text = 'Tocá «Optimizar ahora», o elegí abajo un proceso para quitarlo. Todo se puede deshacer.' }
    $off = @(if ($App.Security) { if ($App.Security.Modos.defender -eq 'apagado' -and -not $App.Security.OtroAntivirus) { 'Defender está apagado' }; if ($App.Security.Modos.actualizaciones -eq 'apagadas') { 'las actualizaciones están apagadas' } })
    if ($off.Count) { $note = $off -join ' y '; $UI.TweakSummary.Text = "$($note.Substring(0, 1).ToUpper())$($note.Substring(1)). $($UI.TweakSummary.Text)" }
    Set-Shown $UI.TweakUndo ([bool]@($App.Tweaks | Where-Object { $_.Cambiado }).Count)
    Update-TweakDetail
}

function Get-SelectedTweak {
    $item = $UI.TweakList.SelectedItems | Select-Object -First 1
    if ($item) { return $item.Tag }
}

# Lo que se arregla en otro lado: qué botón lleva hasta ahí. Lo del BIOS no tiene.
function Get-LimitDoor([string]$id) {
    switch ($id -replace '^vos\|', '') {
        'superposicion' { $file = "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe"; if ([IO.File]::Exists($file)) { @{ Texto = 'Abrir NVIDIA App'; Abre = $file } } }
        'discos' { @{ Texto = 'Optimizar discos'; Hace = { Show-DriveOptimize } } }
        'monitor' { @{ Texto = 'Abrir Pantalla'; Abre = 'ms-settings:display-advanced' } }
    }
}

function Update-TweakDetail {
    $tweak = Get-SelectedTweak
    $isProgram = $App.TweakEasy -and $tweak -and $tweak.Estado -eq 'Proceso'
    $isLive = $App.TweakEasy -and $tweak -and $tweak.Estado -eq 'Vivo'
    $door = if ($App.TweakEasy -and $tweak -and $tweak.Estado -eq 'Vos') { Get-LimitDoor $tweak.Id }
    $UI.TweakApply.Text = if (-not $App.TweakEasy) { 'Aplicar marcados' } elseif ($door) { $door.Texto } elseif ($isLive) { 'Ver todos' } elseif ($isProgram -and -not $tweak.Programa) { 'Volver a activar' } else { 'Quitar' }
    Set-Shown $UI.TweakApplyBox ($door -or $isProgram -or $isLive -or -not $App.TweakEasy)
    if (-not $tweak) { $UI.TweakTitle.Text = 'Tocá un ajuste para ver qué se pierde'; $UI.TweakDetail.Text = "$(if (-not $App.TweakEasy) { 'Nada viene marcado. ' })Antes de cambiar algo anoto cómo estaba, así puedo dejarlo igual."; return }
    $UI.TweakTitle.Text = $tweak.Nombre
    $extra = @()
    if ($tweak.Estado -ne 'Bien' -and $tweak.Admin) { $extra += 'Windows te pide permiso.' }
    if ($tweak.Estado -ne 'Bien') { $extra += switch ($tweak.Reinicio) { 'equipo' { 'Vale cuando reinicies la compu.' } 'sesion' { 'Vale cuando cierres la sesión y vuelvas a entrar.' } } }
    if ($tweak.Cambiado) { $extra += "Lo cambié yo $(Format-Age ([DateTime]::Parse($tweak.Desde)))." }
    $UI.TweakDetail.Text = (@($tweak.Que, $tweak.Costo) + $extra | Where-Object { $_ }) -join ' '
}

# El resultado de aplicar o deshacer, en una línea.
function Format-TweakResults($results, [string]$one, [string]$many) {
    $ok = @($results | Where-Object { $_.Ok }); $failed = @($results | Where-Object { -not $_.Ok })
    $text = if ($ok.Count -eq 1) { "Listo: $one 1 ajuste." } elseif ($ok.Count) { "Listo: $many $($ok.Count) ajustes." } else { 'No cambió nada.' }
    if (@($ok | Where-Object { $_.Reinicio -eq 'equipo' }).Count) { $text += ' Reiniciá la compu para terminar.' }
    elseif (@($ok | Where-Object { $_.Reinicio -eq 'sesion' }).Count) { $text += ' Cerrá la sesión y volvé a entrar para terminar.' }
    if ($failed.Count) { $text += ' No pude con ' + (@($failed | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ') + '.' }
    $point = Get-PointText ([string]@($results | ForEach-Object { $_.Punto } | Where-Object { $_ })[0]); if ($point) { $text += " $point" }
    Set-Status $text $(if ($failed.Count) { 'warn' } else { 'accent' })
}

function Complete-Tweaks($r, [string]$one, [string]$many) {
    $answer = @($r)[-1]
    $App.Tweaks = @($answer.Ajustes)
    foreach ($item in $UI.TweakList.Items) { $item.Checked = $false }
    Fill-TweakList
    Start-TuneRefresh
    Format-TweakResults @($answer.Resultados) $one $many
}

function Invoke-SelectedTweaks {
    $tweaks = @(Get-ListTags $UI.TweakList | Where-Object { $_.Estado -ne 'Bien' })
    if (-not $tweaks.Count) { Set-Status 'Marcá al menos un ajuste para cambiar.' 'warn'; return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $note = 'Anoto cómo está cada uno: lo podés deshacer desde esta página.'
    $list = $null
    if ($tweaks.Count -le 6) { $text = (@($tweaks | ForEach-Object { "•  $($_.Nombre): $($_.Costo)" }) -join "`n") + "`n`n$note" }
    else {
        # Muchos no entran como texto: van en una lista que se desplaza.
        $text = "Mirá qué se pierde con cada uno. $note"
        $list = New-DialogList @(@('Ajuste', 260), @('Qué se pierde', 530)) 0 ($tweaks.Count + 3) 820
        $list.DetailColumn = 1; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
        foreach ($tweak in $tweaks) {
            $row = New-Object Windows.Forms.ListViewItem([string]$tweak.Nombre)
            [void](Add-Cell $row $tweak.Costo)
            $row.ToolTipText = Join-Tip @($tweak.Nombre, $tweak.Costo) ': '
            [void]$list.Items.Add($row)
        }
    }
    if (@($tweaks | Where-Object { $_.Admin }).Count) { $text += ' Windows te pide permiso una sola vez.' }
    if (-not (Show-Dialog $(if ($tweaks.Count -eq 1) { 'Cambiar 1 ajuste' } else { "Cambiar $($tweaks.Count) ajustes" }) $text 'Cambiar' 'Cancelar' $false $list $(if ($list) { 870 } else { 600 }))) { return }
    [void](Start-Work 'Cambiando los ajustes…' '$done = @(Invoke-Tweaks $entrada.Ids $progress); @{ Resultados = $done; Ajustes = @(Get-Tweaks) }' @{ Ids = @($tweaks | ForEach-Object { $_.Id }) } {
        param($r) Complete-Tweaks $r 'cambié' 'cambié'
    })
}

# Qué deshacer, de todo lo que cambió la app. Si había una fila elegida, viene marcada solo esa.
function Select-TweaksToUndo($tweaks, [string[]]$ids) {
    if (-not $tweaks.Count) { return }
    $list = New-DialogList @(@('Ajuste', 300), @('Cuándo lo cambié', 170), @('Qué hace', 330)) 0 ([Math]::Min(6, $tweaks.Count) + 2) 820
    $list.CheckBoxes = $true; $list.DetailColumn = 2; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($tweak in $tweaks) {
        $row = New-Object Windows.Forms.ListViewItem([string]$tweak.Nombre)
        [void](Add-Cell $row (Format-Age ([DateTime]::Parse($tweak.Desde)))); [void](Add-Cell $row $tweak.Que)
        $row.Tag = $tweak; $row.ToolTipText = $tweak.Que; $row.Checked = $tweak.Id -in $ids
        [void]$list.Items.Add($row)
    }
    $App.UndoChoice = @($tweaks | Where-Object { $_.Id -in $ids })
    $list.Add_ItemChecked({ $App.UndoChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    if (-not (Show-Dialog 'Deshacer cambios' 'Marcá lo que querés dejar como estaba antes.' 'Deshacer' 'Cancelar' $false $list 870)) { return }
    $App.UndoChoice
}

function Undo-SelectedTweaks {
    $tweaks = @(Get-ListTags $UI.TweakList | Where-Object { $_.Cambiado })
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    if ($App.TweakEasy -or -not $tweaks.Count) {
        $tweaks = @(Select-TweaksToUndo @($App.Tweaks | Where-Object { $_.Cambiado }) @($tweaks | ForEach-Object { $_.Id }))
        if (-not $tweaks.Count) { Set-Status 'No deshice nada.'; return }
    }
    [void](Start-Work 'Dejando los ajustes como estaban…' '$done = @(Undo-Tweaks $entrada.Ids $progress); $now = @(Get-Tweaks); $back = @($done | Where-Object { $_.Ok } | ForEach-Object { $_.Id }); Register-TweakDecision @($now | Where-Object { $_.Id -in $back }) @() $entrada.Nivel; Add-TweakRejection $back; @{ Resultados = $done; Ajustes = $now }' @{ Ids = @($tweaks | ForEach-Object { $_.Id }); Nivel = $(if ($App.Tune) { $App.Tune.Carga.Nivel } else { 0 }) } {
        param($r) Complete-Tweaks $r 'dejé como estaba' 'dejé como estaban'
    })
}

function Show-DriveOptimize {
    [void](Start-Work 'Mirando cómo está cada disco…' 'Get-DriveHealth' $null {
        param($r)
        $drives = @($r | Where-Object { $_ })
        if (-not $drives.Count) { Set-Status 'No encontré discos internos para optimizar.' 'warn'; return }
        Select-DrivesToOptimize $drives
    })
}

function Select-DrivesToOptimize($drives) {
    $list = New-DialogList @(@('Unidad', 160), @('Tipo', 100), @('Libre', 125, $true), @('Optimizado', 110), @('Fragmentado', 125, $true), @('Mi consejo', 320)) 0 ([Math]::Ceiling($drives.Count * 1.45)) 960
    $list.CheckBoxes = $true; $list.DetailColumn = 5; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($drive in $drives) {
        $row = New-Object Windows.Forms.ListViewItem("$($drive.Letra): $($drive.Nombre)".Trim())
        [void](Add-Cell $row $drive.Tipo)
        [void](Add-Cell $row "$(Format-Size $drive.Libre) ($([int](100 * $drive.Libre / [Math]::Max(1L, $drive.Bytes))) %)" ([long]$drive.Libre))
        [void](Add-Cell $row $(if ($drive.Ultima) { Format-Age $drive.Ultima } else { 'sin fecha' }))
        [void](Add-Cell $row $(if ($drive.Tipo -eq 'SSD') { 'no aplica' } elseif ($drive.Fragmentado -ge 0) { "$($drive.Fragmentado) %" } else { 'sin medir' }))
        [void](Add-Cell $row $drive.Texto)
        $row.Tag = $drive; $row.Checked = $drive.Consejo -eq 'Conviene'
        if ($drive.Consejo -eq 'Dejalo') { $row.ForeColor = $App.P.Warn }
        [void]$list.Items.Add($row)
    }
    # Un disco que falla no se puede elegir: desfragmentarlo lo hace trabajar horas y puede terminar de romperlo.
    $list.Add_ItemCheck({ param($sender, $change) if ($change.NewValue -eq 'Checked' -and $sender.Items[$change.Index].Tag.Consejo -eq 'Dejalo') { $change.NewValue = 'Unchecked' } })
    $App.DriveChoice = @($drives | Where-Object { $_.Consejo -eq 'Conviene' })
    $list.Add_ItemChecked({ $App.DriveChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    $text = "$(if ($App.DriveChoice.Count) { 'Marqué los que conviene optimizar.' } else { 'Tus discos están al día: no hace falta optimizar ninguno.' }) A los SSD les paso TRIM, que tarda poco; a los rígidos los desfragmento, y puede tardar horas. Uso la herramienta de Windows, con su permiso. No borro tus archivos."
    if (-not (Show-Dialog 'Optimizar discos' $text 'Optimizar los marcados' 'Cancelar' $false $list 1000)) { return }
    $letters = @($App.DriveChoice | ForEach-Object { $_.Letra })
    if (-not $letters.Count) { Set-Status 'No marcaste ninguno.'; return }
    [void](Start-Work 'Esperando el permiso de Windows…' '$before = @(Get-DriveHealth); $done = @(Invoke-DriveOptimize $entrada.Letras $progress); @{ Hechos = $done; Antes = $before; Ahora = @(Get-DriveHealth) }' @{ Letras = $letters } {
        param($r)
        $answer = @($r)[-1]; $ok = @($answer.Hechos | Where-Object { $_.Ok }); $failed = @($answer.Hechos | Where-Object { -not $_.Ok })
        $text = if ($ok.Count) { "Listo: optimicé $(@($ok | ForEach-Object { $_.Nombre }) -join ', ')." } else { 'No optimicé ningún disco.' }
        foreach ($one in $ok) {
            $was = @($answer.Antes | Where-Object { "$($_.Letra):" -eq $one.Nombre })[0]; $is = @($answer.Ahora | Where-Object { "$($_.Letra):" -eq $one.Nombre })[0]
            if ($was -and $is -and $was.Tipo -ne 'SSD' -and $was.Fragmentado -gt $is.Fragmentado -and $is.Fragmentado -ge 0) { $text += " $($one.Nombre) pasó de $($was.Fragmentado) % a $($is.Fragmentado) % fragmentado." }
        }
        if ($failed.Count) { $text += ' No pude con ' + (@($failed | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ') + '.' }
        Set-Status $text $(if ($failed.Count) { 'warn' } else { 'accent' })
    })
}

function Show-MemoryUse {
    [void](Start-Work 'Mirando qué usa la memoria…' 'Get-MemoryUse' $null { param($r) Show-MemoryDialog (@($r)[-1]) })
}

function Show-MemoryDialog($use) {
    $list = New-DialogList @(@('Programa', 330), @('Memoria', 110, $true), @('Procesos', 90, $true)) 0 $use.Programas.Count 640 22
    $icons = @{}
    foreach ($program in $use.Programas) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        $row.Name = [string]$program.Proceso; $icons[$row.Name] = $program.Icono
        $row.ToolTipText = $program.Proceso
        [void](Add-Cell $row (Format-Size $program.Bytes) ([long]$program.Bytes))
        [void](Add-Cell $row ([string]$program.Procesos) ([int]$program.Procesos))
        [void]$list.Items.Add($row)
    }
    Set-RowIcons $list $icons
    $share = [int](100 * $use.Libre / [Math]::Max(1L, $use.Total))
    $advice = if ($share -ge 25) { 'Tenés de sobra: cerrar programas no va a acelerar nada.' } else { 'Queda poca: cerrá lo que no uses, y apagá en Arranque lo que se abre solo.' }
    $rest = [Math]::Max(0L, $use.Total - $use.Libre - $use.Sistema - $use.Tuyos)
    $text = "Tus programas ocupan $(Format-Size $use.Tuyos); los de Windows, $(Format-Size $use.Sistema). Otros $(Format-Size $rest) son del núcleo de Windows, los controladores y lo que comparten entre ellos.`n`nHay $(Format-Size $use.Libre) libres de $(Format-Size $use.Total). $advice No «libero RAM»: vaciarla a la fuerza hace que todo vuelva a cargarse más lento."
    if (Show-Dialog 'Qué usa la memoria' $text 'Ir a Arranque' 'Cerrar' $false $list 690) { Show-Page 'Arranque' }
}

# ---------------------------------------------------------------- Asistente

$UI.AskTimer = New-Object Windows.Forms.Timer
$UI.AskTimer.Interval = 100
$UI.AskTimer.Add_Tick({ Complete-Assistant })

# Trabaja aparte de lo demás: mientras piensa, la app se puede seguir usando.
function Start-Assistant([string]$kind, [string]$text, [string]$work, $inputData, [scriptblock]$done) {
    if ($App.Assist.Job) { return $false }
    $App.Assist.Job = New-WorkJob $text $work $inputData $false
    $App.Assist.Job.Done = $done; $App.Assist.Tipo = $kind
    Update-AssistantControls
    if ($kind -ne 'pregunta') { Set-Status $text }
    $UI.AskTimer.Start()
    return $true
}

function Stop-Assistant {
    $job = $App.Assist.Job
    if (-not $job) { return }
    $job.Progress.Cancelar = $true
    $request = $job.Progress.Pedido
    if ($request) { try { $request.Abort() } catch { } }
}

function Complete-Assistant {
    $job = $App.Assist.Job
    if (-not $job) { $UI.AskTimer.Stop(); return }
    $p = $job.Progress
    if (-not $job.Handle.IsCompleted) {
        if ($App.Assist.Tipo -eq 'pregunta') { $text = if ($p.Parcial) { [string]$p.Parcial } else { [string]$p.Texto }; if ($text -ne $App.Assist.Visto) { $App.Assist.Visto = $text; Show-PendingAnswer $text } }
        return
    }
    $UI.AskTimer.Stop()
    $result = @(); $failure = ''
    try { $result = @($job.Shell.EndInvoke($job.Handle) | ForEach-Object { $_ }) } catch { $failure = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message } }
    $job.Shell.Dispose(); $job.Runspace.Dispose()
    $kind = $App.Assist.Tipo
    $App.Assist.Job = $null; $App.Assist.Tipo = ''
    if ($kind -ne 'pregunta' -and -not $App.Job) { Set-Status '' }
    try { & $job.Done $result $failure } catch { Show-Error $_.Exception.Message }
    Update-AssistantControls
}

function Open-AssistantPage {
    if ($captureDir) { Update-AssistantControls; Show-Chat; return }
    if (-not $App.Assist.Job) { Set-AssistantState $(if (Test-AssistantAccepted (Get-Settings)) { 'Listo' } else { 'SinPermiso' }) }
    Show-Chat
    if ($UI.AskText.CanFocus) { [void]$UI.AskText.Focus() }
}

# SinPermiso (todavía no aceptó que se mande algo) o Listo.
function Set-AssistantState([string]$state) { $App.Assist.Estado = $state; Update-AssistantControls }

# Qué se ve y qué se puede tocar, según lo que falte y lo que esté haciendo.
function Update-AssistantControls {
    $assist = $App.Assist
    $busy = [bool]$assist.Job; $asking = $assist.Tipo -eq 'pregunta'; $ready = $assist.Estado -eq 'Listo'
    $show = $assist.Estado -and -not $ready
    if ($UI.AskSetup.Visible -ne [bool]$show -or $captureDir) { Set-Shown $UI.AskSetup ([bool]$show); Set-Shown $UI.AskSetupGap ([bool]$show) }
    $UI.AskData.Enabled = -not $busy
    $UI.AskNew.Enabled = -not $busy -and $assist.Charla.Count -gt 0
    $UI.AskText.Enabled = $ready
    $UI.AskSend.Enabled = $ready -and (-not $busy -or $asking)
    $UI.AskSend.Text = if ($asking) { 'Detener' } else { 'Preguntar' }
    $UI.AskSend.Glyph = if ($asking) { $G.Close } else { $G.Send }
    Update-AssistantOffers ($ready -and -not $busy)
}

# Cuenta qué se manda y a quién. Sin el sí, el asistente no manda nada.
function Show-AssistantTerms {
    if ($App.Assist.Job) { return }
    $text = "Con cada pregunta mando lo que escribas, lo último de la charla y el resumen de tu PC que está en «Qué ve»: discos, memoria, ajustes, y nombres de programas y de juegos. Nada de archivos, rutas ni tu usuario.`n`nTambién le pido consejo solo, con ese mismo resumen y el de tu equipo para jugar: al analizar en Optimizar, al abrir Arranque o Juegos y al terminar una partida, con lo que midió. Lo apagás en Ajustes.`n`nPuede prepararte un plan para limpiar, optimizar o jugar. No cambia nada hasta que lo revises y lo confirmes.`n`n" +
        "Va al servidor de NitroSweep, que se lo pasa a Gemini, de Google. El servidor no guarda lo que preguntás: solo cuenta cuántas hacés por día, con un código que cambia todos los días en lugar de tu dirección de internet.`n`n" +
        "Google puede usarlo para mejorar sus productos y lo pueden leer personas: no escribas datos personales. También pide ser mayor de 18 años."
    if (-not (Show-Dialog 'Antes de usar el asistente' $text 'Acepto, soy mayor de 18' 'Ahora no' $false $null 600)) { return }
    Update-Setting 'AsistenteAcepto' $true; Update-Setting 'AsistentePermiso' $assistantTerms
    Set-AssistantState 'Listo'; Set-Status 'Listo: ya podés preguntar.' 'accent'
    if ($UI.AskText.CanFocus) { [void]$UI.AskText.Focus() }
}

# Lo que la ventana ya sabe de la PC, para no analizar todo en cada pregunta.
function Get-AssistantData {
    $settings = Get-Settings
    $quarantine = @(Get-Quarantine)
    $tweaks = if ($App.Tweaks) { $App.Tweaks } else { $App.FirstTune.Ajustes }
    $tune = if ($App.Tune) { $App.Tune } else { $App.FirstTune }
    @{
        Analizado = [bool]$App.Loaded
        Unidades = @(foreach ($drive in [IO.DriveInfo]::GetDrives()) { if ($drive.DriveType -eq 'Fixed' -and $drive.IsReady) {
            $days = $null; try { $forecast = Get-Forecast $drive.Name; if ($forecast.DiasHastaLleno -and $forecast.DiasHastaLleno -le 365) { $days = [int]$forecast.DiasHastaLleno } } catch { }
            @{ Letra = $drive.Name.TrimEnd('\'); Libre = $drive.AvailableFreeSpace; Bytes = $drive.TotalSize; Dias = $days } } })
        Salud = @($App.Health.Discos)
        Caches = @($App.CacheRows | ForEach-Object { [pscustomobject]@{ Nombre = [string]$_.Nombre; Bytes = [long]$_.Bytes; Abierta = [bool]$_.Abierta; Admin = [bool]$_.Entrada.Admin } })
        Sugerencias = @($App.Suggestions | ForEach-Object { [pscustomobject]@{ Categoria = [string]$_.Categoria; Bytes = [long]$_.Bytes; Confianza = [string]$_.Confianza } })
        Aplicaciones = @($App.Apps | Where-Object { $_.Recomendada -and -not $_.Ignorada } | ForEach-Object { [pscustomobject]@{ Nombre = [string]$_.Nombre; Bytes = [long]$_.Bytes } })
        Arranque = @($App.Startup | Where-Object { $_.Encendido } | ForEach-Object { [pscustomobject]@{ Nombre = [string]$_.Nombre; Sobra = [bool]($_.Sobra -and -not $_.Cuidado); Encendido = $true; Id = [string]$_.Id; Cuidado = [bool]$_.Cuidado; Demora = $_.Demora; Nivel = [string]$_.Nivel; Falta = [string]$_.Motivo -like 'Su programa ya no existe*' } })
        Ajustes = $(if ($tweaks) { @($tweaks | ForEach-Object { [pscustomobject]@{ Id = [string]$_.Id; Nombre = [string]$_.Nombre; Que = [string]$_.Que; Estado = [string]$_.Estado; Grupo = [string]$_.Grupo } }) }); Puntaje = $tune.Puntaje
        Juegos = @(if ($App.Loaded) { try { Get-GameList $App.Apps | Sort-Object { if ($_.Ultima) { $_.Ultima } else { [DateTime]::MinValue } } -Descending | ForEach-Object { [pscustomobject]@{ Nombre = [string]$_.Nombre; Ultima = $(if ($_.Ultima) { Format-Age $_.Ultima } else { '' }) } } } catch { } })
        Seguridad = $App.Security.Modos
        Cuarentena = @{ Cuantos = $quarantine.Count; Bytes = [long](($quarantine | Measure-Object Bytes -Sum).Sum) }
        ModoJuego = [bool]$settings.ModoJuego; Dormir = [bool]$settings.DormirFondo; OptimizarSolo = [bool]$settings.OptimizarSolo
    }
}

function Send-Question([string]$question) {
    $question = $question.Trim()
    if (-not $question) { [void]$UI.AskText.Focus(); return }
    if ($App.Assist.Job -or $App.Assist.Estado -ne 'Listo') { return }
    $history = @($App.Assist.Charla.ToArray()); $App.Assist.Tuya = $true
    $App.Assist.Charla.Add([pscustomobject]@{ Quien = 'vos'; Texto = $question; Accion = ''; Fallo = $false })
    $App.Assist.Visto = ''
    $UI.AskText.Text = ''
    Show-Chat
    Show-PendingAnswer 'Mirando cómo está tu PC…'
    $data = @{ Pregunta = $question; Antes = $history; Datos = Get-AssistantData }
    [void](Start-Assistant 'pregunta' '' 'Invoke-Assistant $entrada.Pregunta $entrada.Antes $entrada.Datos $progress' $data {
        param($r, $failure)
        $chat = $App.Assist.Charla
        $answer = @($r)[-1]
        if ($failure) {
            # La pregunta vuelve a la caja, para no escribirla de nuevo.
            $UI.AskText.Text = $chat[$chat.Count - 1].Texto
            $chat[$chat.Count - 1].Fallo = $true
            $chat.Add([pscustomobject]@{ Quien = 'asistente'; Texto = $failure; Accion = ''; Fallo = $true })
            Show-Chat; return
        }
        $text = $answer.Texto
        if ($answer.Cancelado) { $text = if ($text) { "$text…" } else { 'Detenido.' } } elseif ($answer.Cortada) { $text += '… (la respuesta era muy larga y se cortó)' }
        $chat.Add([pscustomobject]@{ Quien = 'asistente'; Texto = $text; Accion = $answer.Accion; Elementos = @($answer.Elementos); Fallo = $answer.Cancelado -and -not $answer.Texto })
        Show-Chat
        if ($App.Page -eq 'Asistente' -and $form.Visible) { $UI.AskText.Enabled = $true; [void]$UI.AskText.Focus() }
    })
}

function Reset-Chat { $App.Assist.Charla.Clear(); $App.Assist.Tuya = $false; Show-Chat; Update-AssistantControls }

function Add-ChatText([string]$text, $font, $color) {
    $UI.Chat.SelectionStart = $UI.Chat.TextLength; $UI.Chat.SelectionLength = 0
    $UI.Chat.SelectionFont = $font; $UI.Chat.SelectionColor = $color
    $UI.Chat.AppendText($text)
}

# La charla vive solo mientras la app está abierta: no se guarda en el disco.
function Show-Chat {
    if (-not $App.Assist) { return }
    $UI.Chat.Clear()
    if (-not $App.Assist.Charla.Count) {
        Add-ChatText "¿Qué querés saber de tu PC?`n" $Fonts.Section $App.P.Ink
        Add-ChatText "`nMiro el espacio, la memoria, los discos, el arranque y las mejoras pendientes, y te contesto con eso. Puedo equivocarme: los datos exactos están en cada página.`n`nPedime que limpie, que optimice o que prepare la PC para jugar: te armo el plan y no cambio nada hasta que lo confirmes. La charla no se guarda en esta PC." $Fonts.Body $App.P.Muted
    }
    foreach ($turn in $App.Assist.Charla) {
        if ($UI.Chat.TextLength) { Add-ChatText "`n`n" $Fonts.Small $App.P.Muted }
        Add-ChatText "$(if ($turn.Quien -eq 'vos') { 'Vos' } else { 'Asistente' })`n" $Fonts.Strong $(if ($turn.Quien -eq 'vos') { $App.P.Muted } else { $App.P.Accent })
        Add-ChatText $turn.Texto $Fonts.Body $(if ($turn.Fallo -and $turn.Quien -ne 'vos') { $App.P.Warn } else { $App.P.Ink })
    }
    $App.Assist.Desde = $UI.Chat.TextLength
    if ($App.Assist.Tipo -eq 'pregunta' -and $App.Assist.Visto) { Show-PendingAnswer $App.Assist.Visto }
    elseif ($App.Assist.Charla.Count) { $UI.Chat.ScrollToCaret() } else { $UI.Chat.SelectionStart = 0; $UI.Chat.ScrollToCaret() }
}

# La respuesta mientras llega: solo se reescribe ese pedazo.
function Show-PendingAnswer([string]$text) {
    [WindowAppearance]::HoldPainting($UI.Chat.Handle)
    try {
        $UI.Chat.ReadOnly = $false
        $UI.Chat.Select($App.Assist.Desde, $UI.Chat.TextLength - $App.Assist.Desde); $UI.Chat.SelectedText = ''
        Add-ChatText "`n`n" $Fonts.Small $App.P.Muted
        Add-ChatText "Asistente`n" $Fonts.Strong $App.P.Accent
        Add-ChatText $text $Fonts.Body $(if ($App.Assist.Job.Progress.Parcial) { $App.P.Ink } else { $App.P.Muted })
        $UI.Chat.ScrollToCaret()
    } finally { $UI.Chat.ReadOnly = $true; [WindowAppearance]::ReleasePainting($UI.Chat.Handle) }
}

$assistantQuestions = '¿Qué limpio?', '¿Por qué anda lenta?', '¿Qué saco del arranque?', 'Preparala para jugar'
$assistantPageQuestions = @{
    Limpieza = '¿Qué me conviene limpiar? Prepará el plan.'; Sugerencias = '¿Qué me conviene sacar para liberar espacio? Prepará el plan.'
    Aplicaciones = '¿Qué programas me conviene desinstalar?'; Arranque = 'Sacá del arranque lo que me conviene.'
    Optimizar = 'Optimizá mi PC para que ande más rápido.'; Juegos = 'Prepará mi PC para jugar.'; Disco = '¿Cómo están mis discos y cómo libero espacio?'
    'Diagnóstico' = '¿Por qué anda lenta mi PC y qué puedo hacer?'; Rendimiento = '¿Qué está frenando mi PC ahora y qué puedo hacer?'
}

function Update-AssistantOffers([bool]$on) {
    $chat = $App.Assist.Charla
    $last = if ($chat.Count) { $chat[$chat.Count - 1] }
    $wanted = @(if (-not $on) { } elseif (-not $last) { $assistantQuestions } elseif ($last.Accion -and $assistantActions.Contains($last.Accion)) { $last.Accion })
    $key = $wanted -join '|'
    if ($App.Assist.Ofertas -eq $key) { return }
    $App.Assist.Ofertas = $key
    foreach ($old in @($UI.AskOffers.Controls)) { $UI.AskOffers.Controls.Remove($old); $old.Dispose() }
    foreach ($name in $wanted) {
        $action = if ($last) { $assistantActions[$name] }
        $button = New-Button $(if ($action) { $action.Boton } else { $name }) $(if ($action) { $G.Move } else { '' }) $false $false
        $button.Margin = Pad 0 0 8 0; $button.Name = $name
        if ($action) { $button.Add_Click({ Invoke-AssistantAction $this.Name }) } else { $button.Add_Click({ Send-Question $this.Name }) }
        $UI.AskOffers.Controls.Add($button); Set-Colors $button
    }
    if ($App.Page -eq 'Asistente') { Update-Shape 'Asistente' $true }
}

# Abre lo que el asistente propuso. Nada de esto borra ni cambia algo sin mostrarlo y preguntar antes.
function Invoke-AssistantAction([string]$id) {
    if (-not $assistantActions.Contains($id)) { return }
    if ($App.Job -and $id -in 'plan', 'analizar-pc', 'procesos', 'memoria') { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    switch ($id) {
        'plan' { $last = $App.Assist.Charla.ToArray() | Select-Object -Last 1; if ($last.Accion -eq 'plan') { Start-AssistantPlan $last.Elementos } }
        'analizar-pc' { Show-Page 'Optimizar'; Start-SystemAnalysis }
        'procesos' { Show-ProcessReport }
        'memoria' { Show-MemoryUse }
        'salud' { Show-Page 'Disco'; Show-DiskHealth }
        default { Show-Page ($id.Substring(0, 1).ToUpper() + $id.Substring(1)) }
    }
}

# ---- El plan: Gemini elige de la lista, la app lo muestra y la persona confirma

# Cada página tiene su pregunta: el botón «Gemini» la hace sola.
function Start-PageQuestion([string]$name) {
    Show-Page 'Asistente'
    if ($App.Assist.Job) { return }
    if ($App.Assist.Estado -ne 'Listo') { $UI.AskText.Text = $assistantPageQuestions[$name]; return }
    Send-Question $assistantPageQuestions[$name]
}

# ---- Gemini acompaña: revisa solo al analizar, al abrir Juegos y al terminar una partida

# Cada revisión: en qué página se muestra y qué dice mientras trabaja y al terminar.
$geminiKinds = @{
    optimizar = @{ Pagina = 'Optimizar'; Mientras = 'Gemini está revisando el análisis…'; Listo = 'Gemini revisó el análisis' }
    juegos    = @{ Pagina = 'Juegos'; Mientras = 'Gemini está buscando cómo mejorar tus juegos…'; Listo = 'Gemini: para que tus juegos anden mejor' }
    arranque  = @{ Pagina = 'Arranque'; Mientras = 'Gemini está revisando qué se abre con Windows…'; Listo = 'Gemini revisó tu arranque' }
    partida   = @{ Pagina = 'Juegos'; Mientras = 'Gemini está buscando cómo mejorar tus juegos…'; Listo = '' }
}

function Test-GeminiHelp {
    return (-not $captureDir -and (Test-AssistantAlone (Get-Settings)))
}

# Cada revisión cuenta para el límite diario de Gemini: se repite a lo sumo cada $hours horas, salvo la de una partida.
function Start-GeminiReview([string]$kind, [double]$hours = 6, $session = $null) {
    if (-not (Test-GeminiHelp) -or -not $App.Loaded -or $App.Exiting) { return $false }
    $last = $App.GeminiAsked[$kind]
    if ($last -and ((Get-Date) - $last).TotalHours -lt $hours) { return $false }
    $page = $geminiKinds[$kind].Pagina
    $data = @{ Tipo = $kind; Datos = Get-AssistantData; Sesion = $session }
    $started = Start-Assistant 'revision' $geminiKinds[$kind].Mientras 'Invoke-AssistantReview $entrada.Tipo $entrada.Datos $entrada.Sesion $progress' $data {
        param($r, $failure)
        Complete-GeminiReview $App.GeminiKind $App.GeminiSession @($r)[-1] $failure
    }
    if (-not $started) { return $false }
    $App.GeminiAsked[$kind] = Get-Date; $App.GeminiKind = $kind; $App.GeminiSession = $session
    $title = if ($kind -eq 'partida') { "Gemini está revisando tu partida de $($session.Nombre)…" } else { $geminiKinds[$kind].Mientras }
    Show-GeminiCard $page $title 'Seguís usando la app mientras tanto. No cambio nada sin que lo confirmes.' $null
    return $true
}

function Complete-GeminiReview([string]$kind, $session, $answer, [string]$failure) {
    $page = $geminiKinds[$kind].Pagina
    if ($failure -or -not $answer -or $answer.Cancelado -or -not $answer.Texto) {
        # Sin la revisión, la página sigue igual. Si se acabó el límite, se vuelve a probar en unas horas.
        Hide-GeminiCard $page
        if ($failure) { Set-Status "Gemini no pudo revisar: $failure" }
        return
    }
    $question = $assistantReviews[$kind]
    $App.Assist.Charla.Add([pscustomobject]@{ Quien = 'vos'; Texto = $question; Accion = ''; Fallo = $false })
    $App.Assist.Charla.Add([pscustomobject]@{ Quien = 'asistente'; Texto = $answer.Texto; Accion = $answer.Accion; Elementos = @($answer.Elementos); Fallo = $false })
    if ($App.Page -eq 'Asistente') { Show-Chat }
    $App.GeminiReviews[$page] = $answer
    $title = if ($kind -eq 'partida') { "Gemini revisó tu partida de $($session.Nombre)" } else { $geminiKinds[$kind].Listo }
    if ($kind -eq 'arranque') { $App.StartupAdvice = @($answer.Elementos | ForEach-Object { $_.Clave }); Fill-StartupList }
    Show-GeminiCard $page $title $answer.Texto $(if ($answer.Accion -eq 'plan' -and @($answer.Elementos).Count) { @($answer.Elementos) })
    if ($App.Page -ne $page) { Set-Status "$title. Lo ves en $page." 'accent' }
}

function Show-GeminiCard([string]$page, [string]$title, [string]$text, $plan) {
    $parts = $UI.Gemini[$page]
    if (-not $parts) { return }
    $parts.Title.Text = $title
    # En Arranque nombra programa por programa: necesita más lugar.
    $parts.Text.Text = Limit-Text ($text -replace '\s*\n+\s*', ' ') $(if ($page -eq 'Arranque') { 640 } else { 420 })
    if ($page -eq 'Optimizar') { $parts.Text.AutoSize = $false; $parts.Text.Height = S 20; $parts.Text.Text = "$title. $($parts.Text.Text)" }
    $parts.Plan.Visible = [bool]@($plan).Count
    $parts.Chat.Visible = -not $App.Assist.Job -or $App.Assist.Tipo -ne 'revision'
    Set-Shown $parts.Card $true; Set-Shown $parts.Gap $true
    Request-PageLayout
}

function Hide-GeminiCard([string]$page) {
    $parts = $UI.Gemini[$page]
    if (-not $parts) { return }
    Set-Shown $parts.Card $false; Set-Shown $parts.Gap $false
}

function Show-GeminiPlan([string]$page) {
    $answer = $App.GeminiReviews[$page]
    if (-not $answer -or -not @($answer.Elementos).Count) { return }
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    Start-AssistantPlan @($answer.Elementos)
}

# Mientras dura la partida se anota cada 5 segundos cómo anda: con eso Gemini revisa la partida al terminar.
function Add-GameSample {
    $game = $App.Game
    if (-not $game) { return }
    $stats = $App.GameStats
    if (-not $stats -or $stats.Id -ne $game.Id) { $stats = $App.GameStats = @{ Id = $game.Id; Fps = New-Object Collections.Generic.List[double]; Bajo = 0.0; Cpu = New-Object Collections.Generic.List[int]; Memoria = 0; Frenados = 0; Calor = New-Object Collections.Generic.List[double]; Vueltas = 0; Bajos = New-Object Collections.Generic.List[double]; Mira = New-Object Collections.Generic.List[hashtable]; Cargan = @{}; Hz = 60; Usual = 0.0; Fuerte = $false }
        try { $stats.Hz = [int](@([ScreenRates]::All() | ForEach-Object { $_.Now }) | Measure-Object -Maximum).Maximum; $stats.Usual = Get-GameUsual $game.Ruta } catch { } }
    # La temperatura cambia despacio: con mirarla una vez por minuto alcanza.
    if ($stats.Vueltas++ % 12 -eq 0) { try { $heat = [double](@([HeatProbe]::Cards() | ForEach-Object { $_.Celsius }) | Measure-Object -Maximum).Maximum; if ($heat -gt 0) { $stats.Calor.Add($heat) } } catch { } }
    # Sin las métricas a la vista, nadie más le dice a la otra copia qué juego contar.
    if ($App.FrameLink -and -not $App.GamePanel) { $App.FrameLink.Target = [int]$game.Id }
    # Fuera del juego muchos bajan los FPS a propósito: solo cuenta cuando está adelante.
    if ((Test-FrameLink) -and $App.FrameLink.Fps -gt 0 -and [GameBooster]::Foreground().Id -eq $game.Id) {
        $fps = [double]$App.FrameLink.Fps; $low = [Math]::Min($fps, [double]$App.FrameLink.Low)
        $stats.Fps.Add($fps); if ($low -gt 0) { $stats.Bajos.Add($low) }
        if ((Get-Settings).MedirFps) { Add-GameLook $stats $game $fps $low }
    }
    $stats.Cpu.Add([int][GameBooster]::Cpu())
    $stats.Memoria = [Math]::Max($stats.Memoria, [int][GameBooster]::Memory())
    $stats.Frenados = [Math]::Max($stats.Frenados, [int]$game.Frenados)
}

# Además de los FPS, qué estaba pasando en la PC: con eso se encuentra la causa si el juego va mal.
function Add-GameLook($stats, $game, [double]$fps, [double]$low) {
    if ($stats.Vueltas % 3 -eq 1) { [GameEyes]::LookAsync() }
    $folder = Get-GameFolder $game.Ruta; $background = 0.0; $disk = 0.0
    if ($stats.Vueltas % 6 -eq 1) {
        foreach ($program in [ProcessBoard]::Last) {
            if ($program.Kind -eq 'Windows' -or $program.Name -in 'CleanIAApp', 'powershell' -or ([string]$program.File).StartsWith($folder, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $background += $program.Cpu; $disk += $program.Disk
            if ($program.Cpu -ge 1) { $seen = $stats.Cargan[$program.Name]; if (-not $seen) { $seen = $stats.Cargan[$program.Name] = @{ Suma = 0.0; Nombre = $program.Title; Ruta = $program.File; Mio = $program.Mine } }; $seen.Suma += $program.Cpu }
        }
        $stats.Repasos++; [ProcessBoard]::RefreshAsync()
    }
    if ($stats.Mira.Count -ge 2400) { $stats.Mira.RemoveAt(0) }
    if ($null -eq $App.VideoTotal) { $App.VideoTotal = try { Get-VideoMemory } catch { 0L } }
    $videoUse = if ($App.VideoTotal) { [Math]::Min(100, 100 * 1GB * [GameEyes]::Get('gpu-mem') / $App.VideoTotal) } else { 0 }
    $stats.Mira.Add(@{ Video = $videoUse; Fps = $fps; Bajo = $low; Placa = [GameEyes]::Get('gpu-uso'); Grados = [GameEyes]::Get('gpu-temp'); Memoria = [double][GameBooster]::Memory(); Fondo = $background; Disco = $disk })
    # Cada dos minutos de juego se mira cómo viene. Si va mal se aprieta ahí mismo: todo se deshace al salir.
    if ($stats.Mira.Count % 24) { return }
    $now = Get-GameMeasures @($stats.Mira.GetRange($stats.Mira.Count - 24, 24)) $stats.Hz $stats.Usual
    if ((Get-GameHealth $now).Mal) { $stats.Fuerte = $true; Start-GameBoost $game.Id $game.Ruta $true }
}

# Para contar los FPS sin que haya que pedirlo. Solo si Windows no va a mostrar su cartel en medio de la partida.
function Sync-GameLink {
    if ($captureDir) { return }
    if (-not $App.Game) { if ($App.LinkMine) { $App.LinkMine = $false; if (-not $App.PanelFree) { Stop-FrameLink } }; [GameEyes]::Close(); return }
    if ($App.FrameLink -or $App.LinkTried -eq $App.Game.Id -or -not (Get-Settings).MedirFps -or (Test-ElevationPrompt)) { return }
    $App.LinkTried = $App.Game.Id; $App.LinkMine = Start-FrameLink
    if ($App.LinkMine) { Close-GamePanel }
}

# Una partida corta no dice mucho: desde 5 minutos, Gemini la revisa.
function Complete-GameSession($done) {
    $stats = $App.GameStats; $App.GameStats = $null
    if (-not $done -or [int]$done.Minutos -lt 5) { return }
    $session = @{ Nombre = [string]$done.Nombre; Minutos = [int]$done.Minutos; Fps = 0; Bajo = 0; Cpu = 0; Memoria = 0; Frenados = 0 }
    if ($stats) {
        if ($stats.Fps.Count) { $session.Fps = [int][Math]::Round(($stats.Fps | Measure-Object -Average).Average); $sorted = @($stats.Bajos | Sort-Object); if ($sorted.Count) { $session.Bajo = [int][Math]::Round($sorted[[int][Math]::Floor($sorted.Count / 10)]) } }
        if ($stats.Cpu.Count) { $session.Cpu = [int][Math]::Round(($stats.Cpu | Measure-Object -Average).Average) }
        $session.Memoria = $stats.Memoria; $session.Frenados = $stats.Frenados
    }
    # Aparte: lo que lee Gemini de la partida no cambia.
    $heat = if ($stats -and $stats.Calor.Count) { $stats.Calor | Measure-Object -Average -Maximum }
    try {
        Add-GameSession ([string]$done.Ruta) @{ Minutos = $session.Minutos; Fps = $session.Fps; Bajo = $session.Bajo; Grados = [int]$heat.Average; Max = [int]$heat.Maximum }
        $tune = $stats -and (Get-Settings).MedirFps -and $stats.Mira.Count -ge 24
        if ($tune) { Start-GameTuning $done $stats }
        $worse = if (-not $tune) { Test-GameWarning ([string]$done.Ruta) }
        if ($worse) { Show-Balloon "$($worse.Nombre) anda peor que antes" "$($worse.Texto). Tocá para ver el historial." 'Herramientas' }
    } catch { Write-ErrorLog 'historial por juego' $_ $appVersion }
    Start-AutoSaveCopy
    [void](Start-GeminiReview 'partida' 0 $session)
}

function Start-GameTuning($done, $stats) {
    $turns = [Math]::Max(1, [int]$stats.Repasos)
    $heavy = @(foreach ($name in $stats.Cargan.Keys) { $one = $stats.Cargan[$name]; [pscustomobject]@{ Proceso = $name; Nombre = $one.Nombre; Ruta = $one.Ruta; Mio = $one.Mio; Cpu = [Math]::Round($one.Suma / $turns, 1) } })
    Start-QuietWork 'mejorar-juego' 'Complete-GameTuning $entrada.Ruta $entrada.Medido $entrada.Cargan' {
        param($r)
        $answer = @($r | Where-Object { $_ })[-1]; if (-not $answer) { return }
        if (@($answer.Limitar).Count) { Add-ProgramLimits @($answer.Limitar) }
        Start-GameFixes $true
        $note = Format-GameTuning $answer
        if ($note) { Set-Status "$($note.Titulo). $($note.Texto)" $(if ($answer.Mal) { 'warn' } else { 'accent' }); Send-UpdateNote @{ Titulo = $note.Titulo; Texto = $note.Texto; Etiqueta = 'juego' } }
    } @{ Ruta = [string]$done.Ruta; Medido = (Get-GameMeasures $stats.Mira $stats.Hz $stats.Usual); Cargan = $heavy }
}

# Los ajustes se miran de nuevo: entre la respuesta y el clic pudo cambiar algo.
function Start-AssistantPlan($elements) {
    if (-not $App.Loaded) { Set-Status 'Esperá a que termine de analizar la PC.' 'warn'; return }
    $App.PlanAsked = @($elements)
    [void](Start-Work 'Armando el plan…' '@{ Ajustes = @(Get-Tweaks) }' $null {
        param($r)
        $App.Tweaks = @(@($r)[-1].Ajustes); Fill-TweakList
        Show-AssistantPlan (Get-AssistantPlan $App.PlanAsked)
    })
}

# De lo elegido a cosas de verdad. Todo sale de las listas de la app, con los mismos cuidados que en cada página.
function Get-AssistantPlan($elements) {
    $keys = @{}; foreach ($kind in 'Cache', 'Sugerencia', 'Arranque', 'Ajuste', 'Modo') { $keys[$kind] = @($elements | Where-Object { $_.Tipo -eq $kind } | ForEach-Object { $_.Clave }) }
    $new = { param($kind, $id, $group, $name, $note, $bytes, $admin, $item) [pscustomobject]@{ Tipo = $kind; Id = $id; Grupo = $group; Nombre = [string]$name; Nota = [string]$note; Bytes = [long]$bytes; Admin = [bool]$admin; Elemento = $item } }
    foreach ($row in @($App.CacheRows | Where-Object { $_.Nombre -in $keys.Cache -and $_.Bytes -gt 0 -and -not $_.Entrada.Admin })) {
        & $new 'Cache' "cache|$($row.Nombre)" 'Limpieza' $row.Nombre $(if ($row.Abierta) { 'Está abierta: si no la cerrás antes, la salto.' } else { 'Se vuelve a crear sola.' }) $row.Bytes $false $row
    }
    foreach ($item in @($App.Suggestions | Where-Object { $_.Categoria -in $keys.Sugerencia -and $_.Confianza -eq 'Alta' })) {
        & $new 'Sugerencia' "sugerencia|$($item.Id)" $(if ($item.Accion -eq 'Unificar') { 'Unificar' } else { 'A la cuarentena' }) $item.Nombre "$($item.Motivo)." $item.Bytes $false $item
    }
    foreach ($entry in @($App.Startup | Where-Object { $_.Id -in $keys.Arranque -and $_.Encendido -and -not $_.Cuidado })) {
        & $new 'Arranque' "arranque|$($entry.Id)" 'Arranque' "Que $($entry.Nombre) no se abra solo" $(if ($entry.Motivo) { $entry.Motivo } else { 'Sigue instalado: lo abrís cuando lo necesites.' }) 0 $entry.Admin $entry
    }
    foreach ($tweak in @($App.Tweaks | Where-Object { $_.Id -in $keys.Ajuste -and $_.Estado -ne 'Bien' -and $_.Grupo -ne 'Seguridad' })) { & $new 'Ajuste' $tweak.Id $tweak.Grupo $tweak.Nombre $tweak.Costo 0 $tweak.Admin $tweak }
    $settings = Get-Settings
    if ('dormir' -in $keys.Modo -and -not $settings.DormirFondo) { & $new 'Modo' 'dormir' 'Segundo plano' 'Dormir lo que no uso' 'Lo que no usás trabaja al mínimo, sin cerrarse. Se despierta al abrirlo.' 0 $false $null }
    if ('juego' -in $keys.Modo -and -not $settings.ModoJuego) { & $new 'Modo' 'juego' 'Juegos' 'Activar el modo juego' "Al abrir un juego, lo demás trabaja al mínimo.$(if (-not $settings.Bandeja) { ' Activa también el piloto automático, que limpia lo seguro.' })" 0 $false $null }
}

function Show-AssistantPlan($plan) {
    $plan = @($plan | Where-Object { $_ })
    if (-not $plan.Count) { [void](Show-Dialog 'Plan de Gemini' 'Ya está todo hecho: no queda nada de lo que propuso para cambiar.' 'Entendido'); return }
    $list = New-DialogList @(@('Qué', 270), @('Sección', 130), @('Tamaño', 85, $true), @('Qué pasa', 380)) 0 ([Math]::Min(7, $plan.Count) + 2) 900
    $list.CheckBoxes = $true; $list.DetailColumn = 3; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($item in $plan) {
        $row = New-Object Windows.Forms.ListViewItem($item.Nombre)
        [void](Add-Cell $row $item.Grupo); [void](Add-Cell $row $(if ($item.Bytes) { Format-Size $item.Bytes } else { '—' }) $item.Bytes); [void](Add-Cell $row $item.Nota)
        $row.ToolTipText = "$($item.Nombre): $($item.Nota)"; $row.Tag = $item; $row.Checked = $true
        [void]$list.Items.Add($row)
    }
    $App.PlanMarked = $plan
    $list.Add_ItemChecked({ $App.PlanMarked = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    $kinds = @($plan | ForEach-Object { $_.Tipo } | Select-Object -Unique)
    $text = 'Lo eligió Gemini con los datos de tu PC. Destildá lo que no quieras: solo hago lo marcado.'
    if ('Cache' -in $kinds) { $text += ' La limpieza no se puede deshacer, pero los programas vuelven a crear eso solos.' }
    if ('Sugerencia' -in $kinds) { $text += " Lo que va a la cuarentena lo podés restaurar durante $([int](Get-Settings).DiasCuarentena) días." }
    if (@($kinds | Where-Object { $_ -in 'Ajuste', 'Arranque', 'Modo' }).Count) { $text += ' Los cambios de Windows y del arranque se pueden deshacer.' }
    if (@($plan | Where-Object Admin).Count) { $text += ' Windows te puede pedir permiso.' }
    if (-not (Show-Dialog 'Plan de Gemini' $text 'Hacer lo marcado' 'Cancelar' $false $list 950)) { return }
    Invoke-AssistantPlan $plan @($App.PlanMarked)
}

function Invoke-AssistantPlan($plan, $chosen) {
    if (-not @($chosen).Count) { Set-Status 'No marcaste nada, así que no cambié nada.'; return }
    $pick = { param($kind) @($chosen | Where-Object { $_.Tipo -eq $kind } | ForEach-Object { $_.Elemento }) }
    # La IA local aprende de lo que se ofreció, también de lo que la persona destildó.
    $tune = @($plan | Where-Object { $_.Tipo -in 'Ajuste', 'Arranque' })
    $App.PlanModes = @($chosen | Where-Object { $_.Tipo -eq 'Modo' } | ForEach-Object { $_.Id })
    $work = '$out = @{ Limpieza = @(); Cambios = @() }; if (@($entrada.Filas).Count) { $out.Limpieza = @(Invoke-CacheClean $entrada.Filas $progress ''Manual'') }; $out.Movidos = @(& {' + "`r`n$quarantineWork`r`n" +
        '}); if (@($entrada.Ids).Count) { $out.Cambios = @(Invoke-SystemPlan $entrada.Plan $entrada.Ids $entrada.Nivel $progress) }; $out.Ajustes = @(Get-Tweaks); $out'
    $data = @{ Filas = @(& $pick 'Cache'); Items = @(& $pick 'Sugerencia'); Learn = $true; Plan = $tune; Ids = @($chosen | Where-Object { $_.Tipo -in 'Ajuste', 'Arranque' } | ForEach-Object { $_.Id }); Nivel = $(if ($App.Tune) { $App.Tune.Carga.Nivel } else { 0 }) }
    [void](Start-Work 'Haciendo el plan…' $work $data { param($r) Complete-AssistantPlan (@($r)[-1]) })
}

function Complete-AssistantPlan($answer) {
    $App.Tweaks = @($answer.Ajustes)
    if ('dormir' -in $App.PlanModes) { Set-Sleep $true }
    if ('juego' -in $App.PlanModes) { Enable-GameMode }
    $clean = @($answer.Limpieza); $moved = @($answer.Movidos); $changes = @($answer.Cambios)
    $parts = @()
    if ($clean.Count) { $App.LastClean = $clean; Set-Shown $UI.CleanDetail $true; $parts += "Liberé $(Format-Size ([long](($clean | Measure-Object Bytes -Sum).Sum)))." }
    $okMoved = @($moved | Where-Object Ok); $okChanges = @($changes | Where-Object Ok).Count + @($App.PlanModes).Count
    $kept = @($okMoved | Where-Object { -not $_.Unificado }); $joined = @($okMoved | Where-Object { $_.Unificado })
    if ($kept.Count) { $parts += "Moví $($kept.Count) a la cuarentena ($(Format-Size ([long](($kept | Measure-Object Bytes -Sum).Sum))))." }
    if ($joined.Count) { $parts += "Unifiqué $($joined.Count) repetidos." }
    if ($okChanges) { $parts += "Hice $okChanges $(if ($okChanges -eq 1) { 'cambio' } else { 'cambios' }) en Windows y la app." }
    $skipped = @($clean | Where-Object Omitida | ForEach-Object Nombre | Select-Object -Unique)
    if ($skipped.Count) { $parts += "Salté $($skipped -join ', '): estaba en uso." }
    $failed = @(@($moved | Where-Object { -not $_.Ok } | ForEach-Object { "$($_.Nombre) ($($_.Error))" }) + @($changes | Where-Object { -not $_.Ok } | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }))
    if ($failed.Count) { $parts += "No pude con $($failed -join ', ')." }
    $restart = @($changes | Where-Object Ok | ForEach-Object { $_.Reinicio })
    if ('equipo' -in $restart) { $parts += 'Reiniciá la compu para terminar.' } elseif ('sesion' -in $restart) { $parts += 'Cerrá la sesión y volvé a entrar para terminar.' }
    if (-not $parts.Count) { $parts += 'No hizo falta cambiar nada.' }
    $text = $parts -join ' '
    # Queda en la charla: así Gemini sabe qué se hizo si se le sigue preguntando.
    if (-not $App.Assist.Job) { $App.Assist.Charla.Add([pscustomobject]@{ Quien = 'asistente'; Texto = "Plan hecho. $text"; Accion = ''; Elementos = @(); Fallo = $false; Hecho = $true }); Show-Chat; Update-AssistantControls }
    Fill-TweakList; Start-TuneRefresh
    $App.AfterRefreshStatus = $text
    Start-Refresh
}

function Show-AssistantData {
    [void](Start-Assistant 'datos' 'Juntando lo que ve el asistente…' 'Get-FreshContext $entrada' (Get-AssistantData) {
        param($r, $failure)
        if ($failure) { Show-Error $failure; return }
        Show-AssistantDataDialog ([string]@($r)[-1])
    })
}

function Show-AssistantDataDialog([string]$text) {
    $box = New-Object Windows.Forms.TextBox
    $box.Multiline = $true; $box.ReadOnly = $true; $box.ScrollBars = 'Vertical'; $box.Font = $Fonts.Body; $box.TabStop = $false
    $box.Text = $text -replace "`r?`n", "`r`n`r`n"
    $field = New-Field $box 12 10
    $field.Size = New-Object Drawing.Size((S 652), (S 330))
    [void](Show-Dialog 'Qué ve el asistente' 'Con cada pregunta mando este resumen, lo que escribiste y lo último de la charla al servidor de la app, que se lo pasa a Gemini. No lleva rutas, nombres de tus archivos ni tu usuario.' 'Entendido' '' $false $field 700)
}

# ---- Analizar mi PC

function Start-SystemAnalysis {
    if (-not $App.Loaded) { Set-Status 'Esperá a que termine de analizar los programas.' 'warn'; return }
    Hide-TuneBanner
    [void](Start-Work 'Analizando tu PC…' 'Get-SystemAnalysis $entrada.Arranque $progress' @{ Arranque = @($App.Startup) } { param($r) $App.Tune = @($r)[-1]; $App.Tweaks = @($App.Tune.Ajustes); Fill-TweakList; Update-TuneCard; [void](Start-GeminiReview 'optimizar' 0.5); Show-SystemAnalysis $App.Tune })
}

function Show-SystemAnalysis($tune) {
    $facts = $tune.Hechos
    $text = "$($facts.Windows) · $(Format-Size $facts.Ram) de memoria · $($facts.Nucleos) hilos · Windows en $(if ($facts.Disco) { $facts.Disco } else { 'disco' }) con $($facts.DiscoLibre) % libre.`n"
    $text += "Tu PC está $($tune.Carga.Nombre)$(if (@($tune.Carga.Motivos).Count) { ": $(@($tune.Carga.Motivos) -join ', ')" })."
    foreach ($tip in @($tune.Consejos)) { $text += "`n•  $tip" }
    $plan = @($tune.Plan)
    if (-not $plan.Count) { [void](Show-Dialog 'Análisis de tu PC' "$text`n`nNo encontré nada más para aligerar: los ajustes que convienen ya están hechos." 'Entendido' '' $false $null 620); return }
    $text += "`n`nMarqué lo que te conviene. No toco la Microsoft Store, tus programas, Defender ni las actualizaciones. Todo se puede deshacer."
    $text += if ($tune.ConIA) { ' La IA ya tuvo en cuenta lo que elegiste antes.' } elseif ($tune.Instalada) { ' La IA aprende de lo que dejes marcado.' } else { ' Si instalás la IA local en Ajustes, aprende de lo que elijas.' }
    $list = New-DialogList @(@('Mejora', 290), @('Para qué', 120), @('Qué se pierde', 410)) 0 ([Math]::Min(6, $plan.Count) + 2) 850
    $list.CheckBoxes = $true; $list.DetailColumn = 2; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($item in $plan) {
        $row = New-Object Windows.Forms.ListViewItem([string]$item.Nombre)
        [void](Add-Cell $row $item.Grupo); [void](Add-Cell $row $item.Costo)
        $row.ToolTipText = Join-Tip @($item.Nombre, $item.Costo) ': '; $row.Tag = $item; $row.Checked = [bool]$item.Marcado
        [void]$list.Items.Add($row)
    }
    $App.PlanChoice = @($plan | Where-Object { $_.Marcado } | ForEach-Object { $_.Id })
    $list.Add_ItemChecked({ $App.PlanChoice = @($this.CheckedItems | ForEach-Object { $_.Tag.Id }) })
    if (-not (Show-Dialog 'Análisis de tu PC' $text 'Optimizar ahora' 'Cancelar' $false $list 900)) { return }
    $ids = @($App.PlanChoice)
    if (-not $ids.Count) { Set-Status 'No marcaste nada, así que no cambié nada.'; return }
    [void](Start-Work 'Optimizando tu PC…' '$done = @(Invoke-SystemPlan $entrada.Plan $entrada.Ids $entrada.Nivel $progress); @{ Resultados = $done; Ajustes = @(Get-Tweaks); Arranque = @($done | Where-Object { -not $_.Id }).Count }' @{ Plan = $plan; Ids = $ids; Nivel = $tune.Carga.Nivel } {
        param($r)
        $answer = @($r)[-1]
        $limits = @($plan | Where-Object { $_.Tipo -eq 'Limite' -and $_.Id -in $App.PlanChoice })
        if ($limits.Count) { Add-ProgramLimits @($limits | ForEach-Object { $_.Elemento }); $answer.Resultados = @($answer.Resultados) + @($limits | ForEach-Object { [pscustomobject]@{ Id = ''; Nombre = $_.Nombre; Ok = $true; Motivo = ''; Reinicio = '' } }) }
        if ('solo' -in $App.PlanChoice) { Set-AutoOptimize $true $true; $answer.Resultados = @($answer.Resultados) + [pscustomobject]@{ Id = ''; Nombre = 'Revisar la carga cada tanto'; Ok = $true; Motivo = ''; Reinicio = '' } }
        if ('cerrar' -in $App.PlanChoice) { Set-CloseUnused $true $true; $answer.Resultados = @($answer.Resultados) + [pscustomobject]@{ Id = ''; Nombre = 'Cerrar lo que no uso'; Ok = $true; Motivo = ''; Reinicio = '' } }
        if ('dormir' -in $App.PlanChoice) { Set-Sleep $true; $answer.Resultados = @($answer.Resultados) + [pscustomobject]@{ Id = ''; Nombre = 'Dormir lo que no uso'; Ok = $true; Motivo = ''; Reinicio = '' } }
        Complete-Tweaks $r 'hice' 'hice'
        if ($answer.Arranque) { $text = $UI.StatusText.Text; $role = $UI.StatusText.Tag; Start-Refresh; $App.AfterRefreshStatus = $text }
    })
}

# La primera vez que se usa en esta PC analiza sola, sin cambiar nada, y lo cuenta en Inicio.
function Start-FirstAnalysis {
    if ($captureDir) { return }
    if ((Get-Settings).AnalisisVisto) {
        Start-QuietWork 'analisis' 'Get-SecurityState' { param($r) $App.Security = @($r)[-1]; Update-TuneBanner }
    } else {
        Start-QuietWork 'analisis' '@{ Analisis = Get-SystemAnalysis; Seguridad = Get-SecurityState }' {
            param($r) $App.FirstTune = @($r)[-1].Analisis; $App.Security = @($r)[-1].Seguridad; Update-TuneBanner
        }
    }
}

function Update-TuneBanner {
    $state = $App.Security
    $count = if ($App.FirstTune) { @($App.FirstTune.Plan | Where-Object { $_.Marcado }).Count } else { 0 }
    $App.TuneNotice = if ($state -and $state.Modos.defender -eq 'apagado' -and -not $state.OtroAntivirus -and -not $App.DefenderLater) { 'defender' } elseif ($count) { 'analisis' } else { '' }
    if ($App.TuneNotice -eq 'defender') {
        $UI.TuneTitle.Text = 'Defender está apagado'; $UI.TuneText.Text = 'Encendelo apenas termines de instalar.'; $UI.TuneButton.Text = 'Encender'
    } elseif ($count) {
        $UI.TuneTitle.Text = if ($count -eq 1) { 'Encontré 1 mejora para tu PC' } else { "Encontré $count mejoras para tu PC" }
        $UI.TuneText.Text = 'Miralas antes: todavía no cambié nada.'; $UI.TuneButton.Text = 'Ver mejoras'
    }
    $UI.TuneButton.Size = $UI.TuneButton.GetPreferredSize([Drawing.Size]::Empty)
    Set-Shown $UI.TuneBanner ([bool]$App.TuneNotice); Set-Shown $UI.TuneGap ([bool]$App.TuneNotice)
}

function Hide-TuneBanner {
    if ($App.TuneNotice -eq 'defender') { $App.DefenderLater = $true } else { $App.FirstTune = $null; Update-Setting 'AnalisisVisto' (Get-Date).ToString('o') }
    Update-TuneBanner
}

function Open-TuneBanner {
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    if ($App.TuneNotice -eq 'defender') { Start-SecurityChange @(@{ Id = 'defender'; Modo = 'encendido' }); return }
    Show-Page 'Optimizar'; Start-SystemAnalysis
}

# ---- Defender, actualizaciones y aislamiento del núcleo

function Show-Security {
    [void](Start-Work 'Mirando cómo está la seguridad…' 'Get-SecurityState' $null { param($r) $App.Security = @($r)[-1]; Show-SecurityDialog $App.Security })
}

function Show-SecurityDialog($state) {
    $controls = @(Get-ModeCatalog $state.Edicion)
    $panel = New-Box 'None' 0 ''
    $panel.Dock = 'None'; $panel.Size = New-Object Drawing.Size((S 640), (S (100 * $controls.Count)))
    $App.ModeBoxes = @{}
    for ($i = 0; $i -lt $controls.Count; $i++) {
        $control = $controls[$i]
        $name = New-Label $control.Nombre $Fonts.Strong
        $name.Location = New-Object Drawing.Point(0, (S (100 * $i + 5)))
        $combo = New-Combo 290
        $combo.Location = New-Object Drawing.Point((S 350), (S (100 * $i)))
        $combo.AccessibleName = $control.Nombre
        foreach ($mode in $control.Modos) { [void]$combo.Items.Add($mode.Nombre) }
        if ($control.Id -eq 'actualizaciones' -and $state.Cambiado) { [void]$combo.Items.Add('Como estaban antes de usar la app') }
        $detail = New-Label '' $Fonts.Small 'muted' $false
        $detail.Location = New-Object Drawing.Point(0, (S (100 * $i + 38))); $detail.Size = New-Object Drawing.Size((S 640), (S 54))
        $combo.Tag = @{ Control = $control; Detalle = $detail }
        $combo.Add_SelectedIndexChanged({
            $mode = @($this.Tag.Control.Modos)[$this.SelectedIndex]
            $this.Tag.Detalle.Text = if ($mode) { $mode.Que } else { 'Vuelve a poner lo que había antes de que yo cambiara algo.' }
        })
        $combo.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@($control.Modos | ForEach-Object { $_.Id }), $state.Modos[$control.Id]))
        $App.ModeBoxes[$control.Id] = @{ Combo = $combo; Antes = $combo.SelectedIndex; Control = $control; Elegido = $combo.SelectedIndex }
        $combo.Name = $control.Id
        $combo.Add_SelectedIndexChanged({ $App.ModeBoxes[$this.Name].Elegido = $this.SelectedIndex })
        $panel.Controls.AddRange(@($name, $combo, $detail))
    }
    $text = 'Elegí cómo lo querés. Queda así hasta que lo cambies, también después de reiniciar.'
    if ($state.OtroAntivirus) { $text += ' Tenés otro antivirus a cargo: por eso Defender descansa.' }
    if ($state.ServicioApagado) { $text += ' Otro programa apagó el servicio de actualizaciones, y eso también frena la Microsoft Store: al cambiar esta opción lo vuelvo a habilitar.' }
    if ($state.Edicion.Home) { $text += ' Tu Windows es Home: Microsoft garantiza las opciones de actualizaciones solo en Pro, así que puede no respetarlas.' }
    if (-not (Show-Dialog 'Seguridad y actualizaciones' $text 'Guardar' 'Cancelar' $false $panel 690)) { return }
    $choices = @(); $undo = $false
    foreach ($box in @($App.ModeBoxes.Values | Where-Object { $_.Elegido -ne $_.Antes })) {
        $mode = @($box.Control.Modos)[$box.Elegido]
        if (-not $mode) { $undo = $true; continue }
        if ($box.Control.Id -eq 'defender' -and $mode.Id -eq 'apagado' -and $state.Candado) { Show-TamperHelp; continue }
        if ($mode.Riesgo -and -not (Show-Dialog "$($box.Control.Nombre): $($mode.Nombre.ToLower())" "$($mode.Riesgo)`n`nLo podés volver atrás desde acá cuando quieras." 'Sí, cambiarlo' 'Dejarlo como está' $true $null 560)) { continue }
        $choices += @{ Id = $box.Control.Id; Modo = $mode.Id }
    }
    if ($choices.Count -or $undo) { Start-SecurityChange $choices $undo }
}

# Con esa protección encendida, Windows no deja que ningún programa apague Defender. La apaga la persona, en la pantalla de Windows.
function Show-TamperHelp {
    $text = "Windows tiene activada la «Protección contra alteraciones», que impide que un programa apague el antivirus. La tenés que apagar vos:`n`n1.  Tocá «Abrir Seguridad de Windows».`n2.  En «Configuración de antivirus y protección contra amenazas», entrá en «Administrar la configuración».`n3.  Apagá «Protección contra alteraciones».`n4.  Volvé acá y elegí de nuevo «Apagado».`n`nSi es por un solo programa, es más seguro excluir su carpeta: está en el menú Seguridad."
    if (Show-Dialog 'Falta un paso en Windows' $text 'Abrir Seguridad de Windows' 'Cerrar' $false $null 580) { Start-Process 'windowsdefender://threatsettings' }
}

function Start-SecurityChange($choices, [bool]$undo = $false) {
    [void](Start-Work 'Cambiando la seguridad…' '$done = @(); if ($entrada.Volver) { $done += @(Undo-Tweaks @("actualizaciones") $progress) }; if (@($entrada.Modos).Count) { $done += @(Set-SystemModes $entrada.Modos $progress) }; @{ Resultados = $done; Seguridad = Get-SecurityState }' @{ Modos = @($choices); Volver = $undo } {
        param($r)
        $answer = @($r)[-1]
        $App.Security = $answer.Seguridad; $App.DefenderLater = $false
        if ($null -ne $App.Tweaks) { Fill-TweakList }
        Update-TuneBanner
        $ok = @($answer.Resultados | Where-Object { $_.Ok }); $failed = @($answer.Resultados | Where-Object { -not $_.Ok })
        $text = if ($ok.Count) { "Listo. $(@($ok | ForEach-Object { $_.Nombre }) -join '. ')." } else { 'No cambió nada.' }
        if (@($ok | Where-Object { $_.Reinicio -eq 'equipo' }).Count) { $text += ' Reiniciá la compu para terminar.' }
        if ($failed.Count) { $text += ' No pude con ' + (@($failed | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ') + '.' }
        Set-Status $text $(if ($failed.Count) { 'warn' } else { 'accent' })
    })
}

function Add-DefenderFolder {
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Elegí la carpeta del programa que Defender frena por error'
    if ($dialog.ShowDialog($form) -eq 'OK') { Add-DefenderExclusion $dialog.SelectedPath }
}

function Add-DefenderFile {
    $dialog = New-Object Windows.Forms.OpenFileDialog
    $dialog.Title = 'Elegí el archivo que Defender frena por error'
    $dialog.DereferenceLinks = $true
    if ($dialog.ShowDialog($form) -eq 'OK') { Add-DefenderExclusion $dialog.FileName }
}

function Add-DefenderExclusion([string]$path) {
    try { $path = Test-ExclusionPath $path } catch { [void](Show-Dialog 'Esa no' $_.Exception.Message 'Entendido'); return }
    $text = "Windows pide que la agregues vos. Te copio la ruta y te abro la pantalla:`n$path`n`n1.  Bajá hasta «Exclusiones» y tocá «Agregar o quitar exclusiones».`n2.  Tocá «Agregar exclusión» y elegí «Carpeta» o «Archivo».`n3.  Pegá la ruta con Ctrl+V.`n`nDefender no va a revisar nada de lo que haya ahí. Hacelo solo si bajaste el programa de su página oficial. Si ya lo mandó a su cuarentena, restauralo desde «Historial de protección»."
    if (-not (Show-Dialog 'Excluir de Defender' $text 'Copiar y abrir' 'Cancelar' $false $null 600)) { return }
    try { [Windows.Forms.Clipboard]::SetText($path) } catch { }
    Start-Process 'windowsdefender://threatsettings'
    Set-Status 'Copié la ruta: pegala en las exclusiones de Windows.' 'accent'
}

# ---- Rendimiento en vivo

# Mide aparte y solo con la página a la vista: al irse, al minimizar o en la bandeja no gasta nada.
$UI.PerfTimer = New-Object Windows.Forms.Timer
$UI.PerfTimer.Interval = 250
$UI.PerfTimer.Add_Tick({ Watch-PerfPage })
$UI.Pages['Rendimiento'].Add_VisibleChanged({ if ($this.Visible -and $App.Perf -and -not $captureDir) { $UI.PerfTimer.Start() } })

function Open-PerfPage {
    if ($captureDir) { return }
    if (-not $App.Perf) { $App.Perf = New-Object PerfMonitor }
    if (-not $App.PerfNames.Count) {
        $App.PerfNames.cpu = ([string](Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue).ProcessorNameString).Trim()
        Start-QuietWork 'piezas' 'Get-Hardware' { param($r) $found = @($r | Where-Object { $_ })[-1]; if ($found) { $App.PerfNames.gpu = [string]$found.Placa; $App.PerfNames.modulos = [int]$found.Modulos; if ($App.Perf) { Update-PerfPage $false $false } } }
    }
    $UI.PerfTimer.Start(); Watch-PerfPage
}

function Watch-PerfPage {
    $shown = $form.Visible -and $UI.Pages['Rendimiento'].Visible
    if ($shown -and $form.WindowState -ne 'Minimized') {
        $App.Perf.Start(); $UI.PerfScene.Spinning = $UI.PerfFans.Spinning = $UI.PerfCoolers.Spinning = $true
        $count = $App.Perf.Count
        if ($count -ne $App.PerfSeen) { $App.PerfSeen = $count; Update-PerfPage $true $false }
        return
    }
    $App.Perf.Stop(); $UI.PerfScene.Spinning = $UI.PerfFans.Spinning = $UI.PerfCoolers.Spinning = $false
    # Minimizada, el reloj queda para notar cuándo vuelve.
    if (-not $shown) { $UI.PerfTimer.Stop() }
}

function Select-PerfPart([string]$id) {
    if ($App.PerfPart -eq $id) { return }
    $App.PerfPart = $id
    foreach ($tile in $UI.PerfTiles.Values) { $tile.Chosen = $tile.Name -eq $id }
    foreach ($part in $UI.PerfScene, $UI.PerfChart, $UI.PerfRows) { Set-Colors $part }
    Set-PerfView
    if ($App.Perf) { $App.Perf.Focus = $id }
    Update-PerfPage $false $true
}

# Lo medido, o los datos de ejemplo de las capturas: Datos (lo último), Series, Nucleos, Red y Programas.
# La refrigeración ocupa menos que los programas: lo que sobra es para los ventiladores.
function Set-PerfRoom {
    $high = S $(if ($App.PerfPart -ne 'vent') { 196 } elseif ($UI.PerfScene.Width -lt (S 200)) { 172 } else { 136 })
    if ($perfUse.Height -ne $high) { $perfUse.Height = $high }
    $UI.PerfCoolers.Width = [int]($perfUse.Width * $(if ($UI.PerfCoolers.Count -gt 1) { 0.44 } else { 0.24 }))
}

# Los ventiladores usan las mismas dos tarjetas que las demás piezas, con otro contenido.
function Set-PerfView {
    $fans = $App.PerfPart -eq 'vent'
    $reader = if ($App.PerfSample) { $App.PerfSample.Lector } else { -not $launcherPath -or -not $App.Perf -or $App.Perf.Count -eq 0 -or $App.Perf.Reader }
    foreach ($pair in @($UI.PerfMain, (-not $fans)), @($UI.PerfFans, $fans), @($UI.PerfCoolers, (-not $fans -and $UI.PerfCoolers.Count -gt 0 -and $perfUse.Width -ge (S 620))), @($UI.PerfRoom, (-not $fans -and $UI.PerfCoolers.Count -gt 0 -and $perfUse.Width -ge (S 620))), @($UI.PerfRows, (-not $fans)), @($UI.PerfHealth, $fans), @($perfLimit, ($App.PerfPart -notin 'red', 'vent')), @($UI.PerfReader, ($fans -and -not $reader)), @($UI.PerfGuide, $fans), @($UI.PerfSpeed, ($fans -and $reader)), @($UI.PerfLiquid, ($fans -and $reader))) {
        # Visible dice que no si la página está oculta: se compara con lo último que se pidió.
        if ($pair[0].AccessibleDescription -ne "$($pair[1])") { $pair[0].AccessibleDescription = "$($pair[1])"; Set-Shown $pair[0] $pair[1] }
    }
    Set-PerfRoom
}

# Paso a paso para conectar los ventiladores del gabinete. Los dibujos son de FanGuide, en Ayudantes.cs: uno por paso.
$fanSteps = @(
    @('Así queda todo', 'Los ventiladores del gabinete van al módulo. Del módulo salen dos cables: uno a la fuente, que le da corriente, y otro a la placa madre, que maneja la velocidad.', 'Si tu gabinete no trae módulo, enchufá cada ventilador a la placa madre: mirá el paso 5.'),
    @('Apagá y desenchufá', 'Apagá la PC, poné la llave de la fuente en O y sacá el cable de la pared. Después apretá el botón de encendido unos segundos, para que se descargue.', 'Tocá una parte de metal del gabinete antes de agarrar los cables: descarga la electricidad estática.'),
    @('Los ventiladores, al módulo', 'El módulo suele estar atrás, del otro lado de la placa madre. Enchufá ahí cada ventilador. La guía del enchufe entra de un solo lado: no hagas fuerza.', 'Usá solo el módulo que vino con tu gabinete. Si el enchufe es de otra forma, es propio de esa marca.'),
    @('Corriente para el módulo', 'Buscá en la fuente un cable SATA de corriente, chato y ancho, y conectalo al módulo. Algunos usan uno de 4 patas grandes, llamado Molex.', 'Si tu módulo no tiene esta entrada, se alimenta de la placa madre. Fijate en su manual cuántos ventiladores soporta.'),
    @('El módulo, a la placa madre', 'Llevá el cable de 4 agujeros del módulo a un conector que diga SYS_FAN o CHA_FAN. El nombre está impreso al lado. Uno de 3 agujeros también entra, siguiendo la guía.', 'No uses CPU_FAN: es para el ventilador o la bomba del procesador.'),
    @('Las luces van aparte', 'Si tienen luces, llevan otro cable. El de 3 pines va al conector de 5V, que suele decir ARGB, ADD_GEN o JRAINBOW.', 'Nunca lo enchufes en el de 12V, de 4 pines: puede quemar las luces para siempre.'),
    @('Prendé y miralo acá', 'Cerrá el gabinete, enchufá la PC y prendela. Abrí Rendimiento, «Ventiladores»: el nuevo aparece solo.', 'Con un módulo es normal ver uno solo por todos: la mayoría informa las vueltas de uno. Si gira y no aparece, tu módulo no informa la velocidad.'))

function Set-FanStep([int]$step) {
    $guide = $App.FanGuide; $guide.Dibujo.Step = $step; $step = $guide.Dibujo.Step; $words = $fanSteps[$step]
    $guide.Paso.Text = 'Paso {0} de {1}' -f ($step + 1), $fanSteps.Count
    $guide.Titulo.Text = $words[0]; $guide.Texto.Text = $words[1]; $guide.Ojo.Text = $words[2]; $guide.Dibujo.AccessibleName = "$($words[0]). $($words[1])"
    $guide.Texto.Top = $guide.Titulo.Bottom + (S 10); $guide.Ojo.Top = $guide.Texto.Bottom + (S 14)
    $guide.Antes.Enabled = $step -gt 0; $guide.Sigue.Enabled = $step -lt $fanSteps.Count - 1
}

function Show-FanGuide([int]$first = 0) {
    $panel = New-Box 'None' 0 ''; $panel.Dock = 'None'; $panel.Size = New-Object Drawing.Size((S 752), (S 330))
    $draw = New-Object FanGuide; $draw.Zoom = $App.Scale; $draw.SmallFont = $Fonts.Small; $draw.StrongFont = $Fonts.Strong; $draw.SetBounds(0, 0, (S 448), (S 330))
    $count = New-Label '' $Fonts.Small 'muted'; $title = New-Label '' $Fonts.Section; $text = New-Label '' $Fonts.Body; $care = New-Label '' $Fonts.Body 'warn'
    $y = 4; foreach ($label in $count, $title, $text, $care) { $label.MaximumSize = New-Object Drawing.Size((S 284), 0); $label.Location = New-Object Drawing.Point((S 468), (S $y)); $y += 22 }
    $before = New-Button 'Anterior' '' $false $false; $before.Location = New-Object Drawing.Point((S 468), (S 292)); $before.Add_Click({ Set-FanStep ($App.FanGuide.Dibujo.Step - 1) })
    $next = New-Button 'Siguiente' '' $true $false; $next.Location = New-Object Drawing.Point(($before.Right + (S 8)), (S 292)); $next.Add_Click({ Set-FanStep ($App.FanGuide.Dibujo.Step + 1) })
    $panel.Controls.AddRange(@($draw, $count, $title, $text, $care, $before, $next))
    $App.FanGuide = @{ Dibujo = $draw; Paso = $count; Titulo = $title; Texto = $text; Ojo = $care; Antes = $before; Sigue = $next }
    Set-FanStep $first
    [void](Show-Dialog 'Conectar los ventiladores del gabinete' 'Si tu gabinete trae ventiladores que no aparecen acá, puede que falte conectarlos a la placa madre.' 'Cerrar' '' $false $panel 800)
    $App.FanGuide = $null
}

# Instala el servicio que lee la placa madre (Launcher.cs, --sensores). Windows pide permiso una sola vez.
function Install-FanReader([bool]$newer = $false) {
    if ($App.ReaderSetup) { return }
    $text = "Para leer los ventiladores y la temperatura del procesador hace falta un controlador de Windows. Instalo PawnIO, que es libre y está firmado, y un lector chico basado en LibreHardwareMonitor.`n`nTrabaja mientras mirás esta página. Si elegís una velocidad para tus ventiladores, queda trabajando y arranca con Windows para mantenerla.`n`nSe quita desde Aplicaciones instaladas de Windows: «NitroSweep - lector de ventiladores»."
    if ($newer) { $text = 'El lector que tenés instalado solo mira los ventiladores. El nuevo también puede cambiarles la velocidad, con un mínimo seguro y a pleno si algo se calienta.' }
    if (-not (Show-Dialog $(if ($newer) { 'Actualizar el lector de ventiladores' } else { 'Ver los ventiladores de la placa madre' }) $text $(if ($newer) { 'Actualizar' } else { 'Instalar' }) 'Ahora no' $true $null 520)) { return }
    try { $options = @{ FilePath = $launcherPath; ArgumentList = '--sensores'; WindowStyle = 'Hidden'; PassThru = $true }; if (-not (Test-Elevated)) { $options.Verb = 'RunAs' }; $App.ReaderSetup = Start-Process @options -ErrorAction Stop }
    catch { Set-Status 'No diste permiso: sigo mostrando solo los de la placa de video.' 'warn'; return }
    $UI.PerfReader.Enabled = $false; Set-Status 'Instalando el lector de ventiladores…'
    $check = New-Object Windows.Forms.Timer; $check.Interval = 500
    $check.Add_Tick({
        if (-not $App.ReaderSetup.HasExited) { return }
        $this.Stop(); $this.Dispose(); $code = $App.ReaderSetup.ExitCode; $App.ReaderSetup = $null; $UI.PerfReader.Enabled = $true; $App.FanSent = $null
        if ($code -eq 0) { Set-Status 'Listo: en unos segundos aparecen los ventiladores de la placa madre.' 'accent' } else { Set-Status 'No pude instalar el lector de ventiladores. Probá de nuevo o reiniciá la PC.' 'warn' }
    })
    $check.Start()
}

# ---- La velocidad de los ventiladores. La aplica y la vigila el servicio; acá se elige y se guarda.
$fanSpeeds = [ordered]@{ auto = 'Automática: la decide tu PC'; p30 = 'Silenciosa · 30 %'; p45 = 'Lenta · 45 %'; p60 = 'Intermedia · 60 %'; p80 = 'Rápida · 80 %'; p100 = 'Máxima · 100 %'; juego = 'Rápida solo al jugar'; propia = 'Personalizada' }

function New-FanPick($panel, [string]$key, [string]$name, [string]$choice, [double]$y) {
    $label = New-Label $name $Fonts.Body '' $false; $label.AutoEllipsis = $true; $label.TextAlign = 'MiddleLeft'; $label.SetBounds((S 0), (S $y), (S 176), (S 30))
    $combo = New-Combo 226; $combo.DropDownStyle = 'DropDownList'; $combo.Location = New-Object Drawing.Point((S 184), (S $y)); $combo.AccessibleName = $name
    foreach ($text in $fanSpeeds.Values) { [void]$combo.Items.Add([Idioma]::T($text)) }
    $number = New-Object ModernNumber; $number.Maximum = 100; $number.Minimum = 30; $number.Font = $Fonts.Body; $number.SetBounds((S 420), (S $y), (S 84), (S 29)); $number.AccessibleName = "$name %"
    $known = @($fanSpeeds.Keys).IndexOf($choice); if (-not $choice) { $known = 0 }
    $number.Value = if ($choice -match '^p(\d+)$') { [int]$Matches[1] } else { 60 }
    $pick = [pscustomobject]@{ Llave = $key; Lista = $combo; Numero = $number; Nombre = $label }
    $combo.Tag = $number; $combo.Add_SelectedIndexChanged({ $this.Tag.Visible = $this.Enabled -and $this.SelectedIndex -eq $fanSpeeds.Count - 1 })
    $combo.SelectedIndex = if ($known -ge 0) { $known } else { $fanSpeeds.Count - 1 }
    $number.Visible = $known -lt 0
    $panel.Controls.AddRange(@($label, $combo, $number))
    return $pick
}

function Get-FanPick($pick) {
    $key = @($fanSpeeds.Keys)[$pick.Lista.SelectedIndex]
    if ($key -eq 'propia') { return "p$([int]$pick.Numero.Value)" }
    return $key
}

# Windows dibuja en relieve un rótulo apagado y en oscuro no se lee: se lo pinta más suave.
function Set-FanPickInk($label, [bool]$on) { $label.Tag = if ($on) { '' } else { 'muted' }; $label.ForeColor = if ($on) { $App.P.Ink } else { $App.P.Muted } }

function Set-FanPickMode {
    $speed = $App.FanSpeed; $single = $speed.Uno.Checked
    foreach ($pick in $speed.Cada) { $pick.Lista.Enabled = $single; Set-FanPickInk $pick.Nombre $single; $pick.Numero.Visible = $single -and $pick.Lista.SelectedIndex -eq $fanSpeeds.Count - 1 }
    $speed.Todos.Lista.Enabled = -not $single; Set-FanPickInk $speed.Todos.Nombre (-not $single); $speed.Todos.Numero.Visible = -not $single -and $speed.Todos.Lista.SelectedIndex -eq $fanSpeeds.Count - 1
}

function Show-FanSpeed {
    if ($App.ReaderSetup) { return }
    if (-not $App.PerfSample) {
        if ([BoardFans]::Version -eq 1) { Install-FanReader $true; return }
        if (-not @($App.FanKeys).Count) { Set-Status 'No encontré ventiladores que se puedan manejar en esta PC. Si recién abrís la página, esperá unos segundos.' 'warn'; return }
    }
    $settings = if ($App.FanSample) { $App.FanSample } else { Get-Settings }; $each = ConvertFrom-FanChoice $settings.VentUno; $fans = @($App.FanKeys)
    $panel = New-Box 'None' 0 ''; $panel.Dock = 'None'; $panel.AutoScroll = $fans.Count -gt 6
    $all = New-FanPick $panel '' 'Todos a la vez' $(if ($settings.VentTodos) { $settings.VentTodos } else { 'auto' }) 0
    $single = New-Check 'Elegir uno por uno'; $single.Location = New-Object Drawing.Point(0, (S 44)); $single.Checked = [bool]$settings.VentUno; $panel.Controls.Add($single)
    $y = 78
    $picks = @(foreach ($fan in $fans) { $start = if ($each[$fan.Llave]) { $each[$fan.Llave] } elseif ($settings.VentTodos) { $settings.VentTodos } else { 'auto' }; New-FanPick $panel $fan.Llave $fan.Nombre $start $y; $y += 38 })
    $panel.Size = New-Object Drawing.Size((S 524), (S ([Math]::Min($y, 306))))
    $App.FanSpeed = @{ Todos = $all; Uno = $single; Cada = $picks }
    $single.Add_CheckedChanged({ Set-FanPickMode }); Set-FanPickMode
    $text = [Idioma]::T('Queda guardada y se aplica sola cada vez que prendés la PC. Si algo se calienta, los subo a pleno hasta que se enfríe, y ninguno baja de un mínimo seguro.')
    if ($settings.RefriLiquida) { $text += ' ' + [Idioma]::T('La bomba nunca baja del 70 %.') }
    if (-not $settings.ModoJuego) { $text += "`n`n" + [Idioma]::T('«Rápida solo al jugar» necesita el modo juego activado.') }
    if ([BoardFans]::Stuck -and -not $App.PerfSample) { $text += "`n`n" + [Idioma]::T('El lector se cerró de golpe. Para volver a la velocidad automática, reiniciá la PC.') }
    $ok = Show-Dialog 'Velocidad de los ventiladores' $text 'Aplicar' 'Cancelar' $false $panel 572
    if ($ok) {
        Update-Setting 'VentTodos' (Get-FanPick $all)
        Update-Setting 'VentUno' $(if ($single.Checked) { @($picks | ForEach-Object { "$($_.Llave)=$(Get-FanPick $_)" }) -join ';' } else { '' })
        $App.FanSent = $null; Sync-FanSpeed; Set-FanTimer; Set-Status 'Listo: guardé la velocidad de los ventiladores.' 'accent'
    }
    $App.FanSpeed = $null
}

# Compara lo elegido con lo que hace el servicio y manda solo lo que cambió. Se le da tiempo a responder antes de insistir.
function Sync-FanSpeed {
    if ($captureDir -or ($App.FanSent -and ((Get-Date) - $App.FanSent).TotalSeconds -lt 5)) { return }
    $settings = Get-FanSettings; if (-not ($settings.VentTodos -or $settings.VentJuego -or $settings.VentPrestado) -or [BoardFans]::Version -lt 2) { return }
    $playing = [bool]$App.Game -and -not $App.Exiting; $orders = [int[]]@(Get-FanOrders ([BoardFans]::Knobs) $settings $playing)
    # Queda anotado antes de cambiar: si la app se corta en plena partida, al abrirse de nuevo los devuelve.
    if ($playing -and $settings.VentJuego -and -not $settings.VentPrestado) { Update-Setting 'VentPrestado' $true }
    elseif (-not $playing -and $settings.VentPrestado -and -not $orders.Count -and @([BoardFans]::Knobs).Count) { Update-Setting 'VentPrestado' $false }
    if ($orders.Count) { $App.FanSent = Get-Date; [void][BoardFans]::Send($orders) }
}

# «Solo al jugar» cambia con la página cerrada: es lo único que hace falta mirar desde afuera.
$UI.FanTimer = New-Object Windows.Forms.Timer
$UI.FanTimer.Interval = 5000
$UI.FanTimer.Add_Tick({ Invoke-FanTick })
function Get-FanSettings { $settings = Get-Settings; $settings.VentJuego = if ($App.Game) { (Get-GameProfile $App.Game.Ruta).Vent } else { '' }; $settings }
function Test-FanGame { $settings = Get-Settings; return [bool]($settings.VentPrestado -or @($settings.PerfilesJuego.Values | Where-Object { $_.Vent }).Count -or "$(if ($settings.VentUno) { $settings.VentUno } else { $settings.VentTodos })" -match 'juego') }
function Set-FanTimer { $App.FanPlaying = $null; if (-not $captureDir -and (Test-FanGame)) { $UI.FanTimer.Start() } else { $UI.FanTimer.Stop() } }
function Invoke-FanTick {
    $playing = [bool]$App.Game; if ($App.FanPlaying -eq $playing -and $null -ne $App.FanPlaying) { return }
    $heat = 0.0; if (-not [BoardFans]::Wake() -or $null -eq [BoardFans]::Read([BoardFans]::Map, [ref]$heat) -or [BoardFans]::Version -lt 2) { return }
    $settings = Get-FanSettings
    if (@(Get-FanOrders ([BoardFans]::Knobs) $settings $playing).Count -or $settings.VentPrestado -ne [bool]($playing -and $settings.VentJuego)) { Sync-FanSpeed } else { $App.FanPlaying = $playing }
}

# Cómo anda la refrigeración del procesador, en palabras.
function Get-CoolingText([string]$state, [double]$heat, [double]$load, [double]$rpm, [bool]$liquid, [bool]$reader, [object[]]$others = @()) {
    $now = 'El procesador está a {0:0} °C con {1:0} % de uso.' -f $heat, $load
    $title = switch ($state) { 'Bien' { 'Funciona bien' } 'Revisar' { 'Conviene revisarla' } 'Problema' { 'Parece que hay un problema' } 'Midiendo' { 'Midiendo…' } default { 'No hay datos para saberlo' } }
    $text = if ($state -eq 'Problema' -and $rpm -eq 0) {
        if ($liquid) { 'La bomba giraba y se detuvo. Guardá lo que estés haciendo, apagá la PC y revisá que siga enchufada: sin la bomba, el procesador se calienta en segundos.' } else { 'El ventilador del procesador giraba y se detuvo. Guardá lo que estés haciendo, apagá la PC y revisá que esté enchufado y que nada lo trabe.' }
    } elseif ($state -eq 'Problema') {
        "$now " + $(if ($liquid) { 'Es demasiado. Puede fallar la bomba, aunque marque que gira, o los ventiladores del radiador. Conviene apagar la PC y revisarlos.' } else { 'Es demasiado. El disipador puede estar flojo, tapado de polvo o con la pasta térmica seca. Conviene apagar la PC y revisarlo.' })
    } elseif ($state -eq 'Revisar') {
        "$now " + $(if ($liquid) { 'Es bastante calor. Fijate que giren los ventiladores del radiador y que no tenga polvo.' } else { 'Es bastante calor. Fijate que el ventilador gire y que el disipador no tenga polvo.' })
    } elseif ($state -eq 'Bien') {
        "$now " + $(if ($rpm -gt 0) { if ($liquid) { 'La bomba gira a {0:0} rpm.' -f $rpm } else { 'Su ventilador gira a {0:0} rpm.' -f $rpm } } elseif ($liquid) { 'No veo la bomba: puede estar enchufada en un conector que no informa la velocidad.' }
            # La placa no dice cuál es el del procesador: se cuentan los que ve, con su nombre, sin afirmar cuál es.
            elseif ($others.Count -eq 1) { '{0} gira a {1:0} rpm: es el único que informa tu placa madre.' -f $others[0].Name, $others[0].Rpm }
            elseif ($others.Count) { "Veo $($others.Count) ventiladores girando, a $((@($others | ForEach-Object { '{0:0}' -f $_.Rpm })) -join ', ') rpm. Tu placa madre no dice cuál es el del procesador." }
            elseif (-not $reader) { 'Todavía no puedo ver las vueltas de sus ventiladores: tocá «Ver los de la placa madre». La temperatura es buena.' }
            else { 'No puedo ver las vueltas del ventilador: tu placa madre no las informa. La temperatura es buena.' })
    } elseif ($state -eq 'Midiendo') { 'En unos segundos te digo cómo está.' }
    elseif (-not $reader) { 'Falta leer la placa madre. Tocá «Ver los de la placa madre»: se instala una sola vez.' }
    else { 'Esta PC no informa la temperatura del procesador.' }
    return @{ Titulo = $title; Texto = $text }
}

function Update-PerfFans($now) {
    $liquid = $UI.ChkLiquid.Checked; $cool = $now.Refri
    $all = [PcFan[]]@($now.Ventiladores | Where-Object { $_ })
    # El conector del procesador, con refrigeración líquida, es el de la bomba.
    if ($liquid) { foreach ($fan in $all) { if ($fan.Cooler -and $fan.Name -eq [Idioma]::T('Procesador')) { $fan.Name = [Idioma]::T('Bomba del procesador') } } }
    $UI.PerfFans.EmptyText = [Idioma]::T($(if ($now.Medido) { 'Esta PC no informa sus ventiladores.' } else { 'Midiendo…' }))
    $App.FanKeys = @(foreach ($fan in $all) { if ($fan.Knob) { [pscustomobject]@{ Llave = $fan.Knob.Key; Nombre = $fan.Name } } })
    $UI.PerfFans.SetFans($all); Sync-FanSpeed
    $words = Get-CoolingText $cool.Estado $cool.Grados $cool.Uso $cool.Vueltas $liquid $now.Lector @($all | Where-Object { $_.Board -and $_.Rpm -gt 0 })
    $UI.PerfHealth.Show($cool.Estado, [Idioma]::T($words.Titulo), [Idioma]::T($words.Texto))
}

function Get-PerfReading([string]$id) {
    if ($App.PerfSample) { return $App.PerfSample }
    $perf = $App.Perf; $series = @{}
    foreach ($key in 'cpu-uso', 'ram-uso', 'gpu-uso', 'disco-uso', 'red-baja', 'red-sube', 'vent-rpm', 'vent-por') { $series[$key] = $perf.Series($key) }
    return @{ Datos = $perf.Last; Series = $series; Nucleos = $perf.Cores; Red = $perf.Network; Programas = $perf.Top($id, 5)
        Ventiladores = $perf.Fans; Lector = $perf.Reader; Medido = $perf.Count -gt 0; Refri = @{ Estado = $perf.CoolingState; Grados = $perf.CoolingHeat; Uso = $perf.CoolingLoad; Vueltas = $perf.CoolingRpm } }
}

# Los datos sueltos de cada pieza. Lo que la PC no informa no figura.
function Get-PerfFacts([string]$id, $data, $series, [string]$network) {
    $peak = { param($key) $all = @($series[$key]); if ($all.Count) { ($all | Measure-Object -Maximum).Maximum } else { 0 } }
    switch ($id) {
        'cpu' {
            if ($data['cpu-mhz']) { , @('Velocidad', ('{0:0.0} GHz' -f ($data['cpu-mhz'] / 1000))) }
            if ($data['cpu-temp']) { , @('Temperatura', ('{0:0} °C' -f $data['cpu-temp'])) }
            , @('Hilos', [string][Environment]::ProcessorCount)
            , @('Lo más alto', ('{0:0} %' -f (& $peak 'cpu-uso')))
        }
        'ram' {
            if ($data['ram-total']) { , @('En uso', ('{0:0.0} GB' -f $data['ram-gb'])); , @('Libre', ('{0:0.0} GB' -f ($data['ram-total'] - $data['ram-gb']))); , @('Total', ('{0:0.0} GB' -f $data['ram-total'])) }
            , @('Lo más alto', ('{0:0} %' -f (& $peak 'ram-uso')))
        }
        'gpu' {
            if ($data['gpu-temp']) { , @('Temperatura', ('{0:0} °C' -f $data['gpu-temp'])) }
            if ($data['gpu-mhz']) { , @('Velocidad', ('{0:0} MHz' -f $data['gpu-mhz'])) }
            if ($data['gpu-mem']) { , @('Memoria de video', ('{0:0.0} GB' -f $data['gpu-mem'])) }
            if ($data['gpu-watts']) { , @('Consumo', ('{0:0} W' -f $data['gpu-watts'])) } else { , @('Lo más alto', ('{0:0} %' -f (& $peak 'gpu-uso'))) }
        }
        'disco' {
            , @('Lee', [PerfMonitor]::Bytes([double]$data['disco-lee'])); , @('Escribe', [PerfMonitor]::Bytes([double]$data['disco-escribe']))
            if ($null -ne $data['disco-libre']) { , @("Libre en $env:SystemDrive", (Format-Size $data['disco-libre'])) }
            , @('Lo más alto', ('{0:0} %' -f (& $peak 'disco-uso')))
        }
        'red' {
            , @('Descarga', [PerfMonitor]::Bits([double]$data['red-baja'])); , @('Subida', [PerfMonitor]::Bits([double]$data['red-sube']))
            , @('Lo más alto', [PerfMonitor]::Bits((& $peak 'red-baja')))
        }
    }
}

# fresh: llegó una lectura nueva. switched: se eligió otra pieza.
function Update-PerfPage([bool]$fresh, [bool]$switched) {
    $id = $App.PerfPart; $now = Get-PerfReading $id
    $data = @{}; foreach ($key in $now.Datos.Keys) { $data[$key] = $now.Datos[$key] }
    $key = @{ cpu = 'cpu-uso'; ram = 'ram-uso'; gpu = 'gpu-uso'; disco = 'disco-uso'; red = 'red-baja'; vent = 'vent-rpm' }
    # Sin las vueltas, el porcentaje.
    if (-not $data.ContainsKey('vent-rpm') -and $data.ContainsKey('vent-por')) { $key.vent = 'vent-por' }; $UI.PerfTiles.vent.Unit = if ($key.vent -eq 'vent-por') { '%' } else { 'rpm' }
    $fanTop = if ($key.vent -eq 'vent-por') { 100 } else { [Math]::Max(1000, [Math]::Ceiling((@($now.Series['vent-rpm']) + 0 | Measure-Object -Maximum).Maximum / 500 + 0.4) * 500) }
    $netTop = [PerfMonitor]::Ceiling([double[]]$now.Series['red-baja'], [double[]]$now.Series['red-sube'])
    foreach ($part in $perfParts.Keys) {
        $value = if ($data.ContainsKey($key[$part])) { [double]$data[$key[$part]] } else { -1 }
        $UI.PerfTiles[$part].Show([double[]]$now.Series[$key[$part]], $(switch ($part) { 'red' { $netTop } 'vent' { $fanTop } default { 100 } }), $value, $fresh)
    }
    # Hasta cuatro, primero los que giran: todos, en el detalle.
    $wheels = @($now.Ventiladores | Where-Object { $_ })
    $UI.PerfCoolers.SetFans([PcFan[]]@(@($wheels | Where-Object { $_.Spinning }) + @($wheels | Where-Object { -not $_.Spinning }) | Select-Object -First 4))
    Set-PerfView
    if ($id -eq 'vent') { $UI.PerfUseTitle.Text = if ($UI.PerfGuide.Compact) { '' } else { 'Refrigeración del procesador' }; Update-PerfFans $now; return }
    $value = if ($data.ContainsKey($key[$id])) { [double]$data[$key[$id]] } else { -1 }
    $measured = [bool]$data.Count
    $top = if ($id -eq 'red') { $netTop } else { 100 }; $share = 100 * $value / $top
    # La red al tope de su gráfico no es un problema: ese tope se acomoda solo.
    # Una placa de video a pleno mientras jugás es lo esperado: tampoco se marca.
    $tight = $id -notin 'red', 'gpu' -and $share -ge 90
    $word = if ($value -lt 0) { if ($measured) { 'Sin datos' } else { 'Midiendo…' } } elseif ($tight) { if ($id -eq 'ram') { 'Casi llena' } else { 'Al límite' } } elseif ($id -eq 'red') { if ($value -ge 12500) { 'Bajando' } else { 'Tranquila' } } elseif ($id -eq 'ram') { if ($share -ge 70) { 'Bastante llena' } else { 'Con lugar de sobra' } } elseif ($share -ge 90) { 'A pleno' } elseif ($share -ge 60) { 'Trabajando mucho' } elseif ($share -ge 25) { 'Trabajando' } else { 'Con lugar de sobra' }
    $unit = if ($id -eq 'red') { 'red' } else { '%' }
    $UI.PerfScene.Show($id, $share, $value, $unit, [Idioma]::T($word), $tight, $(if ($id -eq 'cpu') { [double[]]$now.Nucleos } else { [double[]]@() }), $switched)
    if ($id -eq 'disco' -and -not $App.PerfSample) { try { $data['disco-libre'] = (New-Object IO.DriveInfo($env:SystemDrive)).AvailableFreeSpace } catch { } }
    $facts = @(if ($measured) { Get-PerfFacts $id $data $now.Series $now.Red })
    $sticks = [int]$App.PerfNames.modulos
    $about = switch ($id) {
        'cpu' { $App.PerfNames.cpu } 'gpu' { $App.PerfNames.gpu } 'red' { $now.Red } 'disco' { 'El disco que más trabaja' }
        'ram' { if ($sticks -gt 1) { "$sticks módulos" } elseif ($sticks) { '1 módulo' } }
    }
    $UI.PerfChart.EmptyText = [Idioma]::T($(if ($measured -and $value -lt 0) { 'Esta PC no informa este dato.' } else { 'Midiendo…' }))
    $UI.PerfChart.SetTexts([Idioma]::T(@{ cpu = 'Procesador'; ram = 'Memoria'; gpu = 'Placa de video'; disco = 'Disco'; red = 'Red' }[$id]), [Idioma]::T([string]$about), [string[]]@($facts | ForEach-Object { [Idioma]::T($_[0]) }), [string[]]@($facts | ForEach-Object { $_[1] }))
    $UI.PerfChart.Show([double[]]$now.Series[$key[$id]], $(if ($id -eq 'red') { [double[]]$now.Series['red-sube'] } else { [double[]]@() }), $top, $unit, $(if ($id -eq 'cpu') { [double[]]$now.Nucleos } else { [double[]]@() }), $fresh, $switched)

    $UI.PerfUseTitle.Text = switch ($id) { 'cpu' { 'Lo que más usa el procesador' } 'ram' { 'Lo que más memoria ocupa' } 'gpu' { 'Lo que más usa la placa de video' } 'disco' { 'Lo que más lee y escribe' } 'red' { 'Programas que usan la red' } }
    $UI.PerfRows.EmptyText = [Idioma]::T($(if ($id -eq 'red') { 'Windows no dice cuánto usa cada programa sin permisos de administrador.' } elseif (-not $measured -or $switched) { 'Midiendo…' } else { 'Ningún programa lo está usando.' }))
    $programs = @(if ($id -ne 'red') { $now.Programas | Where-Object { $_ } })
    # Las barras se comparan con el que más usa, pero con un piso: un 1 % no tiene que llenar la barra.
    $most = [Math]::Max([double]$(switch ($id) { 'ram' { [Math]::Max(1, $data['ram-total']) * 1GB / 6 } 'disco' { 5MB } default { 20 } }), [double](@($programs | ForEach-Object { [PerfMonitor]::Value($_, $id) }) + 0 | Measure-Object -Maximum).Maximum)
    $UI.PerfRows.SetRows([string[]]@($programs | ForEach-Object { $_.Title }), [string[]]@($programs | ForEach-Object { $used = [PerfMonitor]::Value($_, $id); switch ($id) { 'ram' { Format-Size $used } 'disco' { [PerfMonitor]::Bytes($used) } default { '{0:0.0} %' -f $used } } }), [double[]]@($programs | ForEach-Object { [PerfMonitor]::Value($_, $id) / $most }), (-not $switched))
}

# ---- Modo juego

# Mira cada 5 segundos qué ventana está adelante: no cuesta nada. Lo demás corre aparte y con prioridad baja.
$UI.GameTimer = New-Object Windows.Forms.Timer
$UI.GameTimer.Interval = 5000
$UI.GameTimer.Add_Tick({ Invoke-GameTick })
$UI.MeterTimer = New-Object Windows.Forms.Timer
$UI.MeterTimer.Interval = 1500
$UI.MeterTimer.Add_Tick({ if ($form.Visible -and $UI.Pages['Juegos'].Visible) { Update-GameMeters } else { $this.Stop() } })

function Invoke-GameTick {
    if ($App.Quiet['juego'] -or $App.Quiet['fps'] -or $App.Exiting) { return }
    if ($App.Game) {
        if ([GameBooster]::PathOf($App.Game.Id) -ne $App.Game.Ruta) {
            Start-QuietWork 'juego' 'Stop-GameMode' { param($r) $App.Game = $null; Sync-GameLink; Update-GamePage; $done = @($r)[-1]; if ($done) { Set-Status "Terminó $($done.Nombre): dejé todo como estaba." 'accent' }; Complete-GameSession $done }
            return
        }
        Add-GameSample
        if (((Get-Date) - $App.GameSwept).TotalSeconds -ge 30) { Start-GameBoost $App.Game.Id $App.Game.Ruta }
        return
    }
    $front = [GameBooster]::Foreground()
    if (-not $front.Path -or $front.Id -eq $PID) { $App.GameSeen = 0; return }
    # Si adelante sigue lo mismo que recién no era un juego, no hace falta mirarlo de nuevo cada cinco segundos.
    $same = "$($front.Id)|$($front.Path)|$($front.FullScreen)"
    if ($App.NotGame -eq $same -and ((Get-Date) - $App.NotGameTime).TotalSeconds -lt 60) { return }
    if ($null -eq $App.KnownGames -or ((Get-Date) - $App.KnownGamesTime).TotalMinutes -ge 10) { $App.KnownGames = @(Get-KnownGames); $App.KnownGamesTime = Get-Date }
    if (-not (Test-IsGame $front.Path $front.FullScreen (Get-Settings) $App.KnownGames)) { $App.GameSeen = 0; $App.NotGame = $same; $App.NotGameTime = Get-Date; return }
    # Dos veces seguidas: una pantalla de presentación no cuenta.
    if ($App.GameSeen -ne $front.Id) { $App.GameSeen = $front.Id; return }
    if ($App.FpsTried -ne $front.Id) {
        $App.FpsTried = $front.Id
        # La medición pone y saca el modo juego ella misma. Al terminar, la próxima vuelta lo deja puesto entero.
        if (-not $App.Work -and (Test-FpsDue $front.Path)) { Add-FpsTry $front.Path; $App.FpsName = Get-GameName $front.Path; Start-FpsWork $true; return }
    }
    Start-GameBoost $front.Id $front.Path
}

function Start-GameBoost([int]$id, [string]$path, [bool]$hard = $false) {
    $App.GameSwept = Get-Date
    # Los dos frenan programas: el juego manda.
    if ($App.Work) { Stop-Work }
    Start-QuietWork 'juego' "Start-GameMode $id $(ConvertTo-Literal $path) `$false `$$hard" { param($r) $App.Game = @($r | Where-Object { $_ })[-1]; Sync-GameLink; Update-GamePage; Send-ModelWarning }
}

# Una vez por partida: el programa de IA queda abierto, así que la persona tiene que saberlo.
function Send-ModelWarning {
    if (-not $App.Game -or -not $App.Game.IA -or $App.ModelTold -eq $App.Game.Id) { return }
    $App.ModelTold = $App.Game.Id
    $title = "$($App.Game.Nombre) no va a andar de manera óptima"; $text = Format-ModelWarning $App.Game.IA
    # Los avisos de Windows no se ven mientras jugás: va un cartel propio arriba del juego, y el de Windows queda para después.
    try {
        $window = (Get-Process -Id $App.Game.Id -ErrorAction Stop).MainWindowHandle
        $screen = if ($window -ne [IntPtr]::Zero) { [Windows.Forms.Screen]::FromHandle($window) } else { [Windows.Forms.Screen]::PrimaryScreen }
        (New-Object GameNotice($title, $text, $screen.Bounds, [single]$App.ScreenScale, 12)).Show()
    } catch { Write-ErrorLog 'cartel sobre el juego' $_ $appVersion }
    [void](Show-Toast ([Idioma]::T($title)) ([Idioma]::T($text)) 'juego-ia' $launcherPath $launcherIcon 180 $true)
}

function Enable-GameMode {
    Update-Setting 'ModoJuego' $true
    if (-not (Get-Settings).Bandeja) { Set-Autonomy $true }
    $UI.GameTimer.Start()
    Start-GameFixes $true
    Update-GamePage
}

function Set-GameAuto([bool]$on) {
    if ($on) {
        $text = "Cuando abras un juego, sea de Steam, Epic, Xbox o cualquier otro:`n`n•  Los demás programas, incluidos los ayudantes de Windows, trabajan al mínimo y ceden el procesador y la memoria: el juego pasa siempre primero. También esperan su turno en el disco y la placa de video, y usan unos pocos núcleos aparte.`n•  Si la memoria se está por llenar, les pido la que no usan.`n•  Si ComfyUI u Ollama dejaron un modelo cargado en la placa de video y no están trabajando, les pido que lo suelten. Lo cargan de nuevo cuando los uses.`n•  Cierro los programas que elijas en «Cerrar al jugar», si elegís alguno.`n•  Windows pasa a Alto rendimiento, si estaba en un plan más lento y la compu está enchufada.`n•  Yo no limpio ni analizo nada. Solo te aviso si hay un programa de IA abierto, porque ocupa la placa de video. No lo cierro.`n`nNo toco el juego, así que no molesta a los antitrampas. Discord, OBS, Spotify y los programas de tu placa, sonido y periféricos siguen igual. Al cerrar el juego, todo vuelve a como estaba."
        if (-not (Get-Settings).Bandeja) { $text += "`n`nPara enterarme, me quedo en la bandeja: también se activa el piloto automático." }
        if (-not (Show-Dialog 'Modo juego' $text 'Activar' 'Cancelar' $false $null 580)) { return }
        Enable-GameMode
        Set-Status 'Modo juego activado: abrí un juego y me encargo.' 'accent'
    } else {
        Update-Setting 'ModoJuego' $false
        $UI.GameTimer.Stop()
        if ($App.Game) { [void](Stop-GameMode); $App.Game = $null }
        Set-Status 'Modo juego apagado.'
    }
    Update-GamePage
}

# Lo que queda cambiado para siempre, aparte de lo que se hace en cada partida. Se puede deshacer desde Optimizar.
function Show-GamePreparation {
    [void](Start-Work 'Mirando qué le saca recursos a los juegos…' '@(Get-GamePreparation)' $null {
        param($r)
        $tweaks = @($r | Where-Object { $_ })
        if (-not $tweaks.Count) { [void](Show-Dialog 'Windows listo para jugar' 'Los ajustes de Windows que ayudan a los juegos ya están hechos. Lo demás lo hago en cada partida.' 'Entendido'); return }
        $list = New-DialogList @(@('Ajuste', 250), @('Qué mejora', 340), @('Qué se pierde', 270)) 0 ($tweaks.Count + 2) 880
        $list.CheckBoxes = $true; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42)); $list.DetailColumn = 1
        foreach ($tweak in $tweaks) {
            $row = New-Object Windows.Forms.ListViewItem([string]$tweak.Nombre)
            [void](Add-Cell $row $tweak.Que); [void](Add-Cell $row $tweak.Costo)
            $row.ToolTipText = Join-Tip @($tweak.Nombre, $tweak.Que, $tweak.Costo); $row.Tag = $tweak; $row.Checked = $true
            [void]$list.Items.Add($row)
        }
        $App.PrepChoice = $tweaks
        $list.Add_ItemChecked({ $App.PrepChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
        $text = "Windows gasta recursos en esto también mientras jugás. Se cambia una vez y queda; lo podés deshacer desde Optimizar.$(if (@($tweaks | Where-Object Admin).Count) { ' Windows te pide permiso una sola vez.' })"
        if (-not (Show-Dialog 'Preparar Windows para jugar' $text 'Preparar' 'Cancelar' $false $list 930)) { return }
        $ids = @($App.PrepChoice | ForEach-Object { $_.Id })
        if (-not $ids.Count) { Set-Status 'No marcaste nada, así que no cambié nada.'; return }
        [void](Start-Work 'Preparando Windows…' '$done = @(Invoke-Tweaks $entrada.Ids $progress); @{ Resultados = $done; Ajustes = @(Get-Tweaks) }' @{ Ids = $ids } { param($r) Complete-Tweaks $r 'cambié' 'cambié' })
    })
}

function Show-GameClose {
    $programs = @(Get-GameCloseChoices)
    if (-not $programs.Count) { [void](Show-Dialog 'Cerrar al jugar' 'Ahora no hay programas abiertos para elegir. Abrí los que sueles dejar de fondo y volvé acá.' 'Entendido'); return }
    $list = New-DialogList @(@('Programa', 420), @('Memoria que usa', 160, $true)) 0 ([Math]::Min(8, $programs.Count)) 620
    $list.CheckBoxes = $true
    foreach ($program in $programs) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        [void](Add-Cell $row $(if ($program.Bytes) { Format-Size $program.Bytes } else { 'cerrado' }) ([long]$program.Bytes))
        $row.Tag = $program.Proceso; $row.Checked = $program.Elegido
        [void]$list.Items.Add($row)
    }
    $App.CloseChoice = @($programs | Where-Object Elegido | ForEach-Object { $_.Proceso })
    $list.Add_ItemChecked({ $App.CloseChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    if (-not (Show-Dialog 'Cerrar al jugar' 'Marcá los que querés que cierre cuando empieza un juego. Es lo que más memoria libera. Los cierro como si tocaras la X: si hay algo sin guardar, el programa pregunta y queda abierto. Al terminar no los vuelvo a abrir.' 'Guardar' 'Cancelar' $false $list 670)) { return }
    Update-Setting 'CerrarAlJugar' @($App.CloseChoice)
    $count = @($App.CloseChoice).Count
    Set-Status $(if ($count -eq 1) { 'Listo: cierro 1 programa cuando juegues.' } elseif ($count) { "Listo: cierro $count programas cuando juegues." } else { 'Listo: no cierro ningún programa.' }) 'accent'
}

function Set-GameChoice($game, [bool]$on) {
    $settings = Get-Settings
    $path = $game.Ruta.TrimEnd('\')
    $settings.JuegosNo = @($settings.JuegosNo | Where-Object { $_.TrimEnd('\') -ne $path })
    if (-not $on) { $settings.JuegosNo = @($settings.JuegosNo) + $path }
    Save-Settings $settings
    $game.Activo = $on
}

function Add-Game {
    $dialog = New-Object Windows.Forms.OpenFileDialog
    $dialog.Title = 'Elegí el programa del juego'; $dialog.Filter = 'Programas (*.exe)|*.exe'
    if ($dialog.ShowDialog($form) -ne 'OK') { return }
    $settings = Get-Settings
    $settings.JuegosSi = @(@($settings.JuegosSi) + $dialog.FileName | Select-Object -Unique)
    $settings.JuegosNo = @($settings.JuegosNo | Where-Object { $_.TrimEnd('\') -ne $dialog.FileName })
    $folder = Get-GameFolder $dialog.FileName
    $settings.JuegosOcultos = @($settings.JuegosOcultos | Where-Object { $_ -ne $folder })
    Save-Settings $settings
    Fill-GameList
}

function Remove-Game {
    $game = @($UI.GameList.SelectedItems | ForEach-Object { $_.Tag })[0]
    if (-not $game) { Set-Status 'Tocá primero un juego de la lista.' 'warn'; return }
    if (-not $game.Carpeta) { return }
    Set-GameHidden $game.Carpeta $true
    Fill-GameList
    Set-Status "Quité $($game.Nombre) de la lista. Sigue instalado, y lo recuperás en «Más», «Juegos quitados»." 'accent'
}

function Show-HiddenGames {
    $games = @(Get-GameList $App.Apps -Todos | Where-Object { $_.Oculto } | Sort-Object Nombre)
    if (-not $games.Count) { Set-Status 'No quitaste ningún juego de la lista.'; return }
    Show-HiddenGamesDialog $games
}

function Show-HiddenGamesDialog([object[]]$games) {
    $list = New-DialogList @(@('Juego', 330), @('De dónde es', 190)) 0 ([Math]::Min(9, $games.Count)) 560
    $list.CheckBoxes = $true
    foreach ($game in $games) {
        $row = New-Object Windows.Forms.ListViewItem([string]$game.Nombre)
        [void](Add-Cell $row $game.Origen); $row.ToolTipText = $game.Ruta; $row.Tag = $game; $row.Checked = $games.Count -eq 1
        [void]$list.Items.Add($row)
    }
    # Se lee al marcar: al destruir el diálogo la lista se vacía.
    $App.HiddenChoice = @($games | Where-Object { $games.Count -eq 1 })
    $list.Add_ItemChecked({ $App.HiddenChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    if (-not (Show-Dialog 'Juegos quitados' 'Marcá los que querés ver otra vez en la lista. Vuelven con sus horas y su perfil.' 'Volver a mostrar' 'Cancelar' $false $list 610)) { return }
    $chosen = @($App.HiddenChoice)
    if (-not $chosen.Count) { Set-Status 'No marcaste nada, así que no cambié nada.' 'warn'; return }
    foreach ($game in $chosen) { Set-GameHidden $game.Carpeta $false }
    Fill-GameList
    Set-Status $(if ($chosen.Count -eq 1) { "$($chosen[0].Nombre) volvió a la lista." } else { "Volvieron $($chosen.Count) juegos a la lista." }) 'accent'
}

# Con el modo juego puesto, lo que falta en Windows se pone solo. En plena partida no se toca nada de esto.
function Start-GameFixes([bool]$again = $false) {
    if ($captureDir) { Update-FixCard; return }
    # Si había un programa de IA abierto, se mira más seguido: capaz ya lo cerraste.
    $wait = if (@($App.Fixes | Where-Object { $_ -and $_.Nombre -eq 'Programa de IA abierto' }).Count) { 1 } else { 10 }
    if ($App.Game -or (-not $again -and $App.Fixes -and ((Get-Date) - $App.FixTime).TotalMinutes -lt $wait)) { Update-FixCard; return }
    $settings = Get-Settings; $App.FixTime = Get-Date
    Start-QuietWork 'arreglos-juego' "Get-GameFixes `$$([bool]($settings.ModoJuego -and $settings.MedirFps))" {
        param($r)
        $answer = @($r | Where-Object { $_ })[-1]; if (-not $answer) { return }
        $App.Fixes = @($answer.Filas); Update-FixCard
        if (@($answer.Nuevos).Count) { Set-Status "Preparé Windows para jugar: $(@($answer.Nuevos) -join ', '). Se deshace desde Optimizar." 'accent' }
    }
}

function Update-FixCard {
    $rows = @($App.Fixes | Where-Object { $_ }); $UI.FixShow.Enabled = [bool]$rows.Count
    if (-not $rows.Count) { return }
    # Primero lo que hice yo; lo que ya venía bien va después.
    $done = @($rows | Where-Object { $_.Estado -eq 'Arreglado' }) + @($rows | Where-Object { $_.Estado -eq 'Bien' }); $left = @($rows | Where-Object { $_.Estado -eq 'Falta' })
    $UI.FixTitle.Text = if ($left.Count) { 'Qué arreglé y qué falta' } else { 'Todo listo para jugar' }
    $UI.FixBoard.SetRows([string[]]@($done | ForEach-Object { $_.Nombre }), [string[]]@($done | ForEach-Object { $_.Detalle }), [string[]]@($left | ForEach-Object { $_.Nombre }), [string[]]@($left | ForEach-Object { $_.Detalle }))
}

function Show-GameFixes {
    $rows = @($App.Fixes | Where-Object { $_ }); if (-not $rows.Count) { return }
    $list = New-DialogList @(@('Qué', 260), @('Estado', 150), @('Detalle', 470)) 0 ([Math]::Min(11, $rows.Count + 3)) 910
    $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42)); $list.DetailColumn = 2
    foreach ($part in @(@('Falta', 'Lo que falta'), @('Arreglado', 'Lo que arreglé'), @('Bien', 'Ya estaba bien'))) {
        $mine = @($rows | Where-Object { $_.Estado -eq $part[0] }); if (-not $mine.Count) { continue }
        $group = New-Object Windows.Forms.ListViewGroup($part[0], $part[1]); [void]$list.Groups.Add($group)
        foreach ($fix in $mine) {
            $row = New-Object Windows.Forms.ListViewItem([string]$fix.Nombre); $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink; $row.Group = $group
            $cell = Add-Cell $row $(if ($fix.Estado -ne 'Falta') { 'Listo' } elseif ($fix.Quien -eq 'app') { 'En la próxima partida' } elseif ($fix.Quien -eq 'permiso') { 'Preparar Windows' } else { 'Lo hacés vos' })
            $cell.ForeColor = if ($fix.Estado -eq 'Falta') { $App.P.Warn } else { $App.P.Accent }
            (Add-Cell $row $fix.Detalle).ForeColor = $App.P.Ink; $row.ToolTipText = Join-Tip @($fix.Nombre, $fix.Detalle); [void]$list.Items.Add($row)
        }
    }
    $pending = [bool]@($rows | Where-Object { $_.Quien -eq 'permiso' -and $_.Estado -eq 'Falta' }).Count
    $text = 'Con el modo juego activado, lo que se arregla en Windows lo pongo solo y lo que cambia en cada partida vuelve a como estaba al salir. Lo que queda para vos está en el juego, en el BIOS o en el equipo.'
    if ((Show-Dialog 'Qué arreglé y qué falta' $text $(if ($pending) { 'Preparar Windows' } else { 'Entendido' }) $(if ($pending) { 'Cerrar' } else { '' }) $false $list 960) -and $pending) { Show-GamePreparation }
}

function Open-GamePage { Start-GameFixes; Fill-GameList; Update-GamePage; [void][GameBooster]::Cpu(); if (-not $captureDir) { $UI.MeterTimer.Start() } }

function Fill-GameList {
    $App.Filling = $true
    $UI.GameList.BeginUpdate()
    $UI.GameList.Items.Clear()
    foreach ($game in @($(if ($App.GameSample) { $App.GameSample } else { Get-GameList $App.Apps }) | Sort-Object @{ Expression = { if ($_.Ultima) { $_.Ultima } else { [DateTime]::MinValue } }; Descending = $true }, Nombre)) {
        $item = New-Object Windows.Forms.ListViewItem([string]$game.Nombre)
        [void](Add-Cell $item $game.Origen)
        [void](Add-Cell $item $(if ($game.Ultima) { Format-Age $game.Ultima } else { '—' }) $(if ($game.Ultima) { $game.Ultima } else { [DateTime]::MinValue }))
        [void](Add-Cell $item $(if ($game.Minutos -ge 60) { ('{0:0.#} h' -f ($game.Minutos / 60)) } elseif ($game.Minutos) { "$($game.Minutos) min" } else { '—' }) ([int]$game.Minutos))
        $item.ToolTipText = $game.Ruta; $item.Tag = $game; $item.Checked = $game.Activo
        [void]$UI.GameList.Items.Add($item)
    }
    $UI.GameList.EndUpdate()
    $UI.GameList.FitColumns()
    $App.Filling = $false
}

# Qué se hizo y cuánto sirvió, con lo medido en esta partida.
function Format-GameEffect($game) {
    $text = "Frené $($game.Frenados) $(if ($game.Frenados -eq 1) { 'programa' } else { 'programas' })"
    if ($game.Antes -ge 1 -and $game.Despues -lt $game.Antes) { $text += ": usaban $('{0:0.#}' -f $game.Antes) % del procesador y ahora $('{0:0.#}' -f $game.Despues) %" }
    $text += '.'
    if ($game.Cerrados) { $text += " Cerré $($game.Cerrados)." }
    if ($game.Nucleos) { $text += ' Trabajan en núcleos aparte.' }
    if ($game.Liberada -ge 100MB) { $text += " Liberé $(Format-Size $game.Liberada) de memoria." }
    if ($game.VideoLibre -ge 100MB) { $text += " Liberé $(Format-Size $game.VideoLibre) de la memoria de la placa de video." }
    if ($game.IA) { $text += " $(Format-ModelWarning $game.IA)" }
    foreach ($hog in @($game.Video | Where-Object { $_ } | Select-Object -First 1)) { $text += " $($hog.Nombre) ocupa $(Format-Size $hog.Bytes) de la memoria de la placa: si lo cerrás, el juego anda mejor." }
    if ($game.Plan -or $game.Modo) { $text += ' Windows va a Alto rendimiento.' }
    if ($game.Hz) { $text += " El monitor va a $($game.Hz) Hz." }
    if ($game.Fuerte) { $text += ' Aprieto al máximo, como elegiste para este juego.' } elseif ($game.Exigente) { $text += ' Este juego venía lento, así que aprieto al máximo.' }
    return "$text Al salir vuelve todo a como estaba."
}

function Update-GamePage {
    $game = $App.Game; $on = [bool](Get-Settings).ModoJuego -or $game
    $UI.GameHero.Active = [bool]$game
    $UI.GameHero.State = if ($game) { 'EN PARTIDA' } elseif ($on) { 'LISTO PARA JUGAR' } else { 'APAGADO' }
    $UI.GameHero.Heading = if ($game) { $game.Nombre } else { 'MODO JUEGO' }
    $UI.GameHero.Detail = if ($game) { Format-GameEffect $game }
                           elseif ($on) { 'Abrí cualquier juego: lo detecto y le dejo el procesador, la memoria y la placa de video.' }
                           else { 'Toda la PC para el juego: los demás programas esperan su turno, sin cerrarse.' }
    $UI.GameSwitch.Text = if ($on) { 'Apagar modo juego' } else { 'Activar modo juego' }
    $UI.GameSwitch.Accent = -not $on
    Set-GameHeroLayout
    Update-GameMeters
    Sync-GamePanel
    Update-PanelCard
}

function Update-GameMeters {
    $cpu = [GameBooster]::Cpu(); $memory = [GameBooster]::Memory(); $quiet = if ($App.Game) { [int]$App.Game.Frenados } else { 0 }
    $UI.GameMeters.Cpu.Level = $cpu; $UI.GameMeters.Cpu.Number = "$cpu %"
    $UI.GameMeters.Memory.Level = $memory; $UI.GameMeters.Memory.Number = "$memory %"
    $UI.GameMeters.Quiet.Level = [Math]::Min(100, 2 * $quiet); $UI.GameMeters.Quiet.Number = [string]$quiet
}

# ---- Página Herramientas

# Qué hace cada una, dicho una sola vez: la página, los menús y el buscador salen de acá.
$toolCatalog = @(
    @{ Id = 'historial'; Grupo = 'Juegos'; Nombre = 'Historial por juego'; Boton = 'Ver el historial'; Claves = 'horas jugadas fps temperatura rendimiento partida'; Que = 'Cuánto jugaste, a cuántos FPS y con qué temperatura. Te avisa si un juego empieza a andar peor que antes. Los FPS se anotan si activás «Métricas en pantalla».'; Hacer = { Show-GameHistory @(Get-GameHistory) } }
    @{ Id = 'partidas'; Grupo = 'Juegos'; Nombre = 'Copia de partidas'; Boton = 'Elegir y copiar'; Claves = 'guardados saves backup respaldo savegame'; Que = 'Encuentra las partidas guardadas de tus juegos y las copia a otro disco, solas al terminar de jugar. Guarda las últimas cinco versiones de cada juego.'; Hacer = { Show-SaveCopies } }
    @{ Id = 'volver'; Grupo = 'Juegos'; Nombre = 'Recuperar una partida'; Boton = 'Elegir la partida'; Claves = 'restaurar guardado perdido saves'; Que = 'Vuelve a una copia anterior de un juego. Antes guarda la partida de ahora, así también podés arrepentirte.'; Hacer = { Show-SaveRestore } }
    @{ Id = 'mover'; Grupo = 'Juegos'; Nombre = 'Mover juegos entre discos'; Boton = 'Ver mis juegos'; Claves = 'ssd pasar carga lento steam'; Que = 'Muestra cuánto pesa cada juego y en qué disco está, y lo lleva a otro. La tienda lo sigue encontrando donde estaba y se puede traer de vuelta.'; Hacer = { Start-GameDrives } }
    @{ Id = 'velocidad'; Grupo = 'Rendimiento'; Nombre = 'Prueba de velocidad'; Boton = 'Abrir la prueba'; Claves = 'benchmark medir rapidez procesador memoria disco'; Que = 'Mide el procesador, la memoria y el disco en menos de un minuto, y compara con antes de los cambios que hiciste.'; Hacer = { Show-SpeedReport (Get-SpeedReport) } }
    @{ Id = 'trabajo'; Grupo = 'Rendimiento'; Nombre = 'Modo trabajo'; Boton = 'Elegir programas'; Claves = 'concentracion estudiar editar video render silencio avisos'; Que = 'Como el modo juego, para editar, estudiar o generar imágenes: tus programas van primero, los demás esperan y los avisos se callan. No cierra nada.'; Hacer = { Show-WorkMode } }
    @{ Id = 'limites'; Grupo = 'Rendimiento'; Nombre = 'Límite por programa'; Boton = 'Elegir programas'; Claves = 'prioridad baja consume cpu frenar'; Que = 'El programa que elijas trabaja siempre con prioridad baja y no le saca lugar a los demás. Vale mientras NitroSweep esté abierto o en la bandeja.'; Hacer = { Show-ProgramLimits } }
    @{ Id = 'semana'; Grupo = 'Rendimiento'; Nombre = 'Informe de la semana'; Boton = 'Ver el informe'; Claves = 'resumen semanal carga pesado procesador memoria alivio'; Que = 'Qué programas cargaron más la PC, cuánto alivió el optimizador y cómo viene contra la semana anterior. Todo medido, cada dos minutos.'; Hacer = { Show-WeekReport } }
    @{ Id = 'permisos'; Grupo = 'Seguridad'; Nombre = 'Cámara, micrófono y ubicación'; Boton = 'Ver quién los usa'; Claves = 'permisos privacidad espiar acceso'; Que = 'Qué programas usaron tu cámara, tu micrófono o tu ubicación, y cuándo. Les podés quitar el acceso y devolvérselo.'; Hacer = { Start-PermissionUse } }
    @{ Id = 'controladores'; Grupo = 'Seguridad'; Nombre = 'Controladores con problemas'; Boton = 'Revisar ahora'; Claves = 'drivers viejos dispositivos actualizar'; Que = 'Qué piezas fallan y cuáles tienen un controlador de hace años, con el enlace a la página oficial. No instalo nada.'; Hacer = { Start-DriverCheck } }
    @{ Id = 'borrado'; Grupo = 'Seguridad'; Nombre = 'Borrado seguro'; Boton = 'Elegir qué borrar'; Claves = 'triturar destruir archivos definitivo wipe shred'; Que = 'Escribe encima de los archivos antes de borrarlos, para que sea mucho más difícil recuperarlos. En un SSD no se puede asegurar.'; Hacer = { Start-SecureErase } }
    @{ Id = 'ordenar'; Grupo = 'Uso diario'; Nombre = 'Ordenar Descargas y Escritorio'; Boton = 'Elegir la carpeta'; Claves = 'organizar archivos carpetas tipo fecha'; Que = 'Agrupa los archivos sueltos por tipo o por mes. Ves todo antes de mover nada, y después se puede deshacer.'; Hacer = { Show-Tidy } }
    @{ Id = 'tareas'; Grupo = 'Uso diario'; Nombre = 'Programar tareas'; Boton = 'Ver y agregar'; Claves = 'horario apagar suspender automatico hora'; Que = 'Limpiar, revisar, copiar las partidas, suspender o apagar la PC a la hora que elijas.'; Hacer = { Show-Tasks } }
    @{ Id = 'informe'; Grupo = 'Uso diario'; Nombre = 'Informe mensual'; Boton = 'Guardar el informe'; Claves = 'resumen reporte html pdf mes'; Que = 'Una página con el espacio liberado, el arranque, las temperaturas, la salud de los discos y tus juegos, para guardar o imprimir.'; Hacer = { Save-MonthReport } }
)

function Get-ToolStates {
    if ($captureDir) { return @{ historial = '2 juegos, 14,5 h'; partidas = '4 juegos, la última copia es de hoy'; velocidad = 'La última es de ayer'; trabajo = 'Apagado'; limites = '1 programa limitado'; semana = '7 días medidos'; tareas = 'Limpiar, el 28/12 a las 22:30' } }
    $states = @{}; $settings = Get-Settings
    $log = @((Get-GameLog).Values | Where-Object { $_ }); $minutes = [int]($log | ForEach-Object { [int]$_.Minutos } | Measure-Object -Sum).Sum
    $states.historial = if ($log.Count) { "$($log.Count) $(if ($log.Count -eq 1) { 'juego' } else { 'juegos' }), $('{0:0.#}' -f ($minutes / 60)) h" } else { 'Se arma solo cuando jugás con el modo juego' }
    $plan = Get-SavePlan
    $states.partidas = if (-not (Test-SavePlan $plan)) { 'Sin configurar' } elseif ($plan.Error) { "No pude copiar $($plan.Error)" } elseif ($plan.Ultima) { "$($plan.Lugares.Count) juegos, la última copia es de $(Format-Age ([DateTime]::Parse($plan.Ultima)))" } else { 'Todavía no hiciste ninguna' }
    $tests = @(Get-SpeedTests); $states.velocidad = if ($tests.Count) { "La última es de $(Format-Age ([DateTime]::Parse($tests[-1].Fecha)))" } else { 'Todavía sin medir' }
    $states.trabajo = if ($App.Work) { "Activo: $($App.Work.Frenados) programas frenados" } else { 'Apagado' }
    $limits = @($settings.Limitados).Count; $states.limites = if ($limits -eq 1) { '1 programa limitado' } elseif ($limits) { "$limits programas limitados" } else { 'Ninguno' }
    $measured = @((Get-WeekDays $(if ($App.LoadDiary) { $App.LoadDiary } else { Get-LoadDiary })).Keys | Where-Object { $_ -gt (Get-Date).AddDays(-7).ToString('yyyy-MM-dd') }).Count
    $states.semana = if ($measured -eq 1) { '1 día medido' } elseif ($measured) { "$measured días medidos" } else { 'Se arma con «Optimizar solo» activado' }
    $next = @($settings.Tareas | ForEach-Object { $when = Get-TaskNext $_; if ($when) { @{ Que = $_.Que; Cuando = $when } } } | Sort-Object { $_.Cuando })[0]
    $states.tareas = if ($next) { "$([Idioma]::T($taskNames[[string]$next.Que])), el $($next.Cuando.ToString('d/M')) a las $($next.Cuando.ToString('HH:mm'))" } else { 'Ninguna' }
    $tidy = @(Get-TidyHistory)[0]; if ($tidy) { $states.ordenar = "La última vez fue $(Format-Age ([DateTime]::Parse($tidy.Fecha)))" }
    $states
}

function Fill-ToolList {
    $chosen = Get-SelectedTool; $states = Get-ToolStates; $list = $UI.ToolList
    $list.BeginUpdate(); $list.Items.Clear()
    foreach ($tool in $toolCatalog) {
        $row = New-Object Windows.Forms.ListViewItem([Idioma]::T([string]$tool.Nombre)); $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink; $row.Tag = $tool; $row.ToolTipText = $tool.Que
        (Add-Cell $row ([Idioma]::T([string]$tool.Grupo))).ForeColor = $App.P.Muted
        (Add-Cell $row $(if ($states[$tool.Id]) { $states[$tool.Id] } else { '—' })).ForeColor = $App.P.Muted
        [void]$list.Items.Add($row)
        if (($chosen -and $chosen.Id -eq $tool.Id)) { $row.Selected = $true }
    }
    $list.EndUpdate(); $list.FitColumns()
    if (-not $chosen) { $list.Items[0].Selected = $true }
    Update-ToolDetail
}
function Get-SelectedTool { $item = $UI.ToolList.SelectedItems | Select-Object -First 1; if ($item) { $item.Tag } }
function Update-ToolDetail {
    $tool = Get-SelectedTool
    if (-not $tool) { return }
    $UI.ToolTitle.Text = $tool.Nombre; $UI.ToolDetail.Text = $tool.Que
    $UI.ToolAction.Text = if ($tool.Id -eq 'trabajo' -and $App.Work) { 'Terminar' } else { $tool.Boton }
}
function Invoke-Tool([string]$id) {
    $tool = @($toolCatalog | Where-Object { $_.Id -eq $id })[0]
    if (-not $tool) { return }
    & $tool.Hacer
    if ($App.Page -eq 'Herramientas') { Fill-ToolList }
}
function Open-Tool([string]$id) { Show-Page 'Herramientas'; Select-ListRow $UI.ToolList { param($tag) $tag.Id -eq $id }; Invoke-Tool $id }

# ---- Piezas de los diálogos

function New-Panel([double]$width, [double]$height) { $panel = New-Box 'None' 0 ''; $panel.Dock = 'None'; $panel.Size = New-Object Drawing.Size((S $width), (S $height)); return $panel }

# Lo elegido se anota al momento: al cerrar el diálogo el control ya no existe.
function New-PickCombo([string]$key, [string]$label, [string[]]$options, [int]$index, [double]$x, [double]$y, [double]$width) {
    $combo = New-Combo $width; $combo.Name = $key; $combo.AccessibleName = [Idioma]::T($label); $combo.Location = New-Object Drawing.Point((S $x), (S $y))
    foreach ($option in $options) { [void]$combo.Items.Add([Idioma]::T($option)) }
    $combo.SelectedIndex = [Math]::Max(0, [Math]::Min($index, $options.Count - 1)); $App.Pick[$key] = $combo.SelectedIndex
    $combo.Add_SelectedIndexChanged({ $App.Pick[$this.Name] = $this.SelectedIndex })
    return $combo
}
function New-PickLabel([string]$text, [double]$x, [double]$y, [double]$width) { $label = New-Label $text $Fonts.Body '' $false; $label.Location = New-Object Drawing.Point((S $x), (S $y)); $label.Size = New-Object Drawing.Size((S $width), (S 24)); return $label }
function New-PickCheck([string]$key, [string]$text, [bool]$on, [double]$x, [double]$y) {
    $check = New-Check $text $x $y; $check.Name = $key; $check.Checked = $on; $App.Pick[$key] = $on
    $check.Add_CheckedChanged({ $App.Pick[$this.Name] = $this.Checked }); return $check
}
# Una lista para marcar: $App.Picked tiene siempre los marcados.
function Set-PickList($list, $picked) { $list.CheckBoxes = $true; $App.Picked = @($picked); $list.Add_ItemChecked({ $App.Picked = @($this.CheckedItems | ForEach-Object { $_.Tag }) }) }
# Una lista para elegir uno: $App.Choice.
function Set-ChoiceList($list) {
    $list.MultiSelect = $false; $App.Choice = $null
    $list.Add_SelectedIndexChanged({ if ($this.SelectedItems.Count) { $App.Choice = $this.SelectedItems[0].Tag } })
    if ($list.Items.Count) { $App.Choice = $list.Items[0].Tag; $list.Items[0].Selected = $true }
}
function Add-Row($list, [string]$text, [object[]]$cells, $tag, [string]$tip = '') {
    $row = New-Object Windows.Forms.ListViewItem($text)
    foreach ($cell in $cells) { if ($cell -is [array]) { [void](Add-Cell $row ([string]$cell[0]) $cell[1]) } else { [void](Add-Cell $row ([string]$cell)) } }
    $row.Tag = $tag; $row.ToolTipText = $tip; [void]$list.Items.Add($row)
    return $row
}

# ---- Informe de la semana

function Show-WeekReport($week = $null) {
    if (-not $week) { $week = Get-WeekReport $(if ($App.LoadDiary) { $App.LoadDiary } else { Get-LoadDiary }) (Get-Settings) (Get-Date) @(try { Get-ModelFamily } catch { }) }
    $text = Format-WeekReport $week; $rows = @($week.Programas)
    if (-not $rows.Count) { [void](Show-Dialog 'Informe de la semana' $text 'Entendido'); return }
    $list = New-DialogList @(@('Lo que más cargó de fondo', 270), @('Procesador', 100, $true), @('Trabajando', 100, $true), @('Días', 60, $true), @('Qué hago', 230)) 0 $rows.Count 800
    foreach ($one in $rows) {
        $row = Add-Row $list $one.Nombre @(@("$($one.Peso.ToString('0.#')) %", $one.Peso), @("$($one.Presente) %", $one.Presente), @([string]$one.Dias, $one.Dias), [Idioma]::T($one.Hago))
        $row.ToolTipText = $one.Proceso
    }
    # Si todavía no recibe el resumen, se lo ofrece acá.
    $weekly = [bool](Get-Settings).ResumenSemanal
    if (Show-Dialog 'Informe de la semana' $text $(if ($weekly) { 'Poner un límite…' } else { 'Avisarme cada semana' }) 'Cerrar' $false $list 850) {
        if ($weekly) { Open-Tool 'limites' } else { Update-Setting 'ResumenSemanal' $true; Update-Setting 'UltimoResumenSemanal' (Get-Date).ToString('o'); Sync-SettingsPage; Set-Status 'Listo: te aviso una vez por semana.' 'accent' }
    }
}

# ---- Historial por juego

function Show-GameHistory($games) {
    $games = @($games | Where-Object { $_ })
    if (-not $games.Count) { [void](Show-Dialog 'Historial por juego' 'Todavía no hay partidas anotadas. Activá el modo juego en la página Juegos: desde la próxima partida anoto cuánto jugás, los FPS y la temperatura.' 'Entendido'); return }
    $list = New-DialogList @(@('Juego', 190), @('Jugado', 75, $true), @('Partidas', 75, $true), @('FPS', 130, $true), @('Placa de video', 110, $true), @('Sin → con modo juego', 165, $true), @('Cómo anda', 225)) 0 ([Math]::Min(10, $games.Count)) 1000
    foreach ($game in $games) {
        $fps = if ($game.Fps) { "$($game.Fps) (mínimo $($game.Bajo))" } else { '—' }
        $row = Add-Row $list $game.Nombre @(@($(if ($game.Minutos -ge 60) { '{0:0.#} h' -f ($game.Minutos / 60) } else { "$($game.Minutos) min" }), $game.Minutos), @([string]$game.Partidas, $game.Partidas), @($fps, [int]$game.Fps), @($(if ($game.Grados) { "$($game.Grados) °C" } else { '—' }), [int]$game.Grados), @($(if ($game.Modo.Medido) { "$($game.Modo.Sin) → $($game.Modo.Con) FPS" } else { [Idioma]::T('Sin medir') }), [int]$game.Modo.Gana), $game.Texto) $game $game.Modo.Texto
        $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink; foreach ($cell in $row.SubItems) { $cell.ForeColor = $App.P.Ink }
        $row.SubItems[6].ForeColor = switch ($game.Tendencia.Veredicto) { 'Peor' { $App.P.Warn } 'Mejor' { $App.P.Accent } default { $App.P.Muted } }
        $row.SubItems[5].ForeColor = if (-not $game.Modo.Medido) { $App.P.Muted } elseif ($game.Modo.Gana -ge 3) { $App.P.Accent } elseif ($game.Modo.Gana -le -3) { $App.P.Warn } else { $App.P.Ink }
    }
    $text = 'FPS y temperatura son el promedio de las últimas diez partidas. Comparo las tres últimas con las de antes. Si un juego anda peor puede ser una actualización suya, el controlador de video, calor o que subiste la calidad.'
    # Del último que jugaste y no tiene comparación, por qué.
    $unmeasured = @($games | Where-Object { -not $_.Modo.Medido })[0]
    if ($unmeasured) { $text = "$([Idioma]::T($text))`n`n$([Idioma]::T("Sin comparar todavía: $($unmeasured.Nombre).")) $([Idioma]::T($unmeasured.Modo.Texto))" }
    [void](Show-Dialog 'Historial por juego' $text 'Entendido' '' $false $list 1050)
}

# ---- Copia de partidas

function Show-SaveCopies {
    [void](Start-Work 'Buscando las partidas guardadas…' '@{ Lugares = @(Get-SavePlaces @(Get-SaveGames $entrada)); Unidades = @(Get-CopyDrives) }' @($App.Apps | Where-Object { $_ }) {
        param($r)
        $found = @($r)[-1]; Set-Status ''
        $plan = Get-SavePlan; $system = [IO.Path]::GetPathRoot($windowsPrefix)
        Show-SaveDialog $plan $found.Lugares @($found.Unidades | Where-Object { $_.Unidad -ne $system -or $plan.Unidad -eq $system })
        if ($App.Page -eq 'Herramientas') { Fill-ToolList }
    })
}

function Show-SaveDialog($plan, $places, $drives) {
    $places = @($places | Where-Object { $_ }); $drives = @($drives | Where-Object { $_ })
    if (-not $places.Count) { [void](Show-Dialog 'Copia de partidas' 'No encontré partidas guardadas en esta PC. Si jugás a algo que guarda en otro lado, sumá esa carpeta desde «Copia de tus carpetas», en Diagnóstico.' 'Entendido'); return }
    if (-not $drives.Count) { [void](Show-Dialog 'Copia de partidas' 'Encontré tus partidas, pero para que la copia sirva tiene que estar en otro disco. Conectá uno externo o un pendrive y volvé a entrar.' 'Entendido'); return }
    $ready = Test-SavePlan $plan; $mine = @($plan.Lugares | ForEach-Object { $_.Ruta }); $current = Find-CopyDrive $plan $drives
    $panel = New-Panel 700 400
    $names = @($drives | ForEach-Object { "$($_.Unidad.TrimEnd('\')) $($_.Nombre) · $(Format-Size $_.Libre) $([Idioma]::T('libres'))" })
    $panel.Controls.Add((New-PickLabel 'Copiar en' 0 6 100)); $panel.Controls.Add((New-PickCombo 'Disco' 'Copiar en' $names ([Array]::IndexOf($drives, $current)) 110 0 400))
    $panel.Controls.Add((New-PickCheck 'Solo' 'Copiar solas al terminar de jugar y una vez por día' ([bool]$plan.Solo) 0 42))
    $list = New-DialogList @(@('Juego', 220), @('Dónde', 350), @('Tamaño', 90, $true)) 1 10 700
    $list.Location = New-Object Drawing.Point(0, (S 80)); $list.Height = S 320
    foreach ($place in $places) { $row = Add-Row $list $place.Nombre @($place.Ruta, @((Format-Size $place.Bytes), $place.Bytes)) $place $place.Ruta; $row.Checked = if ($ready) { $place.Ruta -in $mine -or ($place.Ruta -notin $plan.No -and $place.Bytes -le 2GB) } else { $place.Bytes -le 2GB } }
    Set-PickList $list @($list.CheckedItems | ForEach-Object { $_.Tag })
    $panel.Controls.Add($list)
    $go = Show-Dialog 'Copia de partidas' 'Copio solo cuando algo cambió y guardo las últimas cinco versiones de cada juego. Los originales no se tocan. Los juegos nuevos se suman solos.' 'Copiar ahora' 'Cerrar' $false $panel 750
    if ($captureDir -or (-not $go -and -not $ready)) { return }
    $picked = @($App.Picked | Where-Object { $_ })
    $plan.No = @($places | Where-Object { $_.Ruta -notin @($picked | ForEach-Object { $_.Ruta }) } | ForEach-Object { $_.Ruta })
    # Lo que ya se copiaba y ahora no aparece (un juego desinstalado) sigue en la lista: su copia se puede recuperar.
    $plan.Lugares = @($plan.Lugares | Where-Object { $_.Ruta -notin $plan.No })
    $plan.Lugares = Join-SavePlaces $plan @($picked | ForEach-Object { [pscustomobject]@{ Nombre = $_.Nombre; Ruta = $_.Ruta; Bytes = 0L } })
    $plan.Solo = [bool]$App.Pick['Solo']; $drive = $drives[$App.Pick['Disco']]
    if ($go -or -not $current -or $drive.Serie -ne $current.Serie) { $plan.Unidad = $drive.Unidad; $plan.Serie = $drive.Serie }
    Save-SavePlan $plan
    if (-not $go) { return }
    if (-not $plan.Lugares.Count) { Set-Status 'Listo: sin juegos elegidos, no copio nada.' 'accent'; return }
    [void](Start-Work 'Copiando tus partidas…' 'Invoke-SaveCopy $null $progress' $null {
        param($r)
        $done = @($r | Where-Object { $_ }); $fresh = @($done | Where-Object { $_.Nueva }); $bad = @($done | Where-Object { -not $_.Ok -and $_.Motivo -ne 'no la encuentro' })
        $text = if ($fresh.Count) { "Copié las partidas de $($fresh.Count) $(if ($fresh.Count -eq 1) { 'juego' } else { 'juegos' }) ($(Format-Size ([long]($fresh | Measure-Object Bytes -Sum).Sum)))." } else { 'La copia de tus partidas ya estaba al día.' }
        if ($bad.Count) { $text += " Con problemas: $(@($bad | ForEach-Object { "$($_.Nombre) ($([Idioma]::T($_.Motivo)))" }) -join '; ')." }
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'accent' })
        if ($App.Page -eq 'Herramientas') { Fill-ToolList }
    })
}

# Al terminar una partida y una vez por día. Sin el disco no hace nada ni molesta: vuelve a probar en la próxima.
function Start-AutoSaveCopy {
    $plan = Get-SavePlan
    if (-not $plan.Solo -or -not (Test-SavePlan $plan)) { return }
    $App.SavesTried = Get-Date
    Start-QuietWork 'guardados' 'if (Find-CopyDrive (Get-SavePlan)) { Invoke-SaveCopy @(Get-SaveGames $entrada) $null }' {
        param($r)
        $done = @($r | Where-Object { $_ -and $_.Nueva })
        if ($done.Count -and $form.Visible) { Set-Status "Copié las partidas de $(@($done | Select-Object -First 3 | ForEach-Object { $_.Nombre }) -join ', ')." 'accent' }
    } @($App.Apps | Where-Object { $_ -and $_.SteamId } | ForEach-Object { [pscustomobject]@{ Nombre = $_.Nombre; SteamId = $_.SteamId } })
}

function Show-SaveRestore {
    $plan = Get-SavePlan
    if (-not (Test-SavePlan $plan)) { [void](Show-Dialog 'Recuperar una partida' 'Primero hay que tener copias: elegí tus juegos en «Copia de partidas».' 'Entendido'); return }
    [void](Start-Work 'Buscando las copias…' '$plan = Get-SavePlan; $drive = Find-CopyDrive $plan; @{ Disco = [bool]$drive; Copias = @(if ($drive) { foreach ($place in $plan.Lugares) { foreach ($version in @(Get-SaveVersions (Get-SaveFolder $place.Nombre $drive.Unidad))) { [pscustomobject]@{ Nombre = $place.Nombre; Ruta = $version.Ruta; Fecha = $version.Fecha; Bytes = [long][FileTools]::Measure($version.Ruta, 0).Bytes } } } }) }' $null {
        param($r)
        $found = @($r)[-1]; Set-Status ''
        if (-not $found.Disco) { Set-Status 'El disco de la copia no está conectado. Conectalo y probá de nuevo.' 'warn'; return }
        Show-SaveRestoreDialog $found.Copias
    })
}

function Show-SaveRestoreDialog($copies) {
    $copies = @($copies | Where-Object { $_ } | Sort-Object Nombre, @{ Expression = 'Fecha'; Descending = $true })
    if (-not $copies.Count) { [void](Show-Dialog 'Recuperar una partida' 'Todavía no hay ninguna copia. Se hace sola al terminar de jugar, o desde «Copia de partidas».' 'Entendido'); return }
    $list = New-DialogList @(@('Juego', 320), @('Copia del', 170), @('Tamaño', 100, $true)) 0 ([Math]::Min(10, $copies.Count)) 620
    foreach ($copy in $copies) { [void](Add-Row $list $copy.Nombre @(@($copy.Fecha.ToString('d/M/yyyy HH:mm'), $copy.Fecha.Ticks), @((Format-Size $copy.Bytes), $copy.Bytes)) $copy $copy.Ruta) }
    Set-ChoiceList $list
    if (-not (Show-Dialog 'Recuperar una partida' 'Cerrá el juego antes. Guardo primero la partida de ahora y después pongo la que elijas. Si el juego usa la nube de su tienda, puede preguntarte cuál querés: elegí la de esta PC.' 'Recuperar' 'Cancelar' $false $list 670)) { return }
    if ($captureDir -or -not $App.Choice) { return }
    if ($App.Game) { Set-Status 'Cerrá el juego antes de recuperar una partida.' 'warn'; return }
    [void](Start-Work 'Recuperando la partida…' 'Restore-SaveCopy $entrada.Nombre $entrada.Ruta $progress' @{ Nombre = $App.Choice.Nombre; Ruta = $App.Choice.Ruta } { param($r) $done = @($r | Where-Object { $_ })[-1]; Set-Status "Listo: $($done.Nombre) volvió a la partida elegida." 'accent' })
}

# ---- Mover juegos

function Start-GameDrives {
    [void](Start-Work 'Midiendo tus juegos…' 'Get-GameDrives @(Get-GameList $entrada) $progress' @($App.Apps | Where-Object { $_ }) { param($r) Set-Status ''; Show-GameDrives @($r | Where-Object { $_ }) })
}

function Show-GameDrives($games) {
    $games = @($games | Where-Object { $_ })
    if (-not $games.Count) { [void](Show-Dialog 'Mover juegos entre discos' 'No encontré juegos que se puedan mover. Los de Xbox se mueven desde Configuración de Windows, en Aplicaciones.' 'Entendido'); return }
    $list = New-DialogList @(@('Juego', 290), @('Tamaño', 90, $true), @('Está en', 150), @('Consejo', 230)) 0 ([Math]::Min(10, $games.Count)) 800
    foreach ($game in $games) { [void](Add-Row $list $game.Nombre @(@((Format-Size $game.Bytes), $game.Bytes), "$($game.Unidad) $([Idioma]::T($game.Tipo))", $(if ($game.Conviene) { 'Conviene pasarlo al SSD' } elseif ($game.Tipo -eq 'SSD') { 'Ya está en un SSD' } else { '—' })) $game $game.Ruta) }
    Set-ChoiceList $list
    $slow = @($games | Where-Object { $_.Conviene }).Count
    $text = "$(if ($slow) { 'En un SSD los juegos cargan mucho más rápido; los FPS casi no cambian. ' } else { 'Sirve para hacer lugar en el disco de Windows. ' })Cerrá el juego y su tienda antes. Para traerlo de vuelta, andá a Disco."
    if (-not (Show-Dialog 'Mover juegos entre discos' $text 'Elegir unidad' 'Cerrar' $false $list 850)) { return }
    if (-not $captureDir -and $App.Choice) { Start-FolderMove ([string]$App.Choice.Ruta) ([long]$App.Choice.Bytes) }
}

# ---- Prueba de velocidad

function Show-SpeedReport($report) {
    if (-not $report) {
        if (Show-Dialog 'Prueba de velocidad' 'Mido el procesador, la memoria y el disco en menos de un minuto. Para que sirva, no uses la PC mientras tanto. Conviene hacer una antes de optimizar y otra después.' 'Medir ahora' 'Cancelar') { Start-SpeedTest }
        return
    }
    $list = New-DialogList @(@('Qué', 260), @('Antes', 150, $true), @('Ahora', 150, $true), @('Cambio', 130)) 0 6 720
    foreach ($part in $report.Filas) {
        $change = switch ($part.Veredicto) { 'Mejor' { "+$($part.Cambio) %" } 'Peor' { "$($part.Cambio) %" } 'Igual' { [Idioma]::T('Igual') } default { '—' } }
        $row = Add-Row $list $part.Nombre @((Format-Speed $part.Id $part.Antes), (Format-Speed $part.Id $part.Ahora), $change) $part
        $row.UseItemStyleForSubItems = $false; foreach ($cell in $row.SubItems) { $cell.ForeColor = $App.P.Ink }
        $row.SubItems[3].ForeColor = switch ($part.Veredicto) { 'Mejor' { $App.P.Accent } 'Peor' { $App.P.Warn } default { $App.P.Muted } }
    }
    $text = if (-not $report.Antes) { 'Es tu primera prueba: con la próxima te muestro qué cambió.' } elseif ($report.Cambios) { "Comparo con la prueba del $($report.Antes.ToString('d/M/yyyy')), la última antes de los cambios que hiciste con la app." } else { "Comparo con tu primera prueba, del $($report.Antes.ToString('d/M/yyyy'))." }
    $text += ' Las diferencias chicas son normales de una vez a otra. Optimizar libera a la PC de trabajo de fondo: no hace más rápidas las piezas.'
    if ($report.Bateria) { $text += ' Una de las pruebas se hizo a batería, y así Windows frena el procesador.' }
    if (Show-Dialog 'Prueba de velocidad' $text 'Medir de nuevo' 'Cerrar' $false $list 770) { if (-not $captureDir) { Start-SpeedTest } }
}

function Start-SpeedTest {
    if ($App.Game) { Set-Status 'Cerrá el juego antes de medir: se llevaría toda la PC.' 'warn'; return }
    [void](Start-Work 'Midiendo la velocidad…' 'Measure-PcSpeed $progress' $null { param($r) Set-Status 'Listo: medí la velocidad de tu PC.' 'accent'; Show-SpeedReport (Get-SpeedReport); if ($App.Page -eq 'Herramientas') { Fill-ToolList } })
}

# ---- Modo trabajo

$workHours = @(1, 2, 4, 8, 0)
function Show-WorkMode {
    if ($App.Work) { Stop-Work; return }
    if ($App.Game) { Set-Status 'Ahora está el modo juego: cerrá el juego primero.' 'warn'; return }
    Show-WorkDialog @(Get-WorkChoices)
}

function Show-WorkDialog($choices) {
    $choices = @($choices | Where-Object { $_ })
    if (-not $choices.Count) { [void](Show-Dialog 'Modo trabajo' 'Abrí primero los programas con los que vas a trabajar y volvé acá.' 'Entendido'); return }
    $panel = New-Panel 620 360
    $panel.Controls.Add((New-PickLabel 'Durante' 0 6 90)); $panel.Controls.Add((New-PickCombo 'Horas' 'Durante' @('1 hora', '2 horas', '4 horas', '8 horas', 'Hasta que lo apague') 1 100 0 220))
    $panel.Controls.Add((New-PickCheck 'Callar' 'Silenciar los avisos de Windows' $true 0 42))
    $list = New-DialogList @(@('Programa', 420), @('Memoria que usa', 160, $true)) 0 9 620; $list.Location = New-Object Drawing.Point(0, (S 80)); $list.Height = S 280
    foreach ($choice in $choices) { [void](Add-Row $list $choice.Nombre @(, @((Format-Size $choice.Bytes), $choice.Bytes)) $choice $choice.Ruta) }
    Set-PickList $list @(); $panel.Controls.Add($list)
    $go = Show-Dialog 'Modo trabajo' 'Marcá los programas que vas a usar. Los demás esperan su turno sin cerrarse, y al terminar vuelve todo a como estaba. La música o una llamada pueden cortarse si no las marcás.' 'Empezar' 'Cancelar' $false $panel 670
    if ($captureDir -or -not $go) { return }
    if (-not @($App.Picked).Count) { Set-Status 'No marcaste ningún programa: no cambié nada.' 'warn'; return }
    $App.WorkSwept = Get-Date
    [void](Start-Work 'Empezando el modo trabajo…' 'Start-WorkMode $entrada.Rutas $entrada.Horas $entrada.Callar' @{ Rutas = [string[]]@($App.Picked | ForEach-Object { $_.Ruta }); Horas = $workHours[$App.Pick['Horas']]; Callar = [bool]$App.Pick['Callar'] } {
        param($r)
        $App.Work = @($r | Where-Object { $_ })[-1]; Sync-ToolTimer
        Set-Status "Modo trabajo: frené $($App.Work.Frenados) programas$(if ($App.Work.Hasta) { " hasta las $($App.Work.Hasta.ToString('HH:mm'))" }). Lo terminás desde Herramientas." 'accent'
        if ($App.Page -eq 'Herramientas') { Fill-ToolList }
    })
}

function Stop-Work {
    if (-not $App.Work) { return }
    # Si justo está dando una vuelta, que termine: si no, volvería a frenar lo que acá se suelta.
    if ($App.Quiet['trabajo']) { [void]$App.Quiet['trabajo'].Handle.AsyncWaitHandle.WaitOne(5000) }
    [void](Stop-WorkMode); $App.Work = $null; Sync-ToolTimer
    Set-Status 'Terminó el modo trabajo: dejé todo como estaba.' 'accent'
    if ($App.Page -eq 'Herramientas') { Fill-ToolList }
}

# ---- Límite por programa

function Show-ProgramLimits { Show-LimitDialog @(Get-LimitChoices) }

function Show-LimitDialog($choices) {
    $choices = @($choices | Where-Object { $_ })
    if (-not $choices.Count) { return }
    $list = New-DialogList @(@('Programa', 330), @('Memoria', 110, $true), @('Procesador usado', 160, $true)) 0 10 640
    foreach ($choice in $choices) { $row = Add-Row $list $choice.Nombre @(@($(if ($choice.Bytes) { Format-Size $choice.Bytes } else { 'cerrado' }), $choice.Bytes), @($(if ($choice.Segundos -ge 1) { Format-Seconds $choice.Segundos } else { '—' }), $choice.Segundos)) $choice $choice.Ruta; $row.Checked = $choice.Limitado }
    Set-PickList $list @($choices | Where-Object { $_.Limitado })
    $text = "Los marcados trabajan siempre con prioridad baja: usan lo que sobra. No los marques si reproducen música o video. Para que valga siempre, dejame en la bandeja."
    if (-not (Show-Dialog 'Límite por programa' $text 'Guardar' 'Cancelar' $false $list 690)) { return }
    if ($captureDir) { return }
    Update-Setting 'Limitados' @($App.Picked | Where-Object { $_ } | ForEach-Object { @{ Proceso = $_.Proceso; Nombre = $_.Nombre; Ruta = $_.Ruta } })
    $count = @($App.Picked | Where-Object { $_ }).Count
    Invoke-LimitTick; Sync-ToolTimer
    if ($count -and -not (Get-Settings).Bandeja) { Set-Autonomy $true }
    Set-Status $(if ($count -eq 1) { 'Listo: 1 programa va con prioridad baja.' } elseif ($count) { "Listo: $count programas van con prioridad baja." } else { 'Listo: ningún programa tiene límite.' }) 'accent'
}

function Invoke-LimitTick { $App.LimitTime = Get-Date; Sync-ProgramLimits @((Get-Settings).Limitados) $App.Limits $(if ($App.Game) { [int]$App.Game.Id } else { 0 }) }

# ---- Cámara, micrófono y ubicación

function Start-PermissionUse {
    [void](Start-Work 'Mirando quién usó la cámara, el micrófono y la ubicación…' 'Get-PermissionUse $entrada' @($App.Apps | Where-Object { $_ -and $_.Paquete } | ForEach-Object { [pscustomobject]@{ Paquete = $_.Paquete; Nombre = $_.Nombre } }) { param($r) Set-Status ''; Show-PermissionDialog @($r | Where-Object { $_ }) })
}

function Show-PermissionDialog($uses) {
    # Lo que nunca los usó ocupa lugar sin decir nada, salvo que ya le hayas quitado el acceso.
    $uses = @($uses | Where-Object { $_ -and ($_.Ultima -or -not $_.Permitido) } | Sort-Object @{ Expression = 'Ahora'; Descending = $true }, @{ Expression = 'Ultima'; Descending = $true })
    if (-not $uses.Count) { [void](Show-Dialog 'Cámara, micrófono y ubicación' 'Windows no anotó que algún programa los haya usado.' 'Entendido'); return }
    $list = New-DialogList @(@('Programa', 280), @('Qué usa', 110), @('Última vez', 150), @('Acceso', 200)) 0 ([Math]::Min(10, $uses.Count)) 780
    foreach ($use in $uses) {
        $row = Add-Row $list $use.Nombre @([Idioma]::T($consentNames[$use.Permiso]), @($(if ($use.Ahora) { 'Ahora mismo' } elseif ($use.Ultima) { $use.Ultima.ToString('d/M/yyyy HH:mm') } else { '—' }), $(if ($use.Ultima) { $use.Ultima.Ticks } else { 0L })), $(if (-not $use.Permitido) { 'Quitado' } elseif ($use.Escritorio) { 'Permitido (de escritorio)' } else { 'Permitido' })) $use $use.Ruta
        $row.UseItemStyleForSubItems = $false; foreach ($cell in $row.SubItems) { $cell.ForeColor = $App.P.Ink }
        if ($use.Ahora) { $row.SubItems[2].ForeColor = $App.P.Warn }; if (-not $use.Permitido) { $row.SubItems[3].ForeColor = $App.P.Accent }
    }
    Set-ChoiceList $list
    if (-not (Show-Dialog 'Cámara, micrófono y ubicación' 'Elegí uno para quitarle el acceso o devolvérselo. A los programas de escritorio, como un navegador, Windows solo se lo quita a todos juntos.' 'Cambiar el acceso' 'Cerrar' $false $list 830)) { return }
    $use = $App.Choice
    if ($captureDir -or -not $use) { return }
    $what = [Idioma]::T($consentNames[$use.Permiso]).ToLower(); $allow = -not $use.Permitido
    if ($use.Escritorio) {
        $ask = if ($allow) { "Vuelven a poder usarlo todos los programas de escritorio ($what)." } else { "Ningún programa de escritorio va a poder usarlo ($what): tampoco el navegador, ni los de videollamadas o de voz de los juegos. Se devuelve desde acá mismo." }
        if (-not (Show-Dialog $(if ($allow) { 'Devolver el acceso a todos' } else { 'Quitar el acceso a todos' }) $ask $(if ($allow) { 'Devolver' } else { 'Quitar' }) 'Cancelar')) { return }
    }
    try { Set-PermissionUse $use.Permiso $use.Id $allow } catch { Show-Error $_.Exception.Message; return }
    Set-Status $(if ($allow) { "Listo: devolví el acceso ($what)." } else { "Listo: quité el acceso ($what). Si el programa está abierto, cerralo y abrilo de nuevo." }) 'accent'
    Start-PermissionUse
}

# ---- Controladores

function Start-DriverCheck {
    [void](Start-Work 'Revisando los controladores…' '@(Get-DeviceProblems); @(Get-OldDrivers)' $null {
        param($r)
        $devices = @($r | Where-Object { $_ }); Set-Status ''
        if ($devices.Count) { Show-Devices $devices } else { [void](Show-Dialog 'Dispositivos y controladores' 'Todas las piezas andan bien y ningún controlador importante tiene más de cuatro años.' 'Entendido') }
    })
}

# ---- Borrado seguro

function Start-SecureErase {
    $panel = New-Panel 440 34
    $panel.Controls.Add((New-PickCombo 'Borrar' 'Qué borrar' @('Archivos sueltos', 'Una carpeta entera') 0 0 0 300))
    if (-not (Show-Dialog 'Borrado seguro' 'Escribo encima del contenido y recién ahí lo borro. No pasa por la Papelera ni por la cuarentena: no hay vuelta atrás.' 'Elegir…' 'Cancelar' $false $panel 500)) { return }
    if ($captureDir) { return }
    $paths = @()
    if ($App.Pick['Borrar'] -eq 0) { $dialog = New-Object Windows.Forms.OpenFileDialog; $dialog.Multiselect = $true; $dialog.Title = [Idioma]::T('Elegí qué borrar para siempre'); $dialog.DereferenceLinks = $false; if ($dialog.ShowDialog($form) -eq 'OK') { $paths = @($dialog.FileNames) } }
    else { $dialog = New-Object Windows.Forms.FolderBrowserDialog; $dialog.Description = [Idioma]::T('Elegí qué borrar para siempre'); $dialog.ShowNewFolderButton = $false; if ($dialog.ShowDialog($form) -eq 'OK') { $paths = @($dialog.SelectedPath) } }
    $dialog.Dispose()
    if (-not $paths.Count) { return }
    foreach ($path in $paths) { $block = Get-EraseBlock $path; if ($block) { Show-Error "No puedo borrar «$([IO.Path]::GetFileName($path))»: $block."; return } }
    [void](Start-Work 'Contando los archivos…' '$files = @(Get-EraseFiles $entrada); @{ Archivos = @($files | ForEach-Object { [pscustomobject]@{ Ruta = $_; Bytes = $(try { (New-Object IO.FileInfo($_)).Length } catch { 0L }) } }); Seguro = Test-SureErase $entrada }' ([string[]]$paths) {
        param($r)
        $found = @($r)[-1]; Set-Status ''
        Show-EraseDialog $App.ErasePaths @($found.Archivos | Where-Object { $_ }) ([bool]$found.Seguro)
    })
    $App.ErasePaths = [string[]]$paths
}

function Show-EraseDialog([string[]]$paths, $files, [bool]$sure) {
    $files = @($files); $bytes = [long]($files | Measure-Object Bytes -Sum).Sum
    $list = New-DialogList @(@('Archivo', 560), @('Tamaño', 100, $true)) 0 ([Math]::Min(8, [Math]::Max(1, $files.Count))) 700
    $list.EmptyText = 'La carpeta está vacía.'
    foreach ($file in @($files | Select-Object -First 200)) { [void](Add-Row $list $file.Ruta @(, @((Format-Size $file.Bytes), $file.Bytes)) $file $file.Ruta) }
    $amount = if ($files.Count -eq 1) { '1 archivo' } else { "$($files.Count) archivos" }
    $text = "Voy a borrar $amount ($(Format-Size $bytes)) y no se van a poder recuperar.$(if ($files.Count -gt 200) { ' Muestro los primeros 200.' })"
    if (-not $sure) { $text += "`n`nEstán en un SSD o en un disco que no reconozco: ahí el propio disco decide dónde escribe y pueden quedar restos. Si es algo muy delicado, lo que de verdad protege es cifrar el disco." }
    if (-not (Show-Dialog '¿Borrar para siempre?' $text 'Borrar para siempre' 'Cancelar' $true $list 750)) { return }
    if ($captureDir) { return }
    [void](Start-Work 'Borrando…' 'Invoke-SecureErase $entrada $progress' $paths {
        param($r)
        $done = @($r | Where-Object { $_ })[-1]; $bad = @($done.Fallidos | Where-Object { $_ })
        $amount = if ($done.Borrados -eq 1) { '1 archivo' } else { "$($done.Borrados) archivos" }
        $text = "Borré $amount ($(Format-Size $done.Bytes))."
        if ($bad.Count) { $text += " Quedaron $($bad.Count) sin borrar: $([IO.Path]::GetFileName($bad[0].Ruta)), $($bad[0].Motivo)." }
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'accent' })
    })
}

# ---- Ordenar carpetas

function Show-Tidy {
    $folders = @(@{ Nombre = 'Descargas'; Ruta = Get-DownloadsFolder }, @{ Nombre = 'Escritorio'; Ruta = [Environment]::GetFolderPath('DesktopDirectory') })
    $last = if ($captureDir) { @{ Id = 'x'; Fecha = (Get-Date).ToString('o'); Carpeta = 'C:\Ejemplo\Descargas'; Archivos = @(1, 2, 3) } } else { @(Get-TidyHistory)[0] }
    $options = @('Ordenar Descargas', 'Ordenar el Escritorio'); if ($last) { $options += "$([Idioma]::T('Deshacer lo último:')) $([IO.Path]::GetFileName($last.Carpeta)), $([DateTime]::Parse($last.Fecha).ToString('d/M HH:mm')) ($(@($last.Archivos).Count))" }
    $panel = New-Panel 480 80
    $panel.Controls.Add((New-PickLabel 'Qué hacer' 0 6 100)); $panel.Controls.Add((New-PickCombo 'Orden' 'Qué hacer' $options 0 110 0 370))
    $panel.Controls.Add((New-PickLabel 'Agrupar' 0 50 100)); $panel.Controls.Add((New-PickCombo 'Modo' 'Agrupar' @('Por tipo', 'Por tipo y mes') 0 110 44 370))
    if (-not (Show-Dialog 'Ordenar una carpeta' 'Junto los archivos sueltos en carpetas: Imágenes, Videos, Documentos… Los accesos directos, las carpetas y lo que se está bajando quedan donde están.' 'Seguir' 'Cancelar' $false $panel 530)) { return }
    if ($captureDir) { return }
    if ($App.Pick['Orden'] -eq 2) {
        [void](Start-Work 'Volviendo cada archivo a su lugar…' 'Undo-Tidy $entrada $progress' ([string]$last.Id) { param($r) $done = @($r | Where-Object { $_ })[-1]; Set-Status "Listo: $($done.Vueltos) archivos volvieron a su lugar.$(if ($done.Faltan) { " $($done.Faltan) ya no estaban." })$(if ($done.Fallidos) { " $($done.Fallidos) están en uso: probá de nuevo." })" $(if ($done.Fallidos) { 'warn' } else { 'accent' }); if ($App.Page -eq 'Herramientas') { Fill-ToolList } })
        return
    }
    $folder = $folders[$App.Pick['Orden']].Ruta
    try { $plan = @(Get-TidyPlan $folder ($App.Pick['Modo'] -eq 1)) } catch { Show-Error $_.Exception.Message; return }
    Show-TidyPlan $folder $plan
}

function Show-TidyPlan([string]$folder, $plan) {
    $plan = @($plan | Where-Object { $_ })
    if (-not $plan.Count) { Set-Status 'Esa carpeta ya está ordenada: no hay archivos sueltos para mover.' 'accent'; return }
    $list = New-DialogList @(@('Archivo', 380), @('Va a', 180), @('Tamaño', 90, $true)) 0 10 700
    foreach ($move in @($plan | Sort-Object Lugar, Nombre)) { $row = Add-Row $list $move.Nombre @($move.Lugar, @((Format-Size $move.Bytes), $move.Bytes)) $move $move.Nombre; $row.Checked = $true }
    Set-PickList $list $plan
    $amount = if ($plan.Count -eq 1) { '1 archivo' } else { "$($plan.Count) archivos" }
    if (-not (Show-Dialog 'Esto es lo que movería' "Son $amount de $folder. Desmarcá lo que quieras dejar. Se deshace desde acá mismo." 'Ordenar' 'Cancelar' $false $list 750)) { return }
    if ($captureDir -or -not @($App.Picked | Where-Object { $_ }).Count) { return }
    [void](Start-Work 'Ordenando…' 'Invoke-Tidy $entrada.Carpeta $entrada.Archivos $progress' @{ Carpeta = $folder; Archivos = @($App.Picked) } { param($r) $done = @($r | Where-Object { $_ })[-1]; Set-Status "Listo: ordené $($done.Movidos) archivos.$(if ($done.Fallidos) { " $($done.Fallidos) están en uso y quedaron donde estaban." })" $(if ($done.Fallidos) { 'warn' } else { 'accent' }); if ($App.Page -eq 'Herramientas') { Fill-ToolList } })
}

# ---- Tareas programadas

$taskDays = @(@('Todos los días', (0..6)), @('De lunes a viernes', (1..5)), @('Lunes', 1), @('Martes', 2), @('Miércoles', 3), @('Jueves', 4), @('Viernes', 5), @('Sábado', 6), @('Domingo', 0), @('Hoy, una sola vez', 'hoy'), @('Mañana, una sola vez', 'mañana'))

function Show-Tasks { while (Show-TaskDialog @((Get-Settings).Tareas)) { } }

# Devuelve si hay que mostrarlo de nuevo, con el cambio hecho.
function Show-TaskDialog($tasks) {
    $tasks = @($tasks | Where-Object { $_ })
    $panel = New-Panel 640 300
    $panel.Controls.Add((New-PickLabel 'Qué' 0 6 80)); $panel.Controls.Add((New-PickCombo 'Que' 'Qué' @($taskNames.Values) 0 90 0 260))
    $panel.Controls.Add((New-PickLabel 'Cuándo' 0 50 80)); $panel.Controls.Add((New-PickCombo 'Cuando' 'Cuándo' @($taskDays | ForEach-Object { $_[0] }) 0 90 44 260))
    $panel.Controls.Add((New-PickLabel 'A las' 370 50 50)); $panel.Controls.Add((New-PickCombo 'Hora' 'Hora' @(0..23 | ForEach-Object { '{0:00}' -f $_ }) 22 430 44 90)); $panel.Controls.Add((New-PickCombo 'Minuto' 'Minutos' @(0..11 | ForEach-Object { '{0:00}' -f (5 * $_) }) 6 530 44 90))
    $remove = New-Button 'Quitar la elegida' $G.Remove $false $false; $remove.Location = New-Object Drawing.Point(0, (S 92)); $remove.Enabled = [bool]$tasks.Count
    $App.TaskRemoved = $false
    $remove.Add_Click({ if ($App.Choice) { Remove-ProgramTask $App.Choice.Id; $App.TaskRemoved = $true; $this.FindForm().Close() } })
    $panel.Controls.Add($remove)
    $list = New-DialogList @(@('Tarea', 210), @('Cuándo', 210), @('Próxima vez', 170)) 0 5 640; $list.Location = New-Object Drawing.Point(0, (S 136)); $list.Height = S 164; $list.EmptyText = 'Todavía no hay tareas.'
    foreach ($task in $tasks) { $next = Get-TaskNext $task; [void](Add-Row $list ([Idioma]::T($taskNames[[string]$task.Que])) @("$(Format-TaskDays $task), $($task.Hora)", $(if ($next) { $next.ToString('d/M/yyyy HH:mm') } else { '—' })) $task) }
    Set-ChoiceList $list; $panel.Controls.Add($list)
    $add = Show-Dialog 'Programar tareas' 'Funcionan mientras esté abierta o en la bandeja. Antes de apagar o suspender te aviso un minuto antes, para que puedas cancelarlo; si estás jugando, no lo hago.' 'Agregar' 'Cerrar' $false $panel 690
    if ($captureDir) { return $false }
    if ($App.TaskRemoved) { Sync-ToolTimer; Set-Status 'Listo: quité esa tarea.' 'accent'; return $true }
    if (-not $add) { return $false }
    $when = $taskDays[$App.Pick['Cuando']][1]; $time = '{0:00}:{1:00}' -f $App.Pick['Hora'], (5 * $App.Pick['Minuto']); $what = @($taskNames.Keys)[$App.Pick['Que']]
    $date = switch ($when) { 'hoy' { (Get-Date).ToString('yyyy-MM-dd') } 'mañana' { (Get-Date).AddDays(1).ToString('yyyy-MM-dd') } default { '' } }
    if ($when -eq 'hoy' -and (Get-Date).Date + [TimeSpan]::Parse($time) -le (Get-Date)) { Show-Error 'Esa hora de hoy ya pasó. Elegí otra, o «Mañana, una sola vez».'; return $true }
    if ($what -eq 'Partidas' -and -not (Test-SavePlan)) { Show-Error 'Primero elegí los juegos y el disco en «Copia de partidas».'; return $true }
    Add-ProgramTask $what $time $(if ($date) { @() } else { @($when) }) $date
    if (-not (Get-Settings).Bandeja) { Set-Autonomy $true }
    Sync-ToolTimer; Set-Status 'Listo: tarea agregada.' 'accent'
    return $true
}

function Invoke-ProgramTask($task) {
    switch ([string]$task.Que) {
        'Limpiar' { [void](Start-Work 'Limpieza programada…' 'Invoke-AutoCleanup $progress ''Programada''' $null { param($r) $text = Format-AutoSummary ($r | Select-Object -Last 1); Show-Balloon 'Limpieza programada' $text 'Inicio'; $App.AfterRefreshStatus = $text; Start-Refresh $true }) }
        'Analizar' {
            Start-QuietWork 'programada' 'try { @(Get-Diagnosis $null) } catch { }; try { @(Get-ToolDiagnosis) } catch { }; try { @(Get-CareDiagnosis) } catch { }; try { @(Get-ExtraDiagnosis) } catch { }' {
                param($r)
                $rows = @($r | Where-Object { $_ -and $_.Id })
                if (-not $rows.Count) { return }
                $App.Diagnosis = $rows; $App.DiagTime = Get-Date; Update-DiagBadge
                $watch = @($rows | Where-Object { $_.Estado -in 'Mal', 'Mirar' })
                Show-Balloon 'Revisé tu PC' $(if (-not $watch.Count) { 'No veo problemas.' } else { "Hay $($watch.Count) $(if ($watch.Count -eq 1) { 'cosa' } else { 'cosas' }) para mirar: $($watch[0].Nombre). Tocá para ver el detalle." }) 'Diagnóstico'
            }
        }
        'Partidas' { Start-AutoSaveCopy }
        default { $App.PowerTask = [string]$task.Que }
    }
}

# Un minuto para arrepentirse. No obliga a cerrar: si un programa tiene algo sin guardar, Windows lo pregunta.
function Show-PowerCount([string]$what) {
    $off = $what -eq 'Apagar'
    $label = New-Label '60' $Fonts.Title 'accent'; $App.PowerLeft = 60; $App.PowerLabel = $label
    # Puede aparecer mientras escribís: Enter y la barra espaciadora tienen que cancelar, no apagar.
    $label.Add_VisibleChanged({ $window = $this.FindForm(); if ($window -and $window.CancelButton) { $window.AcceptButton = $null; $window.ActiveControl = $window.CancelButton } })
    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 1000
    $timer.Add_Tick({
        $App.PowerLeft--; $window = $App.PowerLabel.FindForm()
        if (-not $window) { return }
        if (-not $window.TopMost) { $window.TopMost = $true }
        $App.PowerLabel.Text = [string]$App.PowerLeft
        if ($App.PowerLeft -le 0) { $this.Stop(); $window.DialogResult = 'OK' }
    })
    $timer.Start()
    try { $go = Show-Dialog $(if ($off) { 'Voy a apagar la PC' } else { 'Voy a suspender la PC' }) $(if ($off) { 'Es la tarea que programaste. Guardá lo que tengas abierto. Segundos que faltan:' } else { 'Es la tarea que programaste. Segundos que faltan:' }) $(if ($off) { 'Apagar ahora' } else { 'Suspender ahora' }) 'Cancelar' $false $label } finally { $timer.Stop(); $timer.Dispose(); $App.PowerLabel = $null }
    if ($captureDir) { return }
    if (-not $go) { Set-Status $(if ($off) { 'No apago la PC.' } else { 'No suspendo la PC.' }); return }
    if ($off) { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\shutdown.exe') -ArgumentList '/s', '/t', '0' -WindowStyle Hidden } else { [void][Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false) }
}

# ---- Informe mensual

function Save-MonthReport {
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter = [Idioma]::T('Página web (*.html)|*.html'); $dialog.FileName = "$([Idioma]::T('Informe de la PC')) $((Get-Date).ToString('yyyy-MM')).html"
    $path = if ($dialog.ShowDialog($form) -eq 'OK') { $dialog.FileName }; $dialog.Dispose()
    if (-not $path) { return }
    $App.ReportPath = $path
    [void](Start-Work 'Armando el informe…' '[IO.File]::WriteAllText($entrada, (ConvertTo-MonthPage (Get-MonthData)), (New-Object Text.UTF8Encoding($true)))' $path { param($r) Set-Status 'Guardé el informe y te lo abro. Desde el navegador lo podés imprimir o guardar como PDF.' 'accent'; Start-Process $App.ReportPath })
}

# ---- El reloj de las herramientas: límites, modo trabajo y tareas. Anda solo si hace falta.

$App.Pick = @{}; $App.Picked = @(); $App.WorkSwept = [DateTime]::MinValue; $App.PowerTask = ''
$App.Limits = @{}; $App.LimitTime = [DateTime]::MinValue
$UI.ToolTimer = New-Object Windows.Forms.Timer
$UI.ToolTimer.Interval = 20 * 1000
$UI.ToolTimer.Add_Tick({ if (-not $App.ToolBusy) { $App.ToolBusy = $true; try { Invoke-ToolTick } catch { Write-ErrorLog 'herramientas' $_ $appVersion } finally { $App.ToolBusy = $false } } })
function Sync-ToolTimer { $settings = Get-Settings; if (-not $captureDir -and ($App.Work -or @($settings.Limitados).Count -or $App.Limits.Count -or @($settings.Tareas).Count)) { $UI.ToolTimer.Start() } else { $UI.ToolTimer.Stop() } }

function Invoke-ToolTick {
    if ($App.Exiting) { return }
    if (((Get-Date) - $App.LimitTime).TotalSeconds -ge 55) { Invoke-LimitTick }
    if ($App.Work) {
        if ($App.Work.Hasta -and $App.Work.Hasta -le (Get-Date)) { Stop-Work; Show-Balloon 'Terminó el modo trabajo' 'Dejé todo como estaba.' 'Herramientas' }
        elseif (((Get-Date) - $App.WorkSwept).TotalMinutes -ge 2) { $App.WorkSwept = Get-Date; Start-QuietWork 'trabajo' 'Update-WorkMode' { param($r) $now = @($r | Where-Object { $_ })[-1]; if ($App.Work -and $now) { $App.Work = $now } } }
    }
    # Jugando o en medio de otro trabajo, las tareas esperan.
    if ($App.Game -or $App.Job) { return }
    foreach ($task in @(Get-DueTasks)) { Invoke-ProgramTask $task }
    if ($App.PowerTask -and -not $App.Job) { $what = $App.PowerTask; $App.PowerTask = ''; Show-PowerCount $what }
    Sync-ToolTimer
}

# ---- Diagnóstico

function Open-DiagPage {
    $App.Filling = $true; $UI.ChkSpikes.Checked = [bool](Get-Settings).MirarPicos; $App.Filling = $false
    if ($captureDir) { $App.Diagnosis = $App.DiagSample; Fill-DiagList; return }
    if (-not $App.Diagnosis -or ((Get-Date) - $App.DiagTime).TotalMinutes -ge 5) { Start-Diagnosis } else { Fill-DiagList }
}

# Para el puntaje de Inicio y el número del menú: al cargar, o al abrir la ventana desde la bandeja. Escondida no hace falta.
function Update-Diagnosis {
    if (-not $form.Visible -or -not $App.Loaded -or $captureDir) { return }
    if (-not $App.Diagnosis -or ((Get-Date) - $App.DiagTime).TotalHours -ge 2) { Start-Diagnosis }
}

function Start-Diagnosis {
    if ($App.Quiet['diagnostico']) { return }
    Save-Spikes
    $UI.DiagRun.Enabled = $false
    if (-not $App.Diagnosis) { $UI.DiagHead.Text = 'Revisando tu PC…' }
    # Si fallan los renglones de las herramientas, lo demás de la revisión se muestra igual.
    Start-QuietWork 'diagnostico' 'try { $main = @(Get-Diagnosis $entrada) } catch { return @{ Falla = $_.Exception.Message } }; $main; try { @(Get-ToolDiagnosis) } catch { }; try { @(Get-CareDiagnosis) } catch { }; try { @(Get-ExtraDiagnosis) } catch { }' {
        param($r)
        $UI.DiagRun.Enabled = $true
        $rows = @($r | Where-Object { $_.Id })
        if (-not $rows.Count) { $UI.DiagHead.Text = 'No pude terminar la revisión'; if (-not $App.Score) { $UI.ScoreText.Text = 'No pude terminar la revisión' }; $UI.DiagText.Text = [string]@($r)[0].Falla; return }
        $App.Diagnosis = $rows; $App.DiagTime = Get-Date
        Fill-DiagList
    } $App.Internet
}

function Fill-DiagList {
    $list = $UI.DiagList; $chosen = Get-SelectedDiag
    $words = @{ Bien = 'Bien'; Mirar = 'Para mirar'; Mal = 'Atención'; Info = '—' }; $order = 'Mal', 'Mirar', 'Info', 'Bien'
    $list.BeginUpdate(); $list.Items.Clear()
    foreach ($level in $order) { foreach ($row in @($App.Diagnosis | Where-Object { $_ -and $_.Estado -eq $level })) {
        $item = New-Object Windows.Forms.ListViewItem([string]$row.Nombre)
        $item.UseItemStyleForSubItems = $false; $item.ForeColor = $App.P.Ink; $item.Tag = $row; $item.ToolTipText = "$($row.Resultado)`n$($row.Detalle)"
        (Add-Cell $item $words[$level]).ForeColor = switch ($level) { 'Mal' { $App.P.Danger } 'Mirar' { $App.P.Warn } 'Bien' { $App.P.Accent } default { $App.P.Muted } }
        (Add-Cell $item $row.Resultado).ForeColor = if ($level -in 'Mal', 'Mirar') { $App.P.Ink } else { $App.P.Muted }
        [void]$list.Items.Add($item)
        if ($chosen -and $chosen.Id -eq $row.Id) { $item.Selected = $true }
    } }
    $list.EndUpdate(); $list.FitColumns()
    $watch = @($App.Diagnosis | Where-Object { $_.Estado -in 'Mal', 'Mirar' })
    $UI.DiagHead.Text = if (-not $watch.Count) { 'No veo problemas en tu PC' } elseif ($watch.Count -eq 1) { 'Encontré 1 cosa para mirar' } else { "Encontré $($watch.Count) cosas para mirar" }
    $UI.DiagText.Text = if ($watch.Count) { 'Empezá por la primera: abajo te digo qué hacer.' } else { 'Tocá un renglón para ver el detalle.' }
    if (-not $chosen -and $list.Items.Count) { $list.Items[0].Selected = $true }
    Update-DiagBadge
    Update-Score
    Update-DiagDetail
}

function Get-SelectedDiag { $item = $UI.DiagList.SelectedItems | Select-Object -First 1; if ($item) { $item.Tag } }

function Update-DiagDetail {
    $row = Get-SelectedDiag
    $UI.DiagTitle.Text = if ($row) { $row.Nombre } else { 'Tocá un renglón para ver de qué se trata' }
    $UI.DiagDetail.Text = if ($row) { $row.Detalle } else { '' }
    $button = if ($row -and $row.Id -eq 'fps' -and $App.Quiet['fps']) { 'Cancelar la medición' } elseif ($row) { [string]$row.Boton } else { '' }
    if ($button) { $UI.DiagAction.Text = $button }
    Set-Shown $UI.DiagAction.Parent ([bool]$button)
}

function Invoke-DiagAction {
    $row = Get-SelectedDiag
    if (-not $row) { return }
    switch ($row.Id) {
        'lenta' { Show-Spikes @($row.Datos) }
        'arranque' { Show-StartupReport $row.Datos }
        'efecto' { Show-ChangeEffect $row.Datos }
        'fps' { if ($App.Quiet['fps']) { Stop-FpsTest } else { Start-FpsTest @($row.Datos) } }
        'internet' { Start-InternetTest }
        'video' { if ($row.Datos.Pagina -like 'https://*') { Start-Process $row.Datos.Pagina } }
        'cuelgues' { Show-Crashes @($row.Datos) }
        'calor' { Show-HeatHistory $row.Datos }
        'antivirus' { Show-Security }
        'bateria' { Show-ProcessReport }
        'windows' { Show-WindowsDrift $row.Datos }
        'fuga' { Show-Leaks @($row.Datos) }
        'mejorar' { Show-UpgradeAdvice @($row.Datos) }
        'frenos' { Show-HiddenLimits @($row.Datos) }
        'dispositivos' { Show-Devices @($row.Datos) }
        'copias' { Show-Copies }
        'extensiones' { Show-Extensions @($row.Datos) }
        'instalaciones' { Show-InstallNotes @($row.Datos) }
        'juegos' { Open-Tool 'historial' }
        'partidas' { Open-Tool 'partidas' }
    }
}

function Show-Spikes($spikes) {
    $spikes = @($spikes | Where-Object { $_ })
    $list = New-DialogList @(@('Cuándo', 150), @('Programa', 290), @('Al límite', 120), @('Hasta', 80, $true), @('Duró', 80, $true)) 1 ([Math]::Min(12, $spikes.Count) + 1) 740
    foreach ($spike in @($spikes | Select-Object -First 100)) {
        $row = New-Object Windows.Forms.ListViewItem($spike.Desde.ToString('ddd d/M HH:mm'))
        [void](Add-Cell $row $spike.Nombre); [void](Add-Cell $row $(if ($spike.Que -eq 'Calor') { 'Temperatura' } else { $spike.Que }))
        [void](Add-Cell $row "$($spike.Valor) $(if ($spike.Que -eq 'Calor') { '°C' } else { '%' })" $spike.Valor); [void](Add-Cell $row (Format-Seconds $spike.Segundos) $spike.Segundos)
        [void]$list.Items.Add($row)
    }
    if (Show-Dialog '¿Por qué anda lenta?' 'Cada vez que la PC llegó al límite en los últimos 7 días, y qué programa fue. Si uno se repite y no lo usás, quitalo desde Optimizar.' 'Quitar procesos' 'Cerrar' $false $list 790) { Show-Page 'Optimizar'; Show-RemovePrograms }
}

function Show-StartupReport($report) {
    if (-not $report) { return }
    $programs = @($report.Programas)
    $list = New-DialogList @(@('Programa', 310), @('Arrancó a los', 110, $true), @('Trabajó', 100, $true), @('Leyó del disco', 120, $true)) 0 ([Math]::Min(12, $programs.Count)) 680
    foreach ($program in $programs) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        [void](Add-Cell $row "$($program.A) s" $program.A); [void](Add-Cell $row ('{0:0.0} s' -f $program.Cpu) $program.Cpu); [void](Add-Cell $row (Format-Size $program.Leido) ([long]$program.Leido))
        [void]$list.Items.Add($row)
    }
    $text = "El $($report.Fecha.ToString('d/M')) a las $($report.Fecha.ToString('HH:mm')) la PC quedó tranquila $($report.Segundos) segundos después de mostrar el escritorio. Los que más trabajaron en ese rato son los que más la demoran."
    if (Show-Dialog 'Qué demora el arranque' $text 'Ir a Arranque' 'Cerrar' $false $list 730) { Show-Page 'Arranque' }
}

function Show-ChangeEffect($effect) {
    $changes = @($effect.Cambios | Where-Object { $_ } | Sort-Object Fecha -Descending)
    if (-not $changes.Count) { return }
    $list = New-DialogList @(@('Qué cambiaste', 430), @('Cuándo', 170)) 0 ([Math]::Min(10, $changes.Count) + 1) 660
    foreach ($change in $changes) {
        $row = New-Object Windows.Forms.ListViewItem([Idioma]::T([string]$change.Nombre))
        [void](Add-Cell $row $change.Fecha.ToString('d/M/yyyy HH:mm') $change.Fecha.Ticks); [void]$list.Items.Add($row)
    }
    $text = if ($null -ne $effect.Antes) { "Antes, la PC quedaba tranquila en $($effect.Antes) segundos; ahora, en $($effect.Ahora). Es el valor del medio de hasta cinco arranques de cada lado." } else { 'Todavía no tengo tres arranques medidos de cada lado para comparar.' }
    $text = @($text) + @(Format-EffectExtras $effect) -join ' '
    if (Show-Dialog '¿Sirvieron los cambios?' "$text Cualquiera se puede deshacer desde Optimizar o Arranque." 'Ir a Optimizar' 'Cerrar' $false $list 710) { Show-Page 'Optimizar' }
}

function Show-HeatHistory($report) {
    if (-not $report) { return }
    $list = New-DialogList @(@('Mes', 200), @('Lo habitual', 130, $true), @('Lo más alto', 130, $true), @('Días jugados', 130, $true)) 0 ([Math]::Min(10, $report.Meses.Count)) 640
    foreach ($month in $report.Meses) {
        $name = (Get-Culture).TextInfo.ToTitleCase($month.Mes.ToString('MMMM yyyy'))
        $row = New-Object Windows.Forms.ListViewItem($name)
        foreach ($value in "$($month.Grados) °C", "$($month.Max) °C", "$($month.Dias)") { [void](Add-Cell $row $value) }
        [void]$list.Items.Add($row)
    }
    $text = if ($null -eq $report.Subio) { "Miro la placa de video mientras jugás, desde el $($report.Desde.ToString('d/M/yyyy')). Con tres días de juego recientes y cinco de hace dos meses o más, te digo si calienta más que antes." }
            elseif ($report.Subio -ge 6) { "En las últimas dos semanas calienta $($report.Subio) °C más que hace unos meses. Suele ser polvo en los ventiladores o pasta térmica gastada. También sube si jugás a algo más pesado." }
            else { 'Calienta más o menos lo mismo que hace unos meses.' }
    [void](Show-Dialog 'Temperatura al jugar' $text 'Entendido' '' $false $list 690)
}

function Show-Crashes($crashes) {
    $crashes = @($crashes | Where-Object { $_ })
    $list = New-DialogList @(@('Qué pasó', 140), @('Dónde', 200), @('Veces', 60, $true), @('Última vez', 110), @('Qué significa', 350)) 4 ([Math]::Min(9, $crashes.Count) + 2) 880
    $list.DetailColumn = 4; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($crash in @($crashes | Select-Object -First 60)) {
        $row = New-Object Windows.Forms.ListViewItem([string]$crash.Tipo)
        [void](Add-Cell $row $crash.Nombre); [void](Add-Cell $row ([string]$crash.Veces) ([int]$crash.Veces)); [void](Add-Cell $row $crash.Hora.ToString('d/M HH:mm') $crash.Hora); [void](Add-Cell $row $crash.Texto)
        $row.ToolTipText = $crash.Texto; [void]$list.Items.Add($row)
    }
    [void](Show-Dialog 'Cuelgues y pantallas azules' 'Lo que Windows anotó en los últimos 30 días, de lo más grave a lo más leve.' 'Entendido' '' $false $list 930)
}

function Start-InternetTest {
    [void](Start-Work 'Probando la conexión…' 'Get-InternetReport $progress' $null {
        param($r)
        $App.Internet = @($r | Where-Object { $_ })[-1]
        $verdict = Get-InternetVerdict $App.Internet
        Set-Status "$($verdict.Texto)." $(if ($verdict.Estado -eq 'Bien') { 'accent' } else { 'warn' })
        Start-Diagnosis
        if ($App.Internet.Conectado) { Show-InternetReport $App.Internet }
    })
}

function Show-InternetReport($report) {
    $use = @($report.Uso | Where-Object { $_ }); $total = [long](($use | Measure-Object Total -Sum).Sum)
    $list = New-DialogList @(@('Programa', 320), @('Bajó', 110, $true), @('Subió', 110, $true)) 0 ([Math]::Min(9, $use.Count)) 580
    $list.EmptyText = 'Windows no me dejó ver qué programas usaron internet.'
    foreach ($program in $use) {
        $row = New-Object Windows.Forms.ListViewItem([string]$program.Nombre)
        [void](Add-Cell $row (Format-Size $program.Baja) $program.Baja); [void](Add-Cell $row (Format-Size $program.Sube) $program.Sube); [void]$list.Items.Add($row)
    }
    $near = if ($report.Modem.Lost -eq $report.Modem.Sent) { 'tu módem no contesta estas pruebas' } else { "$([int]$report.Modem.Average) ms hasta el módem" }
    $dns = @($report.Dns | Where-Object { $_.Ms -ge 0 } | ForEach-Object { "$($_.Nombre) $([int]$_.Ms) ms" }) -join ', '
    $cuts = @($report.Cortes | Where-Object { $_ }); $last = if ($cuts.Count) { ", el último el $(@($cuts | Sort-Object Hora)[-1].Hora.ToString('d/M HH:mm'))" }
    $text = "•  Respuesta: $near y $([int]$report.Afuera.Average) ms hasta internet. Se perdieron $($report.Afuera.Lost) de $($report.Afuera.Sent) pruebas.`n•  DNS (traduce los nombres de las páginas): $dns. $($report.Consejo)`n•  Cortes en 7 días: $($cuts.Count)$last.`n`nEn las últimas 24 horas los programas movieron $(Format-Size $total):"
    [void](Show-Dialog 'Tu conexión' $text 'Entendido' '' $false $list 630)
}

# ---- FPS con y sin modo juego

function Start-FpsTest($tests) {
    if ($App.Game) { [void](Show-Dialog 'Cerrá el juego primero' 'Necesito el permiso de Windows antes de que abras el juego, para no interrumpirte la partida.' 'Entendido'); return }
    $tests = @($tests | Where-Object { $_ }); $list = $null
    if ($tests.Count) {
        $list = New-DialogList @(@('Juego', 250), @('Cuándo', 110), @('Sin modo juego', 130, $true), @('Con modo juego', 130, $true)) 0 ([Math]::Min(5, $tests.Count)) 640
        foreach ($test in $tests) {
            $row = New-Object Windows.Forms.ListViewItem([string]$test.Nombre); $row.ToolTipText = Format-FpsResult $test
            [void](Add-Cell $row (Format-Age ([DateTime]::Parse($test.Fecha)))); [void](Add-Cell $row "$([int]$test.Sin) FPS" ([int]$test.Sin)); [void](Add-Cell $row "$([int]$test.Con) FPS" ([int]$test.Con)); [void]$list.Items.Add($row)
        }
    }
    $text = "1.  Tocá «Empezar» y aceptá el permiso de Windows: hace falta para contar las imágenes.`n2.  Abrí el juego y entrá a una partida.`n3.  Jugá normal unos tres minutos, sin cambiar de ventana.`n`nMientras tanto prendo y apago el modo juego dos veces, y comparo. Cuando salgas del juego te aviso cómo dio. No cierro ningún programa.$(if ($tests.Count) { "`n`nTus mediciones:" })"
    if (-not (Show-Dialog 'Medir los FPS de un juego' $text 'Empezar' 'Cancelar' $false $list 690)) { return }
    Start-FpsWork $false
}

# $auto: la que se hace sola la primera vez que jugás a algo. Espera más a que pases el menú, y si no sale no molesta: prueba en otra partida.
function Start-FpsWork([bool]$auto) {
    $App.FpsAuto = $auto; $how = if ($auto) { ' 25 150 60 $true' } else { '' }
    foreach ($old in @(try { [IO.Directory]::GetDirectories($fpsFolder) } catch { })) { try { [IO.Directory]::Delete($old, $true) } catch { } }
    $App.FpsFolder = Join-Path $fpsFolder ([guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($App.FpsFolder)
    $place = ConvertTo-Literal $App.FpsFolder
    Start-QuietWork 'fps-permiso' "try { `$a = @(Invoke-ElevatedRemoval @(@{ Indice = 0; Ruta = $place }) 'Save-FrameTrace' 'fps-permiso')[0]; `$why = [string]`$a.Error } catch { `$why = 'No diste el permiso de Windows, así que no medí nada.' }; if (`$why) { [IO.File]::WriteAllText((Join-Path $place 'cancelar'), `$why) }; 'listo'" { param($r) }
    Start-QuietWork 'fps' "try { Measure-GameFps $place$how } catch { @{ Ok = `$false; Motivo = `$_.Exception.Message } } finally { [IO.File]::WriteAllText((Join-Path $place 'terminar'), '') }" {
        param($r)
        $answer = @($r | Where-Object { $_ })[-1]; $App.FpsFolder = $null; $App.Game = $null
        Update-GamePage
        $text = if ($answer.Ok) { Format-FpsResult $answer.Prueba } else { [string]$answer.Motivo }
        if ($App.FpsAuto -and -not $answer.Ok) {
            # Queda anotado por qué, en Diagnóstico y en el historial. Avisa una sola vez, cuando ya no va a insistir.
            if ((Save-FpsMiss $App.FpsName $text) -lt 3) { return }
            $text = "$($App.FpsName): $text Probé tres veces: podés medirlo desde Diagnóstico."
        }
        Set-Status $text $(if ($answer.Ok) { 'accent' } else { 'warn' })
        Send-UpdateNote @{ Titulo = $(if ($answer.Ok) { 'Listo: medí los FPS' } else { 'No pude medir los FPS' }); Texto = $text; Etiqueta = 'fps' }
        $App.DiagTime = [DateTime]::MinValue
        if ($form.Visible -and $App.Page -eq 'Diagnóstico') { Start-Diagnosis }
    }
    if ($auto) { return }
    Set-Status 'Abrí el juego cuando quieras: empiezo a medir solo.' 'accent'
    Update-DiagDetail
}

function Switch-FpsAuto {
    $on = [bool](Get-Settings).MedirFps
    $text = "Está $(if ($on) { 'activado' } else { 'apagado' }). Con el modo juego puesto, en cada partida:`n`n•  Cuento los FPS y miro la placa, la memoria y lo que trabaja de fondo.`n•  Si el juego va lento o da tirones, aprieto más ahí mismo. Al salir todo vuelve a como estaba.`n•  Al cerrarlo corrijo lo que falte en Windows, y en la partida siguiente compruebo si sirvió. Si anduvo peor, lo deshago.`n•  La primera vez en cada juego comparo los FPS con y sin modo juego. Son unos cuatro minutos y se repite una vez por mes.`n`nSolo lo hago si Windows no necesita mostrarte su cartel de permiso en medio de la partida."
    if (Show-Dialog 'Medir y mejorar los juegos solo' $text $(if ($on) { 'Apagar' } else { 'Activar' }) 'Cancelar' $false $null 620) { Update-Setting 'MedirFps' (-not $on); Set-Status $(if ($on) { 'Ya no mido ni corrijo los juegos solo.' } else { 'Listo: en cada partida mido los FPS y corrijo lo que pueda.' }) 'accent' }
}

function Stop-FpsTest {
    if ($App.FpsFolder) { try { [IO.File]::WriteAllText((Join-Path $App.FpsFolder 'cancelar'), 'Cancelaste la medición.') } catch { } }
    Set-Status 'Cancelé la medición.'
}

# ---- Momentos lentos y calor

$UI.SpikeTimer = New-Object Windows.Forms.Timer
$UI.SpikeTimer.Interval = 60 * 1000
$UI.SpikeTimer.Add_Tick({ try { Save-Spikes; Send-HeatWarning; Send-LeakWarning } catch { } })
$UI.InstallTimer = New-Object Windows.Forms.Timer
$UI.InstallTimer.Interval = 60 * 1000
$UI.InstallTimer.Add_Tick({ if (-not $App.Quiet['instalaciones']) { $scan = [InstallWatch]::Take(); if ($scan) { Start-QuietWork 'instalaciones' 'Update-InstallWatch $entrada' { param($r) } $scan } } })
function Set-InstallWatch([bool]$on) { if ($on) { [InstallWatch]::Start([string[]]@(Get-WatchRoots), [string[]]$watchSkip); $UI.InstallTimer.Start() } else { [InstallWatch]::Stop(); $UI.InstallTimer.Stop() } }

# La placa de video se mira solo con algo a pantalla completa: preguntarle seguido no la dejaría descansar.
function Save-Spikes {
    $found = @([SlowWatch]::Take())
    if ([SlowWatch]::Running -and ($App.Game -or [Presence]::IsBusy())) {
        $hot = @([HeatProbe]::Cards() | Sort-Object Celsius -Descending)[0]
        if ($hot) { try { Add-HeatSample $hot.Celsius } catch { } }
        if ($hot -and $hot.Celsius -ge 88) { $found += [pscustomobject]@{ When = Get-Date; Kind = 'Calor'; Name = 'Placa de video'; Path = ''; Value = [int]$hot.Celsius; Front = $false }; $App.HeatNote = [int]$hot.Celsius }
    }
    if ($found.Count) { Add-Spikes $found }
}

function Send-HeatWarning {
    if (-not $App.HeatNote -or (Test-DoNotDisturb)) { return }
    $heat = $App.HeatNote; $App.HeatNote = $null; $last = (Get-Settings).UltimoAvisoCalor
    if ($last -and ((Get-Date) - [DateTime]::Parse($last)).TotalDays -lt 3) { return }
    Update-Setting 'UltimoAvisoCalor' (Get-Date).ToString('o')
    Show-Balloon 'La placa de video se calentó' "Llegó a $heat °C. Limpiá los ventiladores y dejale aire." 'Diagnóstico'
}

# ---- Volver todo como estaba

function Show-RestoreAll {
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $items = @(Get-RestoreList)
    if (-not $items.Count) { [void](Show-Dialog 'Volver todo como estaba' 'No hay nada para deshacer: no tengo anotado ningún cambio mío en Windows.' 'Entendido'); return }
    Show-RestoreDialog $items
}

function Show-RestoreDialog($items) {
    $items = @($items)
    $list = New-DialogList @(@('Qué cambié', 340), @('Tipo', 170), @('Cuándo', 130)) 0 ([Math]::Min(9, $items.Count)) 680
    foreach ($item in $items) {
        $row = New-Object Windows.Forms.ListViewItem([string]$item.Nombre)
        [void](Add-Cell $row $item.Tipo); [void](Add-Cell $row $(if ($item.Fecha) { Format-Age ([DateTime]::Parse($item.Fecha)) } else { 'encendido' })); [void]$list.Items.Add($row)
    }
    $text = "Deshago todo esto, también lo que cambiaste en «Seguridad». Windows puede pedirte permiso hasta tres veces.`n`nNo vuelven los archivos que limpiaste ni los programas que desinstalaste: lo que esté en la cuarentena lo recuperás desde ahí."
    if (-not (Show-Dialog 'Volver todo como estaba' $text 'Deshacer todo' 'Cancelar' $true $list 730)) { return }
    $UI.GameTimer.Stop(); $App.Game = $null; Stop-Sleeper
    Update-Setting 'Limitados' @((Get-Settings).Limitados | Where-Object { -not $_.Solo }); Invoke-LimitTick; Sync-ToolTimer
    [void](Start-Work 'Dejando todo como estaba…' '$done = @(Restore-Everything $progress); @{ Resultados = $done; Ajustes = @(Get-Tweaks) }' $null {
        param($r)
        $answer = @($r)[-1]; $App.Tweaks = @($answer.Ajustes); $App.Tune = $null
        Fill-TweakList; Update-TuneCard; Update-GamePage; Start-ProgramRefresh
        $bad = @($answer.Resultados | Where-Object { $_ -and -not $_.Ok })
        $text = if ($bad.Count) { "Volví casi todo. No pude con $(@($bad | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ')." } else { 'Listo: quedó todo como estaba. Reiniciá la compu para terminar.' }
        $App.AfterRefreshStatus = $text
        Start-Refresh $true
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'accent' })
    })
}

# ---- Perfil de un juego

$profileFans = [ordered]@{ '' = 'Como siempre'; p45 = 'Lentos · 45 %'; p60 = 'Intermedios · 60 %'; p80 = 'Rápidos · 80 %'; p100 = 'Al máximo · 100 %' }
$profileShow = [ordered]@{ '' = 'Como siempre'; fps = 'Solo los FPS'; todas = 'Todas'; no = 'No mostrarlas' }

function Show-GameProfile {
    $game = @($UI.GameList.SelectedItems | ForEach-Object { $_.Tag })[0]
    if (-not $game) { Set-Status 'Tocá primero un juego de la lista.' 'warn'; return }
    $own = Get-GameProfile $game.Ruta
    $names = @(@($own.Cerrar) + @($own.Dejar) | Where-Object { $_ })
    $programs = @(@(Get-GameCloseChoices) + @($names | ForEach-Object { [pscustomobject]@{ Proceso = $_; Nombre = $_; Bytes = 0L } }) | Where-Object { $_ } | Group-Object Proceso | ForEach-Object { $_.Group[0] } |
        Sort-Object @{ Expression = { $_.Proceso -in $names }; Descending = $true }, @{ Expression = 'Bytes'; Descending = $true } | Select-Object -First 8)
    # Lo que esta PC no puede hacer no se ofrece, salvo que ya esté elegido.
    $can = @{ Vent = $own.Vent -or [BoardFans]::Version -ge 2; Pantalla = $own.Pantalla -or @(try { [ScreenRates]::All() | Where-Object { $_.Max -gt $_.Now + 1 } } catch { }).Count }
    Show-GameProfileDialog $game $own $programs $(if (Test-TwoCards) { Get-GpuChoice $game.Ruta }) $can
}

# A la izquierda, cómo se juega; a la derecha, qué pasa con cada programa.
function Show-GameProfileDialog($game, $own, $programs, $gpu = $null, $can = @{ Vent = $true; Pantalla = $true }) {
    $programs = @($programs | Where-Object { $_ })
    $panel = New-Box 'None' 0 ''; $panel.Dock = 'None'
    $App.ProfileChoice = @{ Plan = [bool]$own.Plan; Fuerte = [bool]$own.Fuerte; Pantalla = [bool]$own.Pantalla; Vent = [string]$own.Vent; Metricas = [string]$own.Metricas; Placa = -1; Programas = @{} }
    $row = {
        param($text, $x, $y, $wide, $options, $chosen, $key)
        $name = New-Label $text $Fonts.Body '' $false
        $name.AutoEllipsis = $true; $name.Location = New-Object Drawing.Point((S $x), (S ($y + 6))); $name.Size = New-Object Drawing.Size((S $wide), (S 24))
        $combo = New-Combo 184
        $combo.Location = New-Object Drawing.Point((S ($x + $wide + 8)), (S $y)); $combo.Name = $key; $combo.AccessibleName = $text
        foreach ($option in $options) { [void]$combo.Items.Add($option) }
        $combo.SelectedIndex = [Math]::Max(0, $chosen); $panel.Controls.AddRange(@($name, $combo)); $combo
    }
    $y = 0
    $combo = & $row 'Métricas en pantalla' 0 $y 176 @($profileShow.Values) @($profileShow.Keys).IndexOf([string]$own.Metricas) 'Metricas'
    $combo.Add_SelectedIndexChanged({ $App.ProfileChoice.Metricas = @($profileShow.Keys)[$this.SelectedIndex] }); $y += 40
    if ($can.Vent) {
        $combo = & $row 'Ventiladores' 0 $y 176 @($profileFans.Values) @($profileFans.Keys).IndexOf([string]$own.Vent) 'Vent'
        $combo.Add_SelectedIndexChanged({ $App.ProfileChoice.Vent = @($profileFans.Keys)[$this.SelectedIndex] }); $y += 40
    }
    if ($null -ne $gpu) {
        $App.ProfileChoice.Placa = $gpu
        $combo = & $row 'Placa de video' 0 $y 176 @('La que elija Windows', 'La que gasta menos', 'La más potente') $gpu 'Placa'
        $combo.Add_SelectedIndexChanged({ $App.ProfileChoice.Placa = $this.SelectedIndex }); $y += 40
    }
    $y += 6
    foreach ($entry in @('Plan', 'Windows en Alto rendimiento', $true), @('Fuerte', 'Frenar todo lo demás al máximo', $true), @('Pantalla', 'Monitor a su frecuencia más alta', [bool]$can.Pantalla)) {
        if (-not $entry[2]) { continue }
        $check = New-Check $entry[1] 0 $y; $check.Name = $entry[0]; $check.Checked = [bool]$App.ProfileChoice[$entry[0]]
        $check.Add_CheckedChanged({ $App.ProfileChoice[$this.Name] = $this.Checked })
        $panel.Controls.Add($check); $y += 34
    }
    $high = $y; $y = 0
    foreach ($program in $programs) {
        $combo = & $row $program.Nombre 408 $y 212 @('Frenarlo', 'Cerrarlo', 'No tocarlo') $(if ($program.Proceso -in $own.Cerrar) { 1 } elseif ($program.Proceso -in $own.Dejar) { 2 } else { 0 }) $program.Proceso
        $App.ProfileChoice.Programas[$program.Proceso] = $combo.SelectedIndex
        $combo.Add_SelectedIndexChanged({ $App.ProfileChoice.Programas[$this.Name] = $this.SelectedIndex }); $y += 40
    }
    $panel.Size = New-Object Drawing.Size((S $(if ($programs.Count) { 812 } else { 372 })), (S ([Math]::Max($high, $y))))
    $text = "Se aplica solo cuando abrís este juego, y al salir vuelve todo a como estaba.$(if ($programs.Count) { ' «No tocarlo» sirve, por ejemplo, para el que usás para grabar o hablar.' } else { ' Para elegir qué hacer con cada programa, abrilos y volvé a entrar.' })"
    if (-not (Get-Settings).ModoJuego -and -not $captureDir) { $text += ' Necesita el modo juego activado.' }
    if (-not (Show-Dialog $game.Nombre $text 'Guardar' 'Cancelar' $false $panel $(if ($programs.Count) { 862 } else { 520 }))) { return }
    $choice = $App.ProfileChoice; $chosen = $choice.Programas
    $close = @($chosen.Keys | Where-Object { $chosen[$_] -eq 1 } | Sort-Object); $leave = @($chosen.Keys | Where-Object { $chosen[$_] -eq 2 } | Sort-Object)
    Save-GameProfile $game.Ruta $close $leave $choice.Plan $choice
    if ($choice.Placa -ge 0) { Set-GpuChoice $game.Ruta $choice.Placa }
    Set-FanTimer; $denied = $choice.Metricas -in 'fps', 'todas' -and (Test-ElevationPrompt) -and -not (Start-FrameLink)
    if ($App.Game) { Close-GamePanel; Sync-GamePanel }
    if ($denied) { Set-Status 'Guardé el perfil, pero sin el permiso de Windows las métricas van sin los FPS.' 'warn'; return }
    Set-Status $(if ((Get-GameProfile $game.Ruta).Propio) { "Listo: guardé el perfil de $($game.Nombre)." } else { "Listo: $($game.Nombre) usa lo mismo que los demás juegos." }) 'accent'
}

# ---- Dispositivos con problemas

function Show-Devices($devices) {
    $devices = @($devices | Where-Object { $_ })
    if (-not $devices.Count) { return }
    $list = New-DialogList @(@('Dispositivo', 270), @('Qué le pasa', 540)) 1 ([Math]::Min(7, $devices.Count) * 2) 860
    $list.DetailColumn = 1; $list.MultiSelect = $false; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 46))
    foreach ($device in $devices) {
        $row = New-Object Windows.Forms.ListViewItem([string]$device.Nombre)
        [void](Add-Cell $row $device.Motivo); $row.ToolTipText = "$($device.Motivo)`n$($device.Id)"; $row.Tag = $device; [void]$list.Items.Add($row)
    }
    # Se lee al cerrar: al destruir el diálogo la lista se vacía.
    $App.DeviceChoice = @($devices | Where-Object { $_.Pagina })[0]
    $list.Add_SelectedIndexChanged({ if ($this.SelectedItems.Count) { $App.DeviceChoice = $this.SelectedItems[0].Tag } })
    $text = 'Es lo que avisa el Administrador de dispositivos. Elegí uno y te abro la página oficial del fabricante. Antes probá Windows Update: en «Actualizaciones opcionales» suele estar el controlador.'
    if (-not (Show-Dialog 'Dispositivos y controladores' $text $(if ($App.DeviceChoice) { 'Abrir la página oficial' } else { 'Abrir Windows Update' }) 'Cerrar' $false $list 910)) { return }
    $page = [string]$App.DeviceChoice.Pagina
    if ($page -like 'https://*') { Start-Process $page } else { Start-Process 'ms-settings:windowsupdate-optionalupdates' }
}

# ---- Copia de carpetas

function Send-CopyReminder {
    $due = Test-CopyReminder
    if ($due) { Show-Balloon 'Conviene copiar tus carpetas' $(if ($due.Dias -lt 0) { 'Las elegiste, pero todavía no hiciste ninguna copia. Tocá para hacerla.' } else { "La última copia es de hace $($due.Dias) días. Tocá para hacer una nueva." }) 'Diagnóstico' }
}

function Show-Copies {
    $plan = Get-CopyPlan
    # La primera vez propone las de siempre; se guardan recién si elegís un disco.
    if (-not $plan.Carpetas.Count) { $plan.Carpetas = @('MyDocuments', 'Desktop', 'MyPictures' | ForEach-Object { [Environment]::GetFolderPath($_) } | Where-Object { $_ -and [IO.Directory]::Exists($_) }) }
    $system = [IO.Path]::GetPathRoot($windowsPrefix)
    Show-CopyDialog $plan @(Get-CopyDrives | Where-Object { $_.Unidad -ne $system -or $plan.Unidad -eq $system })
}

function Show-CopyDialog($plan, $drives) {
    $drives = @($drives | Where-Object { $_ })
    $current = Find-CopyDrive $plan $drives
    # El disco elegido no está: se muestra igual, para no cambiarlo por otro sin que te des cuenta.
    if (-not $current -and ($plan.Serie -or $plan.Unidad)) { $current = [pscustomobject]@{ Unidad = $plan.Unidad; Nombre = ''; Serie = $plan.Serie; Libre = 0L; MismoDisco = $false; Falta = $true }; $drives = @($current) + $drives }
    if (-not $drives.Count) { [void](Show-Dialog 'Copia de tus carpetas' 'Para que la copia sirva tiene que estar en otro disco. Conectá uno externo o un pendrive y volvé a entrar.' 'Entendido'); return }
    $App.CopyPlan = $plan; $App.CopyDrives = $drives
    $panel = New-Box 'None' 0 ''
    $panel.Dock = 'None'; $panel.Size = New-Object Drawing.Size((S 600), (S 268))
    $box = New-Object Windows.Forms.ListBox
    $box.Font = $Fonts.Body; $box.IntegralHeight = $false; $box.AccessibleName = 'Carpetas para copiar'
    foreach ($folder in $plan.Carpetas) { [void]$box.Items.Add($folder) }
    $UI.CopyBox = $box
    $field = New-Field $box 8 8
    $field.Dock = 'None'; $field.Location = New-Object Drawing.Point(0, 0); $field.Size = New-Object Drawing.Size((S 600), (S 130))
    $add = New-Button 'Agregar' $G.Add $false $false
    $add.Location = New-Object Drawing.Point(0, (S 140))
    $add.Add_Click({
        $dialog = New-Object Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Elegí una carpeta'
        if ($dialog.ShowDialog($this.FindForm()) -eq 'OK' -and -not $UI.CopyBox.Items.Contains($dialog.SelectedPath)) {
            $block = Get-CopyBlock $dialog.SelectedPath ''
            if ($block) { [void][Windows.Forms.MessageBox]::Show($this.FindForm(), "No puedo copiar esa carpeta: $block.", 'NitroSweep') } else { [void]$UI.CopyBox.Items.Add($dialog.SelectedPath) }
        }
        $dialog.Dispose()
    })
    $remove = New-Button 'Quitar' $G.Remove $false $false
    $remove.Location = New-Object Drawing.Point(($add.Right + (S 8)), (S 140))
    $remove.Add_Click({ if ($UI.CopyBox.SelectedIndex -ge 0) { $UI.CopyBox.Items.RemoveAt($UI.CopyBox.SelectedIndex) } })
    $where = New-Label 'Copiar en' $Fonts.Body '' $false
    $where.Location = New-Object Drawing.Point(0, (S 194)); $where.Size = New-Object Drawing.Size((S 190), (S 24))
    $disk = New-Combo 390
    $disk.Location = New-Object Drawing.Point((S 200), (S 188)); $disk.AccessibleName = 'Copiar en'
    foreach ($drive in $drives) {
        $note = if ($drive.Falta) { [Idioma]::T('no está conectado') } else { "$(Format-Size $drive.Libre) $([Idioma]::T('libres'))$(if ($drive.MismoDisco) { " · $([Idioma]::T('mismo disco que Windows'))" })" }
        [void]$disk.Items.Add("$($drive.Unidad.TrimEnd('\')) $($drive.Nombre) · $note")
    }
    $disk.SelectedIndex = [Math]::Max(0, [array]::IndexOf($drives, $current))
    $App.CopyDisk = $disk.SelectedIndex
    $disk.Add_SelectedIndexChanged({ $App.CopyDisk = $this.SelectedIndex })
    $often = New-Label 'Avisarme si pasaron' $Fonts.Body '' $false
    $often.Location = New-Object Drawing.Point(0, (S 238)); $often.Size = New-Object Drawing.Size((S 190), (S 24))
    $each = New-Combo 200
    $each.Location = New-Object Drawing.Point((S 200), (S 232)); $each.AccessibleName = 'Avisarme si pasaron'
    foreach ($option in '7 días', '15 días', '30 días') { [void]$each.Items.Add([Idioma]::T($option)) }
    $each.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@(7, 15, 30), [int]$plan.Cada))
    $App.CopyEach = $each.SelectedIndex
    $each.Add_SelectedIndexChanged({ $App.CopyEach = $this.SelectedIndex })
    $panel.Controls.AddRange(@($field, $add, $remove, $where, $disk, $often, $each))
    # Al cerrar el diálogo la lista ya no existe: se anota con cada cambio de foco y al apretar el botón.
    $App.CopyFolders = @($plan.Carpetas)
    $keep = { $App.CopyFolders = @($UI.CopyBox.Items | ForEach-Object { [string]$_ }) }
    $add.Add_Click($keep); $remove.Add_Click($keep)
    $text = 'Copio solo lo nuevo y lo que cambió, y guardo la última versión de cada archivo. Lo que borres del original queda en la copia. No bajo lo que está solo en la nube.'
    $go = Show-Dialog 'Copia de tus carpetas' $text 'Copiar ahora' 'Cerrar' $false $panel 650
    $UI.Remove('CopyBox')
    if ($captureDir) { return }
    $ready = [bool]($plan.Serie -or $plan.Unidad)
    # Sin apretar «Copiar ahora» también se guarda, si ya la usabas: es la forma de sacar una carpeta o de no usarla más.
    if (-not $go -and -not $ready) { return }
    $plan.Carpetas = @($App.CopyFolders); $plan.Cada = @(7, 15, 30)[$App.CopyEach]
    $chosen = $App.CopyDrives[$App.CopyDisk]
    if ($go -and -not $chosen.Falta) { $plan.Unidad = $chosen.Unidad; $plan.Serie = $chosen.Serie }
    # Sin carpetas la copia queda sin usar: si después solo mirás el diálogo, no se guardan las que propone.
    if (-not $plan.Carpetas.Count) { $plan.Unidad = ''; $plan.Serie = '' }
    if ($ready -or $plan.Carpetas.Count) { Save-CopyPlan $plan }
    $App.DiagTime = [DateTime]::MinValue
    if (-not $plan.Carpetas.Count) { Set-Status 'Listo: sin carpetas elegidas, no copio ni te aviso.' 'accent'; if ($App.Page -eq 'Diagnóstico') { Start-Diagnosis }; return }
    if (-not $go) { return }
    if ($chosen.Falta) { Set-Status 'El disco de la copia no está conectado. Conectalo y probá de nuevo, o elegí otro.' 'warn'; return }
    [void](Start-Work 'Copiando tus carpetas…' 'Invoke-FolderCopy $progress' $null {
        param($r)
        $done = @($r | Where-Object { $_ }); $good = @($done | Where-Object { $_.Ok }); $bad = @($done | Where-Object { -not $_.Ok })
        $files = [int]($done | Measure-Object Archivos -Sum).Sum; $bytes = [long]($done | Measure-Object Bytes -Sum).Sum; $cloud = [int]($done | Measure-Object Nube -Sum).Sum
        $text = if ($files) { "Copié $files archivos ($(Format-Size $bytes))." } elseif ($good.Count) { 'La copia ya estaba al día.' } else { 'No copié nada.' }
        if ($cloud) { $text += " $cloud están solo en la nube y no los bajé." }
        if ($bad.Count) { $text += " Con problemas: $(@($bad | ForEach-Object { "$($_.Carpeta) ($($_.Motivo))" }) -join '; ')." }
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'accent' })
        $App.DiagTime = [DateTime]::MinValue
        if ($App.Page -eq 'Diagnóstico') { Start-Diagnosis }
    })
}

# ---- Extensiones y qué dejó cada instalación

function Show-Extensions($extensions) {
    $extensions = @($extensions | Where-Object { $_ })
    if (-not $extensions.Count) { return }
    $list = New-DialogList @(@('Extensión', 260), @('Navegador', 100), @('Estado', 90), @('Qué puede hacer', 440)) 3 ([Math]::Min(9, $extensions.Count) + 2) 930
    $list.DetailColumn = 3; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($extension in $extensions) {
        $row = New-Object Windows.Forms.ListViewItem([string]$extension.Nombre)
        $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink
        (Add-Cell $row $extension.Navegador).ForeColor = $App.P.Muted
        (Add-Cell $row $(if ($extension.Activa) { 'Activa' } else { 'Apagada' })).ForeColor = if ($extension.Activa) { $App.P.Accent } else { $App.P.Muted }
        (Add-Cell $row $extension.Puede).ForeColor = if ($extension.Activa -and $extension.Amplia) { $App.P.Warn } else { $App.P.Muted }
        $row.ToolTipText = "$($extension.Nombre) $($extension.Version) · $($extension.Perfil)`n$($extension.Puede)"
        [void]$list.Items.Add($row)
    }
    [void](Show-Dialog 'Extensiones del navegador' 'Muchas necesitan ver las páginas para funcionar, como un bloqueador de anuncios: no es malo por sí solo. Desconfiá de las que no recuerdes haber puesto. Para quitar una, abrí el menú de extensiones del navegador.' 'Entendido' '' $false $list 980)
}

function Show-InstallNotes($notes) {
    $notes = @($notes | Where-Object { $_ })
    if (-not $notes.Count) { return }
    $list = New-DialogList @(@('Programa', 260), @('Instalado', 100, $true), @('Qué apareció', 450)) 2 ([Math]::Min(9, $notes.Count) + 2) 860
    $list.DetailColumn = 2; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($entry in $notes) {
        $row = New-Object Windows.Forms.ListViewItem([string]$entry.Nombre)
        [void](Add-Cell $row $entry.Fecha.ToString('d/M/yyyy') $entry.Fecha.Ticks)
        [void](Add-Cell $row $(if ($entry.Varios) { 'Se instaló junto con otro: no sé qué es de cada uno' } elseif ($entry.Lugares.Count) { $entry.Lugares -join '; ' } else { 'Nada nuevo a la vista' }))
        $row.ToolTipText = if ($entry.Lugares.Count) { $entry.Lugares -join "`n" } else { $entry.Nombre }
        [void]$list.Items.Add($row)
    }
    [void](Show-Dialog 'Qué dejó cada instalación' 'Cuando quites uno desde Aplicaciones, esto se suma a la búsqueda de restos. Aparece sin marcar, para que lo revises.' 'Entendido' '' $false $list 910)
}

# ---- Archivos grandes de todas las unidades

function Start-BigFiles { [void](Start-Work 'Buscando archivos grandes en todas las unidades…' 'Get-BigFiles $progress' $null { param($r) $found = @($r)[-1]; Show-BigFiles @($found.Lista | Where-Object { $_ }) @($found.Faltan | Where-Object { $_ }) }) }

function Show-BigFiles($files, $late = @()) {
    $files = @($files); $slow = if (@($late).Count) { " No llegué a revisar completo $(@($late) -join ', ') porque es lento o tiene muchísimos archivos." } else { '' }
    if (-not $files.Count) { [void](Show-Dialog 'Archivos grandes' "No encontré archivos de más de 500 MB fuera de Windows.$slow" 'Entendido'); return }
    $list = New-DialogList @(@('Archivo', 280), @('Tamaño', 100, $true), @('Último uso', 110, $true), @('Dónde está', 360)) 3 11 900
    $list.MultiSelect = $false
    foreach ($file in $files) {
        $row = New-Object Windows.Forms.ListViewItem([IO.Path]::GetFileName($file.Ruta))
        $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink
        (Add-Cell $row (Format-Size $file.Bytes) $file.Bytes).ForeColor = $App.P.Ink
        (Add-Cell $row $file.Usado.ToString('d/M/yyyy') $file.Usado.Ticks).ForeColor = if ($file.Viejo) { $App.P.Warn } else { $App.P.Muted }
        (Add-Cell $row ([IO.Path]::GetDirectoryName($file.Ruta))).ForeColor = $App.P.Muted
        $row.Tag = $file.Ruta; $row.ToolTipText = $file.Ruta; [void]$list.Items.Add($row)
    }
    $App.BigChoice = [string]$files[0].Ruta
    $list.Add_SelectedIndexChanged({ if ($this.SelectedItems.Count) { $App.BigChoice = [string]$this.SelectedItems[0].Tag } })
    $list.Add_DoubleClick({ if ($this.SelectedItems.Count) { Open-Location ([string]$this.SelectedItems[0].Tag) } })
    $old = @($files | Where-Object { $_.Viejo })
    $text = "Los $($files.Count) más grandes suman $(Format-Size ([long]($files | Measure-Object Bytes -Sum).Sum)).$(if ($old.Count) { " Sin usar hace más de un año: $($old.Count), con la fecha resaltada." }) No borro nada: elegí uno y te abro su carpeta. Los de un juego o un programa se quitan desinstalándolo.$slow"
    if (Show-Dialog 'Archivos grandes' $text 'Abrir su carpeta' 'Cerrar' $false $list 950) { Open-Location $App.BigChoice }
}

# ---- Informe para pedir ayuda y ajustes traídos de otra PC

function Save-HelpReport {
    if (-not $App.Diagnosis) { Set-Status 'Esperá a que termine la revisión.' 'warn'; return }
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter = 'Texto (*.txt)|*.txt'; $dialog.FileName = 'Informe de la PC.txt'
    $path = if ($dialog.ShowDialog($form) -eq 'OK') { $dialog.FileName }
    $dialog.Dispose()
    if (-not $path) { return }
    $App.ReportPath = $path
    [void](Start-Work 'Armando el informe…' '[IO.File]::WriteAllText($entrada.Ruta, (Get-HelpReport $entrada.Version $entrada.Filas), (New-Object Text.UTF8Encoding($true)))' @{ Ruta = $path; Version = $appVersion; Filas = @($App.Diagnosis) } {
        param($r)
        Set-Status 'Guardé el informe. Saqué tu usuario y el nombre de la PC; dale una leída antes de mandarlo.' 'accent'
        Open-Location $App.ReportPath
    })
}

function Start-ImportedTweaks([string]$path) {
    [void](Start-Work 'Mirando los ajustes de Optimizar del archivo…' 'Get-ImportedTweaks $entrada.Ruta' @{ Ruta = $path } {
        param($r)
        $tweaks = @($r | Where-Object { $_ -and $_.Id })
        if (-not $tweaks.Count) { Set-Status 'Listo, importé los ajustes.' 'accent'; return }
        $list = New-DialogList @(@('Ajuste', 260), @('Qué se pierde', 530)) 0 ([Math]::Min(8, $tweaks.Count) + 3) 820
        $list.DetailColumn = 1; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
        foreach ($tweak in $tweaks) { $row = New-Object Windows.Forms.ListViewItem([string]$tweak.Nombre); [void](Add-Cell $row $tweak.Costo); $row.ToolTipText = $tweak.Costo; [void]$list.Items.Add($row) }
        if (-not (Show-Dialog 'Ajustes de Optimizar de la otra PC' 'El archivo trae estos ajustes de Windows, que acá todavía no están. Los podés deshacer después desde Optimizar.' 'Aplicarlos' 'Ahora no' $false $list 870)) { Set-Status 'Listo, importé los ajustes. Los de Optimizar quedaron como estaban.' 'accent'; return }
        [void](Start-Work 'Cambiando los ajustes…' '$done = @(Invoke-Tweaks $entrada.Ids $progress); @{ Resultados = $done; Ajustes = @(Get-Tweaks) }' @{ Ids = @($tweaks | ForEach-Object { $_.Id }) } { param($r) Complete-Tweaks $r 'apliqué' 'apliqué' })
    })
}

# ---- Después de una actualización de Windows

function Show-WindowsDrift($drift) {
    $tweaks = @($drift.Ajustes | Where-Object { $_ })
    if (-not $tweaks.Count) { return }
    $list = New-DialogList @(@('Ajuste', 280), @('Ahora', 140), @('Qué cambia', 400)) 2 ([Math]::Min(9, $tweaks.Count) + 1) 860
    $list.DetailColumn = 2; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 42))
    foreach ($tweak in $tweaks) {
        $row = New-Object Windows.Forms.ListViewItem([string]$tweak.Nombre)
        [void](Add-Cell $row $tweak.Ahora); [void](Add-Cell $row $tweak.Que); $row.ToolTipText = $tweak.Que; [void]$list.Items.Add($row)
    }
    $text = "Después de la última actualización de Windows$(if ($drift.Fecha) { ", del $($drift.Fecha.ToString('d/M'))," }) estos ajustes ya no están como los dejé.$(if (@($tweaks | Where-Object Admin).Count) { ' Para ponerlos otra vez, Windows te pide permiso una sola vez.' })`n`nSi los cambiaste vos, cerrá esta ventana y no los toco."
    if (Show-Dialog 'Windows cambió ajustes tuyos' $text 'Ponerlos como estaban' 'Dejarlos así' $false $list 910) {
        [void](Start-Work 'Poniendo los ajustes como estaban…' '$done = @(Invoke-Tweaks $entrada.Ids $progress); [void](Watch-WindowsUpdate); @{ Resultados = $done; Ajustes = @(Get-Tweaks) }' @{ Ids = @($tweaks | ForEach-Object { $_.Id }) } {
            param($r)
            $App.DiagTime = [DateTime]::MinValue
            Complete-Tweaks $r 'puse otra vez' 'puse otra vez'
            if ($form.Visible -and $App.Page -eq 'Diagnóstico') { Start-Diagnosis }
        })
        return
    }
    if (-not $captureDir) { Clear-WindowsDrift; $App.DiagTime = [DateTime]::MinValue; if ($App.Page -eq 'Diagnóstico') { Start-Diagnosis } }
}

function Start-WindowsWatch {
    Start-QuietWork 'actualizado' 'Watch-WindowsUpdate' {
        param($r)
        $found = @($r | Where-Object { $_.Cuantos })[-1]
        if ($found) { Show-Balloon 'Windows cambió ajustes tuyos al actualizarse' $(if ($found.Cuantos -eq 1) { 'Fue 1. Tocá para verlo y dejarlo como estaba.' } else { "Fueron $($found.Cuantos). Tocá para verlos y dejarlos como estaban." }) 'Diagnóstico' }
    }
}

# ---- Memoria que no para de crecer

function Send-LeakWarning {
    if (Test-DoNotDisturb) { return }
    foreach ($leak in @(Get-LeakReport)) {
        if ($App.LeakTold[$leak.Proceso]) { continue }
        $App.LeakTold[$leak.Proceso] = $true
        Show-Balloon 'Un programa no para de pedir memoria' "$($leak.Nombre) ya usa $(Format-Size $leak.Ahora). Tocá para ver qué hacer." 'Diagnóstico'
        return
    }
}

function Show-Leaks($leaks) {
    $leaks = @($leaks | Where-Object { $_ })
    if (-not $leaks.Count) { return }
    $list = New-DialogList @(@('Programa', 300), @('Empezó con', 120, $true), @('Ahora usa', 120, $true), @('Hace', 100, $true)) 0 ([Math]::Min(8, $leaks.Count) + 1) 680
    $list.CheckBoxes = $true
    foreach ($leak in $leaks) {
        $row = New-Object Windows.Forms.ListViewItem([string]$leak.Nombre)
        [void](Add-Cell $row (Format-Size $leak.Antes) $leak.Antes); [void](Add-Cell $row (Format-Size $leak.Ahora) $leak.Ahora); [void](Add-Cell $row "$($leak.Horas) h" $leak.Horas)
        $row.Tag = $leak; $row.ToolTipText = $leak.Ruta; [void]$list.Items.Add($row)
    }
    $App.LeakChoice = @()
    $list.Add_ItemChecked({ $App.LeakChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    $text = "Su memoria creció hora tras hora sin bajar. Marcá los que quieras reiniciar: los cierro como si tocaras la X y los vuelvo a abrir. Si tienen algo sin guardar, preguntan y quedan abiertos."
    if (-not (Show-Dialog 'Memoria que no para de crecer' $text 'Reiniciar los marcados' 'Cerrar' $false $list 730)) { return }
    $chosen = @($App.LeakChoice)
    if (-not $chosen.Count) { Set-Status 'No marcaste nada, así que no cambié nada.' 'warn'; return }
    [void](Start-Work 'Reiniciando lo que elegiste…' 'foreach ($program in $entrada.Programas) { Restart-Program $program $progress }' @{ Programas = $chosen } {
        param($r)
        $good = @($r | Where-Object { $_ -and $_.Ok }); $bad = @($r | Where-Object { $_ -and -not $_.Ok })
        $text = if ($good.Count) { "Reinicié $(@($good | ForEach-Object { $_.Nombre }) -join ', ')." } else { 'No pude reiniciar nada.' }
        if ($bad.Count) { $text += " No pude con $(@($bad | ForEach-Object { "$($_.Nombre) ($($_.Motivo))" }) -join ', ')." }
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'accent' })
        Start-Diagnosis
    })
}

# ---- Qué conviene mejorar

function Show-UpgradeAdvice($advice) {
    $advice = @($advice | Where-Object { $_ })
    $list = New-DialogList @(@('Pieza', 130), @('Estado', 100), @('Qué haría', 260), @('Por qué', 430)) 3 ($advice.Count + 1) 950
    $list.DetailColumn = 3; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 58))
    foreach ($entry in $advice) {
        $row = New-Object Windows.Forms.ListViewItem([string]$entry.Pieza)
        $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink; $row.ToolTipText = $entry.Porque
        (Add-Cell $row $entry.Estado).ForeColor = switch ($entry.Estado) { 'Conviene' { $App.P.Warn } 'Está bien' { $App.P.Accent } default { $App.P.Muted } }
        (Add-Cell $row $entry.Que).ForeColor = $App.P.Ink; (Add-Cell $row $entry.Porque).ForeColor = $App.P.Muted
        [void]$list.Items.Add($row)
    }
    [void](Show-Dialog '¿Qué me conviene mejorar?' 'Lo saco de lo que medí en tu PC, no de una lista de ofertas. Antes de comprar, fijate qué piezas acepta tu placa madre.' 'Entendido' '' $false $list 1000)
}

function Show-HiddenLimits($limits) {
    $limits = @($limits | Where-Object { $_ })
    $list = New-DialogList @(@('Qué miré', 220), @('Estado', 90), @('Qué encontré', 640)) 2 ($limits.Count + 1) 950
    $list.DetailColumn = 2; $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 58))
    foreach ($entry in @($limits | Sort-Object { $_.Estado -eq 'Bien' })) {
        $item = New-Object Windows.Forms.ListViewItem([string]$entry.Nombre)
        $item.UseItemStyleForSubItems = $false; $item.ForeColor = $App.P.Ink; $item.ToolTipText = Join-Tip @($entry.Que, $entry.Arreglo)
        (Add-Cell $item $entry.Estado).ForeColor = if ($entry.Estado -eq 'Mirar') { $App.P.Warn } else { $App.P.Accent }
        (Add-Cell $item "$($entry.Que) $($entry.Arreglo)".Trim()).ForeColor = if ($entry.Arreglo) { $App.P.Ink } else { $App.P.Muted }
        [void]$list.Items.Add($item)
    }
    $screen = [bool]@($limits | Where-Object { $_.Id -eq 'monitor' -and $_.Estado -eq 'Mirar' }).Count
    $text = 'Cosas que frenan la PC sin que se note y que no arregla ningún ajuste. Lo que sí puedo arreglar yo aparece en Optimizar.'
    if (Show-Dialog 'Frenos ocultos' $text $(if ($screen) { 'Abrir Pantalla avanzada' } else { 'Entendido' }) $(if ($screen) { 'Cerrar' } else { '' }) $false $list 1000) { if ($screen) { Start-Process 'ms-settings:display-advanced' } }
}

# ---- Resultado para compartir

function Show-Share {
    $results = @(Get-ShareResults | Where-Object { $_ })
    if (-not $results.Count) { [void](Show-Dialog 'Todavía no hay nada para mostrar' 'Cuando limpie al menos 100 MB, mida que Windows prende más rápido o que un juego ganó FPS, armo la imagen con esos números.' 'Entendido'); return }
    Show-ShareDialog $results
}

function Show-ShareDialog($results) {
    $results = @($results)
    $App.ShareImage = [ResultCard]::Render('Lo que ganó mi PC', [string[]]@($results | ForEach-Object { $_.Numero }), [string[]]@($results | ForEach-Object { $_.Texto }), 'Gratis para Windows 10 y 11  ·  nitrosweep.github.io')
    try {
        $panel = New-Box 'None' 0 ''
        $panel.Dock = 'None'; $panel.Size = New-Object Drawing.Size((S 600), (S 362))
        $picture = New-Object Windows.Forms.PictureBox
        $picture.SizeMode = 'Zoom'; $picture.Image = $App.ShareImage; $picture.Size = New-Object Drawing.Size((S 600), (S 315)); $picture.AccessibleName = 'Vista previa de la imagen'
        $save = New-Button 'Guardar como…' $G.Save $false $false
        $save.Location = New-Object Drawing.Point(0, (S 326))
        $save.Add_Click({
            $dialog = New-Object Windows.Forms.SaveFileDialog
            $dialog.Filter = 'Imagen PNG (*.png)|*.png'; $dialog.FileName = 'NitroSweep.png'; $dialog.InitialDirectory = [Environment]::GetFolderPath('MyPictures')
            if ($dialog.ShowDialog($this.FindForm()) -eq 'OK') { try { $App.ShareImage.Save($dialog.FileName, [Drawing.Imaging.ImageFormat]::Png); Set-Status "Guardé la imagen en $($dialog.FileName)." 'accent' } catch { Set-Status 'No pude guardar la imagen ahí.' 'warn' } }
            $dialog.Dispose()
        })
        $panel.Controls.AddRange(@($picture, $save))
        if (Show-Dialog 'Compartir el resultado' 'Son números que medí en esta PC. No lleva tu nombre ni nada tuyo, y no la mando a ningún lado: la compartís vos.' 'Copiar imagen' 'Cerrar' $false $panel 648) {
            try { [Windows.Forms.Clipboard]::SetImage($App.ShareImage); Set-Status 'Copié la imagen: pegala en WhatsApp, Discord o donde quieras.' 'accent' } catch { Set-Status 'No pude copiar la imagen. Probá de nuevo.' 'warn' }
        }
    } finally { $App.ShareImage.Dispose(); $App.ShareImage = $null }
}

# ---- Apps que vienen con Windows

function Show-BundledApps {
    [void](Start-Work 'Buscando las apps que vienen con Windows…' '@(Get-BundledApps)' $null { param($r) Show-BundledDialog @($r | Where-Object { $_ }) })
}

function Show-BundledDialog($apps) {
    $apps = @($apps)
    if (-not $apps.Count) { [void](Show-Dialog 'Apps que vienen con Windows' 'No queda ninguna de las que se pueden quitar sin problemas.' 'Entendido'); return }
    $list = New-DialogList @(@('App', 260), @('Qué es', 500)) 1 ([Math]::Min(10, $apps.Count) + 2) 820
    $list.CheckBoxes = $true
    $groups = @{}
    foreach ($entry in @(@('Puesta', 'Instaladas: marcá las que querés quitar'), @('Quitada', 'Las que quitaste: marcá las que querés de vuelta'))) { $groups[$entry[0]] = New-Object Windows.Forms.ListViewGroup($entry[0], $entry[1]); [void]$list.Groups.Add($groups[$entry[0]]) }
    foreach ($bundled in $apps) {
        $row = New-Object Windows.Forms.ListViewItem([string]$bundled.Nombre)
        [void](Add-Cell $row $bundled.Que); $row.ToolTipText = $bundled.Que; $row.Tag = $bundled.Paquete; $row.Group = $groups[$(if ($bundled.Instalada) { 'Puesta' } else { 'Quitada' })]
        [void]$list.Items.Add($row)
    }
    $App.BundledChoice = @()
    $list.Add_ItemChecked({ $App.BundledChoice = @($this.CheckedItems | ForEach-Object { $_.Tag }) })
    if (-not (Show-Dialog 'Apps que vienen con Windows' 'Solo muestro las que se pueden quitar sin que nada deje de andar. Se quitan de tu cuenta y las recuperás desde acá, gratis.' 'Aplicar' 'Cancelar' $false $list 870)) { return }
    $names = @($App.BundledChoice)
    if (-not $names.Count) { Set-Status 'No marcaste nada, así que no cambié nada.' 'warn'; return }
    [void](Start-Work 'Cambiando las apps…' 'Switch-BundledApps $entrada.Nombres $progress' @{ Nombres = $names } {
        param($r)
        $done = @($r | Where-Object { $_ }); $join = { param($list) @($list | ForEach-Object { $_.Nombre }) -join ', ' }
        $out = @($done | Where-Object { $_.Ok -and $_.Quitada }); $back = @($done | Where-Object { $_.Ok -and -not $_.Quitada }); $store = @($done | Where-Object { $_.Tienda }); $bad = @($done | Where-Object { $_.Motivo })
        $text = @(if ($out.Count) { "Quité $(& $join $out)." }; if ($back.Count) { "Volvió $(& $join $back)." }; if ($store.Count) { "Abrí la Microsoft Store para que instales $(& $join $store)." }; if ($bad.Count) { "No pude con $(& $join $bad): Windows no lo permitió." }) -join ' '
        foreach ($bundled in @($store | Select-Object -First 3)) { try { Start-Process "ms-windows-store://pdp/?ProductId=$($bundled.Tienda)" } catch { } }
        $App.AfterRefreshStatus = $text
        Start-Refresh $true
        Set-Status $text $(if ($bad.Count) { 'warn' } else { 'accent' })
    })
}

# ---- Ping por región

function Start-RegionTest { [void](Start-Work 'Midiendo la conexión con cada región…' 'Get-RegionReport $progress' $null { param($r) Show-RegionReport @($r | Where-Object { $_ })[-1] }) }

function Show-RegionReport($report) {
    $regions = @($report.Regiones)
    $list = New-DialogList @(@('Región', 280), @('Ping', 110, $true), @('Para jugar', 150)) 0 $regions.Count 580
    foreach ($region in $regions) {
        $row = New-Object Windows.Forms.ListViewItem([string]$region.Region)
        $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink
        (Add-Cell $row $(if ($region.Ms -ge 0) { "$([int]$region.Ms) ms" } else { '—' }) ([double]$region.Ms)).ForeColor = $App.P.Ink
        (Add-Cell $row $region.Estado).ForeColor = switch ($region.Estado) { 'Excelente' { $App.P.Accent } 'Bien' { $App.P.Accent } 'Se nota' { $App.P.Warn } default { $App.P.Muted } }
        [void]$list.Items.Add($row)
    }
    $use = $report.Uso
    $busy = if (@($use.Programas).Count) { "Ahora mismo $(@($use.Programas) -join ', ') parece estar usando la conexión ($(Format-Size $use.PorSegundo) por segundo): cerralo o pausalo antes de jugar." }
            elseif ($use.PorSegundo -ge 250KB) { "Algo está usando la conexión ($(Format-Size $use.PorSegundo) por segundo). Puede ser una actualización de Windows." }
            else { 'Ningún programa está usando la conexión en este momento.' }
    $text = "Elegí en el juego la región con menos ping. Medí contra centros de datos de Amazon en cada zona: el servidor de tu juego puede dar un poco distinto.`n`n$busy"
    [void](Show-Dialog 'Ping por región' $text 'Entendido' '' $false $list 630)
}

# ---- ¿Mi PC corre este juego?

function Start-GameCheck {
    $box = New-Object Windows.Forms.TextBox
    $box.Font = $Fonts.Body; $box.MaxLength = 80; $box.AccessibleName = 'Nombre del juego'
    $field = New-Field $box
    $field.Dock = 'None'; $field.Size = New-Object Drawing.Size((S 420), (S 40))
    $App.CheckName = ''
    $box.Add_TextChanged({ $App.CheckName = $this.Text })
    if (-not (Show-Dialog '¿Mi PC corre este juego?' 'Escribí el nombre. Busco en la tienda de Steam qué pide y lo comparo con tu PC. A Steam le llega solo el nombre del juego.' 'Buscar' 'Cancelar' $false $field 468)) { return }
    $name = ([string]$App.CheckName).Trim()
    if (-not $name) { Set-Status 'Escribí el nombre de un juego para buscarlo.' 'warn'; return }
    [void](Start-Work 'Buscando el juego…' '@(Find-SteamGames $entrada.Nombre)' @{ Nombre = $name } {
        param($r)
        $games = @($r | Where-Object { $_ })
        if (-not $games.Count) { [void](Show-Dialog 'No lo encontré' 'Ese juego no está en Steam con ese nombre. Probá escribirlo en inglés o más corto.' 'Entendido'); return }
        if ($games.Count -eq 1) { Start-GameComparison $games[0]; return }
        $list = New-DialogList @(, @('Juego', 480)) 0 $games.Count 520
        $list.MultiSelect = $false
        foreach ($game in $games) { $row = New-Object Windows.Forms.ListViewItem([string]$game.Nombre); $row.Tag = $game; [void]$list.Items.Add($row) }
        $App.CheckGame = $games[0]; $list.Items[0].Selected = $true
        $list.Add_SelectedIndexChanged({ if ($this.SelectedItems.Count) { $App.CheckGame = $this.SelectedItems[0].Tag } })
        $list.Add_DoubleClick({ $this.FindForm().DialogResult = 'OK' })
        if (Show-Dialog '¿Cuál es?' 'Encontré varios. Elegí uno.' 'Comparar' 'Cancelar' $false $list 570) { Start-GameComparison $App.CheckGame }
    })
}

function Start-GameComparison($game) {
    [void](Start-Work 'Comparando con tu PC…' 'Get-GameCheck $entrada.Id $entrada.Nombre $progress' @{ Id = $game.Id; Nombre = $game.Nombre } { param($r) Show-GameCheck @($r | Where-Object { $_ })[-1] })
}

function Show-GameCheck($check) {
    $rows = @($check.Filas | Where-Object { $_ })
    $list = New-DialogList @(@('Pieza', 120), @('Tu PC', 230), @('Pide como mínimo', 250), @('Recomienda', 250), @('Estado', 100)) 3 ([Math]::Max(2, $rows.Count) + 2) 980
    $list.SmallImageList.ImageSize = New-Object Drawing.Size(1, (S 46)); $list.DetailColumn = 3
    foreach ($entry in $rows) {
        $row = New-Object Windows.Forms.ListViewItem([string]$entry.Pieza)
        $row.UseItemStyleForSubItems = $false; $row.ForeColor = $App.P.Ink; $row.ToolTipText = "$($entry.Minimo)`n$($entry.Recomendado)"
        foreach ($text in $entry.Mio, $entry.Minimo, $entry.Recomendado) { (Add-Cell $row $(if ($text) { $text } else { '—' })).ForeColor = $App.P.Muted }
        (Add-Cell $row $entry.Estado).ForeColor = switch ($entry.Estado) { 'No llega' { $App.P.Danger } 'No lo sé' { $App.P.Muted } default { $App.P.Accent } }
        [void]$list.Items.Add($row)
    }
    [void](Show-Dialog $check.Nombre "$($check.Veredicto.Texto)`n`nEs una comparación aproximada con lo que publica el juego en Steam." 'Entendido' '' $false $list 1030)
}

# ---- Métricas sobre el juego

$panelCorners = 'arriba-izquierda', 'arriba-derecha', 'abajo-izquierda', 'abajo-derecha'
$panelSizes = 0.85, 1.0, 1.3, 1.6
$panelColors = @([Drawing.Color]::FromArgb(177, 156, 255), [Drawing.Color]::FromArgb(64, 224, 200), [Drawing.Color]::FromArgb(120, 230, 90), [Drawing.Color]::FromArgb(255, 160, 60), [Drawing.Color]::FromArgb(255, 105, 160), [Drawing.Color]::White)
$panelBacks = 0.82, 0.5, 0.0
$panelFps = 'fps', 'fps-bajo', 'cuadro'
$panelAll = 'fps', 'fps-bajo', 'cuadro', 'gpu-uso', 'gpu-temp', 'gpu-vent', 'gpu-mhz', 'gpu-mem', 'gpu-watts', 'cpu-uso', 'cpu-temp', 'cpu-mhz', 'ram-uso', 'ram-gb', 'hora'
# Un ejemplo para la vista previa y las capturas.
function New-PanelSample {
    $data = New-Object 'Collections.Generic.Dictionary[string,double]'
    foreach ($pair in @('fps', 144), @('fps-bajo', 98), @('cuadro', 6.9), @('gpu-uso', 97), @('gpu-temp', 64), @('gpu-vent', 48), @('gpu-mhz', 1905), @('gpu-mem', 6.2), @('gpu-watts', 212), @('cpu-uso', 38), @('cpu-temp', 61), @('cpu-mhz', 4550), @('ram-uso', 62), @('ram-gb', 9.9), @('hora', 1294.7)) { $data[$pair[0]] = $pair[1] }
    , $data
}

function New-PanelLook($settings) {
    $look = New-Object PanelLook
    $look.Items = [string[]]@($settings.PanelDatos); $look.Corner = [string]$settings.PanelEsquina; $look.Bar = [bool]$settings.PanelBarra
    $pick = { param($list, $at) $list[[Math]::Max(0, [Math]::Min($list.Count - 1, [int]$at))] }
    $look.Size = & $pick $panelSizes $settings.PanelTamano; $look.Accent = & $pick $panelColors $settings.PanelColor; $look.Back = & $pick $panelBacks $settings.PanelFondo
    $look
}

function Format-Keys([int]$keys) {
    if (-not ($keys -band 0xFFFF)) { return 'Sin tecla' }
    $name = [string][Windows.Forms.Keys]($keys -band 0xFFFF)
    (@(if ($keys -band 0x20000) { 'Ctrl' }; if ($keys -band 0x40000) { 'Alt' }; if ($keys -band 0x10000) { 'Shift' }) + ($name -replace '^D(\d)$', '$1')) -join '+'
}

function Show-PanelDialog {
    $settings = Get-Settings
    $panel = New-Box 'None' 0 ''
    $panel.Dock = 'None'; $panel.Size = New-Object Drawing.Size((S 790), (S 498))
    $App.PanelChoice = $settings; $App.PanelValues = @{}
    $App.PanelChoice.PanelTeclas = [bool]$settings.PanelTeclas -or -not $settings.PanelVisto
    if (-not $settings.PanelVisto) { $App.PanelChoice.PanelJuego = $true }
    $columns = @(
        @('Placa de video', @('gpu-uso', 'Uso'), @('gpu-temp', 'Temperatura'), @('gpu-vent', 'Ventilador'), @('gpu-mhz', 'Velocidad'), @('gpu-mem', 'Memoria de video'), @('gpu-watts', 'Consumo')),
        @('Juego', @('fps', 'FPS'), @('fps-bajo', 'FPS mínimos'), @('cuadro', 'Tiempo por imagen'), 'Memoria RAM', @('ram-uso', 'Uso'), @('ram-gb', 'Ocupada')),
        @('Procesador', @('cpu-uso', 'Uso'), @('cpu-temp', 'Temperatura'), @('cpu-mhz', 'Velocidad'), @('hora', 'Hora')))
    for ($i = 0; $i -lt 3; $i++) {
        $y = 0
        foreach ($entry in $columns[$i]) {
            if ($entry -is [string]) { $title = New-Label $entry $Fonts.Strong; $title.Location = New-Object Drawing.Point((S (266 * $i)), (S ($y + 2))); $panel.Controls.Add($title); $y += 28; continue }
            if ($entry[0] -eq 'hora') { $y += 10 } # No es un dato del procesador: va aparte.
            $check = New-Check $entry[1] (266 * $i) $y
            $check.Tag = $entry[0]; $check.Checked = $entry[0] -in @($App.PanelChoice.PanelDatos)
            $check.Add_CheckedChanged({ $id = [string]$this.Tag; $App.PanelChoice.PanelDatos = @(@($App.PanelChoice.PanelDatos | Where-Object { $_ -ne $id }) + $(if ($this.Checked) { $id })); Update-PanelPreview })
            $value = New-Label '' $Fonts.Small 'muted' $false
            $value.SetBounds((S (266 * $i + 168)), (S ($y + 4)), (S 90), (S 20)); $value.AutoEllipsis = $true
            $panel.Controls.AddRange(@($check, $value)); $App.PanelValues[$entry[0]] = $value; $y += 28
        }
    }
    $on = New-Check 'Mostrarlas cuando juego' 532 150
    $on.Checked = [bool]$App.PanelChoice.PanelJuego; $on.Add_CheckedChanged({ $App.PanelChoice.PanelJuego = $this.Checked })
    $useKeys = New-Check 'Usar las teclas' 532 178
    $useKeys.Checked = [bool]$App.PanelChoice.PanelTeclas; $useKeys.Add_CheckedChanged({ $App.PanelChoice.PanelTeclas = $this.Checked })
    $panel.Controls.AddRange(@($on, $useKeys))
    $x = 0
    foreach ($option in @(
        @('Dónde', 'PanelEsquina', 'Arriba a la izquierda', 'Arriba a la derecha', 'Abajo a la izquierda', 'Abajo a la derecha'), @('Forma', 'PanelBarra', 'Lista', 'Barra'), @('Tamaño', 'PanelTamano', 'Chico', 'Normal', 'Grande', 'Muy grande'),
        @('Color', 'PanelColor', 'Violeta', 'Turquesa', 'Verde', 'Naranja', 'Rosa', 'Blanco'), @('Fondo', 'PanelFondo', 'Oscuro', 'Suave', 'Sin fondo'))) {
        $width = if ($x) { 136 } else { 198 }
        $label = New-Label $option[0] $Fonts.Small 'muted'; $label.Location = New-Object Drawing.Point((S $x), (S 214))
        $combo = New-Combo $width; $combo.Location = New-Object Drawing.Point((S $x), (S 234)); $combo.AccessibleName = $option[0]; $combo.Tag = $option[1]
        foreach ($name in $option[2..9]) { if ($name) { [void]$combo.Items.Add($name) } }
        $now = $App.PanelChoice[$option[1]]
        $combo.SelectedIndex = if ($option[1] -eq 'PanelEsquina') { [Math]::Max(0, [array]::IndexOf($panelCorners, [string]$now)) } else { [Math]::Max(0, [Math]::Min($combo.Items.Count - 1, [int]$now)) }
        $combo.Add_SelectedIndexChanged({
            $App.PanelChoice[[string]$this.Tag] = switch ($this.Tag) { 'PanelEsquina' { $panelCorners[$this.SelectedIndex] } 'PanelBarra' { $this.SelectedIndex -eq 1 } default { $this.SelectedIndex } }
            Update-PanelPreview
        })
        $panel.Controls.AddRange(@($label, $combo)); $x += $width + 12
    }
    $x = 0
    foreach ($entry in @(@('Activar o apagar', 'TeclaActivar'), @('Mostrar u ocultar', 'TeclaMostrar'), @('Cambiar de esquina', 'TeclaEsquina'))) {
        $label = New-Label $entry[0] $Fonts.Small 'muted'; $label.Location = New-Object Drawing.Point((S $x), (S 278))
        $box = New-Object Windows.Forms.TextBox
        $box.ReadOnly = $true; $box.Font = $Fonts.Body; $box.Tag = $entry[1]; $box.AccessibleName = $entry[0]; $box.ShortcutsEnabled = $false; $box.Text = [Idioma]::T((Format-Keys $App.PanelChoice[$entry[1]]))
        $box.Add_KeyDown({
            $_.SuppressKeyPress = $true; $_.Handled = $true; $code = [int]$_.KeyCode; $all = [int]$_.KeyData
            if ($code -in 16, 17, 18, 91, 92, 9) { return }
            # Una letra sola no sirve: dejaría de escribirse en los demás programas.
            if ($code -in 8, 46) { $all = 0 } elseif (-not ($all -band 0x60000) -and ($code -lt 112 -or $code -gt 135)) { $this.Text = [Idioma]::T('Sumale Ctrl o Alt'); return }
            $App.PanelChoice[[string]$this.Tag] = $all; $this.Text = [Idioma]::T((Format-Keys $all))
        })
        $field = New-Field $box 10 7; $field.SetBounds((S $x), (S 298), (S 198), (S 34))
        $panel.Controls.AddRange(@($label, $field)); $x += 210
    }
    $hint = New-Label "Tocá un cuadro`ny apretá las teclas." $Fonts.Small 'muted'; $hint.Location = New-Object Drawing.Point((S 640), (S 298)); $panel.Controls.Add($hint)
    $App.PanelPicture = New-Object Windows.Forms.PictureBox
    $App.PanelPicture.SetBounds(0, (S 344), (S 790), (S 152)); $App.PanelPicture.SizeMode = 'CenterImage'; $App.PanelPicture.BackColor = [Drawing.Color]::FromArgb(15, 12, 28); $App.PanelPicture.AccessibleName = 'Vista previa'
    $panel.Controls.Add($App.PanelPicture)
    # Una copia escondida mide mientras tanto, para mostrar al lado de cada dato lo que da en esta PC.
    $App.PanelProbe = $null; $App.PanelKnown = $captureDir -as [bool]
    Update-PanelPreview
    $watch = New-Object Windows.Forms.Timer; $watch.Interval = 1000; $watch.Add_Tick({ try { Update-PanelValues } catch { } })
    if ($captureDir) { Update-PanelValues } else { Set-PanelKeys $false; $App.PanelProbe = New-Object GamePanel(0, (New-Object PanelLook), $App.FrameLink, [single]$App.ScreenScale); $App.PanelProbe.Hushed = $true; $App.PanelProbe.Probe = $true; $watch.Start() }
    try { $ok = Show-Dialog 'Métricas en pantalla' "Se ven sobre el juego, en una ventana aparte que deja pasar los clics. Si no aparecen, poné el juego en «ventana sin bordes». Para los FPS, Windows te pide permiso una vez por sesión.$(if (-not $settings.ModoJuego) { ' Para saber cuándo jugás, también activo el modo juego.' })" 'Guardar' 'Cancelar' $false $panel 850 }
    finally { $watch.Dispose(); if ($App.PanelProbe) { $App.PanelProbe.Close(); $App.PanelProbe.Dispose(); $App.PanelProbe = $null }; if ($App.PanelPicture.Image) { $App.PanelPicture.Image.Dispose() }; $App.PanelPicture = $null }
    if ($ok) { Save-PanelChoice } else { Set-PanelKeys $true }
}

function Update-PanelPreview {
    if (-not $App.PanelPicture) { return }
    $old = $App.PanelPicture.Image
    $App.PanelPicture.Image = [GamePanel]::Mock((New-PanelSample), (New-PanelLook $App.PanelChoice), [single]$App.Scale, $App.PanelPicture.Width, $App.PanelPicture.Height)
    if ($old) { $old.Dispose() }
}

function Update-PanelValues {
    $data = if ($App.PanelProbe) { $App.PanelProbe.Last } else { New-PanelSample }
    if (-not $data.Count) { return }
    foreach ($id in $App.PanelValues.Keys) {
        $text = [GamePanel]::Format($data, $id)
        $App.PanelValues[$id].Text = if ($text) { $text } elseif ($id -in $panelFps) { 'al jugar' } elseif ($id -eq 'cpu-temp') { 'con Afterburner' } else { 'no la informa' }
    }
    if ('cpu-temp' -in $App.PanelValues.Keys) { $UI.Tips.SetToolTip($App.PanelValues['cpu-temp'], 'Windows no da la temperatura del procesador ni los ventiladores del gabinete. La del procesador la tomo de MSI Afterburner o Core Temp, si están abiertos.') }
}

function Save-PanelChoice {
    $settings = Get-Settings; $choice = $App.PanelChoice
    foreach ($name in 'PanelJuego', 'PanelEsquina', 'PanelDatos', 'PanelBarra', 'PanelTamano', 'PanelColor', 'PanelFondo', 'PanelTeclas', 'TeclaActivar', 'TeclaMostrar', 'TeclaEsquina') { $settings[$name] = $choice[$name] }
    $settings.PanelVisto = $true
    Save-Settings $settings
    if ($settings.PanelJuego -and -not $settings.ModoJuego) { Enable-GameMode }
    $note = if ($settings.PanelJuego) { 'Listo: abrí un juego y vas a ver las métricas.' } else { 'Listo: no muestro las métricas.' }
    $denied = $false
    if ($settings.PanelJuego -and (Test-PanelFps $settings)) { $denied = -not (Start-FrameLink) } else { Stop-FrameLink }
    if ($denied) { $note = 'Muestro las métricas sin los FPS: no diste el permiso de Windows.' }
    $taken = @(Set-PanelKeys $true)
    if ($taken.Count) { $note += " Otro programa ya usa $($taken -join ' y '): elegí otra tecla." }
    Close-GamePanel; Sync-GamePanel; Update-PanelCard
    Set-Status $note $(if ($denied -or $taken.Count) { 'warn' } else { 'accent' })
}

function Test-PanelFps($settings) { [bool]@($settings.PanelDatos | Where-Object { $_ -in $panelFps }).Count }

# Contar imágenes pide ser administrador: lo hace otra copia de la app, que termina con esta.
function Start-FrameLink {
    if ($App.FrameLink) { if ($App.FrameLink.Alive) { return $true }; Stop-FrameLink }
    if (-not $launcherPath) { return $false }
    $link = [FrameLink]::Create()
    try { $options = @{ FilePath = $launcherPath; ArgumentList = "--fps $($link.Name) $PID"; WindowStyle = 'Hidden' }; if (-not (Test-Elevated)) { $options.Verb = 'RunAs' }; Start-Process @options -ErrorAction Stop } catch { $link.Dispose(); return $false }
    $App.FrameLink = $link; $App.FrameLinkAt = Get-Date
    # Si la copia con permiso no arranca (Windows le niega el registro de sucesos), se avisa y vuelve el botón.
    $check = New-Object Windows.Forms.Timer; $check.Interval = 11000
    $check.Add_Tick({ $this.Stop(); $this.Dispose(); try { Update-PanelCard; if ($App.FrameLink -and -not $App.FrameLink.Alive) { Set-Status 'No pude empezar a contar los FPS. Probá de nuevo con «Activar FPS».' 'warn' } } catch { } })
    $check.Start()
    return $true
}

# La copia con permiso está contando, o acaba de arrancar y todavía no escribió.
function Test-FrameLink { [bool]($App.FrameLink -and ($App.FrameLink.Alive -or (-not $App.FrameLink.Beat -and ((Get-Date) - $App.FrameLinkAt).TotalSeconds -lt 10))) }
function Stop-FrameLink { if ($App.FrameLink) { Close-GamePanel; $App.FrameLink.Stop = $true; $App.FrameLink.Dispose(); $App.FrameLink = $null } }

function Close-GamePanel { if ($App.GamePanel) { $App.GamePanel.Close(); $App.GamePanel.Dispose(); $App.GamePanel = $null }; $App.GamePanelId = -1 }

# Lo elegido para todos, o lo del perfil del juego que está abierto. La tecla manda sobre el perfil hasta que termina la partida.
function Get-PanelSettings {
    $settings = Get-Settings; if (-not $App.Game) { return $settings }
    $own = (Get-GameProfile $App.Game.Ruta).Metricas
    if ($own) { $settings.PanelJuego = $own -ne 'no' }
    if ($own -eq 'fps') { $settings.PanelDatos = @('fps', 'fps-bajo') } elseif ($own -eq 'todas') { $settings.PanelDatos = $panelAll }
    if ($App.PanelForce -and $App.PanelForce.Id -eq $App.Game.Id) { $settings.PanelJuego = $App.PanelForce.On }
    return $settings
}

# En una partida siguen al juego. Con la tecla también se pueden ver sobre cualquier programa.
function Sync-GamePanel {
    if ($captureDir) { return }
    $settings = Get-PanelSettings
    $id = if ($App.Game -and $settings.PanelJuego) { [int]$App.Game.Id } elseif ($App.PanelFree) { 0 } else { -1 }
    if ($id -eq [int]$App.GamePanelId) { return }
    Close-GamePanel
    if ($id -lt 0) { return }
    # Abierta como administrador no hace falta preguntar nada para los FPS.
    if (-not $App.FrameLink -and (Test-PanelFps $settings) -and -not (Test-ElevationPrompt)) { [void](Start-FrameLink) }
    $App.GamePanel = New-Object GamePanel($id, (New-PanelLook $settings), $App.FrameLink, [single]$App.ScreenScale); $App.GamePanelId = $id
}

function Switch-PanelOn {
    if ($App.Game -and (Get-GameProfile $App.Game.Ruta).Metricas) { $App.PanelForce = @{ Id = $App.Game.Id; On = -not (Get-PanelSettings).PanelJuego }; Sync-GamePanel; Update-PanelCard; return }
    $on = -not (Get-Settings).PanelJuego
    Update-Setting 'PanelJuego' $on
    if ($on -and -not (Get-Settings).ModoJuego) { Enable-GameMode }
    # Sin una partida, se ven igual: así se nota que quedaron activadas.
    $App.PanelFree = $on -and -not $App.Game
    Sync-GamePanel; Update-PanelCard
    Set-Status $(if ($on) { 'Métricas activadas: se ven solas al abrir un juego.' } else { 'Métricas apagadas.' }) 'accent'
}

function Switch-PanelShown {
    if ($App.GamePanel -and $App.Game) { $App.GamePanel.Toggle() }
    else { $App.PanelFree = -not $App.PanelFree; Sync-GamePanel }
    Update-PanelCard
}

function Move-Panel {
    $settings = Get-Settings; $settings.PanelEsquina = @{ 'arriba-izquierda' = 'arriba-derecha'; 'arriba-derecha' = 'abajo-derecha'; 'abajo-derecha' = 'abajo-izquierda'; 'abajo-izquierda' = 'arriba-izquierda' }[[string]$settings.PanelEsquina]
    if (-not $settings.PanelEsquina) { $settings.PanelEsquina = 'arriba-derecha' }
    Save-Settings $settings
    if ($App.GamePanel) { $App.GamePanel.Apply((New-PanelLook (Get-PanelSettings))) }
}

# Las teclas andan también adentro del juego. Devuelve las que ya usa otro programa.
function Set-PanelKeys([bool]$on) {
    foreach ($key in @($App.PanelKeys | Where-Object { $_ })) { $key.Dispose() }
    $App.PanelKeys = @()
    $settings = Get-Settings
    if (-not $on -or -not $settings.PanelTeclas -or $captureDir) { return }
    $App.PanelKeys = @(foreach ($entry in @('TeclaActivar', { Switch-PanelOn }), @('TeclaMostrar', { Switch-PanelShown }), @('TeclaEsquina', { Move-Panel })) {
        $keys = [int]$settings[$entry[0]]; $code = $keys -band 0xFFFF
        if (-not $code) { continue }
        $hot = New-Object GlobalHotKey
        $mods = $(if ($keys -band 0x40000) { 1 } else { 0 }) + $(if ($keys -band 0x20000) { 2 } else { 0 }) + $(if ($keys -band 0x10000) { 4 } else { 0 })
        if ($hot.Register($mods, [Windows.Forms.Keys]$code)) { $hot.Add_Pressed($entry[1]); $hot } else { $hot.Dispose(); Write-Output (Format-Keys $keys) }
    })
    $taken = @($App.PanelKeys | Where-Object { $_ -is [string] }); $App.PanelKeys = @($App.PanelKeys | Where-Object { $_ -isnot [string] })
    $taken
}

# La tarjeta de la página Juegos.
function Update-PanelCard {
    $settings = Get-PanelSettings; $on = [bool]$settings.PanelJuego
    $App.Filling = $true; $UI.PanelOn.Checked = $on; $App.Filling = $false
    $waiting = $on -and (Test-PanelFps $settings) -and -not (Test-FrameLink)
    $UI.PanelFps.Visible = [bool]$waiting; Set-Compact $panelFlow ($panelCard.Width - (S 300))
    $UI.PanelShow.Text = if ($App.GamePanel -and -not $App.GamePanel.Hushed) { 'Ocultar' } else { 'Ver ahora' }
    $UI.PanelText.Text = if ($waiting) { 'Para los FPS falta el permiso de Windows.' } elseif ($settings.PanelTeclas -and $settings.TeclaMostrar) { "$(Format-Keys $settings.TeclaMostrar) las muestra u oculta." } else { 'FPS, temperaturas y uso de la placa, la CPU y la RAM.' }
}

# ---- Novedades

# Con $since muestra todo lo que cambió desde esa versión; vacío, solo la actual.
function Show-News([string]$since) {
    $notes = @(Get-ReleaseNotes $newsText $appVersion $since)
    if (-not $notes.Count) { if (-not $since) { Set-Status 'Esta versión no tiene novedades anotadas.' }; return }
    $text = (@($notes | Select-Object -First 3) | ForEach-Object {
        $(if ($notes.Count -gt 1) { "Versión $($_.Version)`n" } else { '' }) + (($_.Cambios | ForEach-Object { "•  $_" }) -join "`n")
    }) -join "`n`n"
    [void](Show-Dialog "Novedades de la versión $appVersion" $text 'Entendido' '' $false $null 620)
}

# La primera vez que se ve la ventana después de actualizar, sin importar cómo se instaló.
function Show-NewsIfUpdated {
    if ($captureDir -or $App.NewsShown) { return }
    $App.NewsShown = $true
    $version = $null
    if (-not [version]::TryParse($appVersion, [ref]$version)) { return }
    $seen = [string](Get-Settings).UltimaVersionVista
    if ($seen -eq $appVersion) { return }
    Update-Setting 'UltimaVersionVista' $appVersion
    # Recién instalada no hay novedades que contar: es el momento de preguntar por Gemini, una sola vez. Si dice que no, queda en Asistente.
    # Las versiones hasta la 2.1.2 no anotaban la suya.
    if (-not $App.HadSettings) { if (-not (Test-AssistantAccepted (Get-Settings))) { Show-AssistantTerms }; return }
    Show-News $(if ($seen) { $seen } else { '2.1.2' })
}

# ---- Ajustes

function Sync-SettingsPage {
    $App.Filling = $true
    $settings = Get-Settings
    $UI.ChkAuto.Checked = [bool]$settings.AutoLimpieza
    $UI.ChkTray.Checked = [bool]$settings.Bandeja
    $UI.ChkUpdate.Checked = [bool]$settings.ActualizarSolo
    $UI.ChkQuiet.Checked = [bool]$settings.NoMolestar
    $UI.ChkHotkey.Checked = [bool]$settings.AtajoGlobal
    $UI.ChkAdmin.Checked = [bool]$settings.Administrador
    $UI.ChkWeekly.Checked = [bool]$settings.ResumenSemanal
    $UI.ChkMotion.Checked = [bool]$settings.Animaciones
    $UI.ChkPoint.Checked = [bool]$settings.PuntoRestauracion
    $UI.ChkInstalls.Checked = [bool]$settings.VigilarInstalaciones
    $UI.ChkGemini.Checked = [bool]$captureDir -or (Test-AssistantAlone $settings)
    $UI.LetterCombo.SelectedIndex = @{ Pequena = 0; Grande = 2 }[[string]$settings.Letra] -as [int]
    if ([string]$settings.Letra -notin 'Pequena', 'Grande') { $UI.LetterCombo.SelectedIndex = 1 }
    $UI.LanguageCombo.SelectedIndex = [Math]::Max(0, [array]::IndexOf(@('auto', 'es', 'en'), [string]$settings.Idioma))
    Update-ExplorerLabel $launcherPath
    $UI.ChkExplorer.Checked = Test-ExplorerMenu
    $model = Get-ModelStatus
    $UI.AiInstall.Visible = -not $model.Instalada
    $UI.AiUninstall.Visible = $model.Instalada
    if (-not $model.Instalada) {
        $UI.ModelStatus.Text = 'No está instalada.'
        $UI.ModelDetail.Text = 'Pesa menos de 50 KB y no corre en segundo plano: solo hace cuentas cuando hay sugerencias para ordenar.'
    } elseif ($model.Activa) {
        $UI.ModelStatus.Text = "Activa: aprendió de $($model.Ejemplos) decisiones tuyas."
        $UI.ModelDetail.Text = "Ordena las sugerencias, se adelanta si el disco se va a llenar y limpia cuando no usás la compu. Ocupa $(Format-Size $model.Bytes)."
    } else {
        $UI.ModelStatus.Text = "Instalada, aprendiendo: le faltan $($model.Faltan) decisiones tuyas para empezar a opinar."
        $UI.ModelDetail.Text = 'Mientras tanto ya elige el mejor momento para la limpieza automática.'
    }
    foreach ($name in 'UmbralGB', 'DiasPapelera', 'DiasCuarentena', 'DiasSinUso') {
        $number = $UI["Num$name"]
        $number.Value = [Math]::Max($number.Minimum, [Math]::Min($number.Maximum, [decimal]$settings[$name]))
    }
    foreach ($key in $UI.LevelCombos.Keys) {
        $UI.LevelCombos[$key].SelectedItem = $LevelNames[(Get-CategoryLevel $settings $key)]
    }
    foreach ($name in 'CarpetasVigiladas', 'Exclusiones') {
        $box = $UI["Box$name"]
        $box.Items.Clear()
        foreach ($path in @($settings[$name])) { [void]$box.Items.Add($path) }
    }
    $App.Filling = $false
}

# ---------------------------------------------------------------- Bandeja y autonomía

$UI.Tray = New-Object Windows.Forms.NotifyIcon
$UI.Tray.Text = 'NitroSweep'
$UI.Tray.Icon = if ($launcherIcon) { New-Object Drawing.Icon($launcherIcon, [Windows.Forms.SystemInformation]::SmallIconSize) } else { [Drawing.SystemIcons]::Application }
$trayMenu = New-Object Windows.Forms.ContextMenuStrip
$trayMenu.Font = $Fonts.Body
$trayOpen = $trayMenu.Items.Add('Abrir NitroSweep')
$trayOpen.Font = $Fonts.Strong
$trayOpen.Add_Click({ Show-Main })
$trayClean = $trayMenu.Items.Add('Limpiar ahora')
$trayClean.Add_Click({ Invoke-CleanNow })
$UI.TrayUpdate = $trayMenu.Items.Add('Instalar la versión nueva')
$UI.TrayUpdate.Visible = $false
$UI.TrayUpdate.Add_Click({ Install-Update $true })
[void]$trayMenu.Items.Add('-')
$trayExit = $trayMenu.Items.Add('Salir')
$trayExit.Add_Click({ Request-Exit })
$UI.Tray.ContextMenuStrip = $trayMenu
$App.Menus.Add($trayMenu)
foreach ($menu in $App.Menus) { [Flourish]::Unfold($menu) }
$UI.Tray.Add_MouseClick({ if ($_.Button -eq 'Left') { Show-Main } })
$UI.Tray.Add_BalloonTipClicked({
    Show-Main
    if ($App.BalloonPage -eq 'semana') { Open-Tool 'semana' } elseif ($App.BalloonPage) { Show-Page $App.BalloonPage }
})

# Juegos, presentaciones o algo en pantalla completa: no interrumpo.
function Test-DoNotDisturb {
    if ($App.Game -or $App.Work) { return $true }
    if (-not (Get-Settings).NoMolestar) { return $false }
    try { return [Presence]::IsBusy() } catch { return $false }
}

function Show-Balloon([string]$title, [string]$text, [string]$page = '') {
    if (Test-DoNotDisturb) { return }
    $App.BalloonPage = $page
    $UI.Tray.BalloonTipTitle = $title
    $UI.Tray.BalloonTipText = $text
    $UI.Tray.ShowBalloonTip(8000)
}

# Cómo salió la actualización se avisa siempre, con la ventana abierta o no. Si estás jugando, hay algo en pantalla completa o no estás, espera.
# Si Windows no acepta el aviso, va un globo de la bandeja. Sin ícono no hay globo: si no lo usás, aparece solo por un momento.
$UI.NoteTimer = New-Object Windows.Forms.Timer
$UI.NoteTimer.Add_Tick({
    if ($App.UpdateNote) {
        if (Test-DoNotDisturb) { $this.Interval = 30 * 1000; return }
        if (Test-UserAway) { $this.Interval = 2000; return }
        $note = $App.UpdateNote; $App.UpdateNote = $null
        if (Show-Toast $note.Titulo $note.Texto $(if ($note.Etiqueta) { $note.Etiqueta } else { 'version' }) $launcherPath $launcherIcon) { $this.Stop(); return }
        $this.Interval = 20 * 1000
        $UI.Tray.Visible = $true
        Show-Balloon $note.Titulo $note.Texto
        return
    }
    $this.Stop()
    $UI.Tray.Visible = [bool](Get-Settings).Bandeja -or $modeTray
})
function Send-UpdateNote($note) { $App.UpdateNote = $note; $UI.NoteTimer.Interval = 4000; $UI.NoteTimer.Start() }

$UI.AutoTimer = New-Object Windows.Forms.Timer
$UI.AutoTimer.Interval = 2 * 60 * 1000
$UI.AutoTimer.Add_Tick({ Invoke-AutonomyTick })

function Invoke-AutonomyTick {
    $UI.AutoTimer.Interval = 30 * 60 * 1000; $App.GuardNext = (Get-Date).AddMinutes(30); $App.GuardWork = $false
    if ($App.Job) { return }
    $settings = Get-Settings
    try { Add-FreeSpaceSample } catch { }
    # Qué programas están abiertos: así sé cuáles usás. Queda solo en esta PC.
    try { Add-UsageSample } catch { }
    # Mientras juegás o presentás no limpio: el disco y la CPU son tuyos. Vuelvo a mirar en 30 minutos.
    if (Test-DoNotDisturb) { return }
    # Hecha la vuelta, el guardián no necesita llamarme hasta dentro de un rato, o hasta que la PC quede libre y haya algo pendiente.
    $App.GuardNext = (Get-Date).AddHours(4); $App.GuardIdle = Get-GuardIdle
    Send-DefenderReminder $settings
    Send-MonthlySummary $settings
    Send-FullDiskWarning $settings
    Send-WeeklySummary $settings
    Start-OffWatch
    Start-WindowsWatch
    Send-CopyReminder
    if ($settings.AutoLimpieza -and (Test-JunkDue (Get-CleanerMemory))) { Start-QuietWork 'basura' 'Save-JunkSize' { param($r) } }
    Start-BarCheck
    if (-not $App.SavesTried -or ((Get-Date) - $App.SavesTried).TotalHours -ge 20) { Start-AutoSaveCopy }
    if (Test-GrowthDue) { Start-QuietWork 'crecimiento' 'Save-GrowthSnapshot $null' { param($r) } }
    if (-not $App.HealthTime -or ((Get-Date) - $App.HealthTime).TotalHours -ge 24) { Update-HealthCard $true }
    $idle = -1
    try { $idle = [Presence]::IdleSeconds() } catch { }
    if (Test-CleanupDue $settings $idle) {
        [void](Start-Work 'Limpieza automática…' 'Invoke-AutoCleanup $progress ''Automática''' $null {
            param($result)
            $summary = $result | Select-Object -Last 1
            $text = Format-AutoSummary $summary
            $total = [long]$summary.Caches + [long]$summary.Papelera + [long]$summary.Cuarentena
            if ($total -ge 50MB) { Show-Balloon 'Limpieza automática' $text 'Inicio' }
            $App.AfterRefreshStatus = $text
            Start-Refresh $true
        })
        return
    }
    # Lo que la última vez estaba abierto, ahora que quizá lo cerraste.
    if ($settings.AutoLimpieza -and (Test-PendingDue (Get-CleanerMemory) $idle)) {
        [void](Start-Work 'Limpiando lo que había quedado…' 'Invoke-PendingCleanup $progress' $null {
            param($r)
            $summary = $r | Select-Object -Last 1; if (-not $summary.Caches) { return }
            $text = Format-AutoSummary $summary; if ([long]$summary.Caches -ge 200MB) { Show-Balloon 'Limpieza automática' $text 'Inicio' }
            $App.AfterRefreshStatus = $text; Start-Refresh $true
        })
        return
    }
    $battery = $false
    try { $battery = [string][Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -eq 'Offline' } catch { }
    if (Test-OptimizeDue $settings $idle $battery) { Start-AutoOptimize }
    if (-not $form.Visible) {
        $last = $settings.UltimoAvisoSugerencias
        if (-not $last -or ((Get-Date) - [DateTime]::Parse($last)).TotalDays -ge 7) { Start-Refresh $true }
        Request-Trim
    } else {
        Update-Home
    }
}

# El primer día que me toca trabajar en un mes nuevo, te cuento cuánto liberé en el anterior.
function Send-MonthlySummary($settings) {
    $month = (Get-Date).ToString('yyyy-MM')
    if ($settings.UltimoResumenMensual -eq $month) { return }
    Update-Setting 'UltimoResumenMensual' $month
    # La primera vez solo marco el mes: no hay un mes anterior completo para contar.
    if (-not $settings.UltimoResumenMensual) { return }
    $previous = @(Get-MonthlyFreed 2)[0]
    if ($previous.Bytes -lt 100MB) { return }
    Show-Balloon "Resumen de $($previous.Nombre)" "Liberé $(Format-Size $previous.Bytes) en $($previous.Nombre). Tocá para ver los últimos meses." 'Historial'
}

function Send-SuggestionNotice {
    if ($form.Visible) { return }
    $settings = Get-Settings
    $last = $settings.UltimoAvisoSugerencias
    if ($last -and ((Get-Date) - [DateTime]::Parse($last)).TotalDays -lt 7) { return }
    $bytes = [long]((@($App.Suggestions) | Measure-Object Bytes -Sum).Sum)
    if ($bytes -lt 1GB) { return }
    Show-Balloon 'Hay espacio para recuperar' "Encontré $(Format-Size $bytes) en cosas que probablemente no uses. Tocá para revisarlo." 'Sugerencias'
    Update-Setting 'UltimoAvisoSugerencias' (Get-Date).ToString('o')
}

function Set-Autonomy([bool]$on) {
    Update-Setting 'Bandeja' $on
    Set-StartWithWindows $on
    $UI.Tray.Visible = $on -or $modeTray
    if ($on) {
        $UI.AutoTimer.Start()
        try { Add-FreeSpaceSample } catch { }
        Set-Status 'Piloto automático activado. Me vas a encontrar en la bandeja, junto al reloj.' 'accent'
    } elseif (-not $modeTray) {
        $UI.AutoTimer.Stop()
        Set-Status 'Piloto automático apagado.'
    }
    Sync-SettingsPage
    Update-Home
    Update-GuardSign
}

function Set-HotKey([bool]$on) {
    if ($on -and -not $App.HotKey) {
        $App.HotKey = New-Object GlobalHotKey
        $App.HotKey.Add_Pressed({ Show-Main })
        # Ctrl+Alt+L. Si otro programa ya lo usa, Windows no me lo da y sigo sin atajo.
        if (-not $App.HotKey.Register(3, [Windows.Forms.Keys]::L)) {
            $App.HotKey.Dispose(); $App.HotKey = $null
            if ($form.Visible) { Set-Status 'Otro programa ya usa Ctrl+Alt+L, así que no pude tomarlo.' 'warn' }
        }
    } elseif (-not $on -and $App.HotKey) {
        $App.HotKey.Dispose(); $App.HotKey = $null
    }
}

# Abre la ventana ya completa. Si todavía no hay análisis, mientras tanto se ve la pantalla de carga.
function Open-Window {
    if ($form.Visible) { return }
    if ($modeRelay) { try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'Normal' } catch { } }
    if ($App.Opening) { return }
    if ($App.Loaded -or $App.PendingScan -or $captureDir) { Show-Ready; return }
    $App.Opening = $true
    [Splash]::Open($appVersion, $App.Dark, $launcherIcon)
    [Splash]::Report(1, '')
    if (-not $App.Job) { Start-Refresh }
    if ($App.Job) { [Splash]::Watch($App.Job.Progress) }
    # Si el análisis tarda demasiado, la ventana se abre igual y termina adentro.
    $UI.OpenTimer.Stop(); $UI.OpenTimer.Interval = 15 * 1000; $UI.OpenTimer.Start()
}

function Complete-Opening {
    if (-not $App.Opening) { return }
    $UI.OpenTimer.Stop()
    $App.Opening = $false
    Show-Ready
}

# La ventana se dibuja oculta y aparece recién cuando está entera.
function Show-Ready {
    # Si se desconectó el monitor donde estaba, vuelve a uno que se vea.
    if ($form.WindowState -eq 'Normal' -and -not $captureDir) {
        $here = $form.Bounds
        $form.Bounds = Get-WindowPlace @{ X = $here.X; Y = $here.Y; Ancho = $here.Width; Alto = $here.Height } (Get-ScreenAreas) $form.MinimumSize $here.Size
    }
    $handle = $form.Handle
    [WindowAppearance]::SetDarkTitleBar($handle, $App.Dark)
    [WindowAppearance]::SetCloaked($handle, $true)
    try {
        $form.Show()
        [WindowAppearance]::PaintNow($form.Handle)
    } finally {
        [WindowAppearance]::SetCloaked($form.Handle, $false)
        [Splash]::Close()
    }
    $form.Activate()
}

function Show-Main {
    # Una carpeta pedida desde el Explorador: va primero a Disco.
    if ([IO.File]::Exists($openRequest)) {
        try { $App.PendingScan = [IO.File]::ReadAllText($openRequest).Trim() } catch { }
        try { [IO.File]::Delete($openRequest) } catch { }
    }
    Open-Window
    if ($App.Opening) { return }
    if ($form.WindowState -eq 'Minimized') { $form.WindowState = 'Normal' }
    $form.Activate()
    Update-UpdateBanner
    if ($App.PendingScan) {
        Show-Page 'Disco'
        if (-not $App.Job) { $folder = $App.PendingScan; $App.PendingScan = $null; Start-DiskScan $folder }
        return
    }
    if (-not $App.Loaded -and -not $App.Job) { Start-Refresh }
    Update-Diagnosis
    Show-NewsIfUpdated
}

function Save-WindowState {
    $bounds = if ($form.WindowState -eq 'Normal') { $form.Bounds } else { $form.RestoreBounds }
    $settings = Get-Settings
    $settings.Ventana = @{ X = $bounds.X; Y = $bounds.Y; Ancho = $bounds.Width; Alto = $bounds.Height; Maximizada = ($form.WindowState -eq 'Maximized') }
    Save-Settings $settings
}

function Request-Exit {
    if ($App.Job) {
        $App.ExitAfterJob = $true
        if ($UI.Tray.Visible) { Show-Balloon 'NitroSweep' 'Termino lo que estoy haciendo y me cierro.' }
        Set-Status 'Termino lo que estoy haciendo y me cierro.' 'warn'
        return
    }
    Exit-App
}

function Set-AdminMode([bool]$on) {
    if ($on -and -not (Test-CanElevate)) {
        Sync-SettingsPage
        Show-Error 'Tu cuenta de Windows no es de administrador. Con la clave de otra cuenta miraría los archivos de esa cuenta, no los tuyos.'
        return
    }
    Update-Setting 'Administrador' $on
    if (-not $on) { Set-Status 'Listo: la próxima vez me abro sin permisos de administrador.' 'accent'; return }
    if ((Test-Elevated) -or -not $launcherPath) { Set-Status 'Listo: me voy a abrir como administrador.' 'accent'; return }
    if ($App.Job) { Set-Status 'Listo: la próxima vez me abro como administrador.' 'accent'; return }
    if (-not (Show-Dialog 'Reabrirme como administrador' 'Me cierro y vuelvo a abrirme. Windows te va a pedir permiso.' 'Reabrir ahora' 'Más tarde' $false)) { return }
    try { Start-Process -FilePath $launcherPath -ArgumentList '--administrador' -Verb RunAs } catch { Set-Status 'No diste permiso: sigo abierta como estaba.' 'warn'; return }
    Exit-App
}

function Exit-App {
    $App.Exiting = $true
    try { if ($form.Visible) { Save-WindowState } } catch { }
    [Splash]::Close()
    $UI.ToolTimer.Stop()
    if ($App.Work) { try { [void](Stop-WorkMode) } catch { }; $App.Work = $null }
    if ($App.Limits.Count) { try { Sync-ProgramLimits @() $App.Limits } catch { } }
    $UI.GameTimer.Stop(); $UI.MeterTimer.Stop(); $UI.PerfTimer.Stop(); $UI.FanTimer.Stop(); if (Test-FanGame) { $App.FanSent = $null; Sync-FanSpeed }; if ($App.Perf) { $App.Perf.Dispose() }; $UI.StartupTimer.Stop(); $UI.AskTimer.Stop(); Stop-Assistant
    # Los que duermen siguen así si queda el guardián. Si me cierro del todo, se despiertan y se deja listo el próximo arranque.
    if ($App.Handing) { $UI.SleepTimer.Stop() } else {
        try { Stop-Sleeper } catch { }
        try { [void](Register-ClosedPrograms @([Sleeper]::TakeClosed())); [UseWatch]::Save($useFile); if ($launcherPath -and (Get-Settings).Bandeja) { Send-GuardState } } catch { }
    }
    try { Save-LoadDiary } catch { }
    try { Close-GamePanel; Stop-FrameLink } catch { }
    if ($App.Game -or $App.Quiet['juego']) { try { [void](Stop-GameMode) } catch { } }
    $UI.AutoTimer.Stop(); [ShowSignal]::Stop(); $UI.OpenTimer.Stop(); $UI.UpdateTimer.Stop(); $UI.NoteTimer.Stop(); $UI.TrimTimer.Stop()
    Set-HotKey $false
    [void](Set-PanelKeys $false)
    $UI.Tray.Visible = $false
    $UI.Tray.Dispose()
    $form.Close()
    if ($App.Context) { $App.Context.ExitThread() }
}

$form.Add_FormClosing({
    if ($App.Exiting) { return }
    $settings = Get-Settings
    if (($settings.Bandeja -or $modeTray) -and $_.CloseReason -eq 'UserClosing') {
        $_.Cancel = $true
        Save-WindowState
        $form.Hide()
        Request-Trim
        if (-not $App.TrayHint) {
            $App.TrayHint = $true
            Show-Balloon 'Sigo en la bandeja' 'Cuido el disco desde acá. Para cerrarme del todo, clic derecho en el ícono › Salir.'
        }
        return
    }
    if ($App.Job) {
        $_.Cancel = $true
        Request-Exit
        return
    }
    Save-WindowState
})
$form.Add_FormClosed({ if (-not $App.Exiting) { Exit-App } })
# Cambia el tamaño de todo lo que ya está armado, sin cerrar nada. Los diálogos se arman cada vez, ya con el tamaño nuevo.
function Set-UiZoom([double]$zoom) {
    $was = $App.Zoom
    if ([Math]::Abs($zoom - $was) -lt 0.01) { return }
    $App.Zoom = $zoom; $App.Scale = $App.ScreenScale * $zoom; $App.FontScale = $App.FontBase * $zoom
    if (-not $App.FontSets) { $App.FontSets = @{ "$was" = $Fonts.Clone() } }
    if (-not $App.FontSets["$zoom"]) { $App.FontSets["$zoom"] = New-FontSet }
    $next = $App.FontSets["$zoom"]; $swap = New-Object 'Collections.Generic.Dictionary[Drawing.Font,Drawing.Font]'
    foreach ($key in @($Fonts.Keys)) { $swap[$Fonts[$key]] = $next[$key]; $Fonts[$key] = $next[$key] }
    $shown = $form.IsHandleCreated -and $form.Visible
    if ($shown) { [WindowAppearance]::HoldPainting($form.Handle) }
    try {
        [UiZoom]::Apply([Windows.Forms.Control[]]@($sidebar, $main), [single]$was, [single]$zoom, $swap)
        $form.Font = $Fonts.Body
        foreach ($menu in $App.Menus) { $menu.Font = $Fonts.Body }
        # Lo que se guardó en píxeles.
        $times = $zoom / $was
        foreach ($page in @($App.PageLeast.Keys)) { $App.PageLeast[$page] = $App.PageLeast[$page] * $times }
        foreach ($kept in @($App.CardRows.Values)) { $kept.Height *= $times; foreach ($row in $kept.Rows) { $row.Top *= $times; foreach ($entry in $row.Items) { $entry.Shift *= $times } } }
        $App.LabelRoom.Clear(); $App.SubWide.Clear(); $App.Shaped.Clear(); $App.NavEach = $null
        $script:tuneWidth = [Math]::Max($UI.TweakTune.GetPreferredSize([Drawing.Size]::Empty).Width, $UI.TweakOff.GetPreferredSize([Drawing.Size]::Empty).Width)
        $UI.TweakTune.Width = $tuneWidth; $UI.TweakOff.Width = $tuneWidth
        $App.NavNeeds = Get-NavNeeds
        if ($launcherIcon) { $brandIcon.Image = Get-IconImage $launcherIcon (S 32) }
        Update-Rail; Update-NavTitles; Update-Shape $App.Page $true; Request-PageLayout
    } finally { if ($shown) { [WindowAppearance]::ReleasePainting($form.Handle); $form.Refresh() } }
}

# Mira el tamaño de la ventana y la pantalla donde está, y agranda o achica si corresponde.
function Update-Zoom {
    if ($form.WindowState -eq 'Minimized' -or $form.Width -lt 100) { return }
    $area = [Windows.Forms.Screen]::FromControl($form).WorkingArea
    Set-UiZoom (Get-TextZoom (Get-Settings).Letra ($form.Width / $App.ScreenScale) ($form.Height / $App.ScreenScale) ($area.Height / $App.ScreenScale))
}
# Mientras la arrastrás del borde no: recién al soltarla. Con un diálogo abierto espera a que se cierre.
$UI.ZoomTimer = New-Object Windows.Forms.Timer
$UI.ZoomTimer.Interval = 80
$UI.ZoomTimer.Add_Tick({
    if ($App.Dragging -or @([Windows.Forms.Application]::OpenForms | Where-Object { $_.Modal }).Count) { return }
    $this.Stop(); Update-Zoom
})
$form.Add_ResizeBegin({ $App.Dragging = $true })
$form.Add_ResizeEnd({ $App.Dragging = $false; $UI.ZoomTimer.Stop(); $UI.ZoomTimer.Start() })
# Otra resolución u otro monitor: la ventana vuelve a entrar en la pantalla y se adapta.
if (-not $captureDir) {
    [UiZoom]::WatchScreen($form, [Action]{
        if (-not $form.Visible) { return }
        if ($form.WindowState -eq 'Normal') { $here = $form.Bounds; $form.Bounds = Get-WindowPlace @{ X = $here.X; Y = $here.Y; Ancho = $here.Width; Alto = $here.Height } (Get-ScreenAreas) $form.MinimumSize $here.Size }
        $UI.ZoomTimer.Stop(); $UI.ZoomTimer.Start()
    })
}
$form.Add_SizeChanged({ if ($form.WindowState -ne 'Minimized') { if (-not $captureDir -and -not $App.Dragging) { $UI.ZoomTimer.Stop(); $UI.ZoomTimer.Start() }; Update-Rail; Update-Shape $App.Page; Request-PageLayout } })
Update-Rail
$form.Add_KeyDown({
    $target = Get-ShortcutPage @($UI.Nav.Keys) $App.Page $_.KeyCode $_.Control $_.Shift $_.Alt
    if ($target) { $_.Handled = $true; $_.SuppressKeyPress = $true; Show-Page $target; $UI.Nav[$target].Focus() | Out-Null }
})
$form.Add_KeyDown({ if ($_.KeyCode -eq 'K' -and $_.Control -and -not $_.Alt) { $_.Handled = $true; $_.SuppressKeyPress = $true; Show-Search } })
$form.Add_KeyDown({ if ($_.KeyCode -eq 'F5') { if ($App.Page -eq 'Disco') { $UI.DiskScan.PerformClick() } else { Start-Refresh } } })
$form.Add_Shown({
    [WindowAppearance]::SetDarkTitleBar($form.Handle, $App.Dark)
    if ($App.PendingScan) {
        # Vino del Explorador: primero esa carpeta, después el análisis de siempre.
        $folder = $App.PendingScan; $App.PendingScan = $null; $App.RefreshAfter = $true
        Show-Page 'Disco'; Start-DiskScan $folder
    }
    if (-not $App.Loaded -and -not $App.Job) { Start-Refresh }
    # Los datos suelen llegar detrás del cartel de carga, con la ventana todavía escondida.
    Update-Diagnosis
    Show-NewsIfUpdated
})

# ---------------------------------------------------------------- Actualizaciones

$UI.UpdateTimer = New-Object Windows.Forms.Timer
$UI.UpdateTimer.Interval = 60 * 1000
# Lo que falla en un botón o un reloj sigue de largo sin avisar: queda acá, con el renglón donde pasó.
function Save-Errors {
    if (-not $launcherErrors) { return }
    foreach ($record in @($launcherErrors.ReadAll())) { Write-ErrorLog "ventana, $($App.Page)" $record $appVersion }
}
# Lo que falla adentro de un botón o de un reloj no pasa por esa lista: sin esto, .NET muestra su propia ventana, en la que
# «Salir» cierra la app de golpe.
[Windows.Forms.Application]::add_ThreadException({
    param($origin, $failure)
    Write-ErrorLog "ventana, $($App.Page)" $failure.Exception $appVersion
    try { $UI.StatusText.Text = 'Algo falló recién y quedó anotado. Si se repite, mandá el informe desde Diagnóstico.' } catch { }
})
$UI.UpdateTimer.Add_Tick({ Save-Errors; Watch-OwnMemory; Start-Relay; Invoke-UpdateTick })

# En la bandeja cualquier reloj puede volver a traer la memoria: se mira cada minuto y se devuelve cada 5, como mucho.
function Watch-OwnMemory {
    if ($form.Visible -or $UI.TrimTimer.Enabled) { return }
    # La reservada también cuenta: Windows puede sacar de la memoria lo que nadie usa, y ahí la que está en uso se ve chica.
    $self = [Diagnostics.Process]::GetCurrentProcess(); $large = $self.WorkingSet64 -ge 80MB -or $self.PrivateMemorySize64 -ge 150MB; $self.Dispose()
    if (-not $large) { return }
    if ($App.TrimNext -and (Get-Date) -lt $App.TrimNext) { return }
    $App.TrimNext = (Get-Date).AddMinutes(5)
    Request-Trim
}

# ---- Relevo: en la bandeja se queda el guardián (Guardia.cs), que ocupa una fracción de la memoria. Esta copia se va entera.

$App.Born = Get-Date
$form.Add_VisibleChanged({ if ($form.Visible) { Update-GuardSign; $App.WasOpen = $true; $App.HiddenAt = $null } else { $App.HiddenAt = Get-Date } })

# Un aviso que espera a que vuelvas no frena: lo da el guardián. Antes, si me actualizaba de noche, quedaba entera hasta la mañana.
function Test-RelayBusy {
    [bool]($App.Job -or $App.Quiet.Count -or $App.Opening -or $App.Exiting -or $App.Relay -or $App.QuietWait.Count -or $App.ToolBusy -or $App.Game -or $App.FpsFolder -or $App.GamePanel -or $App.FrameLink -or
        $App.Update -or ($App.PendingUpdate -and (Get-Settings).ActualizarSolo) -or $App.Probe -or $App.PendingScan -or ($App.UpdateNote -and -not (Test-UserAway)) -or $App.Assist.Job -or @($App.Queue).Count -or
        [Windows.Forms.Application]::OpenForms.Count -gt 1)
}

function Start-Relay {
    # Contar los FPS es para la partida. Si Windows no pide permiso para volver a hacerlo, no hay por qué quedarse por eso.
    if ($App.FrameLink -and -not $App.Game -and -not $App.PanelFree -and -not $form.Visible -and -not (Test-ElevationPrompt)) { Stop-FrameLink }
    if ($form.Visible -or -not $launcherPath -or -not ($modeTray -or (Get-Settings).Bandeja) -or (Test-RelayBusy)) { return }
    $since = if ($App.HiddenAt) { $App.HiddenAt } else { $App.Born }
    $due = Test-RelayDue @{
        Visible = $form.Visible; Ocupada = [bool]$App.Work; Oculta = ((Get-Date) - $since).TotalMinutes; Pendiente = [bool]$App.GuardWork
        SeAbrio = [bool]$App.WasOpen; Primera = -not $modeRelay; Charla = [bool]$App.Assist.Tuya
        Justa = [Sleeper]::Weak -or [GameBooster]::Memory() -ge 80
    }
    if (-not $due -or (Test-DoNotDisturb)) { return }
    if ($App.RelayFailed -and ((Get-Date) - $App.RelayFailed).TotalHours -lt 6) { return }
    $ready = $null
    try {
        Send-GuardState
        $ready = New-SharedEvent 'Local\LimpiadorIA.Relevo'; [void]$ready.Reset()
        $App.Relay = @{ Ready = $ready; Since = Get-Date; Process = Start-Process -FilePath $launcherPath -ArgumentList '--guardia' -PassThru }
        $UI.RelayTimer.Start()
    } catch { if ($ready) { $ready.Dispose() }; $App.Relay = $null; $App.RelayFailed = Get-Date }
}

$UI.RelayTimer = New-Object Windows.Forms.Timer
$UI.RelayTimer.Interval = 500
$UI.RelayTimer.Add_Tick({ Complete-Relay })

# La nueva ya cargó y espera: recién ahora se va esta. Si te adelantaste a abrirla, o la nueva no arranca, sigue la de siempre.
function Complete-Relay {
    $relay = $App.Relay
    if (-not $relay) { $UI.RelayTimer.Stop(); return }
    $ready = $relay.Ready.WaitOne(0)
    $late = $relay.Process.HasExited -or ((Get-Date) - $relay.Since).TotalSeconds -gt 45
    if (-not $ready -and -not $late -and -not $form.Visible -and -not $App.Opening) { return }
    $UI.RelayTimer.Stop(); $App.Relay = $null; $relay.Ready.Dispose()
    if (-not $ready -or $form.Visible -or (Test-RelayBusy)) {
        try { if (-not $relay.Process.HasExited) { $relay.Process.Kill() } } catch { }
        if (-not $ready -and $late) { $App.RelayFailed = Get-Date }
        return
    }
    try {
        Save-Spikes; Save-LoadDiary; [UseWatch]::Save($useFile)
        $App.Handing = $true
        [Sleeper]::Watch($false); $notes = @([Sleeper]::TakeNotes()); if ($notes.Count) { Register-SleepNotes $notes }
        [void](Register-ClosedPrograms @([Sleeper]::TakeClosed()))
        Send-GuardState
    } catch { $App.Handing = $false; Write-ErrorLog 'dejar al guardián' $_ $appVersion }
    Exit-App
}

# ¿Trabaja el guardián? Con la app abierta la guardia la hace ella; al cerrarla, sigue él.
function Get-GuardHealth {
    $settings = Get-Settings
    if (-not $settings.Bandeja) { return @{ Ok = $false; Texto = [Idioma]::T('Guardián apagado'); Por = 'Al cerrar la app no queda nadie cuidando la PC. Para encenderlo, activá el piloto automático.'; Encender = $true } }
    if ($App.RelayFailed) { return @{ Ok = $false; Texto = [Idioma]::T('Guardián con problemas'); Por = 'No pudo arrancar la última vez, así que me quedo yo en la bandeja y vuelvo a probar en unas horas. La PC sigue cuidada, pero ocupo más memoria.' } }
    $does = @('avisar si hay una versión nueva'); if ($settings.DormirFondo) { $does += 'dormir lo que no usás' }; if ($settings.DormirFondo -and $settings.CerrarSinUso) { $does += 'cerrar lo que no usás hace días' }; if ($settings.OptimizarSolo) { $does += 'aligerar la carga' }; if ($settings.ModoJuego) { $does += 'detectar cuando abrís un juego' }
    $last = if ($App.GuardLast) { " Última guardia: $($App.GuardLast)." } else { '' }
    @{ Ok = $true; Texto = [Idioma]::T('Guardián activo'); Por = "Está trabajando. Al cerrar la ventana queda en la bandeja ocupando muy poca memoria, y se encarga de: $((@($does | ForEach-Object { [Idioma]::T($_) })) -join ', ').$last" }
}
function Update-GuardSign {
    $now = Get-GuardHealth; $was = $App.GuardNow; $App.GuardNow = $now
    if ($was -and $was.Texto -eq $now.Texto -and $was.Por -eq $now.Por) { return }
    $UI.GuardSign.Width = [Windows.Forms.TextRenderer]::MeasureText($now.Texto, $UI.GuardSign.Font).Width + (S 26)
    $UI.Tips.SetToolTip($UI.GuardSign, $now.Por); $UI.GuardSign.Invalidate()
}
function Show-GuardState {
    Update-GuardSign; $now = $App.GuardNow
    if ($now.Encender) { if (Show-Dialog 'Guardián apagado' $now.Por 'Encender' 'Cerrar' $false $null 540) { Set-Autonomy $true; Update-GuardSign } }
    else { [void](Show-Dialog $now.Texto $now.Por 'Entendido' '' $false $null 540) }
}

# Todo lo que el guardián necesita para seguir solo.
function Send-GuardState {
    $stamp = { param($date) if ($date) { ([DateTime]$date).ToString('o') } else { '' } }
    $now = Get-Date; if (-not $App.GuardNext) { $App.GuardNext = $now.AddMinutes(10) }
    $carry = @{
        Avisados = @($App.LeakTold.Keys | ForEach-Object { [string]$_ }); Salud = & $stamp $App.HealthTime; AvisoVersion = & $stamp $App.UpdateNotice; Pista = [bool]$App.TrayHint
        Copias = & $stamp $App.SavesTried; Dia = & $stamp $App.Guard.Dia; Veces = [int]$App.Guard.Veces; Liberada = [long]$App.Guard.Liberada; Reposo = & $stamp $App.GuardIdle
    }
    if (-not $App.SleepPlan) { $App.SleepPlan = @{} }
    Save-GuardState $appVersion @{
        control = $App.GuardNext.Ticks; ociosa = $(if ($App.GuardIdle) { $App.GuardIdle } else { Get-GuardIdle }).Ticks; visto = @($App.GuardSeen | Select-Object -Last 200)
        decidido = @($App.SleepPlan.Keys); despierto = @(@($App.SleepPlan.Keys | Where-Object { -not $App.SleepPlan[$_] }) + @(try { Get-ModelFamily } catch { }))
        dormido = @([Sleeper]::Pack()); memoria = @([LeakWatch]::Save()); relevo = ConvertTo-Json $carry -Compress
        aviso = $(if ($App.UpdateNote) { "$($App.UpdateNote.Titulo)`t$($App.UpdateNote.Texto)" })
    }
}

# Antes de que arranque cualquier reloj: quiénes duermen, qué se avisó ya y lo que el guardián vio mientras tanto.
function Restore-Relay {
    $back = Read-GuardBack; if (-not $back) { return }
    $date = { param($text) if ($text) { [DateTime]::Parse($text) } }
    [LeakWatch]::Load([string[]]@($back.memoria)); [Sleeper]::Configure($sleepKeep, $windowsHelpers, $windowsPrefix, $sleepFile); [Sleeper]::Unpack([string[]]@($back.dormido))
    [InstallWatch]::Continue(); $App.GuardSeen = @($back.visto)
    $App.WakeFor, $App.WakeWhat = [string]@($back.motivo)[-1] -split "`t", 2
    try {
        $carry = ConvertTo-Hashtable (ConvertFrom-Json ([string]([GuardFile]::Read($guardFile)['relevo'] | Select-Object -Last 1)))
        foreach ($id in @($carry.Avisados)) { if ($id) { $App.LeakTold[$id] = $true } }
        $App.HealthTime = & $date $carry.Salud; $App.UpdateNotice = & $date $carry.AvisoVersion; $App.TrayHint = [bool]$carry.Pista; $App.SavesTried = & $date $carry.Copias; $App.GuardIdle = & $date $carry.Reposo
        if ($carry.Dia -and ([DateTime]::Parse($carry.Dia)).Date -eq (Get-Date).Date) { $App.Guard = @{ Dia = (Get-Date).Date; Veces = [int]$carry.Veces; Liberada = [long]$carry.Liberada } }
    } catch { }
    if (-not $App.Guard) { $App.Guard = @{ Dia = (Get-Date).Date; Veces = 0; Liberada = 0L } }
    $App.Guard.Liberada += [long]@($back.liberada)[-1]
    if ($back.renglones) { $App.Guard.Veces += @($back.renglones | Where-Object { $part = $_ -split "`t"; $part[0] -eq 'carga' -and ([DateTime][long]$part[1]).Date -eq (Get-Date).Date }).Count; $App.LoadDiary = Get-LoadDiary; $App.LoadSaved = Get-Date; Import-GuardLoad $App.LoadDiary $back; Add-WeekReleased $App.LoadDiary ([long]@($back.liberada)[-1]) }
    if (@($back.cerrado).Count) { $App.ClosedNow = @(Register-ClosedPrograms $back.cerrado) }
    try { $App.GuardLast = "$(([DateTime][long]$back.desde[0]).ToString('HH:mm')) – $(([DateTime][long]$back.fecha[0]).ToString('HH:mm'))" } catch { }
    $App.GuardBack = $back
}

# Con todo en marcha, hace aquello para lo que lo despertaron. Cuando no quede nada, vuelve el guardián.
function Resume-FromGuard {
    $why = $App.WakeFor; $App.GuardNext = $null
    try { $stored = [long]([GuardFile]::Read($guardFile)['control'] | Select-Object -Last 1); if ($stored) { $App.GuardNext = [DateTime]$stored } } catch { }
    # Lo que juntó se guarda aparte: son varios archivos y nadie lo está esperando.
    $back = $App.GuardBack; $App.GuardBack = $null
    if ($back) { Start-QuietWork 'guardian' 'Import-GuardBack $entrada' { param($r) } $back }
    if ($back.aviso -and -not $App.UpdateNote) { $title, $text = @($back.aviso)[-1] -split "`t", 2; if ($text) { Send-UpdateNote @{ Titulo = $title; Texto = $text } } }
    switch ($why) {
        'control' { $App.GuardWork = $true; $UI.AutoTimer.Interval = 3000 }
        'version' { $App.UpdateNext = $null; Invoke-UpdateTick }
        'fuga' { Send-LeakWarning }
        'memoria' {
            $id, $born, $spent = $App.WakeWhat -split '\|'
            if ($spent) { $App.ModelSeen = @{ "$id|$born" = @{ Segundos = [double]$spent; Desde = (Get-Date).AddMinutes(-21) } }; Start-ModelRelease @([ProcessBoard]::Refresh()) }
        }
        'tecla' { switch ($App.WakeWhat) { 'TeclaActivar' { Switch-PanelOn } 'TeclaMostrar' { Switch-PanelShown } 'TeclaEsquina' { Move-Panel } } }
        'limpiar' { $App.CleanAsked = $true }
        # Lo abriste mientras yo cargaba de fondo.
        'abrir' { if ($modeTray) { $App.ShowAsked = $true } }
    }
    if ($App.ClosedNow -and -not $form.Visible) { Send-ClosedNotice $App.ClosedNow }
}

# Un aviso por día como mucho: qué cerró y dónde pedirle que no lo haga más.
function Send-ClosedNotice($programs) {
    $programs = @($programs | Where-Object { $_ }); if (-not $programs.Count -or (Test-DoNotDisturb)) { return }
    $today = (Get-Date).ToString('yyyy-MM-dd'); if ((Get-Settings).UltimoAvisoCierre -eq $today) { return }
    Update-Setting 'UltimoAvisoCierre' $today
    $names = @($programs | Select-Object -First 3 | ForEach-Object { $_.Nombre }) -join ', '; $bytes = [long]($programs | Measure-Object Bytes -Sum).Sum
    Show-Balloon 'Cerré lo que no usabas' "$names. Ocupaban $(Format-Size $bytes). Si querés que alguno quede abierto, desmarcalo en «Qué trabaja de fondo»." 'Optimizar'
}

function Invoke-UpdateTick {
    if ($App.Update) { Complete-UpdateCheck; return }
    if ($App.PendingUpdate) {
        Install-Update $false
        if (-not $App.PendingUpdate -or $App.UpdateAt -or $App.UpdateAsked) { return }
    }
    # Con «Actualizarme sola» apagado también miro: la ofrezco, y la instala quien usa la PC. Si una queda esperando y sale otra, vale la última.
    $settings = Get-Settings
    if (-not $launcherPath) { return }
    $known = if ($App.PendingUpdate) { [string]$App.PendingUpdate.Version } else { $appVersion }
    if ($App.Probe) {
        if (-not $App.Probe.IsCompleted) { return }
        $location = if ($App.Probe.Status -eq 'RanToCompletion') { [string]$App.Probe.Result } else { '' }
        $App.Probe = $null
        $UI.UpdateTimer.Interval = 60 * 1000
        if (Test-NewerRelease $location $known $settings.ActualizacionFallida ([string]$settings.VersionOmitida)) {
            if ($App.PendingUpdate) { $App.PendingUpdate = $null; Update-UpdateBanner }
            Start-UpdateCheck $false
        }
        return
    }
    # Cada 5 minutos, y apenas se abre. La pregunta es mínima: lo demás arranca solo si hay una versión nueva.
    if ($App.UpdateNext -and (Get-Date) -lt $App.UpdateNext) { return }
    $App.UpdateNext = (Get-Date).AddMinutes(5).AddSeconds(-5)
    $App.Probe = [ReleaseProbe]::Latest("$repoUrl/releases/latest")
    $UI.UpdateTimer.Interval = 2000
}

# Instala la versión publicada antes de esta, por si la nueva trajo un problema.
function Start-Rollback {
    if (-not $launcherPath) { Set-Status 'Volver a otra versión funciona solo desde el programa compilado.' 'warn'; return }
    if ($App.Update -or $App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $text = "Bajo la versión anterior a la $appVersion, compruebo que la haya firmado el autor, me cierro, la instalo y vuelvo.`n`nTus ajustes y la cuarentena quedan igual. No vuelvo a instalar sola la ${appVersion}: solo una versión más nueva que ella."
    if (-not (Show-Dialog 'Volver a la versión anterior' $text 'Volver' 'Cancelar' $false $null 520)) { return }
    $App.PendingUpdate = $null
    Update-UpdateBanner
    Start-UpdateCheck $true $false $true
}

# Cambia «para todos los usuarios» por «solo para mi cuenta», que se actualiza sin permiso de administrador.
function Start-InstallMove {
    if ($App.Update -or $App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return }
    $text = "Hoy estoy instalada para todos los usuarios, y por eso Windows te pide permiso en cada versión.`n`nMe instalo solo para tu cuenta y quito la otra copia. Tus ajustes y la cuarentena quedan igual. Windows te pide permiso esta única vez.`n`nSi otra cuenta de esta PC me usa, ahí voy a dejar de estar. Y si me fijaste en la barra de tareas, tenés que fijarme de nuevo."
    if (-not (Show-Dialog 'Actualizarme sin pedir permiso' $text 'Cambiar' 'Cancelar' $false $null 520)) { return }
    $App.PendingUpdate = $null
    Update-UpdateBanner
    Start-UpdateCheck $true $true
}

# La búsqueda y la descarga van en otro hilo, aparte de los trabajos de limpieza.
function Start-UpdateCheck([bool]$manual, [bool]$move = $false, [bool]$back = $false) {
    if ($App.Update) { return }
    if ($App.PendingUpdate -and -not $back) { $App.UpdateLater = $false; Update-UpdateBanner; return }
    $settings = Get-Settings
    $request = @{ Exe = $launcherPath; Version = $appVersion; Forzar = $manual; Fallida = $settings.ActualizacionFallida; Mudar = $move; Omitida = [string]$settings.VersionOmitida }
    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.Open()
    $runspace.SessionStateProxy.SetVariable('entrada', $request)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    $runspace.SessionStateProxy.SetVariable('motor', $motorScript)
    [void]$shell.AddScript($loadMotor + "$(if ($back) { 'Find-Rollback' } else { 'Find-Update' }) `$entrada")
    $App.Update = @{ Shell = $shell; Runspace = $runspace; Handle = $shell.BeginInvoke(); Manual = $manual }
    $UI.UpdateTimer.Interval = 1000
    $UI.UpdateTimer.Start()
    if ($manual) { Set-Status $(if ($back) { 'Bajando la versión anterior…' } elseif ($move) { 'Bajando el instalador…' } else { 'Buscando versiones nuevas…' }) }
}

function Complete-UpdateCheck {
    $check = $App.Update
    if (-not $check.Handle.IsCompleted) { return }
    $App.Update = $null
    $UI.UpdateTimer.Interval = 60 * 1000
    $result = $null; $failure = $null
    try { $result = @($check.Shell.EndInvoke($check.Handle) | ForEach-Object { $_ }) | Select-Object -Last 1 }
    catch { $failure = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message } }
    $check.Shell.Dispose(); $check.Runspace.Dispose()
    # Carga el motor entero: lo que deja se devuelve al terminar.
    Request-Trim
    if ($failure -or -not $result) {
        # Encontré la versión pero no la pude bajar: espero un poco más antes de volver a probar.
        $App.UpdateNext = (Get-Date).AddMinutes(15)
        if ($failure -match '\((403|429)\)') { $failure = 'GitHub recibió demasiadas consultas desde tu conexión. Probá de nuevo en una hora.' }
        if ($check.Manual) { Set-Status "No pude buscar versiones nuevas: $failure" 'warn' }
        return
    }
    switch ($result.Estado) {
        'Descargada' {
            if ($result.Anterior) {
                # La que dejo atrás no se vuelve a instalar sola: solo una más nueva que ella.
                Update-Setting 'VersionOmitida' ([string]$result.Desde)
                $App.PendingUpdate = $result
                Set-Status "Vuelvo a la versión $($result.Version)…"
                Install-Update $true
                return
            }
            $App.PendingUpdate = $result
            $App.UpdateLater = $false; $App.UpdateAt = $null
            if ($check.Manual) { Set-Status '' }
            if ($result.Mudar) { Install-Update $true; return }
            Update-UpdateBanner
            Install-Update $false
        }
        'SinVersion' { if ($check.Manual) { Set-Status 'Esta copia no tiene número de versión.' 'warn' } }
        'SinAnterior' { Set-Status 'No hay una versión anterior firmada a la que volver. Las firmadas empiezan en la 2.6.0.' 'warn' }
        'NoMsi' { Set-Status 'Instalada con el MSI no puedo volver a una versión anterior: Windows Installer no lo permite.' 'warn' }
        default { if ($check.Manual) { Set-Status "Tenés la última versión ($appVersion)." 'accent' } }
    }
}

# Se instala apenas estoy libre. Si trabajo, hay algo en pantalla completa o me estás usando, espero y vuelvo a mirar cada
# 5 segundos. Desde la bandeja es inmediato, salvo que Windows tenga que pedir permiso: ahí aviso y espero.
function Test-UpdateNeedsAdmin($update) { return (($update.Todos -or $update.Tipo -eq 'Msi') -and (Test-ElevationPrompt)) }

# Instalada para todos, Windows pide permiso en cada versión. Si nadie más usa la PC, ese permiso se aprovecha para pasarme a tu cuenta:
# es el último, y desde ahí me actualizo sola. Si la vez anterior falló, va por el camino de siempre.
function Test-UpdateMoves($update) {
    if ($update.Tipo -ne 'Inno' -or -not $update.Todos -or $update.Anterior) { return $false }
    $settings = Get-Settings
    return ([bool]$settings.ActualizarSolo -and -not $settings.ActualizacionFallida -and (Test-UpdateNeedsAdmin $update) -and (Test-OnlyUser))
}

# Me estás usando si hay un diálogo abierto, o si mi ventana está adelante y tocaste el teclado o el mouse hace menos de un minuto.
function Test-AppInUse {
    if (@([Windows.Forms.Application]::OpenForms | Where-Object { $_.Modal }).Count) { return $true }
    if ($App.Assist.Tipo -in 'pregunta', 'clave') { return $true }
    if ($form.WindowState -eq 'Minimized' -or -not [Windows.Forms.Form]::ActiveForm) { return $false }
    return [Presence]::IdleSeconds() -lt 60
}

# El globo que la ofrece desde la bandeja, una vez por día.
function Send-UpdateOffer($update) {
    if ($App.UpdateNotice -and ((Get-Date) - $App.UpdateNotice).TotalHours -lt 24) { return }
    $App.UpdateNotice = Get-Date
    Show-Balloon 'Hay una versión nueva' $(if (Test-UpdateMoves $update) { "La versión $($update.Version) está lista. Tocá para ver qué trae e instalarla. Windows te pide permiso por última vez: después me actualizo sola." }
        else { "La versión $($update.Version) está lista. Tocá para ver qué trae e instalarla." })
}

function Install-Update([bool]$asked) {
    $update = $App.PendingUpdate
    if (-not $update) { return }
    if ($App.UpdateAsked) { $asked = $true }
    if ($App.Job) {
        # Al terminar el trabajo se vuelve a intentar (Complete-Work).
        Stop-UpdateCount
        if ($asked -and -not $App.UpdateAsked) { $App.UpdateAsked = $true; Set-Status 'Termino lo que estoy haciendo y me actualizo.' 'warn' }
        return
    }
    if (-not $asked) {
        if (Test-DoNotDisturb) { Stop-UpdateCount; return }
        if (-not (Get-Settings).ActualizarSolo) {
            # Apagado, no la instalo sola: con la ventana abierta está el cartel; desde la bandeja, un aviso por día.
            Stop-UpdateCount
            $UI.UpdateTimer.Interval = 60 * 1000
            if (-not $form.Visible) { Send-UpdateOffer $update }
            return
        }
        if ($form.Visible) {
            if ($App.UpdateLater -or (Test-AppInUse)) { Stop-UpdateCount; return }
            if (-not $App.UpdateAt) { $App.UpdateAt = (Get-Date).AddSeconds(10); $UI.UpdateTimer.Interval = 1000 }
            $left = [int][Math]::Ceiling(($App.UpdateAt - (Get-Date)).TotalSeconds)
            if ($left -gt 0) { Update-UpdateText $left; return }
        } elseif (Test-UpdateNeedsAdmin $update) {
            Stop-UpdateCount
            Send-UpdateOffer $update
            return
        }
    }
    $App.UpdateAsked = $false
    $App.PendingUpdate = $null
    Stop-UpdateCount
    $reopen = if ($form.Visible -or $App.Opening) { '' } else { '--bandeja' }
    if (Test-UpdateMoves $update) { $update.Mudar = $true }
    # Queda a la vista mientras se instala, con la app cerrada; el de cómo salió lo reemplaza. Si algo la frena, se borra a los 10 minutos.
    $note = Get-UpdateStartNote $update (Test-UpdateNeedsAdmin $update)
    [void](Show-Toast $note.Titulo $note.Texto 'version' $launcherPath $launcherIcon 10)
    try { Start-UpdateInstall $update $launcherPath $reopen $PID $asked }
    catch { Hide-Toast 'version'; Update-UpdateBanner; Set-Status "No pude instalar la versión $($update.Version): $($_.Exception.Message)" 'warn'; return }
    Exit-App
}

function Update-UpdateBanner {
    $update = $App.PendingUpdate
    $UI.TrayUpdate.Visible = [bool]$update
    Set-Shown $UI.UpdateBox ([bool]($update -and -not $App.UpdateLater))
    if (-not $update) { return }
    $UI.TrayUpdate.Text = "Instalar la versión $($update.Version)"
    $UI.UpdateTitle.Text = "Está lista la versión $($update.Version)"
    Update-UpdateText 0
}

# $left: segundos que faltan para instalarla sola; 0 si no hay cuenta.
function Update-UpdateText([int]$left) {
    $update = $App.PendingUpdate
    $text = if (Test-UpdateMoves $update) { 'Me cierro, la instalo y vuelvo. Windows te pide permiso por última vez: después me actualizo sola.' } elseif (Test-UpdateNeedsAdmin $update) { 'Me cierro, la instalo y vuelvo. Windows te pide permiso.' } else { 'Me cierro, la instalo y vuelvo. Tarda unos segundos.' }
    $UI.UpdateText.Text = if ($left) { "Empiezo en $left s. $text" } elseif ($App.UpdateLater -or -not (Get-Settings).ActualizarSolo) { $text } else { "Apenas dejes de usarme la instalo sola. $text" }
}

function Stop-UpdateCount {
    $App.UpdateAt = $null
    $UI.UpdateTimer.Interval = $(if ($App.PendingUpdate) { 5 } else { 60 }) * 1000
    if ($App.PendingUpdate) { Update-UpdateText 0 }
}

function Set-UpdateLater {
    $App.UpdateLater = $true
    Stop-UpdateCount
    Update-UpdateBanner
    $settings = Get-Settings
    if (-not $settings.ActualizarSolo) { Set-Status 'Bueno. Cuando quieras, la instalás desde Ajustes con «Buscar ahora».'; return }
    $alone = $settings.Bandeja -and -not (Test-UpdateNeedsAdmin $App.PendingUpdate)
    Set-Status $(if ($alone) { 'Bueno. La instalo cuando cierres la ventana y me quede en la bandeja.' } else { 'Bueno. La instalo la próxima vez que me abras.' })
}

function Show-PendingNotes {
    $update = $App.PendingUpdate
    if (-not $update) { return }
    $text = ConvertFrom-ReleaseBody ([string]$update.Notas)
    if (-not $text) { $text = 'Esta versión no trae una descripción.' }
    if (Show-Dialog "Qué trae la versión $($update.Version)" $text 'Actualizar ahora' 'Cerrar' $false $null 620) { Install-Update $true }
}


# ---------------------------------------------------------------- Inicio de la app

$dark = if ($null -ne $startSettings.TemaOscuro) { [bool]$startSettings.TemaOscuro } else { Get-SystemDark }
$App.Filling = $true
Set-Theme $dark
$App.Filling = $false
Sync-SettingsPage
Set-AppView $startSettings.VistaAplicaciones
Set-DiskView $startSettings.VistaDisco
Set-TweakView $startSettings.VistaOptimizar
$App.Filling = $true; $App.AppSort = $startSettings.OrdenAplicaciones; $UI.AppSort.SelectedItem = $App.AppSort; $App.Filling = $false
Update-AppSections
Show-Page 'Inicio'

$spanishWords = '[áéíóúñ¿¡«»]|(?i)\b(el|la|los|las|de|del|que|se|en|con|por|para|una|tu|al|es|y|sin|hay|más|hace|libre|libres|abierta|usa|disco|memoria|programa|programas|juego|elementos|ahora|modo|todo|todos|abrir|ver|limpiar|apagar|activar|vos|meses|quitar|nunca|procesos|datos|sugerencia|encendido|apagado|cuarentena|carpeta|servicio|registro)\b'
# Controles encimados, cortados o con texto que no entra. Lo usa --captura para revisar cada página.
function Find-LayoutIssues($parent) {
    $children = @($parent.Controls | Where-Object { $_ -isnot [SlimScroll] -and $_.Visible -and $_.Width -gt 0 -and $_.Height -gt 0 })
    $nameOf = { param($c) $text = if ($c.Text) { $c.Text } else { $c.Name }; "$($c.GetType().Name) «$(([string]$text).Substring(0, [Math]::Min(44, ([string]$text).Length)))»" }
    for ($i = 0; $i -lt $children.Count; $i++) {
        $one = $children[$i]
        for ($j = $i + 1; $j -lt $children.Count; $j++) {
            $shared = [Drawing.Rectangle]::Intersect($one.Bounds, $children[$j].Bounds)
            if ($shared.Width -gt 2 -and $shared.Height -gt 2) { "se enciman $(& $nameOf $one) y $(& $nameOf $children[$j]) ($($shared.Width)×$($shared.Height))" }
        }
        $scrolls = $parent -is [Windows.Forms.ScrollableControl] -and $parent.AutoScroll
        if (-not $scrolls -and ($one.Right -gt $parent.ClientSize.Width + 2 -or $one.Bottom -gt $parent.ClientSize.Height + 2)) { "se corta $(& $nameOf $one) en $(& $nameOf $parent)" }
        if ($one -is [Windows.Forms.Label] -and $one.Text -and $one.Name -ne 'Fino' -and -not $one.AutoSize -and $one.PreferredWidth -gt $one.Width + 2 -and $one.Height -lt 2 * $one.Font.Height) { "no entra el texto de $(& $nameOf $one)" }
        if ($one -isnot [Windows.Forms.ListView] -and $one -isnot [Windows.Forms.UpDownBase]) { Find-LayoutIssues $one }
        # En inglés no puede quedar nada en español.
        if ([Idioma]::English) {
            $texts = @($one.Text; if ($one -is [Windows.Forms.ListView]) { $one.Columns | ForEach-Object { $_.Text }; $one.Groups | ForEach-Object { $_.Header }; $one.Items | ForEach-Object { $_.ToolTipText; $_.SubItems | ForEach-Object { $_.Text } } } elseif ($one -is [Windows.Forms.ComboBox]) { $one.Items })
            foreach ($text in $texts) { $shown = [Idioma]::T([string]$text); if ($shown -match $spanishWords) { "en español: $($shown.Substring(0, [Math]::Min(160, $shown.Length)))" } }
        }
    }
}

Update-GuardSign
if ($captureDir) {
    # Capturas de cada página en tema claro y oscuro, para revisar el diseño.
    [void][IO.Directory]::CreateDirectory($captureDir)
    foreach ($tone in 'claro', 'oscuro') { foreach ($part in 0.12, 0.6) {
        $picture = [Splash]::Preview($appVersion, $tone -eq 'oscuro', $part, 'Buscando aplicaciones instaladas…')
        $picture.Save((Join-Path $captureDir "carga-$tone-$([int]($part * 100)).png"), [Drawing.Imaging.ImageFormat]::Png); $picture.Dispose()
    } }
    $form.StartPosition = 'Manual'
    $form.Location = New-Object Drawing.Point(0, 0)
    $form.Size = New-Object Drawing.Size((S 1180), (S 760))
    $form.WindowState = 'Normal'
    $form.ShowInTaskbar = $false
    $form.Show()
    $settings = Get-Settings
    $App.CacheRows = @(Measure-Catalog @(Get-CacheCatalog $settings) $null)
    $App.Suggestions = @(Get-Suggestions $settings $null)
    $usage = Get-AppUsage $null
    $App.Apps = @($usage.Apps); $App.AppsSince = $usage.Desde
    $App.Startup = @(Get-StartupItems $App.Apps)
    $App.Loaded = $true
    $App.Tune = Get-SystemAnalysis @($App.Startup); $App.Tweaks = @($App.Tune.Ajustes)
    $App.Fixes = @(foreach ($one in @('Falta', 'Juego de ejemplo', '38 FPS la última vez. Lo que más se nota es bajar sombras y resolución, o activar DLSS, FSR o XeSS en el juego.', 'vos'), @('Falta', 'Velocidad de la memoria', 'Tu memoria trabaja a 2133 y puede llegar a 3200. Entrá al BIOS al prender la PC y activá el perfil XMP, EXPO o DOCP.', 'vos'),
        @('Arreglado', 'Grabación de juegos en segundo plano', 'Windows no graba mientras jugás.', 'app'), @('Arreglado', 'Actualizador de ejemplo limitado', 'Trabajaba de fondo sin parar. Ahora cede el paso.', 'app'), @('Bien', 'Modo de juego de Windows', 'Le da prioridad al juego.', 'app')) { [pscustomobject]@{ Estado = $one[0]; Nombre = $one[1]; Detalle = $one[2]; Quien = $one[3] } })
    $App.Limits = @(Get-HiddenLimits @{ Superpuesta = 310MB; Portatil = $true })
    $App.Board = @(foreach ($one in @('Navegador de ejemplo', 'Abierto', 3.4, 812MB, 'explorer.exe'), @('Bloc de ejemplo', 'Abierto', 0, 96MB, 'notepad.exe'), @('Música de ejemplo', 'Fondo', 0.6, 210MB, 'HelpPane.exe'), @('Nube de ejemplo', 'Fondo', 0.2, 130MB, 'System32\mspaint.exe')) {
        $sample = New-Object LiveProgram; $sample.Name = $one[0]; $sample.Title = $one[0]; $sample.Kind = $one[1]; $sample.Cpu = $one[2]; $sample.Memory = [long]$one[3]; $sample.Count = 4; $sample.Mine = $true; $sample.Icon = [ProcessBoard]::IconOf("$env:SystemRoot\$($one[4])"); $sample })
    $App.GameSample = @([pscustomobject]@{ Nombre = 'Juego de ejemplo'; Ruta = 'C:\Ejemplo\juego.exe'; Origen = 'Steam'; Ultima = (Get-Date).AddHours(-5); Minutos = 750; Activo = $true }
                         [pscustomobject]@{ Nombre = 'Carreras de ejemplo'; Ruta = 'C:\Ejemplo\carreras.exe'; Origen = 'Lo reconoció Windows'; Ultima = $null; Minutos = 0; Activo = $false })
    $App.DiagSample = @(@('lenta', '¿Por qué anda lenta?', 'Mirar', 'Programa de ejemplo llevó el procesador al límite', 'En los últimos 7 días, Programa de ejemplo tuvo el procesador al límite 24 min en total, en 9 momentos. Solo cuento mientras estoy abierto.', 'Ver cada momento'),
        @('arranque', 'Arranque', 'Bien', 'Tranquila en 38 s', 'La última vez, Windows quedó tranquilo 38 segundos después de mostrar el escritorio.', 'Ver qué demora'), @('efecto', '¿Sirvieron los cambios?', 'Bien', 'El arranque bajó de 52 a 38 s', 'Comparé los arranques de antes y de después de los 4 cambios. En esos días pudieron cambiar otras cosas, como una actualización de Windows.', 'Ver los cambios'), @('fps', 'FPS antes y después', 'Info', 'Juego de ejemplo: 71 → 84 FPS', 'Juego de ejemplo: 71 FPS sin modo juego y 84 con él.', 'Medir un juego'),
        @('internet', 'Internet', 'Bien', 'Responde en 18 ms, sin perder datos', 'Al módem: 2 ms. Afuera: 18 ms.', 'Probar de nuevo'), @('calor', 'Temperatura', 'Bien', 'Placa de video a 52 °C', 'Windows no está frenando el procesador. Los grados del procesador se ven en Rendimiento, «Ventiladores», instalando su lector.', ''),
        @('video', 'Controlador de video', 'Mirar', 'Tiene 19 meses', 'Placa de ejemplo, versión 30.0. Bajá el nuevo de la página oficial: suele mejorar juegos y arreglar cuelgues.', 'Abrir la página oficial'), @('cuelgues', 'Cuelgues y pantallas azules', 'Mal', '1 pantalla azul', 'Lo más importante de los últimos 30 días: Código 0x116. La placa de video dejó de responder.', 'Ver el detalle'),
        @('bateria', 'Batería', 'Bien', 'Guarda el 88 % de cuando era nueva', 'Tuvo 210 cargas completas. Lo que más la gasta es el brillo y los programas que trabajan de fondo.', 'Ver qué la gasta'),
        @('dispositivos', 'Dispositivos y controladores', 'Mirar', 'Placa de red de ejemplo no anda bien', 'Placa de red de ejemplo: Le falta el controlador: Windows no sabe usarlo.', 'Ver y arreglar'), @('copias', 'Copia de tus carpetas', 'Mirar', 'La última es de hace 12 días', 'Copio solo lo nuevo y lo que cambió. Lo que borres del original queda en la copia.', 'Copiar o cambiar'),
        @('frenos', 'Frenos ocultos', 'Mirar', 'Tu memoria trabaja a 2133 y puede llegar a 3200.', 'Entrá al BIOS al prender la PC y activá el perfil XMP, EXPO o DOCP. Si no aparece, tu placa madre o tu procesador no lo permiten.', 'Ver qué revisé'),
        @('extensiones', 'Extensiones del navegador', 'Info', '6 activas; 2 ven todas las páginas', 'Una extensión que ve todas las páginas también ve lo que escribís en ellas. Quitá las que no uses o no reconozcas, desde el navegador.', 'Ver la lista'), @('instalaciones', 'Qué deja cada instalación', 'Info', '3 programas anotados', 'Cuando instalás un programa anoto qué carpetas y claves aparecen, para encontrar sus restos el día que lo quites. Solo cuento mientras estoy abierto.', 'Ver lo anotado') | ForEach-Object { [pscustomobject]@{ Id = $_[0]; Nombre = $_[1]; Estado = $_[2]; Resultado = $_[3]; Detalle = $_[4]; Boton = $_[5]; Datos = $null } })
    $App.Diagnosis = $App.DiagSample
    $wave = { param($base, $swing, $phase) , [double[]]@(foreach ($i in 0..59) { [Math]::Max(0, $base + $swing * ([Math]::Sin($i / 5.5 + $phase) * 0.6 + [Math]::Sin($i / 2.1 + 2 * $phase) * 0.3)) }) }
    $App.PerfNames = @{ cpu = 'Procesador de ejemplo de 8 núcleos'; gpu = 'Placa de ejemplo'; modulos = 2 }
    $App.PerfSample = @{ Lector = $true; Medido = $true; Refri = @{ Estado = 'Bien'; Grados = 58; Uso = 43; Vueltas = 1480 }
        Ventiladores = @(foreach ($one in @('Procesador', 1480, -1, $true, $true, 'cpu', 0, -1), @('Gabinete 1', 940, -1, $true, $false, 'placa', 1, 45), @('Gabinete 2', 910, -1, $true, $false, 'placa', 2, 45), @('Placa de video 1', 1720, 58, $false, $false, 'video', 0, -1), @('Placa de video 2', 0, 0, $false, $false, 'video', 1, -1)) { $fan = New-Object PcFan; $word = $one[0] -replace ' \d$'; $fan.Name = [Idioma]::T($word) + $one[0].Substring($word.Length); $fan.Rpm = $one[1]; $fan.Percent = $one[2]; $fan.Board = $one[3]; $fan.Cooler = $one[4]; $knob = New-Object FanKnob; $knob.Kind = $one[5]; $knob.Place = $one[6]; $knob.Wanted = $one[7]; $knob.Floor = 30; $fan.Knob = $knob; $fan })
        Red = 'Ethernet'; Nucleos = [double[]](62, 38, 81, 24, 47, 55, 12, 30, 71, 44, 19, 66, 28, 9, 52, 35)
        Series = @{ 'cpu-uso' = & $wave 44 26 0; 'ram-uso' = & $wave 61 5 1; 'gpu-uso' = & $wave 76 22 2; 'disco-uso' = & $wave 18 18 3; 'red-baja' = & $wave 4200000 3600000 4; 'red-sube' = & $wave 700000 500000 5; 'vent-rpm' = & $wave 1650 160 6 }
        Datos = @{ 'cpu-uso' = 43; 'cpu-mhz' = 4310; 'cpu-temp' = 58; 'ram-uso' = 62; 'ram-gb' = 9.9; 'ram-total' = 15.9; 'gpu-uso' = 94; 'gpu-temp' = 71; 'gpu-mhz' = 1890; 'gpu-mem' = 6.3; 'gpu-watts' = 212; 'disco-uso' = 14; 'disco-lee' = 48e6; 'disco-escribe' = 9e6; 'disco-libre' = 128849018880; 'red-baja' = 5200000; 'red-sube' = 640000; 'vent-rpm' = 1720 }
        Programas = @(foreach ($one in @('Juego de ejemplo', 27.4, 5.1, 88, 31), @('Navegador de ejemplo', 8.2, 2.4, 4.1, 6), @('Programa de ejemplo', 3.6, 1.2, 0.9, 2), @('Música de ejemplo', 1.1, 0.4, 0.3, 0.4), @('Nube de ejemplo', 0.6, 0.3, 0.1, 0.2)) { $use = New-Object PerfProgram; $use.Name = $use.Title = $one[0]; $use.Cpu = $one[1]; $use.Memory = $one[2] * 1GB; $use.Gpu = $one[3]; $use.Disk = $one[4] * 1MB; $use }) }
    $App.DiskResult = [DriveUsage]::ScanAsync((Get-DownloadsFolder)).GetAwaiter().GetResult()
    $App.DiskFolder = $App.DiskResult.Folder
    $issues = New-Object Collections.Generic.List[string]
    $shots = @(@{ Nombre = ''; Ancho = (S 1180); Alto = (S 760); Temas = @($false, $true) }, @{ Nombre = 'chica-'; Ancho = $form.MinimumSize.Width; Alto = $form.MinimumSize.Height; Temas = @($true) },
        @{ Nombre = 'media-'; Ancho = (S 960); Alto = (S 1000); Temas = @($false) },
        @{ Nombre = 'grande-'; Ancho = 1920; Alto = 1040; Temas = @($true) })
    foreach ($shot in $shots) {
        # En la ventana chica se prueban además todos los avisos a la vez: es el peor caso.
        $notices = $shot.Nombre -eq 'chica-'
        $form.Size = New-Object Drawing.Size($shot.Ancho, $shot.Alto)
        foreach ($theme in $shot.Temas) {
            Set-Theme $theme
            Fill-DiskList; Fill-TweakList
            if ($UI.TweakList.Items.Count) { $UI.TweakList.Items[0].Selected = $true }
            foreach ($name in @($UI.Nav.Keys)) {
                if ($name -eq 'Asistente') {
                    $App.Assist.Charla.Clear()
                    if ($shot.Nombre) { Set-AssistantState 'SinPermiso' }
                    else {
                        if ($theme) { foreach ($turn in @('vos', '¿Por qué anda lenta mi PC?', ''), @('asistente', "Tu PC está algo cargada: le queda 18 % de memoria libre y 12 programas se abren solos.`n`nLo que más se nota es sacar del arranque lo que no usás todos los días.", 'arranque')) { $App.Assist.Charla.Add([pscustomobject]@{ Quien = $turn[0]; Texto = $turn[1]; Accion = $turn[2]; Fallo = $false }) } }
                        Set-AssistantState 'Listo'
                    }
                }
                $App.Game = if ($theme -and $name -eq 'Juegos') { [pscustomobject]@{ Nombre = 'Juego de ejemplo'; Frenados = 23; Plan = $true; Antes = 14.2; Despues = 3.1; Cerrados = 0; Nucleos = 4; Liberada = 1.2GB } } else { $null }
                Show-Page $name
                if ($name -eq 'Optimizar') { Show-GeminiCard 'Optimizar' 'Gemini revisó el análisis' 'Lo que más la frena son los 12 programas que se abren solos y la grabación de juegos de fondo. Te armé el plan: primero el arranque y después los ajustes de Windows.' @(1) }
                if ($name -eq 'Arranque') { $App.StartupAdvice = @($App.Startup | Where-Object { $_.Encendido -and -not $_.Cuidado } | Select-Object -First 1 | ForEach-Object { $_.Id }); Fill-StartupList; Show-GeminiCard 'Arranque' 'Gemini revisó tu arranque' 'Conviene desactivar Programa de ejemplo: usa 9 segundos de procesador al prender y casi no lo abrís. También Tienda de ejemplo, que podés abrir cuando la necesites. Dejá activados el sonido y la seguridad de Windows, y Nube de ejemplo, que usás todos los días para guardar tus archivos.' @(1) }
                if ($name -eq 'Juegos') { Show-GeminiCard 'Juegos' 'Gemini revisó tu partida de Juego de ejemplo' 'Promediaste 87 FPS, pero en los peores momentos bajaste a 51 con la memoria casi llena. Dormir lo que no usás y apagar la grabación de fondo es lo que más se va a notar.' @(1) }
                if ($name -eq 'Rendimiento') { Select-PerfPart $(if ($shot.Nombre -eq 'media-') { 'ram' } elseif ($shot.Nombre -eq 'grande-') { 'cpu' } elseif ($theme -and -not $shot.Nombre) { 'gpu' } else { 'vent' }); Update-PerfPage $false $false; if ($shot.Nombre -eq 'chica-') { $UI.Pages[$name].AutoScrollPosition = New-Object Drawing.Point(0, 5000) } }
                Set-Status 'Vista previa de captura.'
                if ($notices) {
                    $UI.UpdateTitle.Text = 'Hay una versión nueva: 9.9.9'; $UI.UpdateText.Text = 'Me cierro, la instalo y vuelvo. Windows te pide permiso.'
                    Set-Shown $UI.UpdateBox ($name -in 'Inicio', 'Sugerencias', 'Disco')
                    Set-Shown $UI.AutoBanner $true; Set-Shown $UI.AutoBannerGap $true
                    $App.FirstTune = @{ Plan = @(1..6 | ForEach-Object { @{ Marcado = $true } }) }; Update-TuneBanner
                    $UI.PromoText.Text = 'Aceptaste siempre las sugerencias de «Entornos de Python sin usar». ¿Querés que las maneje solo de ahora en más?'
                    Set-Shown $UI.PromoBanner $true; Set-Shown $UI.PromoGap $true
                    $UI.VDiskDetail.Text = '2 discos, 48,2 GB. Compactarlos le devuelve a Windows lo que Linux ya no usa.'; Set-Shown $UI.VDisk $true; Set-Shown $UI.VDiskGap $true
                }
                $step = 0
                do {
                    [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 120; [Windows.Forms.Application]::DoEvents()
                    $bitmap = New-Object Drawing.Bitmap($form.ClientSize.Width, $form.ClientSize.Height)
                    foreach ($top in @($sidebar, $main)) { $top.DrawToBitmap($bitmap, $top.Bounds) }
                    [SlimScroll]::DrawOver($bitmap, $form, $form.PointToScreen((New-Object Drawing.Point(0, 0))))
                    $file = '{0}{1}-{2}{3}.png' -f $shot.Nombre, $(if ($theme) { 'oscuro' } else { 'claro' }), $name, $(if ($step) { "-$($step + 1)" } else { '' })
                    $bitmap.Save((Join-Path $captureDir $file), [Drawing.Imaging.ImageFormat]::Png)
                    $bitmap.Dispose()
                    if (-not $step) { foreach ($issue in @(Find-LayoutIssues $form)) { $issues.Add("$($shot.Nombre)$name · $issue") } }
                    $step++
                    $more = $false
                    if ($name -eq 'Ajustes') {
                        $next = $step * ($UI.SettingsScroll.ClientSize.Height - (S 40))
                        $more = $next -lt $UI.SettingsScroll.VerticalScroll.Maximum -and $step -lt 8
                        $UI.SettingsScroll.AutoScrollPosition = New-Object Drawing.Point(0, $(if ($more) { $next } else { 0 }))
                    }
                } while ($more)
            }
        }
    }
    # Agrandar y achicar la ventana: ninguna página puede quedar encimada ni cortada en el camino.
    if ((Get-ArgValue '--parte') -ne 'zoom') { foreach ($size in @(1180, 760), @(960, 700), @(800, 600), @(640, 520), @(700, 900), @(1020, 640), @(1400, 860), @(640, 900), @(1180, 760)) {
        $form.Size = New-Object Drawing.Size((S $size[0]), (S $size[1]))
        foreach ($name in @($UI.Nav.Keys)) {
            Show-Page $name
            foreach ($turn in 1..3) { [Windows.Forms.Application]::DoEvents() }
            foreach ($issue in @(Find-LayoutIssues $form | Where-Object { $_ -notlike 'en español:*' })) { $issues.Add("$($size[0])x$($size[1])-$name · $issue") }
        }
        # Con la página abierta, un tironcito para cada lado.
        foreach ($step in 60, -120, 60) { $form.Width += S $step; [Windows.Forms.Application]::DoEvents() }
    } }
    # Agrandada en vivo tiene que quedar como armada de entrada con ese tamaño, y al volver, igual que antes.
    $measure = { param($parent, $path) foreach ($one in $parent.Controls) { if ($one -isnot [SlimScroll] -and $one.Visible) { "$path/$($one.GetType().Name)$($parent.Controls.IndexOf($one)) $($one.Bounds)"; if ($one -is [Windows.Forms.Panel]) { & $measure $one "$path/$($parent.Controls.IndexOf($one))" } } } }
    $form.Size = New-Object Drawing.Size((S 1180), (S 760)); $start = @{}
    foreach ($name in @($UI.Nav.Keys)) { Show-Page $name; foreach ($turn in 1..3) { [Windows.Forms.Application]::DoEvents() }; $start[$name] = @(& $measure $UI.Pages[$name] $name) }
    foreach ($step in 1.1, 1.25, 1.05, 1.45, 1.0) {
        $clock = [Diagnostics.Stopwatch]::StartNew(); Set-UiZoom $step; $took = $clock.ElapsedMilliseconds
        Write-Output "zoom $step en $took ms" | Out-File (Join-Path $captureDir 'zoom.txt') -Append -Encoding utf8
        foreach ($size in @(1180, 760), @(1900, 1030), @(640, 520)) {
            if ($size[0] -eq 640 -and $step -gt 1) { continue }
            $form.Size = New-Object Drawing.Size([int]($size[0] * $App.ScreenScale), [int]($size[1] * $App.ScreenScale))
            foreach ($name in @($UI.Nav.Keys)) {
                Show-Page $name; foreach ($turn in 1..3) { [Windows.Forms.Application]::DoEvents() }
                foreach ($issue in @(Find-LayoutIssues $form | Where-Object { $_ -notlike 'en español:*' })) { $issues.Add("zoom $step $($size[0])-$name · $issue") }
                if ($step -in 1.1, 1.45 -and $size[0] -ne 640) {
                    $picture = New-Object Drawing.Bitmap($form.ClientSize.Width, $form.ClientSize.Height)
                    foreach ($top in @($sidebar, $main)) { $top.DrawToBitmap($picture, $top.Bounds) }
                    $picture.Save((Join-Path $captureDir "zoom$step-$($size[0])-$name.png"), [Drawing.Imaging.ImageFormat]::Png); $picture.Dispose()
                }
            }
        }
    }
    $form.Size = New-Object Drawing.Size((S 1180), (S 760))
    foreach ($name in @($UI.Nav.Keys)) {
        Show-Page $name; foreach ($turn in 1..3) { [Windows.Forms.Application]::DoEvents() }
        foreach ($gap in @(Compare-Object $start[$name] @(& $measure $UI.Pages[$name] $name) | Select-Object -First 12)) { $issues.Add("al volver, $name · $($gap.SideIndicator) $($gap.InputObject)") }
    }
    # Lo mismo por el camino de siempre: agrandar la ventana y elegir otra letra.
    foreach ($try in @('Mediana', 1920, 1040, 1.3), @('Grande', 1180, 760, 1.25), @('Pequena', 1180, 760, 1.0), @('Mediana', 640, 520, 1.0)) {
        Update-Setting 'Letra' $try[0]; $form.Size = New-Object Drawing.Size([int]($try[1] * $App.ScreenScale), [int]($try[2] * $App.ScreenScale)); $UI.ZoomTimer.Start()
        foreach ($turn in 1..15) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 30 }
        "$($try -join ' ') -> $($App.Zoom)" | Out-File (Join-Path $captureDir 'zoom.txt') -Append -Encoding utf8
    }
    Set-UiZoom 1.0; $form.Size = New-Object Drawing.Size((S 1180), (S 760))
    if ((Get-ArgValue '--parte') -eq 'zoom') { [IO.File]::WriteAllLines((Join-Path $captureDir 'problemas.txt'), @($issues | Select-Object -Unique)); $App.Exiting = $true; $form.Close(); $UI.Tray.Dispose(); return }
    # Los diálogos de desinstalar, con un programa inventado: se abren, se guarda la imagen y se cierran solos.
    $sample = [pscustomobject]@{ Id = 'HKCU\x'; Tipo = 'Programa'; Nombre = 'Programa de ejemplo'; Corto = 'Programa de ejemplo'; Componente = $false; Carpeta = 'C:\Ejemplo'; EnUso = $false }
    $sampleLeft = @(@('Carpeta', "$localAppData\Programs\Programa de ejemplo", '', $true, 'Era su carpeta de instalación', 184549376L), @('Servicio', 'EjemploActualizador', '', $true, 'Servicio de un programa que ya no está', 0L),
        @('Clave', 'HKCU\SOFTWARE\Ejemplo', '', $true, 'Configuración con su nombre', 0L), @('Carpeta', "$roamingAppData\Ejemplo", '', $false, 'Carpeta de su empresa (Ejemplo); no encontré otra app instalada de ella', 5242880L)) |
        ForEach-Object { [pscustomobject]@{ Tipo = $_[0]; Ruta = $_[1]; Valor = $_[2]; Seguro = $_[3]; Motivo = $_[4]; Admin = $false; Bytes = $_[5]; Destino = '' } }
    $App.Shot = @{ Nombre = ''; Problemas = $issues }
    $shooter = New-Object Windows.Forms.Timer
    $shooter.Interval = 500
    $shooter.Add_Tick({
        $open = @([Windows.Forms.Application]::OpenForms | Where-Object { $_ -ne $form -and $_.Modal }) | Select-Object -Last 1
        if (-not $open) { return }
        $picture = New-Object Drawing.Bitmap($open.Width, $open.Height)
        $open.DrawToBitmap($picture, (New-Object Drawing.Rectangle(0, 0, $open.Width, $open.Height))); [SlimScroll]::DrawOver($picture, $open, $open.Location)
        $picture.Save((Join-Path $captureDir "$($App.Shot.Nombre).png"), [Drawing.Imaging.ImageFormat]::Png); $picture.Dispose()
        foreach ($issue in @(Find-LayoutIssues $open)) { $App.Shot.Problemas.Add("$($App.Shot.Nombre) · $issue") }
        $open.DialogResult = 'Cancel'
    })
    $shooter.Start()
    foreach ($theme in $true, $false) {
        Set-Theme $theme
        $tone = if ($theme) { 'oscuro' } else { 'claro' }
        $App.Shot.Nombre = "dialogo-$tone-puntaje"; Show-Score
        $App.Shot.Nombre = "dialogo-$tone-buscar"; Show-Search 'mem'
        $App.Shot.Nombre = "dialogo-$tone-buscar-todo"; Show-Search
        $App.Shot.Nombre = "dialogo-$tone-calor"; Show-HeatHistory ([pscustomobject]@{ Subio = 9; Desde = [DateTime]'2026-05-02'; Meses = @(foreach ($m in 0..5) { [pscustomobject]@{ Mes = ([DateTime]'2026-10-01').AddMonths(-$m); Dias = 12 - $m; Grados = 77 - 2 * $m; Max = 83 - 2 * $m } }) })
        $App.Shot.Nombre = "dialogo-$tone-forzar"; [void](Confirm-ForcedRemoval $sample)
        $App.Shot.Nombre = "dialogo-$tone-oferta"
        [void](Show-Dialog 'No se desinstaló' "$($sample.Corto) sigue en la lista de programas, así que no toqué nada. Si su desinstalador todavía está trabajando, esperá a que termine y tocá «Ya terminó»." 'Ya terminó' 'Dejarla' $false (New-ForceOffer $sample))
        $App.Shot.Nombre = "dialogo-$tone-restos"; [void](Show-Leftovers $sample $sampleLeft 'Forzada')
        # Los de la 2.6.0, con datos de ejemplo.
        $App.Health = [pscustomobject]@{ Discos = @(
            [pscustomobject]@{ Nombre = 'SSD de ejemplo 1 TB'; Letras = @('C:'); Tipo = 'SSD'; Bytes = 1000204886016L; Estado = 'Bien'; Notas = @(); Desgaste = 4; Temperatura = 38 },
            [pscustomobject]@{ Nombre = 'Disco rígido de ejemplo'; Letras = @('D:', 'E:'); Tipo = 'Disco rígido'; Bytes = 500107862016L; Estado = 'Atención'; Notas = @('3 errores de lectura sin corregir'); Desgaste = $null; Temperatura = $null }); Empeoraron = @() }
        $App.Shot.Nombre = "dialogo-$tone-salud"; Show-DiskHealth
        $App.WinSpace = @(foreach ($part in $windowsSpaceParts.Keys) { [pscustomobject]@{ Parte = $part; Nombre = $windowsSpaceParts[$part][0]; Texto = $windowsSpaceParts[$part][1]; Bytes = $(if ($part -eq 'hibernacion') { 6442450944L } else { $null }); Desde = (Get-Date).AddDays(-20) } })
        $App.Shot.Nombre = "dialogo-$tone-espacio"; Show-WindowsSpace
        $deep = { param($id, $name, $text, $bytes, $on) [pscustomobject]@{ Id = $id; Nombre = $name; Texto = $text; Bytes = [long]$bytes; Marcado = $on; Elementos = @(); SinMedir = -not $bytes } }
        $App.Shot.Nombre = "dialogo-$tone-a-fondo"
        Show-DeepClean @((& $deep 'programas' 'Cachés de programas' 'Navegador de ejemplo, Música de ejemplo, Tienda de ejemplo, NVIDIA · sombreadores y más. Se vuelven a crear solas.' 2.4GB $true), (& $deep 'temporales' 'Archivos temporales' 'Lo que los programas dejaron y nadie tocó en días.' 860MB $true), (& $deep 'todo|go' 'Go · compilaciones' 'No perdés nada: la próxima compilación tarda más, porque se arma de nuevo.' 11.2GB $true),
            (& $deep 'windows|descargas' $windowsParts.descargas[0] $windowsParts.descargas[1] 1.3GB $true), (& $deep 'windows|controladores' $windowsParts.controladores[0] $windowsParts.controladores[1] 2.9GB $false), (& $deep 'windows|componentes' $windowsParts.componentes[0] $windowsParts.componentes[1] 0 $true),
            (& $deep 'espacio|anterior' $windowsSpaceParts.anterior[0] $windowsSpaceParts.anterior[1] 0 $false), (& $deep 'papelera' 'Papelera' 'Lo que borraste y todavía se puede recuperar. Después de esto, no.' 640MB $false), (& $deep 'abiertas' 'Está abierto y lo salto' 'Chat de ejemplo. Cerralos antes si querés que los limpie también.' 410MB $false))
        $App.Shot.Nombre = "dialogo-$tone-quees"; Show-PathExplanation "$localAppData\NVIDIA\DXCache"
        $App.Shot.Nombre = "dialogo-$tone-registro"; Show-CleanupLog
        # Los de la 2.7.0.
        $App.AIMovable = @([pscustomobject]@{ Nombre = 'Modelos de ComfyUI (Ejemplo)'; Ruta = 'C:\Ejemplo\ComfyUI\models'; Bytes = 91268055040L }, [pscustomobject]@{ Nombre = 'Hugging Face'; Ruta = 'C:\Ejemplo\.cache\huggingface\hub'; Bytes = 12884901888L })
        $App.Shot.Nombre = "dialogo-$tone-carpetas-ia"; Show-AIFolders
        $App.Shot.Nombre = "dialogo-$tone-reinstalar"
        Show-Reinstall @([pscustomobject]@{ Programa = 'Programa de ejemplo'; Nombre = 'Programa de ejemplo'; Id = 'Ejemplo.Programa'; Version = '3.0.24'; Exacta = $true }, [pscustomobject]@{ Programa = 'Programa de ejemplo'; Nombre = 'Programa de ejemplo (Nightly)'; Id = 'Ejemplo.Programa.Nightly'; Version = '4.0.0'; Exacta = $false })
        $App.Shot.Nombre = "dialogo-$tone-asistente"; Show-AssistantDataDialog "PC: Windows 11 25H2, 16 GB de memoria (9 GB libres).`nDisco C:: 120 GB libres de 466 GB.`nLimpieza: 4,2 GB en cachés y temporales."
        $App.Shot.Nombre = "dialogo-$tone-asistente-aviso"; Show-AssistantTerms
        $App.Shot.Nombre = "dialogo-$tone-asistente-plan"
        Show-AssistantPlan @(
            [pscustomobject]@{ Tipo = 'Cache'; Grupo = 'Limpieza'; Nombre = 'Navegador de ejemplo'; Nota = 'Está abierta: si no la cerrás antes, la salto.'; Bytes = 2147483648L; Admin = $false }
            [pscustomobject]@{ Tipo = 'Sugerencia'; Grupo = 'A la cuarentena'; Nombre = 'Instalador viejo de ejemplo.exe'; Nota = 'Ya está instalado.'; Bytes = 734003200L; Admin = $false }
            [pscustomobject]@{ Tipo = 'Arranque'; Grupo = 'Arranque'; Nombre = 'Que Programa de ejemplo no se abra solo'; Nota = 'Sigue instalado: lo abrís cuando lo necesites.'; Bytes = 0L; Admin = $false }
            [pscustomobject]@{ Tipo = 'Ajuste'; Grupo = 'Juegos'; Nombre = 'Grabación de juegos de fondo'; Nota = 'No vas a poder grabar lo que ya pasó con la Barra de juegos.'; Bytes = 0L; Admin = $true }
            [pscustomobject]@{ Tipo = 'Modo'; Grupo = 'Juegos'; Nombre = 'Activar el modo juego'; Nota = 'Al abrir un juego, lo demás trabaja al mínimo. Activa también el piloto automático, que limpia lo seguro.'; Bytes = 0L; Admin = $false })
        # Los de Optimizar, con datos de ejemplo.
        $App.Shot.Nombre = "dialogo-$tone-memoria"
        Show-MemoryDialog ([pscustomobject]@{ Total = 17179869184L; Libre = 9663676416L; Sistema = 1181116006L; Tuyos = 3006477107L; Programas = @([pscustomobject]@{ Proceso = 'ejemplo'; Nombre = 'Programa de ejemplo'; Procesos = 14; Bytes = 1932735283L; Icono = (Get-ProgramIcon @("$env:SystemRoot\explorer.exe")) }, [pscustomobject]@{ Proceso = 'svchost'; Nombre = 'Servicios de Windows'; Procesos = 68; Bytes = 384827392L; Icono = [ProcessBoard]::ServiceIcon }) })
        $App.Shot.Nombre = "dialogo-$tone-arreglos"; Show-GameFixes
        $App.Shot.Nombre = "dialogo-$tone-juegos-solo"; Switch-FpsAuto
        $App.Shot.Nombre = "dialogo-$tone-procesos"
        $sampleProcess = { param($name, $kind, $state, $why, $cpu, $bytes, $file) [pscustomobject]@{ Proceso = $name; Nombre = $name; Clase = $kind; Estado = $state; Decision = $(if ($why) { [pscustomobject]@{ Dormir = $state -eq 'Dormido'; Puntaje = 80; Motivo = $why } }); Cpu = $cpu; Bytes = [long]$bytes; Disco = 40960.0 * $cpu; Placa = $cpu / 2; Procesos = 3; Icono = [ProcessBoard]::IconOf("$env:SystemRoot\$file") } }
        Show-ProcessDialog @((& $sampleProcess 'Navegador de ejemplo' 'Abierto' 'En uso' 'Navegador sin ventana a la vista' 3.4 812MB 'explorer.exe'), (& $sampleProcess 'Bloc de ejemplo' 'Abierto' 'Dormido' 'Sin ventana a la vista' 0 96MB 'notepad.exe'), (& $sampleProcess 'Actualizador de ejemplo' 'Fondo' 'Dormido' 'Busca versiones o informa fallas' 0.1 48MB 'regedit.exe'),
            (& $sampleProcess 'Música de ejemplo' 'Fondo' 'Lo dejo trabajar' '' 0.6 210MB 'HelpPane.exe'), (& $sampleProcess 'Servicios de Windows' 'Windows' 'Lo necesita Windows' '' 0.4 260MB 'System32\svchost.exe')) @{ Cpu = 4.5; Disco = 90000; Libre = 9663676416L; WindowsCpu = 0.4; WindowsBytes = 1181116006L; TuyosCpu = 4.1; TuyosBytes = 3006477107L }
        $App.Shot.Nombre = "dialogo-$tone-discos"
        Select-DrivesToOptimize @(foreach ($d in @('C', 'Windows', 'SSD', 500GB, 210GB, 3, 0, 0), @('D', 'Datos', 'Disco rígido', 931GB, 402GB, 52, 14, 0), @('E', 'Copias', 'Disco rígido', 465GB, 120GB, 9, 2, 1)) {
            $one = [pscustomobject]@{ Letra = $d[0]; Nombre = $d[1]; Tipo = $d[2]; Bytes = [long]$d[3]; Libre = [long]$d[4]; Ultima = (Get-Date).AddDays(-$d[5]); Fragmentado = $d[6]; Salud = $d[7]; Consejo = ''; Texto = '' }
            $one.Consejo, $one.Texto = Get-DriveAdvice $one; $one })
        # De «Seguridad» y «Analizar mi PC».
        $edition = @{ Version = '25H2'; Producto = 'Windows 11'; Home = $true; Insider = $false }
        $App.Shot.Nombre = "dialogo-$tone-seguridad"
        Show-SecurityDialog @{ Modos = @{ actualizaciones = 'seguridad'; defender = 'encendido'; nucleo = 'encendido' }; Candado = $true; OtroAntivirus = $false; Edicion = $edition; Cambiado = $true; ServicioApagado = $true }
        $App.Shot.Nombre = "dialogo-$tone-candado"; Show-TamperHelp
        $plan = @(Get-TweakCatalog @{ Compilacion = 26200; Portatil = $false; Hibernacion = $false; SistemaEn = 'SSD'; HaySsd = $true; Planes = @{} } | Where-Object { $_.Id -in 'grabacion', 'widgets', 'edge', 'entrega', 'compatibilidad', 'servicios', 'telemetria', 'actividad' } | ForEach-Object {
            [pscustomobject]@{ Tipo = 'Ajuste'; Id = $_.Id; Grupo = $_.Grupo; Nombre = $_.Nombre; Costo = $_.Costo; Marcado = $_.Id -ne 'actividad' } })
        $App.Shot.Nombre = "dialogo-$tone-analisis"
        Show-SystemAnalysis ([pscustomobject]@{ Hechos = @{ Windows = 'Windows 11 25H2'; Ram = 8589934592L; Nucleos = 4; Disco = 'SSD'; DiscoLibre = 12 }; Carga = @{ Nivel = 2; Nombre = 'muy cargada'; Motivos = @('tiene la memoria justa', 'le queda 12 % de memoria libre', '16 programas se abren solos') }
            Plan = $plan; Consejos = @('Reiniciá la compu: hace 12 días que no se apaga del todo.', 'Liberá espacio desde Limpieza: con el disco lleno, Windows se arrastra.'); ConIA = $false; Instalada = $true })
        # Las dos vistas de Optimizar, con mejoras de ejemplo para la fácil.
        $real = $App.Tune
        $App.Tune = [pscustomobject]@{ Plan = @($App.Tweaks | Where-Object { $_.Estado -ne 'Bien' } | Select-Object -First 6 | ForEach-Object { [pscustomobject]@{ Tipo = 'Ajuste'; Id = $_.Id; Grupo = $_.Grupo; Nombre = $_.Nombre; Costo = $_.Costo; Marcado = $_.Id -ne 'uac' } }); Puntaje = 72; Carga = $real.Carga }
        $App.Programs = @(@('a', 'Programa viejo de ejemplo', 'Arranque', 212MB, 'SinUso'), @('b', 'Actualizador de ejemplo', 'Servicio, Tarea', 48MB, 'Programa') | ForEach-Object { [pscustomobject]@{ Id = $_[0]; Nombre = $_[1]; Como = $_[2]; Bytes = [long]$_[3]; Grupo = $_[4]; Costo = 'Sigue instalado: lo abrís vos cuando lo necesites.'; Andando = $true; Admin = $false; Piezas = @(); Icono = [ProcessBoard]::IconOf("$env:SystemRoot\regedit.exe") } })
        Show-Page 'Optimizar'
        foreach ($view in 'Facil', 'Todo') {
            Set-TweakView $view
            if ($view -eq 'Facil') { foreach ($row in $UI.TweakList.Items) { if ($row.Tag.Proceso -eq 'a') { $row.Selected = $true; $row.EnsureVisible() } }; if ($UI.TweakList.Items.Count) { $UI.TweakList.Items[$UI.TweakList.Items.Count - 1].EnsureVisible() } }
            foreach ($size in @(@('', (S 1180), (S 760)), @('chica-', $form.MinimumSize.Width, $form.MinimumSize.Height))) {
                $form.Size = New-Object Drawing.Size($size[1], $size[2])
                [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 120; [Windows.Forms.Application]::DoEvents()
                $picture = New-Object Drawing.Bitmap($form.ClientSize.Width, $form.ClientSize.Height)
                foreach ($top in @($sidebar, $main)) { $top.DrawToBitmap($picture, $top.Bounds) }; [SlimScroll]::DrawOver($picture, $form, $form.PointToScreen((New-Object Drawing.Point(0, 0))))
                $picture.Save((Join-Path $captureDir "$($size[0])$tone-Optimizar-$($view.ToLower()).png"), [Drawing.Imaging.ImageFormat]::Png); $picture.Dispose()
                foreach ($issue in @(Find-LayoutIssues $form)) { $issues.Add("$($size[0])Optimizar-$view · $issue") }
            }
        }
        $App.Tune = $real
        foreach ($row in $UI.TweakList.Items) { $row.Checked = $row.Tag.Estado -ne 'Bien' }
        $App.Shot.Nombre = "dialogo-$tone-ajustes"; Invoke-SelectedTweaks
        $App.Shot.Nombre = "dialogo-$tone-deshacer"; [void](Select-TweaksToUndo @($App.Tweaks | Select-Object -First 4 | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Nombre = $_.Nombre; Que = $_.Que; Desde = (Get-Date).AddDays(-2).ToString('o') } }) @())
        # Los de Diagnóstico y el perfil de un juego.
        $now = Get-Date
        $App.Shot.Nombre = "dialogo-$tone-picos"; Show-Spikes @([pscustomobject]@{ Desde = $now.AddHours(-3); Segundos = 190; Que = 'Procesador'; Nombre = 'Programa de ejemplo'; Valor = 98 }, [pscustomobject]@{ Desde = $now.AddDays(-1); Segundos = 40; Que = 'Disco'; Nombre = 'Tareas de Windows'; Valor = 100 }, [pscustomobject]@{ Desde = $now.AddDays(-2); Segundos = 240; Que = 'Calor'; Nombre = 'Placa de video'; Valor = 89 })
        $App.Shot.Nombre = "dialogo-$tone-arranque"; Show-StartupReport ([pscustomobject]@{ Fecha = $now.AddHours(-5); Segundos = 38; Programas = @([pscustomobject]@{ Nombre = 'Programa de ejemplo'; Cpu = 12.4; Leido = 412MB; A = 6 }, [pscustomobject]@{ Nombre = 'Actualizador de ejemplo'; Cpu = 3.1; Leido = 38MB; A = 11 }) })
        $App.Shot.Nombre = "dialogo-$tone-cuelgues"; Show-Crashes @([pscustomobject]@{ Tipo = 'Pantalla azul'; Nombre = 'Código 0x116'; Veces = 1; Hora = $now.AddDays(-4); Texto = Get-StopReason 0x116 }, [pscustomobject]@{ Tipo = 'Se cerró'; Nombre = 'Juego de ejemplo'; Veces = 5; Hora = $now.AddDays(-1); Texto = 'Se cerró por un error en el controlador de video.' })
        $App.Shot.Nombre = "dialogo-$tone-internet"
        Show-InternetReport ([pscustomobject]@{ Modem = @{ Sent = 15; Lost = 0; Average = 2 }; Afuera = @{ Sent = 30; Lost = 0; Average = 18 }; Dns = @([pscustomobject]@{ Nombre = 'El tuyo'; Ms = 41 }, [pscustomobject]@{ Nombre = 'Cloudflare'; Ms = 16 }); Consejo = 'Cloudflare (1.1.1.1) responde 25 ms antes que el tuyo: las páginas empezarían a abrir un poco antes.'
            Cortes = @([pscustomobject]@{ Hora = $now.AddDays(-2) }); Uso = @([pscustomobject]@{ Nombre = 'navegador'; Baja = 2GB; Sube = 120MB; Total = 2GB + 120MB }, [pscustomobject]@{ Nombre = 'Windows'; Baja = 340MB; Sube = 22MB; Total = 362MB }) })
        $App.Shot.Nombre = "dialogo-$tone-fps"; $App.Game = $null; Start-FpsTest @(@{ Nombre = 'Juego de ejemplo'; Fecha = $now.AddDays(-1).ToString('o'); Sin = 71; Con = 84; SinBajo = 42; ConBajo = 58 })
        $App.Shot.Nombre = "dialogo-$tone-volver"; Show-RestoreDialog @([pscustomobject]@{ Tipo = 'Ajuste de Windows'; Nombre = 'Widgets'; Fecha = $now.AddDays(-3).ToString('o') }, [pscustomobject]@{ Tipo = 'Proceso quitado'; Nombre = 'Actualizador de ejemplo'; Fecha = $now.AddDays(-1).ToString('o') }, [pscustomobject]@{ Tipo = 'Trabajo automático'; Nombre = 'Modo juego'; Fecha = $null })
        $App.Shot.Nombre = "dialogo-$tone-windows"; Show-WindowsDrift ([pscustomobject]@{ Fecha = $now.AddDays(-1); Ajustes = @(Get-TweakCatalog @{ Compilacion = 26200; Portatil = $false; Hibernacion = $false; SistemaEn = 'SSD'; HaySsd = $true; Planes = @{} } | Where-Object { $_.Id -in 'widgets', 'edge' } | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Nombre = $_.Nombre; Ahora = $_.Mal; Que = $_.Que; Admin = $true } }) })
        $App.Shot.Nombre = "dialogo-$tone-fuga"; Show-Leaks @([pscustomobject]@{ Nombre = 'Programa de ejemplo'; Proceso = 'ejemplo'; Ruta = 'C:\Ejemplo\ejemplo.exe'; Antes = 900MB; Ahora = 3.4GB; Horas = 7; Cerrable = $true })
        $App.Shot.Nombre = "dialogo-$tone-frenos"; Show-HiddenLimits @(Get-HiddenLimits @{ Modulos = @(@{ Bytes = 16GB; Tipo = 26; Nominal = 3200; Ahora = 2133; Pieza = ''; Lugar = '' }); Ranuras = 2; Portatil = $false; Hilos = 12; Opciones = ''; Visible = 16GB; Pantallas = @(@{ Now = 60; Max = 144 }) })
        $App.Shot.Nombre = "dialogo-$tone-mejorar"; Show-UpgradeAdvice @(Get-UpgradeAdvice @{ Disco = 'Disco rígido'; DiscoLibre = 34; Ram = 8; Modulos = 1; Ranuras = 2; Memoria = 81; PicosMemoria = 900; PicosProcesador = 60; Juega = $true; Fps = 0; Juego = ''; Placa = 'Placa de ejemplo'; PuntosPlaca = 8000; Procesador = 'Procesador de ejemplo'; PuntosProcesador = 9000; Portatil = $false })
        $App.Shot.Nombre = "dialogo-$tone-compartir"; Show-ShareDialog @([pscustomobject]@{ Numero = '48,2 GB'; Texto = 'liberados en el disco' }, [pscustomobject]@{ Numero = '19 s'; Texto = 'menos para terminar de prender' }, [pscustomobject]@{ Numero = '+8 FPS'; Texto = 'en Juego de ejemplo' })
        $App.Shot.Nombre = "dialogo-$tone-apps-windows"; Show-BundledDialog @($bundledApps | Select-Object -First 9 | ForEach-Object { [pscustomobject]@{ Paquete = $_[0]; Nombre = $_[1]; Que = $_[2]; Instalada = $_[1] -ne 'Mapas' } })
        $App.Shot.Nombre = "dialogo-$tone-ping"; Show-RegionReport ([pscustomobject]@{ Uso = [pscustomobject]@{ PorSegundo = 3.1MB; Programas = @('Programa de ejemplo') }; Regiones = @(for ($i = 0; $i -lt 8; $i++) { $ms = @(38, 152, 201, 178, 224, 231, 296, -1)[$i]; [pscustomobject]@{ Region = $pingRegions[$i][0]; Ms = $ms; Estado = Get-PingWord $ms } }) })
        $App.Shot.Nombre = "dialogo-$tone-corre"
        $samplePc = @{ Procesador = 'Intel Core i5-9400F'; PuntosProcesador = 9600; Placa = 'NVIDIA GeForce GTX 1650'; PuntosPlaca = 7800; Ram = 16; Libre = 220GB; Windows = 26200 }
        $sampleRows = @(Compare-Requirements $samplePc @{ Procesador = 'Intel Core i5-8400 or AMD Ryzen 3 3300X'; Placa = 'NVIDIA GeForce GTX 1060 3 GB'; Memoria = '12 GB RAM'; Disco = '60 GB'; Windows = 'Windows 10' } @{ Procesador = 'Intel Core i7-8700K'; Placa = 'NVIDIA GeForce GTX 1070'; Memoria = '16 GB RAM'; Disco = '60 GB'; Windows = 'Windows 10/11' })
        Show-GameCheck ([pscustomobject]@{ Nombre = 'Juego de ejemplo'; Filas = $sampleRows; Veredicto = Get-GameVerdict $sampleRows $true })
        $App.Shot.Nombre = "dialogo-$tone-dispositivos"; Show-Devices @(Get-DeviceProblems @([pscustomobject]@{ Name = 'Placa de red de ejemplo'; DeviceID = 'PCI\VEN_10EC&DEV_1'; ConfigManagerErrorCode = 28 }, [pscustomobject]@{ Name = 'Pantalla virtual de ejemplo'; DeviceID = 'ROOT\DISPLAY\0'; ConfigManagerErrorCode = 28 }) 'ASUS')
        $App.Shot.Nombre = "dialogo-$tone-copias"; Show-CopyDialog @{ Carpetas = @('C:\Users\Ejemplo\Documentos', 'C:\Users\Ejemplo\Fotos'); Unidad = 'E:\'; Serie = 'X'; Cada = 15; Ultima = $null; Aviso = $null } @([pscustomobject]@{ Unidad = 'E:\'; Nombre = 'Disco externo'; Serie = 'X'; Libre = 480GB })
        $App.Shot.Nombre = "dialogo-$tone-extensiones"; Show-Extensions @((ConvertTo-ExtensionInfo 'Chrome' 'Bloqueador de ejemplo' '1.4' $true @('<all_urls>', 'webRequest') 'Default'), (ConvertTo-ExtensionInfo 'Edge' 'Notas de ejemplo' '2.0' $true @('bookmarks') 'Default'), (ConvertTo-ExtensionInfo 'Firefox' 'Traductor de ejemplo' '3.1' $false @() 'x'))
        $App.Shot.Nombre = "dialogo-$tone-instalaciones"; Show-InstallNotes @([pscustomobject]@{ Nombre = 'Programa de ejemplo'; Fecha = $now.AddDays(-2); Varios = $false; Lugares = @('C:\Program Files\Ejemplo', 'C:\ProgramData\Ejemplo', 'HKCU\SOFTWARE\Ejemplo') }, [pscustomobject]@{ Nombre = 'Otro de ejemplo'; Fecha = $now.AddDays(-5); Varios = $true; Lugares = @() })
        $App.Shot.Nombre = "dialogo-$tone-grandes"; Show-BigFiles @([pscustomobject]@{ Ruta = 'D:\Videos\Grabación de ejemplo.mkv'; Bytes = 48GB; Usado = $now.AddDays(-500); Viejo = $true }, [pscustomobject]@{ Ruta = 'E:\Juegos\Ejemplo\datos.pak'; Bytes = 31GB; Usado = $now.AddDays(-3); Viejo = $false }) @('E:')
        $App.Shot.Nombre = "dialogo-$tone-panel"; Show-PanelDialog
        foreach ($mode in '', 'cpu-0=p80;placa-1=p45;placa-2=p52;video-0=juego;video-1=auto') { $App.FanSample = @{ VentTodos = 'p60'; VentUno = $mode; RefriLiquida = $true; ModoJuego = -not $mode }; $App.FanKeys = @(foreach ($fan in $App.PerfSample.Ventiladores) { [pscustomobject]@{ Llave = $fan.Knob.Key; Nombre = $fan.Name } }); $App.Shot.Nombre = "dialogo-$tone-vent-velocidad$(if ($mode) { '-uno' })"; Show-FanSpeed }; $App.FanSample = $null
        for ($i = 0; $i -lt $fanSteps.Count; $i++) { $App.Shot.Nombre = "dialogo-$tone-ventiladores-$($i + 1)"; Show-FanGuide $i }
        $App.Shot.Nombre = "dialogo-$tone-perfil"; Show-GameProfileDialog $App.GameSample[0] @{ Cerrar = @('a'); Dejar = @('b'); Plan = $true } @([pscustomobject]@{ Proceso = 'a'; Nombre = 'Navegador de ejemplo' }, [pscustomobject]@{ Proceso = 'b'; Nombre = 'Grabador de ejemplo' }, [pscustomobject]@{ Proceso = 'c'; Nombre = 'Editor de ejemplo' }) 2
        $App.Shot.Nombre = "dialogo-$tone-quitados"; Show-HiddenGamesDialog $App.GameSample
        $App.Shot.Nombre = "dialogo-$tone-historial"
        $sampleGame = { param($name, $minutes, $fps, $state, $text) [pscustomobject]@{ Nombre = $name; Minutos = $minutes; Partidas = 14; Fps = $fps; Bajo = $fps - 25; Grados = 71; Tendencia = [pscustomobject]@{ Veredicto = $state }; Texto = $text; Modo = [pscustomobject]@{ Medido = $fps -lt 100; Sin = 64; Con = 72; Gana = 12; Texto = (Get-FpsNote 'ejemplo' @{ Motivos = @{ ejemplo = @{ Motivo = 'Saliste del juego mientras medía. Probá de nuevo sin cambiar de ventana.' } } } @{} $false).Texto } } }
        Show-GameHistory @((& $sampleGame 'Juego de ejemplo' 760 72 'Peor' 'de 90 bajó a 72 FPS'), (& $sampleGame 'Otro juego de ejemplo' 95 140 'Igual' 'anda como siempre'))
        $App.Shot.Nombre = "dialogo-$tone-semana"
        Show-WeekReport ([pscustomobject]@{ Dias = 7; Veces = 2840; Fondo = 8.4; Ocupada = 52; Liberada = 14GB; Duermen = 31; Cerrados = 2; Compara = $true; FondoAntes = 11.7; OcupadaAntes = 61; Programas = @(@('Navegador de ejemplo', 3.1, 64, 7, 'Lo duermo si no lo usás'), @('Emulador de ejemplo', 2.2, 18, 4, 'Te cede el paso'), @('Antivirus de ejemplo', 1.4, 35, 7, 'Es del sistema: no lo toco'), @('Actualizador de ejemplo', 0.6, 9, 6, 'Tiene un límite') | ForEach-Object { [pscustomobject]@{ Proceso = 'ejemplo'; Nombre = $_[0]; Peso = $_[1]; Presente = $_[2]; Dias = $_[3]; Hago = $_[4] } }) })
        $App.Shot.Nombre = "dialogo-$tone-partidas"
        $samplePlaces = @(@('Juego de ejemplo', 'C:\Users\Ejemplo\Saved Games\Juego de ejemplo', 48MB), @('Otro juego de ejemplo', 'C:\Users\Ejemplo\Documentos\My Games\Otro', 3GB) | ForEach-Object { [pscustomobject]@{ Nombre = $_[0]; Ruta = $_[1]; Bytes = [long]$_[2] } })
        Show-SaveDialog @{ Lugares = @(); No = @(); Solo = $true } $samplePlaces @([pscustomobject]@{ Unidad = 'E:\'; Nombre = 'Disco externo'; Serie = 'X'; Libre = 420GB })
        $App.Shot.Nombre = "dialogo-$tone-recuperar"; Show-SaveRestoreDialog @(1..4 | ForEach-Object { [pscustomobject]@{ Nombre = 'Juego de ejemplo'; Ruta = 'E:\x'; Fecha = $now.AddDays(-$_); Bytes = 48MB } })
        $App.Shot.Nombre = "dialogo-$tone-mover-juegos"; Show-GameDrives @([pscustomobject]@{ Nombre = 'Juego de ejemplo'; Ruta = 'D:\Juegos\Ejemplo'; Bytes = 84GB; Unidad = 'D:'; Tipo = 'Disco rígido'; Conviene = $true }, [pscustomobject]@{ Nombre = 'Otro juego de ejemplo'; Ruta = 'C:\Juegos\Otro'; Bytes = 31GB; Unidad = 'C:'; Tipo = 'SSD'; Conviene = $false })
        $App.Shot.Nombre = "dialogo-$tone-velocidad"
        Show-SpeedReport (Get-SpeedReport @(@{ Fecha = '2026-05-02T10:00:00'; Nucleo = 100; Todos = 510; Memoria = 9.5; Lectura = 480; Escritura = 410; Sueltas = 8200 }, @{ Fecha = '2026-05-09T10:00:00'; Nucleo = 112; Todos = 600; Memoria = 9.6; Lectura = 505; Escritura = 330; Sueltas = 9900 }) @([pscustomobject]@{ Fecha = [DateTime]'2026-05-05' }))
        $App.Shot.Nombre = "dialogo-$tone-velocidad-vacia"; Show-SpeedReport $null
        $samplePrograms = @(1..5 | ForEach-Object { [pscustomobject]@{ Proceso = "ejemplo$_"; Nombre = "Programa de ejemplo $_"; Ruta = "C:\Ejemplo\$_.exe"; Bytes = [long]((900 - 120 * $_) * 1MB); Segundos = 700 / $_; Limitado = $_ -eq 2 } })
        $App.Shot.Nombre = "dialogo-$tone-trabajo"; Show-WorkDialog $samplePrograms
        $App.Shot.Nombre = "dialogo-$tone-limites"; Show-LimitDialog $samplePrograms
        $App.Shot.Nombre = "dialogo-$tone-permisos"
        Show-PermissionDialog @(@('microphone', 'Programa de ejemplo', $true, $true, 0), @('webcam', 'Otro programa de ejemplo', $true, $false, 2), @('location', 'App de ejemplo', $false, $false, 9) | ForEach-Object { [pscustomobject]@{ Permiso = $_[0]; Id = 'x'; Nombre = $_[1]; Ruta = ''; Permitido = $_[2]; Ahora = $_[3]; Escritorio = $_[2]; Ultima = $now.AddDays(-$_[4]) } })
        $App.Shot.Nombre = "dialogo-$tone-borrado"; Start-SecureErase
        $App.Shot.Nombre = "dialogo-$tone-borrado-lista"; Show-EraseDialog @('C:\Ejemplo') @(1..5 | ForEach-Object { [pscustomobject]@{ Ruta = "C:\Users\Ejemplo\Documentos\Archivo de ejemplo $_.pdf"; Bytes = [long]($_ * 3MB) } }) $false
        $App.Shot.Nombre = "dialogo-$tone-ordenar"; Show-Tidy
        $App.Shot.Nombre = "dialogo-$tone-ordenar-lista"; Show-TidyPlan 'C:\Users\Ejemplo\Downloads' @(@('Foto de ejemplo.jpg', 'Imágenes\2026-05'), @('Instalador de ejemplo.exe', 'Instaladores\2026-04'), @('Texto de ejemplo.pdf', 'Documentos\2026-05') | ForEach-Object { [pscustomobject]@{ Nombre = $_[0]; Lugar = $_[1]; Bytes = 4MB } })
        $App.Shot.Nombre = "dialogo-$tone-tareas"; [void](Show-TaskDialog @(@{ Id = 'a'; Que = 'Limpiar'; Hora = '22:30'; Dias = @(1); Dia = ''; Creada = $now.ToString('o') }, @{ Id = 'b'; Que = 'Apagar'; Hora = '01:00'; Dias = @(0..6); Dia = ''; Creada = $now.ToString('o') }))
        $App.Shot.Nombre = "dialogo-$tone-apagar"; Show-PowerCount 'Apagar'
        Set-TweakView 'Facil'
        $App.Shot.Nombre = "dialogo-$tone-quitar"
        Show-RemoveDialog @([pscustomobject]@{ Id = 'a'; Nombre = 'Actualizador de ejemplo'; Como = 'Servicio, Tarea'; Bytes = 48MB; Grupo = 'Programa'; Costo = 'Deja de actualizarse solo: hacelo vos cada tanto.'; Piezas = @() }
            [pscustomobject]@{ Id = 'b'; Nombre = 'Programa viejo de ejemplo'; Como = 'Arranque'; Bytes = 212MB; Grupo = 'SinUso'; Costo = 'Sigue instalado: lo abrís vos cuando lo necesites.'; Piezas = @() }
            [pscustomobject]@{ Id = 'c'; Nombre = 'Telemetría de Windows'; Como = 'Servicio'; Bytes = 0L; Grupo = 'Windows'; Costo = 'Windows manda menos datos de uso a Microsoft. No perdés ninguna función.'; Piezas = @() })
        Show-Page 'Disco'; Set-DiskView 'Mapa'; Fill-DiskList
        foreach ($size in @(@('', (S 1180), (S 760)), @('chica-', $form.MinimumSize.Width, $form.MinimumSize.Height))) {
            $form.Size = New-Object Drawing.Size($size[1], $size[2])
            [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 120; [Windows.Forms.Application]::DoEvents()
            $picture = New-Object Drawing.Bitmap($form.ClientSize.Width, $form.ClientSize.Height)
            foreach ($top in @($sidebar, $main)) { $top.DrawToBitmap($picture, $top.Bounds) }; [SlimScroll]::DrawOver($picture, $form, $form.PointToScreen((New-Object Drawing.Point(0, 0))))
            $picture.Save((Join-Path $captureDir "$($size[0])$tone-Disco-mapa.png"), [Drawing.Imaging.ImageFormat]::Png); $picture.Dispose()
            foreach ($issue in @(Find-LayoutIssues $form)) { $issues.Add("$($size[0])Disco-mapa · $issue") }
        }
    }
    $shooter.Dispose()
    [IO.File]::WriteAllLines((Join-Path $captureDir 'problemas.txt'), @($issues | Select-Object -Unique))
    $App.Exiting = $true
    $form.Close()
    $UI.Tray.Dispose()
    return
}

if ($App.RelayLater -and -not (Enter-Relay)) { $App.Exiting = $true; $UI.Tray.Dispose(); $form.Close(); return }
$App.GuardSeen = @(); $App.WakeFor = ''
if ($modeRelay) { try { Restore-Relay } catch { Write-ErrorLog 'volver del guardián' $_ $appVersion } }
try { Start-UseWatch } catch { }
$settings = Get-Settings
# Ya estoy en una versión más nueva que la que dejaste atrás: vuelven las actualizaciones normales.
if ($settings.VersionOmitida -and -not (Test-SkippedVersion $appVersion ([string]$settings.VersionOmitida))) { Update-Setting 'VersionOmitida' $null }
# Si el .exe se movió o se instaló en otra carpeta, el arranque con Windows pasa a apuntar al actual.
if ($settings.Bandeja) { Set-StartWithWindows $true }
$UI.Tray.Visible = [bool]$settings.Bandeja -or $modeTray
if ($settings.Bandeja -or $modeTray) { $UI.AutoTimer.Start() }
try { $App.Game = Repair-GameMode; if ($App.Game) { $App.GameSwept = Get-Date } } catch { }
try { Start-Sleeper } catch { }
# Si la PC se apagó en modo trabajo, los avisos quedaron callados.
try { [void](Stop-WorkMode) } catch { }
Sync-ToolTimer
if ($settings.ModoJuego) { $UI.GameTimer.Start() } elseif ($App.Game) { [void](Stop-GameMode); $App.Game = $null }
if ($settings.AtajoGlobal -and -not $captureDir) { Set-HotKey $true }
Set-FanTimer
[void](Set-PanelKeys $true)
if ($settings.MirarPicos) { [SlowWatch]::Start(); [LeakWatch]::Start(); $UI.SpikeTimer.Start() }
if ($settings.VigilarInstalaciones -and -not $captureDir) { Set-InstallWatch $true }
if ($modeTray -and -not $modeRelay) { Start-QuietWork 'arranque' 'Measure-Startup' { param($r) } }
try {
    $recovered = Repair-Quarantine
    if ($recovered) { $App.AfterRefreshStatus = "Encontré $recovered $(if ($recovered -eq 1) { 'elemento' } else { 'elementos' }) en la cuarentena que no figuraban en la lista. Ya los podés restaurar." }
} catch { }
$outcome = Get-UpdateOutcome
# Si dice que salió bien pero sigo siendo la de antes, cuenta como falla: si no, me actualizaría una y otra vez.
$now = $null
if ($outcome -and $outcome.Ok -and [version]::TryParse($appVersion, [ref]$now) -and $now -lt [version]$outcome.Version) { $outcome.Ok = $false; $outcome.Mensaje = 'Los archivos no cambiaron.' }
if ($outcome) {
    if ($outcome.Ok) {
        Update-Setting 'ActualizacionFallida' $null
        $App.AfterRefreshStatus = "Me actualicé a la versión $appVersion."
        Send-UpdateNote (Get-UpdateNote $newsText $appVersion ([bool](Get-Settings).VersionOmitida))
    } else {
        Update-Setting 'ActualizacionFallida' @{ Version = $outcome.Version; Fecha = (Get-Date).ToString('o') }
        $text = "No pude instalar la versión $($outcome.Version): $($outcome.Mensaje) Vuelvo a probar en 3 días."
        $App.AfterRefreshStatus = $text
        Send-UpdateNote @{ Titulo = "No pude instalar la versión $($outcome.Version)"; Texto = "$($outcome.Mensaje) Sigo en la $appVersion y vuelvo a probar en 3 días." }
    }
}
$UI.UpdateTimer.Start()
Invoke-UpdateTick
if ($modeRelay) { try { Resume-FromGuard } catch { Write-ErrorLog 'seguir al guardián' $_ $appVersion } }
# Se apagó la PC con el guardián en la bandeja: lo que había anotado se suma ahora.
else { try { $left = Read-GuardBack; if ($left) { Start-QuietWork 'guardian' 'Import-GuardBack $entrada' { param($r) } $left } } catch { } }
if ($App.ShowEvent) { [ShowSignal]::Start($App.ShowEvent, [Action]{ try { Show-Main } catch { } }) }
$App.Context = New-Object Windows.Forms.ApplicationContext
if (-not $modeTray -or $App.ShowAsked) { Open-Window } else { Request-Trim }
if ($App.CleanAsked) { Invoke-CleanNow }
[Windows.Forms.Application]::Run($App.Context)
# Si quedó una medición de FPS esperando el juego, que termine también.
Save-Errors
if ($App.FpsFolder) { Stop-FpsTest }
[SlowWatch]::Stop(); [LeakWatch]::Stop()
