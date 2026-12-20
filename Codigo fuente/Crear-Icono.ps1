# Dibuja Limpiador-IA.ico con AppMark (Ayudantes.cs), en todos los tamaños que usa Windows.
#   .\Crear-Icono.ps1 [-Salida otro.ico]
param([string]$Salida = (Join-Path $PSScriptRoot 'Limpiador-IA.ico'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
if (-not ('AppMark' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'Ayudantes.cs') -ReferencedAssemblies System.Windows.Forms, System.Drawing }
[AppMark]::Folder = Join-Path $PSScriptRoot 'Icono'

$images = @(foreach ($size in 16, 20, 24, 32, 40, 48, 64, 96, 128, 256) {
    $bitmap = [AppMark]::Render($size, 0.78)
    $stream = New-Object IO.MemoryStream
    if ($size -ge 96) { $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png) }
    else {
        # Los chicos van como mapa de bits: hay programas que no leen PNG dentro de un .ico.
        $pixels = New-Object IO.BinaryWriter($stream)
        $pixels.Write([uint32]40); $pixels.Write([int]$size); $pixels.Write([int]($size * 2)); $pixels.Write([uint16]1); $pixels.Write([uint16]32)
        foreach ($zero in 1..6) { $pixels.Write([uint32]0) }
        for ($y = $size - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $size; $x++) { $pixels.Write([int]$bitmap.GetPixel($x, $y).ToArgb()) } }
        $pixels.Write((New-Object byte[] ([int][Math]::Ceiling($size / 32) * 4 * $size)))
        $pixels.Flush()
    }
    $bitmap.Dispose()
    @{ Lado = $size; Datos = $stream.ToArray() }
})
$output = New-Object IO.MemoryStream
$writer = New-Object IO.BinaryWriter($output)
$writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$images.Count)
$offset = 6 + 16 * $images.Count
foreach ($image in $images) {
    $side = [byte]($image.Lado % 256)
    $writer.Write($side); $writer.Write($side); $writer.Write([byte]0); $writer.Write([byte]0)
    $writer.Write([uint16]1); $writer.Write([uint16]32); $writer.Write([uint32]$image.Datos.Length); $writer.Write([uint32]$offset)
    $offset += $image.Datos.Length
}
foreach ($image in $images) { $writer.Write([byte[]]$image.Datos) }
$writer.Flush()
[IO.File]::WriteAllBytes($Salida, $output.ToArray())
Get-Item -LiteralPath $Salida
