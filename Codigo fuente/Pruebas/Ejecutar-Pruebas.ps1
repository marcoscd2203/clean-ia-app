# Ejecuta las pruebas con Pester 5 en Windows PowerShell 5.1. Sale con código 1 si alguna falla.
$ErrorActionPreference = 'Stop'
$pester = Get-Module -ListAvailable Pester | Where-Object { $_.Version.Major -ge 5 } | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester) { throw 'Hace falta Pester 5: Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser -SkipPublisherCheck' }
# Para que el programa que abren las pruebas no cuente como una PC más.
$env:CI = 'true'
Import-Module $pester.Path
$config = New-PesterConfiguration
$config.Run.Path = $PSScriptRoot
$config.Run.Exit = $true
$config.Output.Verbosity = 'Detailed'
Invoke-Pester -Configuration $config
