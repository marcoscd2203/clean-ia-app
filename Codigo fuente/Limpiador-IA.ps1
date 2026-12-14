# Clean IA App 2 — interfaz.
# En el .exe, el launcher define $motorScript, $launcherArgs, $launcherIcon y $launcherPath.
# Para desarrollo se puede ejecutar directo: powershell -File Limpiador-IA.ps1 [--bandeja | --auto | --captura <carpeta>]
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
try { [Windows.Forms.Application]::EnableVisualStyles() } catch { }

if (-not (Get-Variable motorScript -ErrorAction SilentlyContinue) -or -not $motorScript) {
    $sourceFolder = $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $sourceFolder 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    $motorScript = [IO.File]::ReadAllText((Join-Path $sourceFolder 'Motor.ps1'))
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
$captureDir = $null
$captureIndex = [Array]::FindIndex([string[]]$argList, [Predicate[string]]{ param($a) $a -eq '--captura' })
if ($captureIndex -ge 0 -and $captureIndex + 1 -lt $argList.Count) { $captureDir = $argList[$captureIndex + 1] }

# ---------------------------------------------------------------- Modo sin ventana

if ($modeAuto) {
    try { Add-FreeSpaceSample } catch { }
    $settings = Get-Settings
    if ($settings.AutoLimpieza -or ($argList -contains '--forzar')) { [void](Invoke-AutoCleanup $null 'Programada') }
    return
}

# ---------------------------------------------------------------- Una sola instancia

$App = @{
    Job = $null; Actions = New-Object Collections.Generic.List[object]; CacheRows = @(); Suggestions = @()
    Loaded = $false; Filling = $false; Exiting = $false; ExitAfterJob = $false; TrayHint = $false
    DiskFolder = $null; DiskResult = $null; Page = 'Inicio'; Dark = $false; P = $null; ProgressTotal = -1
}

if (-not $captureDir) {
    $App.Instance = New-Object Threading.Mutex($false, 'Local\LimpiadorIA.Instancia')
    $owned = $false
    try { $owned = $App.Instance.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
    $App.ShowEvent = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, 'Local\LimpiadorIA.Mostrar')
    if (-not $owned) {
        # Ya está abierto (quizás en la bandeja): se le pide que se muestre.
        if (-not $modeTray) { [void]$App.ShowEvent.Set() }
        return
    }
}

# ---------------------------------------------------------------- Aspecto

$graphics = [Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$App.Scale = $graphics.DpiX / 96.0
$graphics.Dispose()
function S([double]$value) { [int][Math]::Round($value * $App.Scale) }
function Pad([double]$l, [double]$t = $l, [double]$r = $l, [double]$b = $t) { New-Object Windows.Forms.Padding((S $l), (S $t), (S $r), (S $b)) }

function C([string]$hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
$Palettes = @{
    Light = @{
        Background = C '#F3F5F4'; Sidebar = C '#EAEFED'; Surface = C '#FFFFFF'; Border = C '#DDE4E2'
        Ink = C '#1B2623'; Muted = C '#5E6B67'; Accent = C '#0F7B65'; OnAccent = C '#FFFFFF'
        Hover = C '#E2E9E6'; Selected = C '#DCEBE5'; Track = C '#E3E9E7'; Warn = C '#B25E09'; Danger = C '#C42B1C'
    }
    Dark = @{
        Background = C '#161A19'; Sidebar = C '#1C2120'; Surface = C '#212726'; Border = C '#323A38'
        Ink = C '#E8EEEC'; Muted = C '#A3B0AC'; Accent = C '#4FD1A5'; OnAccent = C '#0B231C'
        Hover = C '#2A3331'; Selected = C '#23362F'; Track = C '#2E3735'; Warn = C '#F0A04B'; Danger = C '#FF8A80'
    }
}

function New-AppFont([string[]]$families, [single]$size, [string]$style = 'Regular') {
    foreach ($family in $families) {
        $font = New-Object Drawing.Font($family, $size, [Drawing.FontStyle]$style)
        if ($font.Name -eq $family) { return $font }
        $font.Dispose()
    }
    New-Object Drawing.Font('Segoe UI', $size, [Drawing.FontStyle]$style)
}
$Fonts = @{
    Body = New-AppFont 'Segoe UI Variable Text', 'Segoe UI' 10
    Strong = New-AppFont 'Segoe UI Variable Text Semibold', 'Segoe UI Semibold' 10
    Small = New-AppFont 'Segoe UI Variable Small', 'Segoe UI' 9
    Section = New-AppFont 'Segoe UI Variable Text Semibold', 'Segoe UI Semibold' 11.5
    Title = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 21
    Value = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 19
    Hero = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 27
    Brand = New-AppFont 'Segoe UI Variable Display Semib', 'Segoe UI Semibold' 13
    Icon = New-AppFont 'Segoe Fluent Icons', 'Segoe MDL2 Assets' 11
    IconBig = New-AppFont 'Segoe Fluent Icons', 'Segoe MDL2 Assets' 20
}
function Glyph([int]$code) { [string][char]$code }
$G = @{
    Home = Glyph 0xE80F; Clean = Glyph 0xE74D; Idea = Glyph 0xE82F; Disk = Glyph 0xEDA2; Shield = Glyph 0xEA18
    Settings = Glyph 0xE713; Refresh = Glyph 0xE72C; Folder = Glyph 0xE8B7; Undo = Glyph 0xE7A7; Moon = Glyph 0xE708
    Sun = Glyph 0xE706; Up = Glyph 0xE74A; Check = Glyph 0xE73E; Close = Glyph 0xE711; Add = Glyph 0xE710
    Remove = Glyph 0xE738; Bolt = Glyph 0xE945; Info = Glyph 0xE946; Warning = Glyph 0xE7BA; Recycle = Glyph 0xE74D
    Robot = Glyph 0xE99A; Document = Glyph 0xE8A5; Move = Glyph 0xE8DE; Chart = Glyph 0xE9D2; Save = Glyph 0xE74E
}

function Get-SystemDark {
    try {
        $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
        return ((Get-ItemProperty -LiteralPath $key -ErrorAction Stop).AppsUseLightTheme -eq 0)
    } catch { return $false }
}

# ---------------------------------------------------------------- Fábrica de controles

function New-Label([string]$text, $font, [string]$role = '', [bool]$auto = $true) {
    $label = New-Object Windows.Forms.Label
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
    $button.Radius = S 6
    $button.Padding = Pad 14 7
    $button.Margin = Pad 8 0 0 0
    $button.Text = $text
    $button.Size = $button.GetPreferredSize([Drawing.Size]::Empty)
    if ($action) { $App.Actions.Add($button) }
    return $button
}

function New-Card([double]$padding = 20, [string]$role = '') {
    $card = New-Object CardPanel
    $card.Radius = S 10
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
function Add-Stack($parent, [object[]]$controls) {
    foreach ($control in $controls) { $parent.Controls.Add($control); $control.BringToFront() }
}

function New-List([object[]]$columns, [int]$fill, [bool]$checks = $false) {
    $list = New-Object ModernList
    $list.Dock = 'Fill'
    $list.CheckBoxes = $checks
    $list.Font = $Fonts.Body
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

function Add-Cell($item, [string]$text, $sortKey = $null) {
    $cell = $item.SubItems.Add($text)
    if ($null -ne $sortKey) { $cell.Tag = $sortKey }
    return $cell
}

function New-PageHeader([string]$title, [string]$subtitle) {
    $header = New-Box 'Top' 92
    $row = New-Box 'Top' 52
    $actions = New-Flow 'Right'
    $actions.Padding = Pad 0 6 0 0
    $text = New-Box 'Fill'
    $titleLabel = New-Label $title $Fonts.Title
    $titleLabel.Location = New-Object Drawing.Point((S -2), 0)
    $text.Controls.Add($titleLabel)
    Add-Stack $row @($actions, $text)
    $sub = New-Label $subtitle $Fonts.Body 'muted' $false
    $sub.Dock = 'Fill'
    $sub.TextAlign = 'TopLeft'
    $sub.AutoEllipsis = $true
    Add-Stack $header @($row, $sub)
    return @{ Panel = $header; Actions = $actions; Subtitle = $sub; Title = $titleLabel }
}

# ---------------------------------------------------------------- Colores

function Set-Colors($control) {
    $p = $App.P
    $role = if ($control.Tag -is [string]) { $control.Tag } else { '' }
    $parentBack = if ($control.Parent) { $control.Parent.BackColor } else { $p.Background }
    if ($control -is [CardPanel]) {
        $control.BackColor = $p.Surface
        $control.BorderColor = if ($role -eq 'accent') { $p.Accent } else { $p.Border }
    } elseif ($control -is [NavButton]) {
        $control.BackColor = $p.Sidebar; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent
        $control.HoverColor = $p.Hover; $control.SelectedColor = $p.Selected; $control.MutedColor = $p.Muted
    } elseif ($control -is [ModernButton]) {
        $control.BackColor = $parentBack; $control.ForeColor = $p.Ink; $control.AccentColor = $p.Accent
        $control.OnAccentColor = $p.OnAccent; $control.SurfaceColor = $p.Surface; $control.HoverColor = $p.Hover
        $control.BorderColor = $p.Border; $control.MutedColor = $p.Muted
    } elseif ($control -is [ModernList]) {
        $control.BackColor = $p.Surface; $control.ForeColor = $p.Ink; $control.HeaderBack = $p.Surface
        $control.HeaderFore = $p.Muted; $control.LineColor = $p.Border; $control.MutedColor = $p.Muted
        [WindowAppearance]::SetControlTheme($control.Handle, $App.Dark)
        [WindowAppearance]::SetTheme($control.Handle, $(if ($App.Dark) { 'DarkMode_ItemsView' } else { 'ItemsView' }))
    } elseif ($control -is [UsageBar]) {
        $control.BackColor = $parentBack; $control.TrackColor = $p.Track
        $control.ForeColor = if ($role -eq 'warn') { $p.Warn } else { $p.Accent }
    } elseif ($control -is [CleanupProgressBar]) {
        $control.BackColor = $parentBack; $control.TrackColor = $p.Track; $control.ForeColor = $p.Accent
    } elseif ($control -is [Windows.Forms.LinkLabel]) {
        $control.BackColor = [Drawing.Color]::Transparent
        $control.LinkColor = $p.Accent; $control.ActiveLinkColor = $p.Accent; $control.VisitedLinkColor = $p.Accent
    } elseif ($control -is [Windows.Forms.Label]) {
        $control.BackColor = [Drawing.Color]::Transparent
        $control.ForeColor = switch ($role) { 'muted' { $p.Muted } 'accent' { $p.Accent } 'warn' { $p.Warn } 'danger' { $p.Danger } default { $p.Ink } }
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
    foreach ($child in $control.Controls) { Set-Colors $child }
}

function Set-MenuColors($menu) {
    $p = $App.P
    $menu.BackColor = $p.Surface
    $menu.ForeColor = $p.Ink
    $menu.ShowImageMargin = $false
    foreach ($item in $menu.Items) { $item.BackColor = $p.Surface; $item.ForeColor = $p.Ink }
}

function Set-Theme([bool]$dark) {
    $App.Dark = $dark
    $App.P = if ($dark) { $Palettes.Dark } else { $Palettes.Light }
    $form.SuspendLayout()
    $form.BackColor = $App.P.Background
    Set-Colors $form
    foreach ($menu in $App.Menus) { Set-MenuColors $menu }
    $UI.ThemeButton.Glyph = if ($dark) { $G.Sun } else { $G.Moon }
    $UI.ThemeButton.Text = if ($dark) { 'Tema claro' } else { 'Tema oscuro' }
    $form.ResumeLayout()
    if ($form.IsHandleCreated) { [WindowAppearance]::SetDarkTitleBar($form.Handle, $dark) }
    if ($App.Loaded) { Update-Views }
    $form.Invalidate($true)
}

# ---------------------------------------------------------------- Diálogos

function Show-Dialog([string]$title, [string]$text, [string]$okText = 'Aceptar', [string]$cancelText = '', [bool]$danger = $false, $extra = $null) {
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Clean IA App'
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
    $message.MaximumSize = New-Object Drawing.Size((S 420), 0)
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
    Set-Colors $dialog
    if ($danger) { $ok.AccentColor = $App.P.Danger; $ok.OnAccentColor = [Drawing.Color]::White }
    $dialog.ClientSize = New-Object Drawing.Size((S 468), ($bottom.Bottom + (S 28) + $buttons.Height))
    $dialog.Add_Shown({ [WindowAppearance]::SetDarkTitleBar($this.Handle, $App.Dark) })
    $result = if ($form.Visible) { $dialog.ShowDialog($form) } else { $dialog.ShowDialog() }
    $dialog.Dispose()
    return ($result -eq 'OK')
}

function Show-Error([string]$text) { [void](Show-Dialog 'Algo salió mal' $text 'Entendido') }

# ---------------------------------------------------------------- Trabajo en segundo plano

function Start-Work([string]$text, [string]$work, $inputData, [scriptblock]$done) {
    if ($App.Job) { Set-Status 'Esperá a que termine lo que estoy haciendo.' 'warn'; return $false }
    $progress = [hashtable]::Synchronized(@{ Texto = $text; Hecho = 0; Total = 0 })
    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.ApartmentState = 'STA'
    $runspace.Open()
    $runspace.SessionStateProxy.SetVariable('progress', $progress)
    $runspace.SessionStateProxy.SetVariable('entrada', $inputData)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    # Con la ventana cerrada el trabajo corre en modo de fondo: CPU, disco y memoria con prioridad baja.
    $prefix = if ($form.Visible) { '' } else { "try { [void][Frugal]::BeginBackground() } catch { }`r`n" }
    [void]$shell.AddScript($prefix + $motorScript + "`r`n" + $work)
    $App.Job = @{ Shell = $shell; Runspace = $runspace; Handle = $shell.BeginInvoke(); Progress = $progress; Done = $done }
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
    }
    $job.Shell.Dispose(); $job.Runspace.Dispose()
    $App.Job = $null
    Set-Busy $false
    Set-Status ''
    if ($failure) { Show-Error $failure }
    else {
        try { & $job.Done $result } catch { Show-Error $_.Exception.Message }
    }
    if ($App.ExitAfterJob -and -not $App.Job) { Exit-App; return }
    Request-Trim
}

# En la bandeja le devuelvo la memoria a Windows. Espero unos segundos para no cortar avisos ni animaciones.
function Request-Trim {
    if ($form.Visible) { return }
    $UI.TrimTimer.Stop()
    $UI.TrimTimer.Start()
}

function Set-Busy([bool]$busy) {
    foreach ($button in $App.Actions) { $button.Enabled = -not $busy }
    $UI.Progress.Visible = $busy
    if ($busy) { $UI.Progress.Begin(0) } else { $UI.Progress.End() }
    $form.Cursor = if ($busy) { [Windows.Forms.Cursors]::AppStarting } else { [Windows.Forms.Cursors]::Default }
}

function Set-Status([string]$text, [string]$role = '') {
    $UI.StatusText.Text = $text
    $UI.StatusText.Tag = if ($role) { $role } else { 'muted' }
    $UI.StatusText.ForeColor = switch ($role) { 'accent' { $App.P.Accent } 'warn' { $App.P.Warn } default { $App.P.Muted } }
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

# ---------------------------------------------------------------- Ventana

$form = New-Object Windows.Forms.Form
$form.Text = 'Clean IA App'
$form.AutoScaleMode = 'None'
$form.Font = $Fonts.Body
$form.StartPosition = 'CenterScreen'
$form.MinimumSize = New-Object Drawing.Size((S 980), (S 640))
$form.KeyPreview = $true
if ($launcherIcon) { $form.Icon = $launcherIcon }
$startSettings = Get-Settings
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$width = S 1180; $height = S 760
if ($startSettings.Ventana -is [hashtable]) {
    $width = [int]$startSettings.Ventana.Ancho; $height = [int]$startSettings.Ventana.Alto
}
$form.Size = New-Object Drawing.Size([Math]::Min($area.Width, [Math]::Max($form.MinimumSize.Width, $width)),
                                     [Math]::Min($area.Height, [Math]::Max($form.MinimumSize.Height, $height)))
if ($startSettings.Ventana -is [hashtable] -and $startSettings.Ventana.Maximizada) { $form.WindowState = 'Maximized' }

$UI = @{}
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
$brandName = New-Label 'Clean IA App' $Fonts.Brand
$brandName.Location = New-Object Drawing.Point((S 50), (S 2))
$brandVersion = New-Label "Versión $appVersion" $Fonts.Small 'muted'
$brandVersion.Location = New-Object Drawing.Point((S 51), (S 26))
$brand.Controls.AddRange(@($brandIcon, $brandName, $brandVersion))

$UI.Nav = [ordered]@{}
$navItems = @(
    @('Inicio', $G.Home), @('Limpieza', $G.Clean), @('Sugerencias', $G.Idea),
    @('Disco', $G.Disk), @('Cuarentena', $G.Shield), @('Ajustes', $G.Settings)
)
$navControls = @()
foreach ($entry in $navItems) {
    $nav = New-Object NavButton
    $nav.Text = $entry[0]; $nav.Glyph = $entry[1]; $nav.Name = $entry[0]
    $nav.Font = $Fonts.Body; $nav.GlyphFont = $Fonts.Icon
    $nav.Dock = 'Top'; $nav.Height = S 42
    $nav.Add_Click({ Show-Page $this.Name })
    $UI.Nav[$entry[0]] = $nav
    $navControls += $nav
}

$sideBottom = New-Box 'Bottom' 108
$UI.AutoState = New-Label '' $Fonts.Small 'muted' $false
$UI.AutoState.Dock = 'Top'; $UI.AutoState.Height = S 56; $UI.AutoState.Padding = Pad 12 0 8 0
$UI.ThemeButton = New-Object NavButton
$UI.ThemeButton.Font = $Fonts.Body; $UI.ThemeButton.GlyphFont = $Fonts.Icon
$UI.ThemeButton.Dock = 'Bottom'; $UI.ThemeButton.Height = S 42
$UI.ThemeButton.Add_Click({
    $dark = -not $App.Dark
    Update-Setting 'TemaOscuro' $dark
    Set-Theme $dark
})
Add-Stack $sideBottom @($UI.AutoState, $UI.ThemeButton)

Add-Stack $sidebar (@($brand, (New-Box 'Top' 10)) + $navControls + @($sideBottom))

# ---- Zona principal

$main = New-Box 'Fill' 0 'page'
$status = New-Box 'Bottom' 46 'page'
$status.Padding = Pad 32 8 32 10
$UI.Progress = New-Object CleanupProgressBar
$UI.Progress.Dock = 'Top'; $UI.Progress.Height = S 4; $UI.Progress.Visible = $false
$UI.StatusText = New-Label '' $Fonts.Small 'muted' $false
$UI.StatusText.Dock = 'Fill'; $UI.StatusText.TextAlign = 'MiddleLeft'; $UI.StatusText.AutoEllipsis = $true
Add-Stack $status @($UI.Progress, $UI.StatusText)

$host_ = New-Box 'Fill' 0 'page'
$host_.Padding = Pad 32 22 32 0
Add-Stack $main @($status, $host_)

$UI.Pages = @{}
function New-Page([string]$name) {
    $page = New-Box 'Fill' 0 'page'
    $page.Visible = $false
    $host_.Controls.Add($page)
    $UI.Pages[$name] = $page
    return $page
}

# ---------------------------------------------------------------- Inicio

$page = New-Page 'Inicio'
$UI.HomeHeader = New-PageHeader 'Inicio' ''

# Invitación al modo autónomo.
$UI.AutoBanner = New-Card 18 'accent'
$UI.AutoBanner.Dock = 'Top'; $UI.AutoBanner.Height = S 92
$bannerGlyph = New-Label $G.Robot $Fonts.IconBig 'accent'
$bannerGlyph.Location = New-Object Drawing.Point((S 20), (S 26))
$bannerTitle = New-Label 'Dejalo en piloto automático' $Fonts.Section
$bannerTitle.Location = New-Object Drawing.Point((S 64), (S 16))
$bannerText = New-Label 'Me quedo en la bandeja, mido el disco cada 30 minutos y limpio solo lo seguro. Lo demás te lo sugiero.' $Fonts.Body 'muted'
$bannerText.Location = New-Object Drawing.Point((S 64), (S 44))
$bannerFlow = New-Flow 'Right'
$bannerFlow.Padding = Pad 0 12 0 0
$bannerButton = New-Button 'Activar' $G.Bolt $true
$bannerButton.Add_Click({ Set-Autonomy $true })
$bannerFlow.Controls.Add($bannerButton)
$UI.AutoBanner.Controls.AddRange(@($bannerGlyph, $bannerTitle, $bannerText))
$UI.AutoBanner.Controls.Add($bannerFlow)

# Tarjeta principal: espacio libre y pronóstico.
$hero = New-Card 24
$hero.Dock = 'Top'; $hero.Height = S 164
$heroFlow = New-Flow 'Right'
$heroFlow.FlowDirection = 'TopDown'
$heroFlow.Padding = Pad 16 18 0 0
$UI.CleanNow = New-Button 'Limpiar ahora' $G.Clean $true
$UI.CleanNow.Padding = Pad 22 10
$UI.CleanNow.Size = $UI.CleanNow.GetPreferredSize([Drawing.Size]::Empty)
$UI.CleanNow.Margin = Pad 0
$UI.CleanNow.Add_Click({ Invoke-CleanNow })
$cleanNote = New-Label 'Cachés, Papelera vieja y cuarentena vencida' $Fonts.Small 'muted'
$cleanNote.Margin = Pad 0 8 0 0
$heroFlow.Controls.Add($UI.CleanNow); $heroFlow.Controls.Add($cleanNote)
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
    @('Cuarentena', 'En cuarentena', $G.Shield), @('Inicio', 'Liberado este mes', $G.Check)
)
$column = 0
foreach ($def in $statDefs) {
    $card = New-Card 16
    $card.Dock = 'Fill'
    $card.Margin = if ($column -eq 3) { Pad 0 } else { Pad 0 0 12 0 }
    $card.Name = $def[0]
    $caption = New-Label $def[1] $Fonts.Small 'muted'
    $caption.Location = New-Object Drawing.Point((S 16), (S 14))
    $icon = New-Label $def[2] $Fonts.Icon 'accent'
    $icon.Anchor = 'Top, Right'
    $value = New-Label '—' $Fonts.Value
    $value.Location = New-Object Drawing.Point((S 14), (S 34))
    $detail = New-Label '' $Fonts.Small 'muted'
    $detail.Location = New-Object Drawing.Point((S 16), (S 74))
    $card.Controls.AddRange(@($caption, $icon, $value, $detail))
    $card.Add_Resize({ $this.Controls[1].Location = New-Object Drawing.Point(($this.Width - (S 36)), (S 14)) })
    if ($def[0] -ne 'Inicio' -or $def[1] -ne 'Liberado este mes') {
        foreach ($target in @($card) + @($card.Controls)) {
            $target.Cursor = [Windows.Forms.Cursors]::Hand
            $target.Add_Click({ $c = $this; while ($c -and $c -isnot [CardPanel]) { $c = $c.Parent }; Show-Page $c.Name })
        }
    }
    $stats.Controls.Add($card, $column, 0)
    $UI.Stats[$def[1]] = @{ Value = $value; Detail = $detail }
    $column++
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
Add-Stack $page @($UI.HomeHeader.Panel, $UI.AutoBanner, $UI.AutoBannerGap, $hero, (New-Box 'Top' 14), $stats,
                  (New-Box 'Top' 14), (New-Box 'Bottom' 12), $bottom)

# ---------------------------------------------------------------- Limpieza

$page = New-Page 'Limpieza'
$header = New-PageHeader 'Limpieza' 'Cachés que las apps vuelven a generar solas. Lo que está abierto se omite.'
$UI.CleanSummary = $header.Subtitle
$UI.CleanAnalyze = New-Button 'Analizar' $G.Refresh
$UI.CleanAnalyze.Add_Click({ Start-Refresh })
$UI.CleanRun = New-Button 'Limpiar seleccionado' $G.Clean $true
$UI.CleanRun.Add_Click({ Invoke-CleanSelected })
$header.Actions.Controls.AddRange(@($UI.CleanAnalyze, $UI.CleanRun))
$card = New-Card 6
$card.Dock = 'Fill'
$UI.CacheList = New-List @(@('Origen', 260), @('Tamaño', 110, $true), @('Archivos', 100, $true), @('Estado', 190)) 0 $true
$UI.CacheList.EmptyText = 'Analizando…'
$UI.CacheList.Add_ItemChecked({ if (-not $App.Filling) { Update-CleanSummary } })
$card.Controls.Add($UI.CacheList)
Add-Stack $page @($header.Panel, (New-Box 'Bottom' 12), $card)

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
$header.Actions.Controls.AddRange(@($UI.SuggestAnalyze, $UI.SuggestDismiss, $UI.SuggestMove))

$UI.PromoBanner = New-Card 16 'accent'
$UI.PromoBanner.Dock = 'Top'; $UI.PromoBanner.Height = S 72; $UI.PromoBanner.Visible = $false
$promoGlyph = New-Label $G.Bolt $Fonts.IconBig 'accent'
$promoGlyph.Location = New-Object Drawing.Point((S 18), (S 20))
$UI.PromoText = New-Label '' $Fonts.Body '' $false
$UI.PromoText.Location = New-Object Drawing.Point((S 60), (S 14))
$UI.PromoText.Size = New-Object Drawing.Size((S 520), (S 44))
$UI.PromoText.TextAlign = 'MiddleLeft'
$UI.PromoText.Anchor = 'Top, Left, Right'
$promoFlow = New-Flow 'Right'
$promoFlow.Padding = Pad 0 4 0 0
$promoNo = New-Button 'No, preguntame' '' $false
$promoNo.Add_Click({ Set-PromotionAnswered $UI.PromoBanner.Name; $UI.PromoBanner.Visible = $false })
$promoYes = New-Button 'Sí, que lo haga solo' $G.Check $true
$promoYes.Add_Click({
    $settings = Get-Settings
    $settings.Niveles[$UI.PromoBanner.Name] = 'Automatico'
    Save-Settings $settings
    Set-PromotionAnswered $UI.PromoBanner.Name
    $UI.PromoBanner.Visible = $false
    Sync-SettingsPage
    Set-Status "Listo: «$($Categories[$UI.PromoBanner.Name].Nombre)» ahora se maneja solo." 'accent'
})
$promoFlow.Controls.AddRange(@($promoNo, $promoYes))
$UI.PromoBanner.Controls.AddRange(@($promoGlyph, $UI.PromoText))
$UI.PromoBanner.Controls.Add($promoFlow)
$UI.PromoBanner.Add_Resize({ $UI.PromoText.Width = [Math]::Max((S 200), $this.Width - $promoFlow.Width - (S 90)) })

$card = New-Card 6
$card.Dock = 'Fill'
$UI.SuggestList = New-List @(@('Nombre', 260), @('Por qué', 300), @('Tamaño', 100, $true), @('Último uso', 120, $true), @('Confianza', 100)) 0 $true
$UI.SuggestList.EmptyText = 'Analizando…'
$UI.SuggestList.Add_ItemChecked({ if (-not $App.Filling) { Update-SuggestSummary } })
$card.Controls.Add($UI.SuggestList)
$UI.PromoGap = New-Box 'Top' 12
Add-Stack $page @($header.Panel, $UI.PromoBanner, $UI.PromoGap, (New-Box 'Bottom' 12), $card)

# ---------------------------------------------------------------- Disco

$page = New-Page 'Disco'
$header = New-PageHeader 'Disco' 'Elegí una unidad o una carpeta para ver qué ocupa espacio. Doble clic para entrar en una carpeta.'
$UI.DiskSummary = $header.Subtitle
$UI.DiskDrive = New-Object Windows.Forms.ComboBox
$UI.DiskDrive.DropDownStyle = 'DropDownList'
$UI.DiskDrive.Font = $Fonts.Body
$UI.DiskDrive.Width = S 250
$UI.DiskDrive.Margin = Pad 0 6 0 0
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
$header.Actions.Controls.AddRange(@($UI.DiskDrive, $UI.DiskUp, $UI.DiskPick, $UI.DiskScan))
$UI.DiskDrive.Add_SelectedIndexChanged({ Update-RecycleCard })

$recycle = New-Card 16
$recycle.Dock = 'Top'; $recycle.Height = S 76
$recycleGlyph = New-Label $G.Recycle $Fonts.IconBig 'accent'
$recycleGlyph.Location = New-Object Drawing.Point((S 18), (S 20))
$UI.RecycleTitle = New-Label 'Papelera' $Fonts.Strong
$UI.RecycleTitle.Location = New-Object Drawing.Point((S 60), (S 14))
$UI.RecycleDetail = New-Label '' $Fonts.Small 'muted'
$UI.RecycleDetail.Location = New-Object Drawing.Point((S 60), (S 38))
$recycleFlow = New-Flow 'Right'
$recycleFlow.Padding = Pad 0 4 0 0
$UI.RecycleOld = New-Button 'Vaciar lo viejo' $G.Clean
$UI.RecycleOld.Add_Click({ Invoke-RecyclePurge })
$UI.RecycleAll = New-Button 'Vaciar todo' $G.Remove
$UI.RecycleAll.Add_Click({ Invoke-RecycleEmpty })
$recycleFlow.Controls.AddRange(@($UI.RecycleOld, $UI.RecycleAll))
$recycle.Controls.AddRange(@($recycleGlyph, $UI.RecycleTitle, $UI.RecycleDetail))
$recycle.Controls.Add($recycleFlow)

$UI.VDisk = New-Card 16
$UI.VDisk.Dock = 'Top'; $UI.VDisk.Height = S 76; $UI.VDisk.Visible = $false
$vdiskGlyph = New-Label $G.Disk $Fonts.IconBig 'accent'
$vdiskGlyph.Location = New-Object Drawing.Point((S 18), (S 20))
$vdiskTitle = New-Label 'Discos de WSL y Docker' $Fonts.Strong
$vdiskTitle.Location = New-Object Drawing.Point((S 60), (S 14))
$UI.VDiskDetail = New-Label '' $Fonts.Small 'muted'
$UI.VDiskDetail.Location = New-Object Drawing.Point((S 60), (S 38))
$vdiskFlow = New-Flow 'Right'
$vdiskFlow.Padding = Pad 0 4 0 0
$UI.VDiskCompact = New-Button 'Compactar' $G.Clean
$UI.VDiskCompact.Add_Click({ Invoke-CompactDisks })
$vdiskFlow.Controls.Add($UI.VDiskCompact)
$UI.VDisk.Controls.AddRange(@($vdiskGlyph, $vdiskTitle, $UI.VDiskDetail))
$UI.VDisk.Controls.Add($vdiskFlow)
$UI.VDiskGap = New-Box 'Top' 12
$UI.VDiskGap.Visible = $false

$card = New-Card 6
$card.Dock = 'Fill'
$UI.DiskList = New-List @(@('Nombre', 300), @('Tamaño', 110, $true), @('Del total', 90, $true), @('Archivos', 100, $true), @('Tipo', 90)) 0
$UI.DiskList.EmptyText = 'Tocá «Analizar unidad» o elegí una carpeta.'
$UI.DiskList.Add_DoubleClick({
    $item = $UI.DiskList.SelectedItems | Select-Object -First 1
    if ($item -and $item.Tag.Directory) { Start-DiskScan $item.Tag.Path }
})
$card.Controls.Add($UI.DiskList)
Add-Stack $page @($header.Panel, $recycle, $UI.VDiskGap, $UI.VDisk, (New-Box 'Top' 12), (New-Box 'Bottom' 12), $card)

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
$UI.QuarantineList.EmptyText = 'La cuarentena está vacía.'
$card.Controls.Add($UI.QuarantineList)
Add-Stack $page @($header.Panel, (New-Box 'Bottom' 12), $card)

# ---------------------------------------------------------------- Ajustes

$page = New-Page 'Ajustes'
$header = New-PageHeader 'Ajustes' 'Todo se guarda al instante.'
$scroll = New-Box 'Fill'
$scroll.AutoScroll = $true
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
    $label.Location = New-Object Drawing.Point((S 22), (S ($y + 3)))
    $number = New-Object Windows.Forms.NumericUpDown
    $number.Minimum = $min; $number.Maximum = $max
    $number.Font = $Fonts.Body
    $number.Width = S 72
    $number.Name = $setting
    $number.BorderStyle = 'FixedSingle'
    $card.Controls.Add($label)
    $number.Location = New-Object Drawing.Point(($label.Left + $label.PreferredWidth + (S 8)), (S $y))
    $tail = New-Label $after $Fonts.Body 'muted'
    $tail.Location = New-Object Drawing.Point(($number.Right + (S 8)), (S ($y + 3)))
    $card.Controls.Add($number); $card.Controls.Add($tail)
    $number.Add_ValueChanged({ if (-not $App.Filling) { Update-Setting $this.Name ([int]$this.Value) } })
    $UI["Num$setting"] = $number
}

# Modo autónomo.
$autoCard = New-SettingsCard 'Modo autónomo' 'Qué hago solo, sin preguntarte.' 404
$UI.ChkAuto = New-Object Windows.Forms.CheckBox
$UI.ChkAuto.Text = 'Limpiar solo lo que está en nivel Automático, sin preguntar'
$UI.ChkAuto.AutoSize = $true; $UI.ChkAuto.Font = $Fonts.Body
$UI.ChkAuto.Location = New-Object Drawing.Point((S 22), (S 80))
$UI.ChkAuto.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'AutoLimpieza' $this.Checked; Update-Home } })
$UI.ChkTray = New-Object Windows.Forms.CheckBox
$UI.ChkTray.Text = 'Quedarme en la bandeja y arrancar con Windows'
$UI.ChkTray.AutoSize = $true; $UI.ChkTray.Font = $Fonts.Body
$UI.ChkTray.Location = New-Object Drawing.Point((S 22), (S 112))
$UI.ChkTray.Add_CheckedChanged({ if (-not $App.Filling) { Set-Autonomy $this.Checked } })
$trayNote = New-Label 'Mido el espacio libre cada 30 minutos, limpio cuando hace falta y te aviso con una notificación.' $Fonts.Small 'muted'
$trayNote.Location = New-Object Drawing.Point((S 42), (S 138))
$autoCard.Controls.AddRange(@($UI.ChkAuto, $UI.ChkTray, $trayNote))
New-NumberRow $autoCard 174 'Limpiar también cuando queden menos de' 'GB libres en el disco del sistema' 'UmbralGB' 1 2000
New-NumberRow $autoCard 212 'Vaciar de la Papelera lo que tenga más de' 'días (0 = nunca)' 'DiasPapelera' 0 365
New-NumberRow $autoCard 250 'Borrar definitivamente de la cuarentena después de' 'días' 'DiasCuarentena' 1 365
New-NumberRow $autoCard 288 'Sugerir archivos que no usás hace más de' 'días' 'DiasSinUso' 7 3650
$UI.ChkQuiet = New-Object Windows.Forms.CheckBox
$UI.ChkQuiet.Text = 'No molestar mientras jugás, presentás o usás algo en pantalla completa'
$UI.ChkQuiet.AutoSize = $true; $UI.ChkQuiet.Font = $Fonts.Body
$UI.ChkQuiet.Location = New-Object Drawing.Point((S 22), (S 330))
$UI.ChkQuiet.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'NoMolestar' $this.Checked } })
$UI.ChkHotkey = New-Object Windows.Forms.CheckBox
$UI.ChkHotkey.Text = 'Abrirme con Ctrl+Alt+L desde cualquier lado'
$UI.ChkHotkey.AutoSize = $true; $UI.ChkHotkey.Font = $Fonts.Body
$UI.ChkHotkey.Location = New-Object Drawing.Point((S 22), (S 362))
$UI.ChkHotkey.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'AtajoGlobal' $this.Checked; Set-HotKey $this.Checked } })
$autoCard.Controls.AddRange(@($UI.ChkQuiet, $UI.ChkHotkey))

# Niveles por categoría.
$levelCard = New-SettingsCard 'Qué hacer con cada categoría' 'Automático: lo hago solo.  Sugerido: te lo muestro y decidís vos.  Nunca: no lo toco.' (84 + 38 * $Categories.Count)
$UI.LevelCombos = @{}
$y = 80
foreach ($key in $Categories.Keys) {
    $info = $Categories[$key]
    $name = New-Label $info.Nombre $Fonts.Body
    $name.Location = New-Object Drawing.Point((S 22), (S ($y + 4)))
    $kind = New-Label $(if ($info.Tipo -eq 'cache') { 'caché' } else { 'sugerencia' }) $Fonts.Small 'muted'
    $kind.Location = New-Object Drawing.Point((S 270), (S ($y + 6)))
    $combo = New-Object Windows.Forms.ComboBox
    $combo.DropDownStyle = 'DropDownList'
    $combo.Font = $Fonts.Body
    $combo.Width = S 150
    $combo.Name = $key
    foreach ($level in $LevelNames.Values) { [void]$combo.Items.Add($level) }
    $combo.Location = New-Object Drawing.Point((S 370), (S $y))
    $combo.Add_SelectedIndexChanged({
        if ($App.Filling) { return }
        $settings = Get-Settings
        $settings.Niveles[$this.Name] = @($LevelNames.Keys)[$this.SelectedIndex]
        Save-Settings $settings
        if ($App.Loaded) { Fill-CacheList }
    })
    $levelCard.Controls.AddRange(@($name, $kind, $combo))
    $UI.LevelCombos[$key] = $combo
    $y += 38
}

# Carpetas.
$folderCard = New-SettingsCard 'Carpetas' '' 280
function New-FolderBox($card, [double]$x, [string]$title, [string]$note, [string]$setting) {
    $heading = New-Label $title $Fonts.Strong
    $heading.Location = New-Object Drawing.Point((S $x), (S 54))
    $sub = New-Label $note $Fonts.Small 'muted'
    $sub.Location = New-Object Drawing.Point((S $x), (S 76))
    $box = New-Object Windows.Forms.ListBox
    $box.Font = $Fonts.Body
    $box.BorderStyle = 'FixedSingle'
    $box.IntegralHeight = $false
    $box.Location = New-Object Drawing.Point((S $x), (S 102))
    $box.Size = New-Object Drawing.Size((S 330), (S 116))
    $box.Name = $setting
    $flow = New-Object Windows.Forms.FlowLayoutPanel
    $flow.AutoSize = $true; $flow.WrapContents = $false
    $flow.Location = New-Object Drawing.Point((S ($x - 8)), (S 226))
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
    $flow.Controls.AddRange(@($add, $remove))
    $card.Controls.AddRange(@($heading, $sub, $box, $flow))
    $UI["Box$setting"] = $box
}
New-FolderBox $folderCard 22 'Carpetas vigiladas' 'Ahí busco instaladores viejos, duplicados y archivos grandes.' 'CarpetasVigiladas'
New-FolderBox $folderCard 380 'Nunca tocar' 'Nada dentro de estas carpetas se limpia ni se sugiere.' 'Exclusiones'

# Datos.
$dataCard = New-SettingsCard 'Datos y registro' "Clean IA App $appVersion · los datos se guardan en $dataFolder" 180
$dataFlow = New-Object Windows.Forms.FlowLayoutPanel
$dataFlow.AutoSize = $true; $dataFlow.WrapContents = $false
$dataFlow.Location = New-Object Drawing.Point((S 14), (S 80))
$openLog = New-Button 'Abrir registro' $G.Document $false $false
$openLog.Add_Click({ if ([IO.File]::Exists($logFile)) { Start-Process notepad.exe -ArgumentList ('"{0}"' -f $logFile) } else { Set-Status 'Todavía no hay registro.' } })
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
$dataFlow2 = New-Object Windows.Forms.FlowLayoutPanel
$dataFlow2.AutoSize = $true; $dataFlow2.WrapContents = $false
$dataFlow2.Location = New-Object Drawing.Point((S 14), (S 128))
$monthly = New-Button 'Resumen de los últimos meses' $G.Chart $false $false
$monthly.Add_Click({ Show-MonthlySummary })
$export = New-Button 'Exportar ajustes' $G.Save $false $false
$export.Add_Click({
    $dialog = New-Object Windows.Forms.SaveFileDialog
    $dialog.Filter = 'Ajustes de Clean IA App (*.json)|*.json'
    $dialog.FileName = 'Clean IA App - ajustes.json'
    if ($dialog.ShowDialog($form) -ne 'OK') { return }
    try { Export-AppSettings $dialog.FileName; Set-Status 'Guardé tus ajustes y lo aprendido.' 'accent' } catch { Show-Error $_.Exception.Message }
})
$import = New-Button 'Importar ajustes' $G.Folder $false $false
$import.Add_Click({
    $dialog = New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter = 'Ajustes de Clean IA App (*.json)|*.json'
    if ($dialog.ShowDialog($form) -ne 'OK') { return }
    if (-not (Show-Dialog 'Importar ajustes' 'Reemplazo tus ajustes y lo aprendido por los del archivo. Las rutas que no existan en esta computadora se ignoran.' 'Importar' 'Cancelar')) { return }
    try {
        $settings = Import-AppSettings $dialog.FileName
        Sync-SettingsPage
        Set-Autonomy ([bool]$settings.Bandeja)
        Set-HotKey ([bool]$settings.AtajoGlobal)
        Set-Status 'Listo, importé los ajustes.' 'accent'
    } catch { Show-Error $_.Exception.Message }
})
$dataFlow2.Controls.AddRange(@($monthly, $export, $import))
$dataCard.Controls.AddRange(@($dataFlow, $dataFlow2))

# IA local: opcional, se instala y desinstala desde acá.
$aiCard = New-SettingsCard 'IA local' 'Opcional. Aprende qué sugerencias aceptás y elige el mejor momento para limpiar. Funciona sin internet.' 176
$UI.ModelStatus = New-Label '' $Fonts.Body
$UI.ModelStatus.Location = New-Object Drawing.Point((S 22), (S 78))
$UI.ModelDetail = New-Label '' $Fonts.Small 'muted'
$UI.ModelDetail.Location = New-Object Drawing.Point((S 22), (S 102))
$aiFlow = New-Object Windows.Forms.FlowLayoutPanel
$aiFlow.AutoSize = $true; $aiFlow.WrapContents = $false
$aiFlow.Location = New-Object Drawing.Point((S 14), (S 126))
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
$updateCard = New-SettingsCard 'Actualizaciones' "Tenés la versión $appVersion. Las versiones nuevas se publican en GitHub." 196
$UI.ChkUpdate = New-Object Windows.Forms.CheckBox
$UI.ChkUpdate.Text = 'Instalar solo las versiones nuevas cuando salgan'
$UI.ChkUpdate.AutoSize = $true; $UI.ChkUpdate.Font = $Fonts.Body
$UI.ChkUpdate.Location = New-Object Drawing.Point((S 22), (S 80))
$UI.ChkUpdate.Add_CheckedChanged({ if (-not $App.Filling) { Update-Setting 'ActualizarSolo' $this.Checked } })
$updateNote = New-Label 'Me fijo cada 6 horas. Me cierro, me actualizo y me vuelvo a abrir. Si me instalaste para todos los usuarios, Windows te pide permiso.' $Fonts.Small 'muted'
$updateNote.Location = New-Object Drawing.Point((S 42), (S 106))
$updateFlow = New-Object Windows.Forms.FlowLayoutPanel
$updateFlow.AutoSize = $true; $updateFlow.WrapContents = $false
$updateFlow.Location = New-Object Drawing.Point((S 14), (S 138))
$checkNow = New-Button 'Buscar ahora' $G.Refresh $false $false
$checkNow.Add_Click({
    if (-not $launcherPath) { Set-Status 'Las actualizaciones funcionan solo desde CleanIAApp.exe.' 'warn'; return }
    Start-UpdateCheck $true
})
$repoLink = New-Object Windows.Forms.LinkLabel
$repoLink.Text = ($repoUrl -replace '^https://', '')
$repoLink.AutoSize = $true; $repoLink.Font = $Fonts.Body; $repoLink.UseMnemonic = $false
$repoLink.LinkBehavior = 'HoverUnderline'
$repoLink.Margin = Pad 14 9 0 0
$repoLink.Add_LinkClicked({ Start-Process $repoUrl })
$updateFlow.Controls.AddRange(@($checkNow, $repoLink))
$updateCard.Controls.AddRange(@($UI.ChkUpdate, $updateNote, $updateFlow))

Add-Stack $scroll @($autoCard, (New-Box 'Top' 14), $aiCard, (New-Box 'Top' 14), $levelCard, (New-Box 'Top' 14), $folderCard, (New-Box 'Top' 14), $updateCard, (New-Box 'Top' 14), $dataCard)
Add-Stack $page @($header.Panel, $scroll)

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
New-ContextMenu $UI.QuarantineList $false $false

# ---------------------------------------------------------------- Armado final

Add-Stack $form @($sidebar, $main)
$UI.TrimTimer = New-Object Windows.Forms.Timer
$UI.TrimTimer.Interval = 10 * 1000
$UI.TrimTimer.Add_Tick({
    $UI.TrimTimer.Stop()
    if (-not $form.Visible -and -not $App.Job) { try { [void][Frugal]::Trim() } catch { } }
})
$UI.JobTimer = New-Object Windows.Forms.Timer
$UI.JobTimer.Interval = 120
$UI.JobTimer.Add_Tick({ Complete-Work })

# ---------------------------------------------------------------- Navegación y vistas

function Show-Page([string]$name) {
    if (-not $UI.Pages.Contains($name)) { return }
    $App.Page = $name
    foreach ($key in $UI.Pages.Keys) { $UI.Pages[$key].Visible = ($key -eq $name) }
    foreach ($key in $UI.Nav.Keys) { $UI.Nav[$key].Selected = ($key -eq $name) }
    if ($name -eq 'Cuarentena') { Fill-QuarantineList }
    if ($name -eq 'Disco') { Update-DriveCombo; Update-RecycleCard; Update-VDiskCard }
    if ($name -eq 'Inicio') { Update-Home }
}

function Update-Views {
    Fill-CacheList
    Fill-SuggestionList
    Fill-QuarantineList
    Update-Home
}

function Update-Badges {
    $count = @($App.Suggestions).Count
    $UI.Nav['Sugerencias'].Badge = if ($count) { [string]$count } else { '' }
    $quarantined = @(Get-Quarantine).Count
    $UI.Nav['Cuarentena'].Badge = if ($quarantined) { [string]$quarantined } else { '' }
    $UI.Nav['Sugerencias'].Invalidate(); $UI.Nav['Cuarentena'].Invalidate()
}

function Update-Home {
    $settings = Get-Settings
    $p = $App.P

    # Estado del modo autónomo.
    $autonomous = [bool]$settings.Bandeja
    $UI.AutoBanner.Visible = -not $autonomous
    $UI.AutoBannerGap.Visible = -not $autonomous
    $last = if ($settings.UltimaAutoLimpieza) { Format-Age ([DateTime]::Parse($settings.UltimaAutoLimpieza)) } else { 'nunca' }
    $UI.HomeHeader.Subtitle.Text = if ($autonomous -and $settings.AutoLimpieza) { "Modo autónomo activo · última limpieza automática: $last" }
                                   elseif ($autonomous) { 'Modo autónomo activo, pero la limpieza automática está apagada en Ajustes.' }
                                   else { "Modo autónomo apagado · última limpieza completa: $last" }
    $UI.AutoState.Text = if ($autonomous -and -not $settings.AutoLimpieza) { "Limpieza automática apagada`nÚltima limpieza: $last" } elseif ($autonomous) { "Piloto automático activo`nÚltima limpieza: $last" } else { 'Piloto automático apagado' }
    $UI.AutoState.Font = $Fonts.Small

    # Disco del sistema.
    $drive = New-Object IO.DriveInfo($systemRoot)
    $free = $drive.AvailableFreeSpace; $total = $drive.TotalSize
    $UI.HeroCaption.Text = "Disco del sistema ($($systemRoot.TrimEnd('\')))"
    $UI.HeroValue.Text = "$(Format-Size $free) libres de $(Format-Size $total)"
    $UI.HeroBar.Value = 1 - $free / [double]$total
    $low = $free -lt [long]$settings.UmbralGB * 1GB
    $UI.HeroBar.Tag = if ($low) { 'warn' } else { '' }
    $UI.HeroBar.ForeColor = if ($low) { $p.Warn } else { $p.Accent }
    $forecast = $null
    try { $forecast = Get-Forecast $systemRoot } catch { }
    $UI.HeroForecast.Tag = 'muted'
    if (-not $forecast) {
        $UI.HeroForecast.Text = if ($autonomous) { 'Estoy midiendo cómo cambia tu espacio. En unos días te digo a qué ritmo se llena.' }
                                else { 'Con el modo autónomo mido el disco cada media hora y te aviso antes de que se llene.' }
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
        $ready = @($App.CacheRows | Where-Object { -not $_.Abierta -and $_.Bytes -gt 0 })
        $UI.Stats['Listo para limpiar'].Value.Text = Format-Size ([long](($ready | Measure-Object Bytes -Sum).Sum))
        $UI.Stats['Listo para limpiar'].Detail.Text = "en $($ready.Count) orígenes"
        $suggestions = @($App.Suggestions)
        $UI.Stats['Sugerencias'].Value.Text = Format-Size ([long](($suggestions | Measure-Object Bytes -Sum).Sum))
        $UI.Stats['Sugerencias'].Detail.Text = if ($suggestions.Count -eq 1) { '1 para revisar' } else { "$($suggestions.Count) para revisar" }
    } else {
        $UI.Stats['Listo para limpiar'].Value.Text = '…'; $UI.Stats['Listo para limpiar'].Detail.Text = 'analizando'
        $UI.Stats['Sugerencias'].Value.Text = '…'; $UI.Stats['Sugerencias'].Detail.Text = 'analizando'
    }
    $quarantine = @(Get-Quarantine)
    $UI.Stats['En cuarentena'].Value.Text = Format-Size ([long](($quarantine | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum))
    $UI.Stats['En cuarentena'].Detail.Text = if ($quarantine.Count) { "$($quarantine.Count) elementos · se borran solos" } else { 'vacía' }
    $UI.Stats['Liberado este mes'].Value.Text = Format-Size (Get-FreedThisMonth)
    $UI.Stats['Liberado este mes'].Detail.Text = (Get-Culture).DateTimeFormat.GetMonthName((Get-Date).Month)

    Update-DrivesCard
    Fill-ActivityList
    Update-Badges
}

function Update-DrivesCard {
    $UI.Drives.SuspendLayout()
    foreach ($old in @($UI.Drives.Controls)) { $old.Dispose() }
    $UI.Drives.Controls.Clear()
    $y = 0
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if (-not $drive.IsReady -or $drive.DriveType -notin 'Fixed', 'Removable') { continue }
        $label = if ($drive.VolumeLabel) { "$($drive.Name.TrimEnd('\'))  $($drive.VolumeLabel)" } else { $drive.Name.TrimEnd('\') }
        $name = New-Label $label $Fonts.Strong
        $name.Location = New-Object Drawing.Point(0, $y)
        $info = New-Label "$(Format-Size $drive.AvailableFreeSpace) libres de $(Format-Size $drive.TotalSize)" $Fonts.Small 'muted'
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
        if ($row.Bytes -le 0) { continue }
        $level = Get-CategoryLevel $settings $row.Categoria
        $item = New-Object Windows.Forms.ListViewItem($row.Nombre)
        $item.UseItemStyleForSubItems = $false
        $item.Group = $groups[$row.Categoria]
        $item.Tag = $row
        $item.ToolTipText = ($row.Entrada.Rutas -join "`n")
        [void](Add-Cell $item (Format-Size $row.Bytes) ([long]$row.Bytes))
        [void](Add-Cell $item ('{0:N0}' -f $row.Archivos) ([long]$row.Archivos))
        $state = if ($row.Abierta) { 'Abierta · se omite' } elseif ($level -eq 'Automatico') { 'Automático' } elseif ($level -eq 'Sugerido') { 'Manual' } else { 'Nunca' }
        $cell = Add-Cell $item $state
        $cell.ForeColor = if ($row.Abierta) { $App.P.Warn } elseif ($level -eq 'Automatico') { $App.P.Accent } else { $App.P.Muted }
        $item.Checked = (-not $row.Abierta) -and $level -ne 'Nunca'
        [void]$list.Items.Add($item)
    }
    $list.EmptyText = if ($App.Loaded) { 'No hay cachés para limpiar. Todo en orden.' } else { 'Analizando…' }
    $list.SortBy(1, $true)
    $list.EndUpdate()
    $list.FitColumns()
    $App.Filling = $false
    Update-CleanSummary
}

function Update-CleanSummary {
    $rows = @(Get-ListTags $UI.CacheList)
    $bytes = [long](($rows | Measure-Object Bytes -Sum).Sum)
    $UI.CleanSummary.Text = if ($rows.Count) { "Seleccionado: $(Format-Size $bytes) en $($rows.Count) orígenes. Las apps abiertas se omiten." }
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
        if ($groups.Contains($suggestion.Categoria)) { $item.Group = $groups[$suggestion.Categoria] }
        $item.Tag = $suggestion
        $item.ToolTipText = (@($suggestion.Rutas) -join "`n")
        [void](Add-Cell $item $suggestion.Motivo)
        [void](Add-Cell $item (Format-Size $suggestion.Bytes) ([long]$suggestion.Bytes))
        [void](Add-Cell $item (Format-Age $suggestion.UltimoUso) ([int]$suggestion.Dias))
        $cell = Add-Cell $item $suggestion.Confianza ([int]$suggestion.Puntaje)
        $cell.ForeColor = switch ($suggestion.Confianza) { 'Alta' { $App.P.Accent } 'Media' { $App.P.Ink } default { $App.P.Muted } }
        $item.Checked = $suggestion.Confianza -eq 'Alta'
        [void]$list.Items.Add($item)
    }
    $list.EmptyText = if ($App.Loaded) { 'No encontré nada para sugerirte. Volvé en unos días.' } else { 'Analizando…' }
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
    $UI.PromoBanner.Visible = [bool]$category
    $UI.PromoGap.Visible = [bool]$category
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
    Update-Badges
}

# ---------------------------------------------------------------- Acciones

$refreshWork = @'
$settings = Get-Settings
try { Add-FreeSpaceSample } catch { }
$catalog = @(Get-CacheCatalog $settings)
$rows = @(Measure-Catalog $catalog $progress)
$progress.Total = 0
$progress.Texto = 'Buscando sugerencias…'
$suggestions = @(Get-Suggestions $settings $progress)
[pscustomobject]@{ Caches = $rows; Sugerencias = $suggestions }
'@

function Start-Refresh([bool]$notify = $false) {
    $App.NotifyAfterRefresh = $notify
    [void](Start-Work 'Analizando cachés y buscando sugerencias…' $refreshWork $null {
        param($result)
        $data = $result | Select-Object -Last 1
        $App.CacheRows = @($data.Caches)
        $App.Suggestions = @($data.Sugerencias)
        $App.Loaded = $true
        Update-Views
        if ($App.AfterRefreshStatus) { Set-Status $App.AfterRefreshStatus 'accent'; $App.AfterRefreshStatus = $null }
        if ($App.NotifyAfterRefresh) { Send-SuggestionNotice }
    })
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
    [void](Start-Work 'Limpiando cachés…' '@(Invoke-CacheClean @($entrada) $progress ''Manual'')' $rows {
        param($results)
        $freed = [long](($results | Measure-Object Bytes -Sum).Sum)
        $skipped = @($results | Where-Object Omitida).Count
        $failed = [int](($results | Measure-Object Fallidos -Sum).Sum)
        $text = "Liberé $(Format-Size $freed)."
        if ($skipped) { $text += " Omití $skipped porque estaban abiertas." }
        if ($failed) { $text += " $failed archivos estaban en uso y quedaron." }
        $App.AfterRefreshStatus = $text
        Start-Refresh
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
    Fill-SuggestionList
    Update-Home
    Set-Status 'Descartado. Si lo descartás otra vez, no te lo vuelvo a sugerir.' 'accent'
}

function Invoke-Restore {
    $items = @(Get-ListTags $UI.QuarantineList)
    if (-not $items.Count) { $items = @(Get-ListTags $UI.QuarantineList $false) }
    if (-not $items.Count) { Set-Status 'Marcá lo que querés restaurar.' 'warn'; return }
    $errors = @()
    foreach ($entry in $items) {
        try { Restore-Quarantine $entry.Id } catch { $errors += "• $($entry.Nombre): $($_.Exception.Message)" }
    }
    Fill-QuarantineList
    Update-Home
    if ($errors.Count) { Show-Error ("No pude restaurar:`n" + ($errors -join "`n")) }
    else { Set-Status "Restauré $($items.Count) $(if ($items.Count -eq 1) { 'elemento' } else { 'elementos' }) a su lugar." 'accent' }
}

function Invoke-QuarantineDelete([bool]$all) {
    $items = @(if ($all) { Get-Quarantine } else { Get-ListTags $UI.QuarantineList })
    if (-not $all -and -not $items.Count) { $items = @(Get-ListTags $UI.QuarantineList $false) }
    if (-not $items.Count) { Set-Status $(if ($all) { 'La cuarentena ya está vacía.' } else { 'Marcá lo que querés eliminar.' }) 'warn'; return }
    $bytes = [long](($items | ForEach-Object { [long]$_.Bytes } | Measure-Object -Sum).Sum)
    $text = "Se van a borrar para siempre $($items.Count) elementos ($(Format-Size $bytes)). Esto no se puede deshacer."
    if (-not (Show-Dialog 'Eliminar definitivamente' $text 'Eliminar' 'Cancelar' $true)) { return }
    $ids = @($items | ForEach-Object { $_.Id })
    [void](Start-Work 'Eliminando de la cuarentena…' 'foreach ($id in $entrada) { $progress.Texto = "Eliminando…"; Remove-Quarantine $id }' $ids {
        param($r)
        Fill-QuarantineList
        Update-Home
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
        [void]$UI.DiskDrive.Items.Add("$($drive.Name.TrimEnd('\'))  ·  $(Format-Size $drive.AvailableFreeSpace) libres de $(Format-Size $drive.TotalSize)")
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
    Write-CleanupLog 'Papelera (Manual)' $entrada.Root $purged.Bytes "$($purged.Items) elementos de más de $($entrada.Days) días"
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
    $text = "Se van a borrar para siempre $('{0:N0}' -f $usage.Items) elementos ($(Format-Size $usage.Bytes)) de la Papelera de $($root.TrimEnd('\'))."
    if (-not (Show-Dialog 'Vaciar la Papelera' $text 'Vaciar' 'Cancelar' $true)) { return }
    try {
        [DriveRecycleBin]::Empty($form.Handle, $root)
        Write-CleanupLog 'Papelera (Manual)' $root $usage.Bytes "$($usage.Items) elementos"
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
    $text = "$($result.Folder)  ·  $(Format-Size $result.Used) en $($result.Entries.Count) elementos"
    if ($result.Skipped) { $text += "  ·  $($result.Skipped) sin acceso" }
    $UI.DiskSummary.Text = $text
}

# ---- Discos de WSL y Docker

function Update-VDiskCard {
    $disks = @()
    try { $disks = @(Get-VirtualDisks) } catch { }
    $App.VirtualDisks = $disks
    $UI.VDisk.Visible = [bool]$disks.Count
    $UI.VDiskGap.Visible = [bool]$disks.Count
    if (-not $disks.Count) { return }
    $total = [long](($disks | Measure-Object Bytes -Sum).Sum)
    $names = ($disks | ForEach-Object Nombre) -join ', '
    $UI.VDiskDetail.Text = "$(Format-Size $total) en $names. No se achican solos cuando borrás cosas adentro."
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

# ---- Resumen mensual

function Show-MonthlySummary {
    $months = @(Get-MonthlyFreed 6)
    $max = [long](($months | Measure-Object Bytes -Maximum).Maximum)
    $total = [long](($months | Measure-Object Bytes -Sum).Sum)
    $panel = New-Object Windows.Forms.Panel
    $panel.Size = New-Object Drawing.Size((S 420), (S (30 * $months.Count)))
    $y = 0
    foreach ($month in $months) {
        $name = New-Label ((Get-Culture).TextInfo.ToTitleCase($month.Nombre)) $Fonts.Body
        $name.Location = New-Object Drawing.Point(0, (S $y))
        $bar = New-Object UsageBar
        $bar.Location = New-Object Drawing.Point((S 100), (S ($y + 7)))
        $bar.Size = New-Object Drawing.Size((S 210), (S 10))
        $bar.Value = if ($max -gt 0) { $month.Bytes / $max } else { 0 }
        $size = New-Label (Format-Size $month.Bytes) $Fonts.Body 'muted'
        $size.Location = New-Object Drawing.Point((S 322), (S $y))
        $panel.Controls.AddRange(@($name, $bar, $size))
        $y += 30
    }
    $text = if ($total -gt 0) { "En los últimos $($months.Count) meses liberé $(Format-Size $total)." } else { 'Todavía no liberé espacio en estos meses.' }
    [void](Show-Dialog 'Lo que liberé' $text 'Cerrar' '' $false $panel)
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
        $UI.LevelCombos[$key].SelectedIndex = [array]::IndexOf(@($LevelNames.Keys), (Get-CategoryLevel $settings $key))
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
$UI.Tray.Text = 'Clean IA App'
$UI.Tray.Icon = if ($launcherIcon) { $launcherIcon } else { [Drawing.SystemIcons]::Application }
$trayMenu = New-Object Windows.Forms.ContextMenuStrip
$trayMenu.Font = $Fonts.Body
$trayOpen = $trayMenu.Items.Add('Abrir Clean IA App')
$trayOpen.Font = $Fonts.Strong
$trayOpen.Add_Click({ Show-Main })
$trayClean = $trayMenu.Items.Add('Limpiar ahora')
$trayClean.Add_Click({ Invoke-CleanNow })
[void]$trayMenu.Items.Add('-')
$trayExit = $trayMenu.Items.Add('Salir')
$trayExit.Add_Click({ Request-Exit })
$UI.Tray.ContextMenuStrip = $trayMenu
$App.Menus.Add($trayMenu)
$UI.Tray.Add_MouseClick({ if ($_.Button -eq 'Left') { Show-Main } })
$UI.Tray.Add_BalloonTipClicked({
    Show-Main
    if ($App.BalloonPage) { Show-Page $App.BalloonPage }
    if ($App.ShowMonthly) { $App.ShowMonthly = $false; Show-MonthlySummary }
})

# Juegos, presentaciones o algo en pantalla completa: no interrumpo.
function Test-DoNotDisturb {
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

$UI.AutoTimer = New-Object Windows.Forms.Timer
$UI.AutoTimer.Interval = 2 * 60 * 1000
$UI.AutoTimer.Add_Tick({ Invoke-AutonomyTick })

function Invoke-AutonomyTick {
    $UI.AutoTimer.Interval = 30 * 60 * 1000
    if ($App.Job) { return }
    $settings = Get-Settings
    try { Add-FreeSpaceSample } catch { }
    # Mientras juegás o presentás no limpio: el disco y la CPU son tuyos. Vuelvo a mirar en 30 minutos.
    if (Test-DoNotDisturb) { return }
    Send-MonthlySummary $settings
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
    Show-Balloon "Resumen de $($previous.Nombre)" "Liberé $(Format-Size $previous.Bytes) en $($previous.Nombre). Tocá para ver los últimos meses." 'Inicio'
    $App.ShowMonthly = $true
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

function Show-Main {
    if (-not $form.Visible) { $form.Show() }
    if ($form.WindowState -eq 'Minimized') { $form.WindowState = 'Normal' }
    $form.Activate()
    if (-not $App.Loaded -and -not $App.Job) { Start-Refresh }
}

function Save-WindowState {
    $bounds = if ($form.WindowState -eq 'Normal') { $form.Bounds } else { $form.RestoreBounds }
    $settings = Get-Settings
    $settings.Ventana = @{ Ancho = $bounds.Width; Alto = $bounds.Height; Maximizada = ($form.WindowState -eq 'Maximized') }
    Save-Settings $settings
}

function Request-Exit {
    if ($App.Job) {
        $App.ExitAfterJob = $true
        if ($UI.Tray.Visible) { Show-Balloon 'Clean IA App' 'Termino lo que estoy haciendo y me cierro.' }
        Set-Status 'Termino lo que estoy haciendo y me cierro.' 'warn'
        return
    }
    Exit-App
}

function Exit-App {
    $App.Exiting = $true
    try { if ($form.Visible) { Save-WindowState } } catch { }
    $UI.AutoTimer.Stop(); $UI.ShowTimer.Stop(); $UI.UpdateTimer.Stop(); $UI.TrimTimer.Stop()
    Set-HotKey $false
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
$form.Add_KeyDown({ if ($_.KeyCode -eq 'F5') { if ($App.Page -eq 'Disco') { $UI.DiskScan.PerformClick() } else { Start-Refresh } } })
$form.Add_Shown({
    [WindowAppearance]::SetDarkTitleBar($form.Handle, $App.Dark)
    if (-not $App.Loaded -and -not $App.Job) { Start-Refresh }
})

# ---------------------------------------------------------------- Actualizaciones

$UI.UpdateTimer = New-Object Windows.Forms.Timer
$UI.UpdateTimer.Interval = 60 * 1000
$UI.UpdateTimer.Add_Tick({ Invoke-UpdateTick })

function Invoke-UpdateTick {
    if ($App.Update) { Complete-UpdateCheck; return }
    if ($App.PendingUpdate) { Install-Update; return }
    $settings = Get-Settings
    if (-not $settings.ActualizarSolo -or -not $launcherPath) { return }
    $last = $settings.UltimaBusquedaActualizacion
    if ($last -and ((Get-Date) - [DateTime]::Parse($last)).TotalHours -lt 6) { return }
    Start-UpdateCheck $false
}

# La búsqueda y la descarga van en otro hilo, aparte de los trabajos de limpieza.
function Start-UpdateCheck([bool]$manual) {
    if ($App.Update -or $App.PendingUpdate) { return }
    $settings = Get-Settings
    Update-Setting 'UltimaBusquedaActualizacion' (Get-Date).ToString('o')
    $request = @{ Exe = $launcherPath; Version = $appVersion; Forzar = $manual; Fallida = $settings.ActualizacionFallida }
    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.Open()
    $runspace.SessionStateProxy.SetVariable('entrada', $request)
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    [void]$shell.AddScript($motorScript + "`r`nFind-Update `$entrada")
    $App.Update = @{ Shell = $shell; Runspace = $runspace; Handle = $shell.BeginInvoke(); Manual = $manual }
    $UI.UpdateTimer.Interval = 1000
    $UI.UpdateTimer.Start()
    if ($manual) { Set-Status 'Buscando versiones nuevas…' }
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
    if ($failure -or -not $result) {
        # Sin conexión o con GitHub ocupado no espero las 6 horas: vuelvo a probar en una.
        Update-Setting 'UltimaBusquedaActualizacion' (Get-Date).AddHours(-5).ToString('o')
        if ($failure -match '\((403|429)\)') { $failure = 'GitHub recibió demasiadas consultas desde tu conexión. Probá de nuevo en una hora.' }
        if ($check.Manual) { Set-Status "No pude buscar versiones nuevas: $failure" 'warn' }
        return
    }
    switch ($result.Estado) {
        'Descargada' {
            if ($check.Manual -and -not (Show-Dialog 'Hay una versión nueva' "Está la versión $($result.Version). Me cierro, la instalo y me vuelvo a abrir solo." 'Instalar' 'Más tarde')) {
                try { Remove-Item -LiteralPath $result.Archivo -Force } catch { }
                Set-Status "La versión $($result.Version) queda para más tarde."
                return
            }
            $App.PendingUpdate = $result
            Install-Update
        }
        'SinVersion' { if ($check.Manual) { Set-Status 'Esta copia no tiene número de versión.' 'warn' } }
        default { if ($check.Manual) { Set-Status "Tenés la última versión ($appVersion)." 'accent' } }
    }
}

function Install-Update {
    $update = $App.PendingUpdate
    # Si estoy limpiando, espero a terminar: el temporizador vuelve a intentar cada minuto.
    if (-not $update -or $App.Job) { return }
    # Tampoco me cierro en medio de un juego o una presentación.
    if (-not $form.Visible -and (Test-DoNotDisturb)) { return }
    $App.PendingUpdate = $null
    $reopen = if ($form.Visible) { '' } else { '--bandeja' }
    try { Start-UpdateInstall $update $launcherPath $reopen $PID }
    catch { Set-Status "No pude instalar la versión $($update.Version): $($_.Exception.Message)" 'warn'; return }
    Exit-App
}

$UI.ShowTimer = New-Object Windows.Forms.Timer
$UI.ShowTimer.Interval = 400
$UI.ShowTimer.Add_Tick({ if ($App.ShowEvent -and $App.ShowEvent.WaitOne(0)) { Show-Main } })

# ---------------------------------------------------------------- Inicio de la app

$dark = if ($null -ne $startSettings.TemaOscuro) { [bool]$startSettings.TemaOscuro } else { Get-SystemDark }
$App.Filling = $true
Set-Theme $dark
$App.Filling = $false
Sync-SettingsPage
Show-Page 'Inicio'

if ($captureDir) {
    # Capturas de cada página en tema claro y oscuro, para revisar el diseño.
    [void][IO.Directory]::CreateDirectory($captureDir)
    $form.StartPosition = 'Manual'
    $form.Location = New-Object Drawing.Point(0, 0)
    $form.Size = New-Object Drawing.Size((S 1180), (S 760))
    $form.WindowState = 'Normal'
    $form.ShowInTaskbar = $false
    $form.Show()
    $settings = Get-Settings
    $App.CacheRows = @(Measure-Catalog @(Get-CacheCatalog $settings) $null)
    $App.Suggestions = @(Get-Suggestions $settings $null)
    $App.Loaded = $true
    $App.DiskResult = [DriveUsage]::ScanAsync((Get-DownloadsFolder)).GetAwaiter().GetResult()
    $App.DiskFolder = $App.DiskResult.Folder
    foreach ($theme in @($false, $true)) {
        Set-Theme $theme
        Fill-DiskList
        foreach ($name in 'Inicio', 'Limpieza', 'Sugerencias', 'Disco', 'Cuarentena', 'Ajustes') {
            Show-Page $name
            Set-Status 'Vista previa de captura.'
            [Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 150
            [Windows.Forms.Application]::DoEvents()
            $bitmap = New-Object Drawing.Bitmap($form.ClientSize.Width, $form.ClientSize.Height)
            foreach ($top in @($sidebar, $main)) { $top.DrawToBitmap($bitmap, $top.Bounds) }
            $file = Join-Path $captureDir ('{0}-{1}.png' -f $(if ($theme) { 'oscuro' } else { 'claro' }), $name)
            $bitmap.Save($file, [Drawing.Imaging.ImageFormat]::Png)
            $bitmap.Dispose()
        }
    }
    $App.Exiting = $true
    $form.Close()
    $UI.Tray.Dispose()
    return
}

$settings = Get-Settings
# Si el .exe se movió o se instaló en otra carpeta, el arranque con Windows pasa a apuntar al actual.
if ($settings.Bandeja) { Set-StartWithWindows $true }
$UI.Tray.Visible = [bool]$settings.Bandeja -or $modeTray
if ($settings.Bandeja -or $modeTray) { $UI.AutoTimer.Start() }
if ($settings.AtajoGlobal -and -not $captureDir) { Set-HotKey $true }
try {
    $recovered = Repair-Quarantine
    if ($recovered) { $App.AfterRefreshStatus = "Encontré $recovered $(if ($recovered -eq 1) { 'elemento' } else { 'elementos' }) en la cuarentena que no figuraban en la lista. Ya los podés restaurar." }
} catch { }
$outcome = Get-UpdateOutcome
if ($outcome) {
    if ($outcome.Ok) {
        Update-Setting 'ActualizacionFallida' $null
        $App.AfterRefreshStatus = "Me actualicé a la versión $appVersion."
        if ($modeTray) { Show-Balloon 'Clean IA App' "Me actualicé a la versión $appVersion." }
    } else {
        Update-Setting 'ActualizacionFallida' @{ Version = $outcome.Version; Fecha = (Get-Date).ToString('o') }
        $text = "No pude instalar la versión $($outcome.Version): $($outcome.Mensaje) Vuelvo a probar en 3 días."
        if ($modeTray) { Show-Balloon 'Clean IA App' $text } else { $App.AfterRefreshStatus = $text }
    }
}
$UI.UpdateTimer.Start()
$UI.ShowTimer.Start()
$App.Context = New-Object Windows.Forms.ApplicationContext
if (-not $modeTray) { $form.Show() } else { Request-Trim }
[Windows.Forms.Application]::Run($App.Context)
