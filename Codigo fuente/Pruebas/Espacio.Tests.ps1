# Pruebas de las sugerencias nuevas de la 2.6.0 y del espacio de Windows (Pester 5, Windows PowerShell 5.1).
# Trabajan en TestDrive: no tocan Windows ni los archivos del usuario.

BeforeAll {
    $source = Split-Path -Parent $PSScriptRoot
    if (-not ('FileTools' -as [type])) {
        Add-Type -Path (Join-Path $source 'Ayudantes.cs'), (Join-Path $source 'Diagnostico.cs'), (Join-Path $source 'Herramientas.cs'), (Join-Path $source 'Guardia.cs'), (Join-Path $source 'Limpieza.cs'), (Join-Path $source 'Sugerencias.cs'), (Join-Path $source 'Ventana.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing
    }
    . (Join-Path $source 'Motor.ps1')
    $dataFolder = Join-Path $TestDrive 'datos'
    [void][IO.Directory]::CreateDirectory($dataFolder)
    $settingsFile = Join-Path $dataFolder 'ajustes.json'
    $logFile = Join-Path $dataFolder 'registro.log'
    $historyFile = Join-Path $dataFolder 'historial.json'

    function New-File([string]$path, [long]$length = 0, [int]$daysOld = 0) {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        $stream = [IO.File]::Create($path); $stream.SetLength($length); $stream.Dispose()
        if ($daysOld) { [IO.File]::SetLastWriteTime($path, (Get-Date).AddDays(-$daysOld)) }
        return $path
    }
    function New-Learning { @{ Aceptaciones = @{}; Rechazos = @{}; Promociones = @{} } }
}

Describe 'Capturas de pantalla viejas' {
    It 'junta las viejas de cada carpeta y deja las recientes' {
        $folder = Join-Path $TestDrive 'Imagenes\Screenshots'
        1..3 | ForEach-Object { New-File (Join-Path $folder "vieja$_.png") 10MB (100 + $_) | Out-Null }
        New-File (Join-Path $folder 'reciente.png') 10MB 2 | Out-Null
        $found = @(Get-ScreenshotSuggestions @{ Exclusiones = @() } (New-Learning) 90 @(,@($folder, 'Capturas de pantalla', '*.png')))
        $found.Count | Should -Be 1
        $found[0].Categoria | Should -Be 'capturas'
        $found[0].Rutas.Count | Should -Be 3
        $found[0].Rutas | Should -Not -Contain (Join-Path $folder 'reciente.png')
        $found[0].Bytes | Should -Be (30MB)
        $found[0].Motivo | Should -BeLike '3 archivos, del *'
    }
    It 'nunca entra en la limpieza automática' {
        Get-CategoryLevel @{ Niveles = @{ capturas = 'Automatico' } } 'capturas' | Should -Be 'Sugerido'
    }
}

Describe 'Comprimidos ya descomprimidos' {
    It 'sugiere el comprimido si al lado está su carpeta con el contenido' {
        $root = Join-Path $TestDrive 'Descargas'
        $zip = New-File (Join-Path $root 'Juego.zip') 40MB 30
        New-File (Join-Path $root 'Juego\datos.pak') 50MB | Out-Null
        New-File (Join-Path $root 'Otro.rar') 40MB 30 | Out-Null
        New-File (Join-Path $root 'Otro\leeme.txt') 1KB | Out-Null
        New-File (Join-Path $root 'Nuevo.7z') 40MB 3 | Out-Null
        New-File (Join-Path $root 'Nuevo\a.bin') 40MB | Out-Null
        $files = @((New-Object IO.DirectoryInfo($root)).GetFiles())
        $found = @(Get-ExtractedArchiveSuggestions @{ Exclusiones = @() } (New-Learning) $files)
        @($found | ForEach-Object { $_.Rutas[0] }) | Should -Be @($zip) -Because 'la carpeta de Otro casi está vacía y Nuevo es de hace 3 días'
        $found[0].Motivo | Should -BeLike '*«Juego»*'
    }
}

Describe 'Qué ofrece la limpieza a fondo' {
    It 'en otro disco mira solo lo de ese disco, sin nada de Windows' {
        $other = 'Q:\'; $entry = { param($id, $paths, $admin) $list = New-Object Collections.Generic.List[string]; foreach ($p in $paths) { $list.Add($p) }; [pscustomobject]@{ Id = $id; Nombre = $id; Categoria = 'apps'; Admin = $admin; Rutas = $list } }
        $both = & $entry 'dos' @("${systemRoot}a", 'Q:\a') $null
        $here = @(Select-DriveCatalog @($both, (& $entry 'c' @("${systemRoot}b") $null), (& $entry 'w' @('t') 'descargas')) $other (Get-Settings))
        ($here | ForEach-Object Id) -join ',' | Should -Be 'dos'; @($here[0].Rutas) | Should -Be @('Q:\a'); $both.Rutas.Count | Should -Be 2 -Because 'no cambia el catálogo'
        @(Get-DeepDrives)[0] | Should -Be $systemRoot
        $row = { param($id, $kind, $path) [pscustomobject]@{ Id = $id; Nombre = $id; Categoria = $kind; Bytes = 1GB; Abierta = $false; SinMedir = $false; Entrada = [pscustomobject]@{ Admin = $null; Rutas = @($path) } } }
        $plan = @(Get-DeepCleanPlan @((& $row 'x' 'apps' 'Q:\a'), (& $row 'tmp:raiz' 'temporales' 'Q:\Temp'), (& $row 'y' 'apps' "${systemRoot}b")) @() 5MB @{ Niveles = @{} } $other)
        ($plan | ForEach-Object { "$($_.Id)=$($_.Marcado)" }) -join ',' | Should -Be 'programas=True,raiz|temp=False,papelera=False'
    }
    It 'aconseja en cada fila' {
        Get-DeepAdvice ([pscustomobject]@{ Id = 'papelera' }) $false | Should -Be 'Elegís vos'; Get-DeepAdvice ([pscustomobject]@{ Id = 'programas' }) $true | Should -Be 'Conviene'
    }
    It 'no ofrece lo que cambia cómo funciona Windows' {
        $space = @(foreach ($part in $windowsSpaceParts.Keys) { [pscustomobject]@{ Parte = $part; Nombre = $part; Texto = 't'; Bytes = 1GB } })
        @(Get-DeepCleanPlan @() $space 0 @{ Niveles = @{} } | ForEach-Object Id) | Should -Be @('espacio|anterior', 'espacio|sobras')
    }
    It 'un documento entre los temporales no se borra, aunque sea viejo' {
        $base = Join-Path $TestDrive 'temporales'; [void](New-Item -ItemType Directory "$base\correo" -Force); $old = (Get-Date).AddDays(-60)
        foreach ($name in 'correo\informe.docx', 'correo\x.tmp', 'suelto.tmp', 'dibujo.psd') { [IO.File]::WriteAllText("$base\$name", 'x'); $file = Get-Item "$base\$name"; $file.CreationTime = $old; $file.LastWriteTime = $old }
        (Get-Item "$base\correo").CreationTime = $old
        [void][FileTools]::DeleteUnits($base, 2, 7, [string[]]@(), [string[]]@())
        (Get-ChildItem $base -Recurse -File | ForEach-Object Name | Sort-Object) -join ',' | Should -Be 'dibujo.psd,informe.docx'
    }
}

Describe 'Limpieza a fondo' {
    BeforeAll {
        function New-Row($category, $bytes, $admin = $null, $open = $false, $path = "$($systemRoot)Ejemplo") { [pscustomobject]@{ Id = "x:$category"; Nombre = "Fila $category"; Categoria = $category; Bytes = [long]$bytes; Archivos = 1; Abierta = $open; SinMedir = $admin -eq 'componentes'; Entrada = [pscustomobject]@{ Admin = $admin; Rutas = @($path) } } }
        $settings = @{ Niveles = @{ desarrollo = 'Nunca' } }
    }
    It 'junta todo, marca lo que vuelve solo y deja sin marcar lo que no tiene vuelta' {
        $rows = @((New-Row 'apps' 100MB), (New-Row 'navegadores' 50MB $null $true), (New-Row 'temporales' 20MB), (New-Row 'compilado' 11GB), (New-Row 'windows' 0 'componentes'), (New-Row 'windows' 1GB 'descargas'), (New-Row 'desarrollo' 9GB), (New-Row 'apps' 7GB $null $false 'Q:\Otro'))
        $space = @([pscustomobject]@{ Parte = 'anterior'; Nombre = 'Vieja'; Texto = 't'; Bytes = $null }, [pscustomobject]@{ Parte = 'sobras'; Nombre = 'Restos'; Texto = 't'; Bytes = 2GB })
        $plan = @(Get-DeepCleanPlan $rows $space 300MB $settings)
        @($plan | Where-Object Marcado | ForEach-Object Id) | Should -Be @('programas', 'temporales', 'todo|x:compilado', 'windows|componentes', 'windows|descargas', 'espacio|sobras')
        @($plan | Where-Object { -not $_.Marcado } | ForEach-Object Id) | Should -Be @('espacio|anterior', 'papelera', 'abiertas')
        Get-DeepCleanTotal $plan | Should -Be (120MB + 11GB + 1GB + 2GB) -Because 'lo que está en Nunca, abierto o en otro disco no cuenta'
    }
    It 'hace solo lo elegido' {
        Mock Invoke-CacheClean { @([pscustomobject]@{ Nombre = 'a'; Bytes = 5MB }) }; Mock Invoke-WindowsSpace { @([pscustomobject]@{ Nombre = 'b'; Bytes = 7MB; Motivo = '' }) }
        $plan = @(Get-DeepCleanPlan @((New-Row 'apps' 100MB), (New-Row 'compilado' 11GB)) @([pscustomobject]@{ Parte = 'anterior'; Nombre = 'h'; Texto = 't'; Bytes = 1GB }) 0 $settings)
        (Invoke-DeepClean @($plan | Where-Object Marcado) $null).Bytes | Should -Be 5MB
        Should -Invoke Invoke-WindowsSpace -Times 0 -Exactly; Should -Invoke Invoke-CacheClean -Times 1 -Exactly -ParameterFilter { @($rows).Count -eq 2 }
        (Invoke-DeepClean @($plan | Where-Object Id -like 'espacio*') $null).Bytes | Should -Be 7MB
        $package = @(Get-DeepCleanPlan @((New-Row 'paquetes' 5MB)) @() 0 $settings); (Invoke-DeepClean $package $null).Bytes | Should -Be 5MB -Because 'si la persona lo marca, se borra'
        Should -Invoke Invoke-WindowsSpace -Times 1 -Exactly -ParameterFilter { $parts -eq 'anterior' }
    }
}

Describe 'Espacio de Windows' {
    It 'los restos de una actualización se quitan recién a los diez días' {
        $root = Join-Path $TestDrive 'restos'; $old = Join-Path $root '$Windows.~BT'; $new = Join-Path $root '$Windows.~WS'
        New-File "$old\Sources\a.wim" 3MB | Out-Null; New-File "$new\b.bin" 1MB | Out-Null
        [IO.Directory]::SetLastWriteTime($old, (Get-Date).AddDays(-20))
        ($found = @(Get-WindowsSpaceInfo $root | Where-Object Parte -eq 'sobras')).Count | Should -Be 1; $found[0].Bytes | Should -Be 3MB
        (Clear-WindowsSpacePart $root 'sobras').Motivo | Should -Be ''
        [IO.Directory]::Exists($old) | Should -BeFalse; [IO.Directory]::Exists($new) | Should -BeTrue
        (Clear-WindowsSpacePart $root 'sobras').Motivo | Should -Be 'ya no estaba'
    }
    It 'borra la versión anterior aunque sus archivos sean de otro dueño' {
        $root = Join-Path $TestDrive 'disco'
        New-File (Join-Path $root 'Windows.old\Windows\System32\a.dll') 1MB | Out-Null
        [IO.File]::SetAttributes((Join-Path $root 'Windows.old\Windows\System32\a.dll'), 'ReadOnly')
        $result = Clear-WindowsSpacePart $root 'anterior'
        [IO.Directory]::Exists((Join-Path $root 'Windows.old')) | Should -BeFalse
        $result.Motivo | Should -Be ''
    }
    It 'el script con permisos se arma completo y válido' {
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } {
            $script:command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($ArgumentList -split ' ')[-1]))
            [pscustomobject]@{ } | Add-Member ScriptMethod WaitForExit { } -PassThru
        }
        $results = @(Invoke-WindowsSpace @('hibernacion', 'inventada') $null)
        $results.Count | Should -Be 1
        $results[0].Motivo | Should -Be 'no terminó'
        { [scriptblock]::Create($script:command) } | Should -Not -Throw
        $script:command | Should -Match "foreach\(\`$p in 'hibernacion'\)"
    }
    It 'si no das permiso no cambia nada y lo dice' {
        Mock Start-Process -ParameterFilter { $Verb -eq 'RunAs' } { throw 'cancelado' }
        (@(Invoke-WindowsSpace @('restauracion') $null))[0].Motivo | Should -Be 'no diste permiso'
    }
    It 'lista lo que hay para achicar' {
        $parts = @(Get-WindowsSpaceInfo | ForEach-Object Parte)
        $parts | Should -Contain 'restauracion'
        foreach ($part in $parts) { $windowsSpaceParts.Contains($part) | Should -BeTrue }
    }
}

Describe 'Simular la limpieza automática' {
    It 'dice qué limpiaría sin borrar nada, y omite lo abierto' {
        $quarantineFile = Join-Path $dataFolder 'cuarentena.json'
        $cache = Join-Path $TestDrive 'cache-app'
        New-File (Join-Path $cache 'a.bin') 3MB 10 | Out-Null
        $open = Join-Path $TestDrive 'cache-abierta'
        New-File (Join-Path $open 'b.bin') 2MB 10 | Out-Null
        Write-Json $settingsFile @{ AutoLimpieza = $true; DiasPapelera = 0; Niveles = @{}; Exclusiones = @(); CarpetasVigiladas = @() }
        Mock Get-CacheCatalog {
            $one = [pscustomobject]@{ Id = 'app:x'; Nombre = 'App X'; Categoria = 'apps'; Proceso = $null; Rutas = @($cache); EdadDias = 0; Excluir = @(); Clave = $null; Reposo = 0; Contenedores = @(); Admin = $null }
            $two = [pscustomobject]@{ Id = 'app:y'; Nombre = 'App Y'; Categoria = 'apps'; Proceso = '^powershell'; Rutas = @($open); EdadDias = 0; Excluir = @(); Clave = $null; Reposo = 0; Contenedores = @(); Admin = $null }
            @($one, $two)
        }
        Mock Get-Suggestions { @() }
        $preview = Get-AutoCleanupPreview $null
        $preview.Total | Should -Be (3MB)
        ($preview.Lineas | Where-Object Nombre -eq 'App Y').Nota | Should -BeLike 'está abierta: la limpiaría cuando la cierres*'
        [IO.File]::Exists((Join-Path $cache 'a.bin')) | Should -BeTrue
        [IO.File]::Exists((Join-Path $open 'b.bin')) | Should -BeTrue
    }
    It 'medir la Papelera no borra nada' {
        $result = [DriveRecycleBin]::MeasureOlderThan([IO.Path]::GetPathRoot($TestDrive), 36500)
        $result.Items | Should -Be 0
    }
}

Describe 'Registro de limpiezas' {
    It 'lee el registro de la más nueva a la más vieja' {
        $logFile = Join-Path $dataFolder 'registro-prueba.log'
        Write-CleanupLog 'Caché (Manual)' 'Chrome' 1048576 '12 archivos'
        Write-CleanupLog 'Movido a otro disco' 'C:\x' 5 '-> D:\x | con barra'
        $entries = @(Get-CleanupLog 10)
        $entries.Count | Should -Be 2
        $entries[0].Accion | Should -Be 'Movido a otro disco'
        $entries[0].Detalle | Should -Be '-> D:\x | con barra'
        $entries[1].Bytes | Should -Be 1048576
    }
}

Describe 'Qué creció' {
    It 'compara contra la foto de hace una semana y ordena por lo que más creció' {
        $growthFile = Join-Path $dataFolder 'crecimiento-prueba.json'
        $root = Join-Path $TestDrive 'perfil'
        $a = New-File (Join-Path $root 'Juegos\a.bin') 1MB
        $b = New-File (Join-Path $root 'Chico\b.bin') 1MB
        Mock Get-GrowthFolders { @((Join-Path $root 'Juegos'), (Join-Path $root 'Chico'), (Join-Path $root 'Nueva')) }
        Save-GrowthSnapshot $null | Out-Null
        Get-Growth | Should -BeNullOrEmpty -Because 'con una sola foto no hay con qué comparar'
        # La primera foto pasa a ser de hace 8 días.
        $data = Read-Json $growthFile @{}
        $data.Actual.Fecha = (Get-Date).AddDays(-8).ToString('o')
        Write-Json $growthFile $data
        Test-GrowthDue | Should -BeTrue
        New-File (Join-Path $root 'Juegos\c.bin') 300MB | Out-Null
        New-File (Join-Path $root 'Chico\d.bin') 10MB | Out-Null
        New-File (Join-Path $root 'Nueva\e.bin') 250MB | Out-Null
        $growth = Save-GrowthSnapshot $null
        @($growth.Carpetas | ForEach-Object Nombre) | Should -Be @('Juegos', 'Nueva')
        $growth.Carpetas[0].Creció | Should -Be (300MB)
        $growth.Carpetas[1].Nueva | Should -BeTrue
        Test-GrowthDue | Should -BeFalse
    }
}

Describe 'Aviso de disco lleno' {
    It 'avisa si se llena en menos de 30 días, como mucho una vez por semana' {
        $soon = [pscustomobject]@{ DiasHastaLleno = 12; BytesPorDia = -2GB }
        Test-FullDiskWarning @{ UltimoAvisoDisco = $null } $soon | Should -BeTrue
        Test-FullDiskWarning @{ UltimoAvisoDisco = (Get-Date).AddDays(-2).ToString('o') } $soon | Should -BeFalse
        Test-FullDiskWarning @{ UltimoAvisoDisco = (Get-Date).AddDays(-8).ToString('o') } $soon | Should -BeTrue
        Test-FullDiskWarning @{ UltimoAvisoDisco = $null } ([pscustomobject]@{ DiasHastaLleno = 90 }) | Should -BeFalse
        Test-FullDiskWarning @{ UltimoAvisoDisco = $null } ([pscustomobject]@{ DiasHastaLleno = $null }) | Should -BeFalse
        Test-FullDiskWarning @{ UltimoAvisoDisco = $null } $null | Should -BeFalse
    }
}

Describe 'Salud de los discos' {
    It 'avisa solo cuando un disco empeora' {
        $healthFile = Join-Path $dataFolder 'salud-prueba.json'
        $script:state = 'Bien'
        Mock Get-DiskHealth { [pscustomobject]@{ Nombre = 'Disco de prueba'; Estado = $script:state; Letras = @('Z:') } }
        @((Update-DiskHealth).Empeoraron).Count | Should -Be 0
        $script:state = 'Atención'
        @((Update-DiskHealth).Empeoraron).Count | Should -Be 1
        @((Update-DiskHealth).Empeoraron).Count | Should -Be 0 -Because 'ya avisé de ese estado'
        $script:state = 'Mal'
        @((Update-DiskHealth).Empeoraron).Count | Should -Be 1
    }
}

Describe 'Modelos de ComfyUI sin usar' {
    BeforeAll {
        function New-Png([string]$path, [string]$text) {
            $stream = New-Object IO.MemoryStream
            $write = { param([byte[]]$b) $stream.Write($b, 0, $b.Length) }
            & $write ([byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A))
            $chunk = {
                param([string]$type, [byte[]]$data)
                $length = [BitConverter]::GetBytes([int]$data.Length); [Array]::Reverse($length)
                & $write $length; & $write ([Text.Encoding]::ASCII.GetBytes($type)); & $write $data; & $write ([byte[]](0, 0, 0, 0))
            }
            & $chunk 'IHDR' (New-Object byte[] 13)
            & $chunk 'tEXt' ([Text.Encoding]::UTF8.GetBytes("prompt`0$text"))
            & $chunk 'IDAT' ([Text.Encoding]::ASCII.GetBytes('modelo_en_idat.safetensors'))
            & $chunk 'IEND' (New-Object byte[] 0)
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
            [IO.File]::WriteAllBytes($path, $stream.ToArray())
        }
        $script:comfy = Join-Path $TestDrive 'ComfyUI'
        foreach ($name in 'checkpoints\illustrious_v1.safetensors', 'loras\estilo.safetensors', 'loras\olvidada.safetensors', 'loras\modelo_en_idat.safetensors', 'vae\nueva.safetensors') {
            $file = New-File (Join-Path $script:comfy "models\$name") 120MB 200
            [IO.File]::SetCreationTime($file, (Get-Date).AddDays(-200))
        }
        [IO.File]::SetCreationTime((Join-Path $script:comfy 'models\vae\nueva.safetensors'), (Get-Date).AddDays(-2))
        [IO.File]::SetLastWriteTime((Join-Path $script:comfy 'models\vae\nueva.safetensors'), (Get-Date).AddDays(-2))
        New-File (Join-Path $script:comfy 'user\default\workflows\retrato.json') | Out-Null
        [IO.File]::WriteAllText((Join-Path $script:comfy 'user\default\workflows\retrato.json'), '{"widgets_values":["illustrious\\illustrious_v1.safetensors"]}')
        New-Png (Join-Path $script:comfy 'output\ComfyUI_00001_.png') '{"lora_name":"estilo.safetensors"}'
    }
    It 'lee el texto del PNG sin pasar a la imagen' {
        $text = [FileTools]::PngText((Join-Path $script:comfy 'output\ComfyUI_00001_.png'), 1MB)
        $text | Should -BeLike '*estilo.safetensors*'
        $text | Should -Not -BeLike '*modelo_en_idat*'
        [FileTools]::PngText((Join-Path $script:comfy 'user\default\workflows\retrato.json'), 1MB) | Should -Be ''
    }
    It 'sugiere solo los que ningún workflow ni imagen usa, y que llegaron hace mucho' {
        $install = [pscustomobject]@{ Tipo = 'comfyui'; Ruta = $script:comfy }
        $found = @(Get-ComfyModelSuggestions @{ Exclusiones = @() } (New-Learning) 90 @($install))
        @($found | ForEach-Object { Split-Path $_.Rutas[0] -Leaf } | Sort-Object) | Should -Be @('modelo_en_idat.safetensors', 'olvidada.safetensors')
        $found[0].Categoria | Should -Be 'modelos-comfy'
        $found[0].Motivo | Should -BeLike 'Ninguno de tus 1 workflows y 1 imágenes lo usa*'
        Get-CategoryLevel @{ Niveles = @{ 'modelos-comfy' = 'Automatico' } } 'modelos-comfy' | Should -Be 'Sugerido'
    }
    It 'sin workflows ni imágenes no sugiere nada' {
        $empty = Join-Path $TestDrive 'ComfyVacio'
        New-File (Join-Path $empty 'models\loras\x.safetensors') 120MB 200 | Out-Null
        @(Get-ComfyModelSuggestions @{ Exclusiones = @() } (New-Learning) 90 @([pscustomobject]@{ Tipo = 'comfyui'; Ruta = $empty })).Count | Should -Be 0
    }
}

Describe '¿Qué es esto?' {
    It 'reconoce carpetas conocidas por su ruta' {
        (Get-PathExplanation 'C:\Windows\WinSxS').Veredicto | Should -Be 'No'
        (Get-PathExplanation 'C:\Windows\System32').Veredicto | Should -Be 'No'
        (Get-PathExplanation 'C:\Windows.old').Veredicto | Should -Be 'Sí'
        (Get-PathExplanation 'C:\Users\x\AppData\Local\Temp\').Veredicto | Should -Be 'Sí'
        (Get-PathExplanation 'D:\proyectos\web\node_modules').Que | Should -BeLike '*JavaScript*'
        (Get-PathExplanation 'F:\IA\ComfyUI\models\loras').Que | Should -BeLike '*ComfyUI*'
        (Get-PathExplanation 'D:\Clean IA App - Movido\Steam').Veredicto | Should -Be 'No'
        (Get-PathExplanation 'D:\NitroSweep - Movido\Steam').Veredicto | Should -Be 'No'
        (Get-PathExplanation 'C:\Users\x\Documents\Mis cosas') | Should -BeNullOrEmpty
    }
    It 'reconoce archivos por su extensión y proyectos por sus archivos' {
        $iso = New-File (Join-Path $TestDrive 'que\ubuntu.iso') 1KB
        (Get-PathExplanation $iso).Que | Should -BeLike '*imagen de disco*'
        $project = Join-Path $TestDrive 'que\mi-app'
        New-File (Join-Path $project 'Cargo.toml') | Out-Null
        (Get-PathExplanation $project).Consejo | Should -BeLike '*cargo build*'
    }
}
