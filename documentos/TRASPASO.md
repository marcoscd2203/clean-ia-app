# Traspaso del proyecto Clean IA App (antes «Limpiador de IA»)

Estado al **14/12/2026**. Documento para seguir el trabajo desde otra cuenta u otra sesión de Claude sin perder
nada. Leelo entero antes de tocar algo; después, [`PENDIENTES.md`](PENDIENTES.md) (bugs, pruebas sin hacer y plan)
y [`README.md`](../README.md) (qué hace la app, para el usuario final).

## 1. Qué es

Aplicación para Windows x64 que mantiene el disco limpio: borra cachés que se regeneran, sugiere qué revisar
(modelos sin usar, duplicados, instaladores viejos, entornos de Python) y mueve a una cuarentena lo que no es
seguro borrar de inmediato. Tiene piloto automático en la bandeja, actualizador propio e IA local opcional.

La interfaz (Windows Forms) y el motor están en **Windows PowerShell 5.1**, embebidos como recursos en un
lanzador **C#** que se compila con el `csc.exe` v4 que trae Windows. No usa NuGet ni paquetes externos.

## 2. Dónde está cada cosa

| Qué | Dónde |
|---|---|
| Código al día | `D:\Clean App\.claude\worktrees\project-status-check-0de100` (rama `claude/project-status-check-0de100`: tiene la 2.1.2 sin commit ni publicar) |
| Carpeta principal | `D:\Clean App`: rama `main`, al día con GitHub (2.1.1) |
| GitHub | `https://github.com/marcoscd2203/clean-ia-app` (**público**), rama principal `main` |
| Nombres viejos del repo | `shana2203/limpiador-ia` y `marcoscd2203/limpiador-ia` (redirigen) |
| App instalada | `C:\Program Files\Clean IA App` (2.1.1, instalador Inno, para todos los usuarios) |
| Datos reales del usuario | `%LOCALAPPDATA%\LimpiadorIA` (ajustes, historial, índice de cuarentena, registro, IA) |
| Cuarentena | Unidad del sistema: `%LOCALAPPDATA%\LimpiadorIA\Cuarentena`. Otras unidades: `X:\LimpiadorIA.Cuarentena` (oculta) |
| Inno Setup 6 | `%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe` |
| Memoria de Claude | `%USERPROFILE%\.claude\projects\D--Clean-App\memory\` |

### Archivos del código (`Codigo fuente\`)

| Archivo | Qué tiene |
|---|---|
| `version.txt` | Versión única: de acá la toman todos los scripts |
| `Motor.ps1` | Lógica sin interfaz: catálogo de cachés, seguridad de rutas, sugerencias, aprendizaje, cuarentena, historial, limpieza automática, actualizaciones |
| `Limpiador-IA.ps1` | Ventana, bandeja, navegación y acciones. Los trabajos largos corren en otro runspace con `Start-Work` |
| `Ayudantes.cs` | Controles propios, medición y borrado de archivos (`FileTools`, `DriveUsage`), Papelera, atajo global, bajo consumo (`Frugal`) |
| `Launcher.cs` | El `.exe`: carga los dos `.ps1` embebidos y limpia `PSModulePath` |
| `Compilar.ps1` | Genera `CleanIAApp.exe` |
| `Compilar-Instalador.ps1` | Genera el MSI |
| `Compilar-Setup.ps1` + `Limpiador-IA.iss` | Generan el instalador de Inno Setup |
| `Firmar.ps1` | Firma si hay certificado; si no, no hace nada |
| `Pruebas\` | Pruebas de Pester 5 (seguridad, cuarentena, interfaz, mejoras de la 2.1, actualizaciones): 70 en total |

`.github\workflows\compilar.yml` corre las pruebas en cada PR y en cada push a `main`, y publica los Releases.

## 3. Reglas de trabajo

Pedidas por el usuario:

- **Al terminar cada trabajo, sin que lo pida:** actualizar `documentos\PENDIENTES.md` y `documentos\TRASPASO.md`.
  También durante el trabajo, cada vez que cambie algo importante (un bug encontrado, una decisión, una versión).
- Hablarle en español rioplatense. Los textos de la app van en voseo («tocá», «podés»).

Del proyecto:

- **No renombrar los identificadores internos:** carpeta `LimpiadorIA`, mutex `Local\LimpiadorIA.*`, valor `Run`
  `LimpiadorIA`, UpgradeCode del MSI y AppId de Inno. El cambio de nombre fue solo de lo visible, para no perder
  datos ni romper la actualización desde la 1.x.
- **No probar contra los datos reales** de `%LOCALAPPDATA%\LimpiadorIA`. Usar una carpeta temporal; si no queda otra,
  respaldar antes y limpiar después.
- Ejecutar y probar con `powershell.exe` 5.1, no con `pwsh` 7: `Add-Type` de `Ayudantes.cs` falla ahí.
- El repo es público: nada de claves, certificados ni datos personales, tampoco en estos documentos.
- Hacer commit, subir a GitHub o publicar una versión solo cuando el usuario lo pida.
- Con `gh`, pasar siempre `--repo marcoscd2203/clean-ia-app` (y `--head <rama>` al crear un PR).

## 4. Comandos de uso diario

Desde la carpeta del código al día, en este orden:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\Codigo fuente\Compilar.ps1'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\Codigo fuente\Compilar-Instalador.ps1'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\Codigo fuente\Compilar-Setup.ps1'
```

Pruebas (necesitan Pester 5, que hoy **no está instalado** en esta PC):

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File '.\Codigo fuente\Pruebas\Ejecutar-Pruebas.ps1'
```

El PowerShellGet 1.0 de esta PC no baja módulos. La vez anterior se bajó el `.nupkg` de Pester a una carpeta temporal
y se agregó esa carpeta a `PSModulePath`.

Capturas de todas las páginas, para revisar la interfaz:

```powershell
.\CleanIAApp.exe --captura <carpeta>
```

Otros parámetros: `--bandeja` (arranca minimizada), `--auto` (limpia sin ventana) y `--auto --forzar`.

**Probar el actualizador sin tocar la instalación real:** compilar una copia con una versión menor en una carpeta
temporal, cambiando la carpeta de datos y todo `LimpiadorIA`, y apuntar `$repoUrl` y `$releasesApi` a un servidor en
`http://localhost`. Para Inno, cambiar también AppId, nombre y carpeta. **Antes de abrirla, crear su `ajustes.json` con
`AutoLimpieza` en `false`:** si no, limpia las cachés y la Papelera reales. Al terminar, quitar su valor `Run`.

### Publicar una versión (solo si el usuario lo pide)

1. Cambiar `Codigo fuente\version.txt`.
2. PR a `main`, esperar que pasen las pruebas y fusionar.
3. Subir la etiqueta `vX.Y.Z`, igual a `version.txt`. GitHub Actions compila los tres archivos y crea el Release.

Las apps instaladas buscan versiones nuevas cada 6 horas: publicar un Release les llega a todos los usuarios.

## 5. Qué funciona

- Limpieza de cachés por niveles (Automático, Sugerido, Nunca) y sugerencias con puntaje.
- Modelos repetidos reemplazados por enlaces duros.
- Explorador de disco y vaciado de la Papelera por antigüedad.
- IA local opcional: se instala y se desinstala desde Ajustes.
- Actualización automática: portátil (2.0.9 → 2.1.1) e Inno (2.0.0 → 2.1.1) comprobadas el 13/12.
- Consumo en la bandeja: unos 13 MB después del recorte de memoria y 0 % de CPU entre chequeos.

- Actualizador probado de punta a punta el 14/12 con una copia aislada: portátil, Inno por usuario y rechazo de un archivo
  con el SHA-256 incorrecto. También la búsqueda y la descarga reales desde GitHub.

**En la 2.1.1 publicada la cuarentena falla con dos o más elementos.** Está arreglado en la 2.1.2.

## 6. Historia

| Fecha | Qué |
|---|---|
| 14/12/2026 | **2.1.2 (sin publicar):** cuarentena arreglada y con reparación automática, reintento del actualizador, teclado de los botones, íconos. Repo local ordenado |
| 14/12/2026 | Revisión general. Encontrado y reproducido el bug de la cuarentena, con un arreglo probado en una copia temporal. Creados estos documentos |
| 13/12/2026 | **2.1.1:** el actualizador fallaba si la app se abría desde PowerShell 7 (PR 4) |
| 13/12/2026 | **2.1.0:** actualizador, IA local opcional, mejoras de limpieza, menos consumo. Releases armados por Actions (PR 3) |
| 13/12/2026 | **2.0.0:** modo autónomo, interfaz nueva, nombre nuevo, instalador de Inno Setup (PR 1 y 2) |
| 18/11/2026 | **1.0.0:** primera versión, como «Limpiador de IA» |

## 7. Qué sigue

1. Publicar la 2.1.2, cuando el usuario lo pida.
2. Elegir mejoras de la lista de PENDIENTES.
3. Hacer las pruebas que faltan.

El detalle está en [`PENDIENTES.md`](PENDIENTES.md).
