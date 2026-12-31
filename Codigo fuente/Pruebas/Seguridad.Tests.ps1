# Pruebas de los filtros de seguridad del motor (Pester 5, Windows PowerShell 5.1).
# Ejecutar desde la carpeta «Codigo fuente»:  powershell -File Pruebas\Ejecutar-Pruebas.ps1

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $windows = $windowsPrefix.TrimEnd('\')
}

Describe 'Test-SafePath' {
    It 'rechaza vacío y nulo' {
        Test-SafePath $null | Should -BeFalse
        Test-SafePath '' | Should -BeFalse
    }

    It 'rechaza la carpeta de Windows con y sin barra final' {
        Test-SafePath $windows | Should -BeFalse
        Test-SafePath ($windows + '\') | Should -BeFalse
        Test-SafePath ($windows.ToLowerInvariant()) | Should -BeFalse
    }

    It 'rechaza lo que está dentro de Windows' {
        Test-SafePath (Join-Path $windows 'System32') | Should -BeFalse
        Test-SafePath (Join-Path $windows 'WinSxS\algo.dll') | Should -BeFalse
    }

    It 'rechaza rutas que llegan a Windows con ..' {
        Test-SafePath ($systemRoot + 'Temp\..\' + (Split-Path $windows -Leaf) + '\System32') | Should -BeFalse
    }

    It 'rechaza la raíz de una unidad' {
        Test-SafePath $systemRoot | Should -BeFalse
        Test-SafePath $systemRoot.TrimEnd('\') | Should -BeFalse
    }

    It 'rechaza rutas relativas y de red' {
        Test-SafePath 'Temp\algo' | Should -BeFalse
        Test-SafePath '\\servidor\recurso\carpeta' | Should -BeFalse
    }

    It 'rechaza unidades que no existen' {
        $free = [char[]]'QRSTUVWXYZ' | Where-Object { -not [IO.Directory]::Exists("${_}:\") } | Select-Object -First 1
        if ($free) { Test-SafePath "${free}:\carpeta" | Should -BeFalse }
    }

    It 'acepta una carpeta normal del usuario' {
        Test-SafePath (Join-Path $localAppData 'Temp') | Should -BeTrue
        Test-SafePath (Join-Path $localAppData 'no-existe\todavia') | Should -BeTrue
    }

    It 'rechaza enlaces (junction) y lo que cuelga de ellos' {
        $real = Join-Path $TestDrive 'real'
        $link = Join-Path $TestDrive 'enlace'
        [void][IO.Directory]::CreateDirectory((Join-Path $real 'dentro'))
        cmd /c mklink /J "$link" "$real" | Out-Null
        Test-SafePath $real | Should -BeTrue
        Test-SafePath $link | Should -BeFalse
        Test-SafePath (Join-Path $link 'dentro') | Should -BeFalse
    }
}

Describe 'Barreras con la lista entera' {
    It 'deja pasar lo mismo que las tres funciones, una por una' {
        $place = Join-Path $TestDrive 'barreras'; $real = Join-Path $place 'real\adentro'; $link = Join-Path $place 'enlace'
        [void][IO.Directory]::CreateDirectory($real); [void][IO.Directory]::CreateDirectory((Join-Path $place 'libre\cache')); [void][IO.Directory]::CreateDirectory((Join-Path $place 'nunca\cache'))
        cmd /c mklink /J "$link" "$place\real" | Out-Null
        $settings = @{ Exclusiones = @("$place\nunca\", 'D:\Otra') }
        $paths = @("$place\libre\cache", "$place\libre", "$place\enlace\adentro", "$place\real\adentro", "$place\enlace", "$place\nunca", "$place\nunca\cache", "$place\nunca2", "$place\libre\..\nunca\cache",
            "$env:windir\Temp", "$env:SystemDrive\", "$env:SystemDrive\x\..\Windows\Temp", '\\equipo\carpeta', 'relativa\cache', $userProfile, $localAppData, (Get-DownloadsFolder), "$userProfile\Documents\algo", "$localAppData\Temp", 'Z:\nada', "$place\li|bre")
        try {
            foreach ($installed in $false, $true) {
                $one = @($paths | Where-Object { (Test-SafePath $_) -and -not (Test-PersonalPath $_ $installed) -and -not (Test-Excluded $settings $_) })
                $all = @([FileTools]::CleanPaths([string[]]$paths, $installed, [string[]]$driveRoots, $windowsPrefix, $userProfile, $localAppData, $roamingAppData, (Get-DownloadsFolder), [string[]]$settings.Exclusiones))
                ($all -join '|') | Should -Be ($one -join '|')
                $all -contains "$place\libre\cache" | Should -BeTrue
                $all -contains "$place\enlace\adentro" | Should -BeFalse
                $all -contains "$place\nunca\cache" | Should -BeFalse
            }
        } finally { [IO.Directory]::Delete($link) }
    }
}

Describe 'Test-Excluded' {
    BeforeAll {
        $settings = @{ Exclusiones = @('D:\Proyectos', 'C:\Datos\') }
    }

    It 'excluye la carpeta y lo que tiene adentro' {
        Test-Excluded $settings 'D:\Proyectos' | Should -BeTrue
        Test-Excluded $settings 'D:\Proyectos\app\cache' | Should -BeTrue
        Test-Excluded $settings 'c:\datos\x' | Should -BeTrue
    }

    It 'no excluye carpetas que solo empiezan igual' {
        Test-Excluded $settings 'D:\Proyectos2' | Should -BeFalse
        Test-Excluded $settings 'C:\DatosViejos\x' | Should -BeFalse
    }

    It 'sin exclusiones no excluye nada' {
        Test-Excluded @{ Exclusiones = @() } 'D:\Proyectos' | Should -BeFalse
    }
}

Describe 'FileTools.DeleteFiles' {
    It 'no borra archivos más nuevos que el límite ni carpetas excluidas' {
        $root = Join-Path $TestDrive 'cache'
        $keep = Join-Path $root 'guardar'
        [void][IO.Directory]::CreateDirectory($keep)
        $old = Join-Path $root 'viejo.bin'
        $new = Join-Path $root 'nuevo.bin'
        $kept = Join-Path $keep 'viejo.bin'
        foreach ($file in $old, $new, $kept) { [IO.File]::WriteAllBytes($file, (New-Object byte[] 1024)) }
        [IO.File]::SetLastWriteTimeUtc($old, [DateTime]::UtcNow.AddDays(-30))
        [IO.File]::SetLastWriteTimeUtc($kept, [DateTime]::UtcNow.AddDays(-30))

        $result = [FileTools]::DeleteFiles($root, 7, [string[]]@($keep))

        $result.Files | Should -Be 1
        [IO.File]::Exists($old) | Should -BeFalse
        [IO.File]::Exists($new) | Should -BeTrue
        [IO.File]::Exists($kept) | Should -BeTrue
    }

    It 'no sigue enlaces' {
        $outside = Join-Path $TestDrive 'afuera'
        $root = Join-Path $TestDrive 'cache2'
        [void][IO.Directory]::CreateDirectory($outside)
        [void][IO.Directory]::CreateDirectory($root)
        $target = Join-Path $outside 'importante.txt'
        [IO.File]::WriteAllText($target, 'no borrar')
        cmd /c mklink /J "$(Join-Path $root 'enlace')" "$outside" | Out-Null

        [void][FileTools]::DeleteFiles($root, 0)

        [IO.File]::Exists($target) | Should -BeTrue
    }
}

Describe 'DriveUsage' {
    It 'cuenta una sola vez los archivos con enlaces duros' {
        $root = Join-Path $TestDrive 'uso'
        $a = Join-Path $root 'a'
        $b = Join-Path $root 'b'
        [void][IO.Directory]::CreateDirectory($a)
        [void][IO.Directory]::CreateDirectory($b)
        $file = Join-Path $a 'grande.bin'
        [IO.File]::WriteAllBytes($file, (New-Object byte[] 100000))
        cmd /c mklink /H "$(Join-Path $b 'grande.bin')" "$file" | Out-Null

        $result = [DriveUsage]::ScanAsync($root).GetAwaiter().GetResult()

        $result.Used | Should -Be 100000
        (($result.Entries | Measure-Object Files -Sum).Sum) | Should -Be 1
    }
}
