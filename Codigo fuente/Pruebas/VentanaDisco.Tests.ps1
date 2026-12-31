# La página Disco de la ventana en C#. Lo que se mueve es una carpeta de prueba; en la otra unidad queda en una carpeta propia que se borra al terminar.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) { Add-Type -Path (& (Join-Path $source 'Fuentes.ps1')) -ReferencedAssemblies System.Windows.Forms, System.Drawing }
    foreach ($file in 'Motor.ps1', 'Aplicaciones.ps1', 'Optimizar.ps1') { . (Join-Path $source $file) }
    $box = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'PruebaCIA-disco'; if ([IO.Directory]::Exists($box)) { [void][FileTools]::DeleteTree($box) }; $dataFolder = "$box\datos"; [void][IO.Directory]::CreateDirectory($dataFolder)
    $usual = [Mover]::Place; [Mover]::Place = 'NitroSweep - Prueba ' + [guid]::NewGuid().ToString('N').Substring(0, 8); $here = [IO.Path]::GetPathRoot($box)
    $other = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' -and $_.Name -ne $here -and $_.AvailableFreeSpace -gt 2GB } | ForEach-Object { $_.Name })[0]
    function New-Models([string]$root) { foreach ($name in 'modelos\a.bin', 'modelos\sub\b.bin', 'config.json') { $path = "$root\$name"; [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)); [IO.File]::WriteAllText($path, "contenido de $name " + ('x' * 5000)) } }
    $says = [Action[string]] { }
}
AfterAll { if ($other -and [IO.Directory]::Exists("$other$([Mover]::Place)")) { [void][FileTools]::DeleteTree("$other$([Mover]::Place)") }; [Mover]::Place = $usual; [void][FileTools]::DeleteTree($box) }

Describe 'Llevar a otro disco en C#' {
    It 'rechaza lo mismo que el motor' {
        $paths = @('C:\', $env:SystemRoot, $userProfile, $localAppData, (Get-DownloadsFolder), "$localAppData\Temp", $dataFolder, "$box\nada", $box, "D:\NitroSweep - Movido\x"); $by = New-Object Mover $dataFolder
        (@($paths | ForEach-Object { "$_ $($by.Can($_))" }) -join ';') | Should -Be (@($paths | ForEach-Object { "$_ $(Test-MovableFolder $_)" }) -join ';'); "$($by.Can($box))" | Should -Be 'True'; "$($by.Can($dataFolder))" | Should -Be 'False'
    }
    It 'mueve, deja un enlace que funciona y lo trae de vuelta sin perder nada' {
        if ($other) {
            $from = "$box\ComfyUI\models"; New-Models $from; $out = "$box\afuera"; New-Models $out; [void](& cmd.exe /d /c "mklink /J `"$from\enlace`" `"$out`""); $was = [FileTools]::Measure($from, 0); $by = New-Object Mover $dataFolder
            $made = $by.Move($from, $other, $says); $made.Target | Should -Be "$other$([Mover]::Place)\models"; "$([Mover]::IsLink($from))" | Should -Be 'True'; [IO.File]::ReadAllText("$from\config.json").StartsWith('contenido de config.json') | Should -BeTrue; [IO.File]::Exists("$($made.Target)\enlace\config.json") | Should -BeTrue
            "$([IO.Directory]::Exists("$from.cia-mudando"))" | Should -Be 'False'; $moved = $by.Moved(); $moved.Count | Should -Be 1; $moved[0].Origen | Should -Be $from
            $by.Back($moved[0].Id, $says); "$([Mover]::IsLink($from))" | Should -Be 'False'; "$([IO.Directory]::Exists($made.Target))" | Should -Be 'False'; [FileTools]::Measure($from, 0).Bytes | Should -Be $was.Bytes; $by.Moved().Count | Should -Be 0; [IO.File]::Exists("$out\config.json") | Should -BeTrue
        }
    }
    It 'si algo la tiene abierta no cambia nada' {
        if ($other) {
            $from = "$box\abierta"; New-Models $from; $held = [IO.File]::Open("$from\config.json", 'Open', 'Read', 'Read'); try { { (New-Object Mover $dataFolder).Move($from, $other, $says) } | Should -Throw } finally { $held.Dispose() }
            "$([Mover]::IsLink($from))" | Should -Be 'False'; [IO.File]::Exists("$from\modelos\a.bin") | Should -BeTrue; "$([IO.Directory]::Exists("$other$([Mover]::Place)\abierta"))" | Should -Be 'False'; (New-Object Mover $dataFolder).Moved().Count | Should -Be 0
        }
    }
}

Describe 'Disco en C#' {
    It 'explica cada ruta igual que el motor' {
        $paths = @('C:\Windows.old\x', 'C:\Windows', 'C:\pagefile.sys', 'C:\hiberfil.sys', 'C:\$Recycle.Bin', "$localAppData\Temp", "$localAppData\Temp\claude", "$localAppData\Packages\x", 'C:\Program Files\Git', 'D:\x\node_modules\a', 'D:\j\steamapps\common\x', 'D:\y\ComfyUI\models\a.safetensors', 'D:\y\ComfyUI\output', 'C:\x\.git\a', 'C:\Users\x\OneDrive - Algo\a', 'D:\cosas', "$env:SystemRoot\notepad.exe", $box)
        foreach ($name in 'a.iso', 'b.zip', 'c.log', 'd.nada') { [IO.File]::WriteAllText("$box\$name", 'x'); $paths += "$box\$name" }; [void][IO.Directory]::CreateDirectory("$box\web\node_modules"); [IO.File]::WriteAllText("$box\web\package.json", '{}'); $paths += "$box\web"
        foreach ($path in $paths) { $old = Get-PathExplanation $path; $new = [PathGuide]::Explain($path); "$path|$($new -join '|')" | Should -Be "$path|$(if ($old) { "$($old.Que)|$($old.Veredicto)|$($old.Consejo)" })" }
    }
    It 'aconseja sobre cada unidad igual que el motor' {
        $now = Get-Date
        foreach ($kind in 'SSD', 'Disco rígido') { foreach ($health in 0, 1) { foreach ($free in 5, 50) { foreach ($broken in -1, 3, 20) { foreach ($days in -1, 5, 40) {
            $last = if ($days -ge 0) { $now.AddDays(-$days) }; $old = @(Get-DriveAdvice ([pscustomobject]@{ Tipo = $kind; Bytes = 100; Libre = $free; Salud = $health; Ultima = $last; Fragmentado = $broken }) $now); $one = New-Object DriveState; $one.Kind = $kind; $one.Bytes = 100; $one.Free = $free; $one.Health = $health; $one.Last = $last; $one.Broken = $broken
            ([Disks]::Advice($one, $now) -join '|') | Should -Be ($old -join '|')
        } } } } }
    }
    It 'solo da por sobrante lo que Windows dejó hace más de diez días' {
        foreach ($name in '$Windows.~BT', '$GetCurrent') { [void][IO.Directory]::CreateDirectory("$box\raiz\$name") }; [IO.Directory]::SetLastWriteTime("$box\raiz\`$Windows.~BT", (Get-Date).AddDays(-20)); @([WindowsSpace]::Leftovers("$box\raiz")) -join ';' | Should -Be "$box\raiz\`$Windows.~BT"
    }
}

Describe 'Lo que pide permiso' {
    It 'no hace nada si la lista cambió, y rechaza lo que no conoce' {
        $place = "$box\permiso"; [void][IO.Directory]::CreateDirectory($place); $order = { param($text) [IO.File]::WriteAllText("$place\lista.json", $text); (Get-FileHash "$place\lista.json").Hash }
        $hash = & $order '{"Lista":[{"Letra":"C: /X"},{"Letra":""}],"Usuario":""}'; [Raised]::Run(@('--permiso', 'optimizar', $place, ('0' * 64))) | Should -Be 5; "$([IO.File]::Exists("$place\resultado.json"))" | Should -Be 'False'
        [Raised]::Run(@('--permiso', 'optimizar', $place, $hash)) | Should -Be 0; $said = [IO.File]::ReadAllText("$place\resultado.json") | ConvertFrom-Json; (@($said.Errores) -join ';') | Should -Be 'Unidad no permitida.;Unidad no permitida.'
        foreach ($pair in @('compactar', '{"Lista":[{"Rutas":["C:\\Windows\\notepad.exe"]}]}', 'Disco no permitido.'), @('windows', '{"Lista":[{"Parte":"otra"}]}', 'Pedido desconocido.'), @('nada', '{"Lista":[{}]}', 'Pedido desconocido.')) { $hash = & $order $pair[1]; [void][Raised]::Run(@('--permiso', $pair[0], $place, $hash)); $said = [IO.File]::ReadAllText("$place\resultado.json") | ConvertFrom-Json; "$($said.Errores[0])" | Should -Be $pair[2] }
    }
}
