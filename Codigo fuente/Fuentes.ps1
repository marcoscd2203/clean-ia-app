# Los archivos en C# de la app, en un solo lugar: los usan Compilar.ps1 y las pruebas. Launcher.cs va aparte porque es el programa.
foreach ($name in 'Ayudantes', 'Diagnostico', 'Herramientas', 'Guardia', 'Limpieza', 'Fondo', 'Sugerencias', 'Aplicaciones', 'Desinstalar', 'Winget', 'Disco', 'Ventana', 'VentanaApps', 'VentanaDisco', 'VentanaPares') { Join-Path $PSScriptRoot "$name.cs" }
