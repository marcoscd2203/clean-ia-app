# Traspaso del proyecto NitroSweep PC Optimizer (antes «Clean IA App» y «Limpiador de IA»)

Estado al **2/1/2027**, con la mudanza a C# terminada y publicada (3.0.0), la 3.0.1 con las correcciones de la revisión la 3.0.2 con el modo juego medido, y la 3.1.0 con cuatro funciones nuevas, que incluye la 3.0.3, la 3.1.1 con «Aplicar recomendados» y la 3.2.0 con el escalonado que decide solo: **para seguir, empezá por la sección 0 de `PENDIENTES.md`**. Documento para seguir el trabajo desde otra cuenta u otra sesión de Claude sin perder
nada. Leelo entero antes de tocar algo; después, [`PENDIENTES.md`](PENDIENTES.md) (bugs, pruebas sin hacer y plan)
y [`README.md`](../README.md) (qué hace la app, para el usuario final).

## 1. Qué es

Aplicación para Windows x64 que mantiene el disco limpio: borra cachés que se regeneran, sugiere qué revisar
(modelos sin usar, duplicados, instaladores viejos, entornos de Python) y mueve a una cuarentena lo que no es
seguro borrar de inmediato. Tiene piloto automático en la bandeja, actualizador propio y un asistente que contesta con Gemini o con un modelo de Ollama.

La interfaz (Windows Forms) y el motor están en **Windows PowerShell 5.1**, embebidos como recursos en un
lanzador **C#** que se compila con el `csc.exe` v4 que trae Windows. No usa NuGet ni paquetes externos.

## 2. Dónde está cada cosa

| Qué | Dónde |
|---|---|
| Código al día | `main` en GitHub, con la 2.36.12 publicada |
| Copias de trabajo | `D:\Clean App\.claude\worktrees\`: una por sesión. Antes de usar una vieja, compararla con `origin/main` |
| Carpeta principal | `D:\Clean App`: rama `main`. El 29/12 estaba 139 commits atrás: antes de trabajar ahí, traer lo último de GitHub |
| GitHub | `https://github.com/marcoscd2203/clean-ia-app` (**público**), rama principal `main` |
| Nombres viejos del repo | `shana2203/limpiador-ia` y `marcoscd2203/limpiador-ia` (redirigen) |
| App instalada | `C:\Program Files\Clean IA App` (2.36.2 desde el 30/12 a las 06:57; se actualiza sola desde la bandeja; instalador Inno, para todos los usuarios) |
| Datos reales del usuario | `%LOCALAPPDATA%\LimpiadorIA` (ajustes, historial, índice de cuarentena, registro, IA) |
| Cuarentena | Unidad del sistema: `%LOCALAPPDATA%\LimpiadorIA\Cuarentena`. Otras unidades: `X:\LimpiadorIA.Cuarentena` (oculta) |
| Inno Setup 6 | `%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe` |
| Clave privada de los Releases | `%USERPROFILE%\.clean-ia-app\clave-releases.xml` (solo en la PC del usuario; **nunca** al repo) |
| Memoria de Claude | `%USERPROFILE%\.claude\projects\D--Clean-App\memory\` |

### Archivos del código (`Codigo fuente\`)

| Archivo | Qué tiene |
|---|---|
| `version.txt` | Versión única: de acá la toman todos los scripts |
| `Motor.ps1` | Lógica sin interfaz: catálogo de cachés, seguridad de rutas, sugerencias, aprendizaje, cuarentena, historial, limpieza automática, actualizaciones |
| `Guardia.cs` | El guardián de la bandeja (`Guard`), que no carga PowerShell, y `UseWatch`, que mide qué programas se usan |
| `Aplicaciones.ps1` | Aplicaciones instaladas, cuánto se usan, recomendaciones, desinstalación, búsqueda de restos, deshacer y programas de arranque. Se carga después de `Motor.ps1` |
| `Optimizar.ps1` | Ajustes de Windows: catálogo, aplicar y deshacer, optimizar discos y uso de memoria. Se carga después de `Aplicaciones.ps1` |
| `Asistente.ps1` | Asistente con Gemini: conexión con el servidor, resumen de la PC, acciones que puede proponer. Se carga después de `Optimizar.ps1` |
| `Diagnostico.ps1` y `Diagnostico.cs` | Página Diagnóstico: momentos lentos, arranque, FPS, internet, temperatura, cuelgues, batería y volver todo como estaba |
| `Herramientas.ps1` y `Herramientas.cs` | Lo de la 2.16: cambios de Windows al actualizarse, memoria que crece, qué mejorar, apps de Windows, ping por región, «¿corre este juego?», métricas en pantalla y resultado para compartir |
| `Cuidado.ps1` | Lo de la 2.17: punto de restauración, dispositivos con problemas, copia de carpetas, qué deja cada instalación, extensiones, videos repetidos, archivos grandes, placa por juego e informe para pedir ayuda. Su parte en C# está en `Herramientas.cs`; la de fotos HEIC y WebP (`WicPhoto`), en `Ayudantes.cs` |
| `Utiles.ps1` | Lo de la 2.23 (página Herramientas): historial por juego, copia de partidas, mover juegos, prueba de velocidad, modo trabajo, límites, permisos, controladores viejos, borrado seguro, ordenar carpetas, tareas programadas e informe mensual. `SpeedTest` y `SecureErase` están en `Herramientas.cs`; las pruebas, en `Pruebas\Utiles.Tests.ps1` |
| `Traducir.ps1` e `Idiomas\` | La app en inglés: `en.txt` tiene cada texto y su traducción; `Novedades-en.txt`, las novedades |
| `..\servidor` | Worker de Cloudflare que guarda la clave de Gemini, las instrucciones y los límites de uso |
| `Novedades.txt` | Lo que cambió en cada versión: lo muestra la app y sale en el Release |
| `Limpiador-IA.ps1` | Ventana, bandeja, navegación y acciones. Los trabajos largos corren en otro runspace con `Start-Work` |
| `Ayudantes.cs` | Controles propios, medición y borrado de archivos (`FileTools`, `DriveUsage`), Papelera, atajo global, bajo consumo (`Frugal`) |
| `Launcher.cs` | El `.exe`: carga los `.ps1` y las novedades, embebidos, y limpia `PSModulePath` |
| `Compilar.ps1` | Genera `CleanIAApp.exe` |
| `Compilar-Instalador.ps1` | Genera el MSI |
| `Compilar-Setup.ps1` + `Limpiador-IA.iss` | Generan el instalador de Inno Setup |
| `Firmar.ps1` | Firma si hay certificado; si no, no hace nada |
| `Firmar-Release.ps1` | Firma un Release en borrador con la clave privada (`firma.json` + `firma.sig`) y lo publica. `-CrearClave` la crea |
| `Pruebas\` | Pruebas de Pester 5 (seguridad, cuarentena, interfaz, mejoras de la 2.1, actualizaciones, aplicaciones, historial, vistas, fotos, cierre, limpieza profunda; desde la 2.6.0 también proyectos, mudanzas, espacio y winget) |

`.github\workflows\compilar.yml` corre las pruebas en cada PR y en cada push a `main`, y publica los Releases.

## 3. Reglas de trabajo

Pedidas por el usuario:

- **Al terminar cada trabajo, sin que lo pida:** actualizar `documentos\PENDIENTES.md` y `documentos\TRASPASO.md`.
  También el `README.md` y constantemente durante el trabajo, cada vez que cambie algo importante (un bug encontrado, una decisión, una versión), junto con la
  memoria de Claude (repetido el 29/12).
- **Siempre conectado a local, GitHub y Remote Control** (29/12), igual que Kizuna Image Forge. Un hook de Claude en la PC del usuario
  (`%USERPROFILE%\.claude\hooks\nitrosweep_conexion.py`) lo comprueba al abrir la sesión, cada 30 minutos de uso y después de un reinicio.
  El usuario eligió solo el hook, sin tarea programada.
- **Todo en segundo plano, sin mostrar ventanas** (20/12, repetido y ampliado el 2/1/2027): pruebas, compilación, mediciones,
  capturas, consolas y navegador. No hay que molestar a quien esté usando la PC. Lo que tiene ventana va en un escritorio oculto.
- Hablarle en español rioplatense. Los textos de la app van en voseo («tocá», «podés»).

Del proyecto:

- **No renombrar los identificadores internos:** carpeta `LimpiadorIA`, mutex `Local\LimpiadorIA.*`, valor `Run`
  `LimpiadorIA`, UpgradeCode del MSI y AppId de Inno. El cambio de nombre fue solo de lo visible, para no perder
  datos ni romper la actualización desde la 1.x.
- **No probar contra los datos reales** de `%LOCALAPPDATA%\LimpiadorIA`. Usar una carpeta temporal; si no queda otra,
  respaldar antes y limpiar después.
- Ejecutar y probar con `powershell.exe` 5.1, no con `pwsh` 7: `Add-Type` de `Ayudantes.cs` falla ahí.
- PowerShell no distingue mayúsculas: en `Limpiador-IA.ps1` ninguna variable puede llamarse `$app`, porque taparía a `$App`.
- **No desinstalar aplicaciones reales para probar.** `Aplicaciones.Tests.ps1` usa una de mentira («Zorzal Prueba CIA»).
- `Test-AppPath`, `Test-AppKey`, `Remove-LeftoverItem`, `Restore-LeftoverItem`, `Set-StartupItem`, `Get-WindowsLeftFiles`, `Clear-WindowsPart`, `Set-TweakValue` y `Optimize-Drive` también corren como administrador: no pueden depender de otras
  funciones ni variables del motor, y cualquier cambio ahí necesita su prueba.
- El repo es público: nada de claves, certificados ni datos personales, tampoco en estos documentos.
- Hacer commit o subir a GitHub solo cuando el usuario lo pida. Excepción pedida el 23/12: al terminar mejoras de la app, ya probadas, se publica el Release firmado.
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
y se agregó esa carpeta a `PSModulePath`. Si está en `%TEMP%`, la propia app la borra al limpiar los temporales.
GitHub usa Pester 6: ahí, todo `Mock` con `-ParameterFilter` necesita también uno general para las demás llamadas.
Sus máquinas tampoco traen la clave `Run` de `HKCU`.

Capturas de todas las páginas, para revisar la interfaz:

```powershell
.\CleanIAApp.exe --captura <carpeta>
```

Otros parámetros: `--bandeja` (arranca minimizada), `--auto` (limpia sin ventana), `--auto --forzar`, `--informe <archivo>`
(escribe un resumen en texto, sin ventana, en unos 10 segundos) y `--analizar <carpeta>` (abre Disco en esa carpeta; si la app
ya está abierta, le pasa la carpeta por `abrir.txt`).

**Pester en esta PC:** no está instalado. En la sesión del 17/12 se bajó Pester 5.7.1 a la carpeta temporal de la sesión y se
corrió con `Import-Module <carpeta>\Pester.psd1` desde `powershell.exe`. Con Pester 5 fallan 6 pruebas de `Aplicaciones` que
simulan `Start-Process` (el `Mock` se llama a sí mismo); en GitHub, con Pester 6, pasan. No es un error de la app.

**Probar el actualizador sin tocar la instalación real:** compilar una copia con una versión menor en una carpeta
temporal, cambiando la carpeta de datos y todo `LimpiadorIA`, y apuntar `$repoUrl` y `$releasesApi` a un servidor en
`http://localhost`. Para Inno, cambiar también AppId, nombre y carpeta. **Antes de abrirla, crear su `ajustes.json` con
`AutoLimpieza` en `false`:** si no, limpia las cachés y la Papelera reales. Al terminar, quitar su valor `Run`.

### Publicar una versión (al terminar mejoras ya probadas, o si el usuario lo pide)

1. Cambiar `Codigo fuente\version.txt` y escribir lo nuevo en `Codigo fuente\Novedades.txt`.
2. PR a `main`, esperar que pasen las pruebas y fusionar.
3. Subir la etiqueta `vX.Y.Z`, igual a `version.txt`. GitHub Actions compila los tres archivos y crea el Release **en borrador**
   (desde la 2.6.0): las apps no ven los borradores.
4. En la PC del usuario, con `gh` autenticado: `.\Codigo fuente\Firmar-Release.ps1 -Version X.Y.Z`. Baja los archivos del
   borrador, firma su SHA-256 con la clave privada, sube `firma.json` y `firma.sig` y publica el Release.
5. Comprobar que las PC la reciban (pedido del usuario, 29/12): `releases/latest` lleva a la etiqueta nueva; están `firma.json`, `firma.sig` y los tres
   archivos con el nombre viejo que buscan las apps instaladas (`Setup-Clean-IA-App-X.Y.Z.exe`, `Setup-Clean-IA-App.msi` y `CleanIAApp.exe`), y la PC del
   usuario se actualiza sola.
6. Abrir https://nitrosweep.github.io/ y ver que el botón de descarga apunte al instalador de esa versión (pedido del usuario, 29/12). La página lo
   toma sola del último Release, pero GitHub deja consultar 60 veces por hora por conexión: si se agotan, vale la versión escrita en `index.html`. Por eso,
   en cada Release, cambiarla también ahí (repo `nitrosweep/nitrosweep.github.io`: los dos botones y el número). Sumar ahí las funciones importantes.

Si `gh` dice «unable to find git executable in PATH», el PATH de Windows tiene una comilla suelta (en esta PC,
`C:\Program Files\GitHub CLI"`). Alcanza con sacarla en la consola: `$env:PATH = $env:PATH.Replace('"','')`.

Desde la 2.6.0 la app rechaza un Release sin firma, con firma de otra clave o con archivos que no coinciden. Si la clave
privada se pierde, las apps instaladas no aceptan más versiones: hay que respaldarla fuera de la PC. Para cambiarla, publicar
primero una versión firmada con la vieja que traiga las dos claves públicas en `$releaseKeys` (`Motor.ps1`).

Las apps instaladas buscan versiones nuevas cada 5 minutos (desde la 2.5.1) y se instalan solas: publicar un Release les llega enseguida a todos los
usuarios. No hay forma de frenarlo después.

## 5. Qué funciona

- Limpieza de cachés por niveles (Automático, Sugerido, Nunca) y sugerencias con puntaje.
- Modelos repetidos reemplazados por enlaces duros.
- Explorador de disco y vaciado de la Papelera por antigüedad.
- La IA propia que aprendía de tus decisiones se sacó en la 3.3.0 (ver ahí).
- Actualización automática: portátil (2.0.9 → 2.1.1) e Inno (2.0.0 → 2.1.1) comprobadas el 13/12.
- Consumo en la bandeja: unos 13 MB después del recorte de memoria y 0 % de CPU entre chequeos.

- Actualizador probado de punta a punta el 14/12 con una copia aislada: portátil, Inno por usuario y rechazo de un archivo
  con el SHA-256 incorrecto.
- **Actualizador online comprobado el 14/12:** la 2.1.1 oficial (portátil) bajó la 2.1.2 de GitHub, se instaló y se reabrió
  en 75 segundos, idéntica a la publicada. Con «No molestar» y algo en pantalla completa la baja y espera. En la 2.1.x
  esa espera no se ve; la 2.2.0 muestra el aviso.

### Lo nuevo de la 2.2.0

- **Aplicaciones:** el uso sale de `PcaAppLaunchDic.txt` (último arranque), `FeatureUsage\AppSwitched` (veces al frente),
  UserAssist, Steam y `uso.json` (lo que ve la app desde la bandeja). Recomienda solo con evidencia: 30 días sin abrir, o
  muy poco uso después de 14. Lo ignorado queda en `AppsIgnoradas`.
- **Desinstalar:** abre el desinstalador propio, espera a que desaparezca de la lista y recién ahí busca restos. Los seguros
  vienen marcados; los probables, no. Archivos a la cuarentena y registro copiado en `respaldos\`. Lo que necesita permisos
  va en un solo PowerShell elevado, con la lista comprobada por SHA-256.
- **Aviso de versión nueva:** con la ventana abierta nunca se cierra sola. En la bandeja instala sola, salvo que Windows
  tenga que pedir permiso: ahí notifica una vez por día.
- **Historial, comparador de duplicados, «¿Por qué?» y novedades.** Las fotos y los videos repetidos se buscan desde 1 MB.

### Lo nuevo de la 2.3.0

- **Vistas e íconos:** la clase `AppList` de `Ayudantes.cs` dibuja filas, tarjetas y títulos de grupo. No usa el dibujo de
  Windows porque en tema oscuro deja textos negros y una barra de desplazamiento blanca. La vista queda en `VistaAplicaciones`.
- **De dónde sale cada ícono:** `Get-AppIconSources` arma la lista de lugares (registro, acceso directo, Windows Installer,
  carpeta) y `AppIcons.Load` los prueba en orden, en otro hilo. Los de la Store salen de `shell:AppsFolder`. Sin ícono, se
  dibuja la inicial.

### Lo nuevo de la 2.4.0

- **Listas:** el dibujo de filas, casillas y títulos pasó de `AppList` a `ModernList`: lo usan todas. `AppList` agrega íconos,
  tarjetas y marcas propias (`AllowMarks`, `Marked`, `SetMarked`), porque Windows no tiene casillas en las tarjetas.
- **Varias a la vez:** `$App.Queue` y `Step-AppRemoval` pasan a la siguiente; al final hay un resumen.
- **Deshacer:** la entrada de la cuarentena lleva `Registro` con un paso por cada cosa quitada. Las claves vuelven de su `.reg`
  (se comprueba que solo toque esa clave); los valores sueltos y el PATH se agregan de a uno, para no pisar cambios posteriores.
- **Datos de la Store:** entrada de la cuarentena con `Mezclar`: es una copia y no cuenta como espacio liberado.
- **Programas fuera de la lista:** `New-ManualProgram` arma uno de tipo `Manual` a partir de la carpeta.
- **Arranque:** usa `StartupApproved` (el mismo lugar que el Administrador de tareas) y `SystemAppData` para la Store. No borra
  nada. La propia app no aparece: se maneja en Ajustes.
- **Fotos parecidas:** `PhotoIndex` en `Ayudantes.cs`; los resúmenes quedan en `fotos.txt`. La categoría `parecidas` tiene
  `APedido`: no entra en la limpieza automática ni en los niveles. Dos fotos con distinta fecha de captura nunca coinciden.

### 2.5.0: cerrar y volver a abrir

- `Close-App` y `Open-App` en `Motor.ps1`, y `AppCloser` en `Ayudantes.cs`. Usa el Administrador de reinicio de Windows: los
  navegadores lo toman como un apagado y guardan todas sus ventanas (cerrarlas de a una perdería las demás).
- Solo termina un proceso a la fuerza si ya no tiene ninguna ventana a la vista (quedó en la bandeja). Python y los servicios de
  juegos no se cierran nunca (`$neverClose`), ni lo que es de administrador o de Windows.
- `Invoke-CacheClean` cierra solo si recibe `$closeApps`: lo usa la página Limpieza, después de que el usuario acepta la lista.

### 2.5.0: limpieza profunda

- **Por bloques:** un origen con `Reposo` usa `MeasureUnits` y `DeleteUnits` (`FileTools`). Cada subcarpeta se va entera si nadie
  la toca hace esos días, y alcanza un archivo abierto para dejarla. Cuenta también la fecha de creación, porque lo descomprimido
  conserva fechas viejas. `Contenedores` son las carpetas que agrupan bloques (`Temp\claude`, los canales de NVIDIA).
- **`SoloPreguntar`** en `$Categories`: nunca pasa a Automático, ni importando ajustes ni con la promoción. Lo usan `windows` y
  `emuladores` (`Get-DevSuggestions`, que no sugiere nada si Android Studio, un emulador o Java están abiertos).
- **Windows:** `Invoke-WindowsCleanup` manda `Clear-WindowsPart` entero en la línea de comandos del proceso con permisos (unos
  9.000 caracteres; el máximo de Windows es 32.767). Se saltea si hay un reinicio pendiente. DISM va sin `/ResetBase`.
- De los navegadores no se toca `Service Worker\ScriptCache`: ahí están las extensiones y dejarían de andar.

### 2.5.0: íconos, cuarentena y administrador

- **Íconos:** `Get-AppIconSources` agrega `Find-InnerIcons` (subcarpetas) y `$iconFamilies` (siglas: C++, SDK…) como `texto:C++|#color`.
  El hilo que los lee los deja en `ready`, así no se pierden si la ventana se vuelve a crear. `SubtitleColumn` es el renglón chico.
- **Cuarentena:** `FileTools.DeleteTree` en vez de `Directory.Delete`, que falla con carpetas de solo lectura.
- **Administrador:** ajuste `Administrador`; la app se relanza con `--administrador` y permiso. No se ofrece si la cuenta no puede
  serlo. Todo lo que se abre para el usuario va con `Start-AsUser`, para que no herede el permiso; los bloqueos entre instancias,
  con `New-SharedMutex` y `New-SharedEvent`.

### 2.5.0: forzar la desinstalación

- `Get-ForceBlock` decide si se puede; `Stop-FolderProcesses` cierra lo suyo; `Remove-AppLeftovers` con `$force` quita primero
  servicios y tareas, después archivos y al final su entrada en la lista. Si la carpeta no sale, la entrada queda (`Tras`).
- `Move-InUse` también corre como administrador: no puede depender de otra cosa que `Test-AppPath`. Si la carpeta está retenida la
  mueve archivo por archivo, y si uno no sale devuelve todo a su lugar.

### 2.5.0: interfaz

- `Set-Banner` arma los avisos, `Set-Compact` deja los botones con ícono si no entran y `Set-Shown` muestra un bloque sin que
  cambie de orden. `FlowLayoutPanel` siempre con `New-Flow`: creado a mano mide 100 px de alto y tapa lo de abajo.
- `--captura` prueba tres tamaños y los diálogos, y anota en `problemas.txt` lo encimado o cortado. Correrlo después de tocar la
  interfaz. Quedan 3 avisos conocidos e inofensivos en la ventana mínima. En esas capturas una lista desplegable puede verse fuera
  de la zona que se desplaza: se atribuye a la captura y no se comprobó en la ventana real.

### 2.5.1: actualización automática

- Cada 5 minutos `ReleaseProbe` pregunta por `releases/latest`, que no gasta las 60 consultas por hora de la API. `Find-Update` (API y
  descarga) corre solo si `Test-NewerRelease` dice que hay algo nuevo.
- Con la ventana abierta cuenta 60 segundos (`$App.UpdateAt`); un trabajo, un diálogo o la pantalla completa reinician la cuenta.
- El instalador aparte vuelve a comprobar el SHA-256 y retiene el archivo hasta terminar.
- `Mudar`: pasa de «todos los usuarios» a `/CURRENTUSER`, quita la copia vieja con un solo permiso y, si se lo niegan, deshace.
- Probado de punta a punta con una copia con otra carpeta de datos y un servidor local.

### 2.6.0: actualizaciones firmadas

- `Motor.ps1`: `$releaseKeys` (clave pública RSA 3072), `Get-ReleaseManifest` y `Test-ReleaseSignature`. `Get-VerifiedUpdate`
  compara el SHA-256 del archivo bajado con el de `firma.json`, y `firma.json` dice la versión: no sirve copiarla a otro Release.
- Volver a la anterior: `Find-Rollback` busca la versión firmada más nueva por debajo de la actual y la instala;
  `VersionOmitida` evita reinstalar sola la que se dejó, hasta que salga otra más nueva. Con el MSI no se ofrece.

### 2.6.0: espacio

- Proyectos viejos: `FileTools.FindProjects` y `LastSourceChange` (`Ayudantes.cs`); `Get-ProjectSuggestions` dice nombre, fecha
  del último cambio del código (sin contar dependencias ni compilados; de `.git` solo `logs\HEAD`) y el comando para recrear.
- Llevar a otro disco: `Move-FolderToDrive` copia con robocopy, comprueba archivos y bytes, deja una unión (`mklink /J`) y
  anota en `mudanzas.json`. La carpeta va a `X:\Clean IA App - Movido`. Si algo falla, no cambia nada.
- Espacio de Windows: `Invoke-WindowsSpace` corre `Clear-WindowsSpacePart` con un solo pedido de permiso. Windows.old pasa
  primero a ser de Administradores (por SID, sin depender del idioma).
- Modelos de ComfyUI: `FileTools.PngText` lee los fragmentos de texto del PNG sin leer la imagen. Se buscan los nombres en los
  workflows de `user\` y en las últimas 3.000 imágenes de `output\`.

### 2.6.0: avisos e interfaz

- `Start-QuietWork` corre trabajos chicos (salud de discos, qué creció) aparte de `Start-Work`, sin bloquear ni mostrar nada.
- Archivos nuevos en `%LOCALAPPDATA%\LimpiadorIA`: `crecimiento.json` (dos fotos de tamaños, una por semana), `salud.json`
  (último estado de cada disco, para avisar solo cuando empeora) y `mudanzas.json`.
- Ajustes nuevos: `UltimoAvisoDisco`, `ResumenSemanal`, `UltimoResumenSemanal` y `VersionOmitida`.
- Menú del Explorador: `HKCU\Software\Classes\Directory\shell\LimpiadorIA` y `...\Drive\shell\LimpiadorIA`.
- `New-DialogList` arma las listas de los diálogos nuevos. `--captura` también saca salud, espacio, «¿Qué es esto?» y registro.
- Inicio y Disco se desplazan cuando la ventana es baja, para que sus listas no queden aplastadas.

### 2.7.0

- **Enlaces al mover:** robocopy va con `/XJ`, que saltea los enlaces. `FileTools.FindLinks` los lista (leyendo el punto de
  reanálisis) y `Copy-FolderVerified` los rehace. Un tipo desconocido o un enlace simbólico sin permiso cancela la mudanza. Para
  borrar copias se usa `DeleteTree`, nunca `Remove-Item -Recurse`, que en PowerShell 5.1 puede entrar en los enlaces.
- **Carpetas de IA:** `Get-AIFolders` (500 MB o más) corre como trabajo callado; la tarjeta aparece si otra unidad tiene lugar.
- **Mapa:** control `TreeMap` en `Ayudantes.cs`. Elige en `DiskList`, que queda oculta, así que menús y acciones son los mismos.
  La vista queda en `VistaDisco`.
- **Reinstalar:** la entrada de la cuarentena lleva `Programa`. `Invoke-Winget` es el único lugar que ejecuta winget.

### 2.8.0

- **Cuándo se instala una versión:** `Install-Update`. Espera si hay un trabajo, pantalla completa con «No molestar», un diálogo o la
  ventana adelante con uso en el último minuto (`Test-AppInUse`). Mira cada 5 s y al terminar cada trabajo. `Test-ElevationPrompt` dice
  si Windows va a preguntar: solo en ese caso, desde la bandeja, avisa y espera.
- **Apertura:** `Launcher.cs` abre `Splash` (hilo propio, en `Ayudantes.cs`) antes de cargar PowerShell. El primer análisis
  (`$App.EarlyJob`) corre mientras se arma la ventana. `Open-Window` espera el análisis (15 s como mucho) y `Show-Ready` dibuja la
  ventana oculta (DWM cloak) y la muestra entera.
- **Ícono:** `AppMark` lo dibuja; `Crear-Icono.ps1` genera el `.ico`. La pantalla de carga usa el mismo dibujo con el anillo llenándose.
- **Probar en un escritorio aparte:** ahí Windows informa «pantalla completa»; para probar actualizaciones, `NoMolestar` en `false`.

### 2.9.0

- **Catálogo:** `Get-TweakCatalog` en `Optimizar.ps1`. Cada ajuste dice qué hace (`Que`), qué se pierde (`Costo`), si es «Recomendado» u
  «Opcional» y sus `Valores` (`Dato` es el bueno; `Defecto`, lo que hace Windows si el valor no existe). Los que no son de esa PC no salen.
- **Sumar uno:** agregarlo al catálogo **y** a la lista `$allowed` de `Set-TweakValue`; una prueba comprueba que estén los dos. Los permitidos
  están escritos ahí porque esa función corre como administrador.
- **Deshacer:** `optimizar.json` guarda `Existia`, `Antes` y `Despues` de cada valor, antes de tocarlo. Si el usuario lo cambió después, no se pisa.
- **Afuera a propósito:** los trucos sin efecto, y `Start_TrackProgs` y el último acceso de NTFS, que la app usa para saber qué no se usa.
- **Lo que baja la seguridad** (Defender, actualizaciones, aislamiento del núcleo) va aparte, en `Get-ModeCatalog` y `Set-SystemModes`, con
  advertencia. Lo pidió el usuario el 19/12. El análisis no lo propone. Con la «Protección contra alteraciones» activada Windows ignora
  esos valores: la app abre la pantalla de Windows para que la apague la persona, y **no se esquiva**.
- **Las exclusiones de Defender las agrega la persona** (`Test-ExclusionPath` controla la carpeta y la app abre la pantalla). El 19/12 la app
  las agregaba sola y Defender bloqueó el motor entero como `Trojan:PowerShell/Kimsuky.DA!MTB`: no abría. Se sacó la función; no hay que
  disfrazar código para pasar el antivirus. Lo revisa una prueba que carga los tres archivos juntos, como `Launcher.cs`.
- **Windows Update nunca se apaga por el servicio** (`wuauserv`): rompe la Microsoft Store. Se usan directivas; la lista de permitidos
  solo acepta volver a habilitarlo. En Windows Home, Microsoft no garantiza esas directivas.
- **Análisis:** `Get-SystemAnalysis`. `Get-TweakScore` pone las reglas (carga de la PC, usos, lo que no se toca); la IA local mezcla su
  opinión, hasta 40 %, desde 8 decisiones. Su modelo va en `modelo.json`, en `Optimizar`, separado del de las sugerencias.
- **Optimizar solo:** `Invoke-AutoOptimize`, desde `Invoke-AutonomyTick`. Solo los de `$autoTweaks`: del usuario, sin permiso y sin cambiar cómo
  se ve Windows. Uno por uno y una sola vez; lo deshecho va a `Rechazados` en `optimizador.json`. Viene apagado.
- **Modo juego:** `GameBooster` (C#) baja la prioridad de los demás, les activa el ahorro de Windows y les baja la prioridad de memoria. No toca el
  proceso del juego, por los antitrampas. Anota todo en `juego.json` antes de cambiar; `Repair-GameMode` lo deshace si la app se cortó.
  Medido el 19/12 con un juego simulado (Ryzen 5 5600X, fondo al 40 %): de 150 a 160 cuadros por segundo, y el 1 % peor de 93 a 130; sin fondo da
  161 y 133. Ese día reservar núcleos no sumó; con más carga sí suma, y está desde la 2.26.0 (ver ahí).
- **`limite-energia` no va con juegos:** apaga el freno de Windows a los programas de fondo, que es lo que usan el modo juego y «Dormir».
- **Dormir:** `Sleeper` (C#). Cada 2 minutos duerme lo que lleva 5 sin ventana a la vista; `SetWinEventHook` avisa cuando un programa pasa adelante y
  se despierta en el momento, con los que abrió. No duerme lo de `$sleepKeep`, lo que abrió un programa en uso o protegido, ni lo que usó más de
  medio núcleo (salvo navegadores minimizados y actualizadores). Anota en `dormidos.txt` y `Repair` los despierta si la app se cortó.
- **La IA de dormir (histórico: en la 3.3.0 quedó solo la cuenta, ver ahí):** `Get-SleepDecision`. Parte de `Get-SleepStart` (lo que el programa es) y lo corrige el modelo `Dormir`, dentro de `modelo.json`,
  que cuenta qué pasó con cada programa, en total y por franja del día (`Veces`). Simulado el 19/12 con 300 usos inventados: reglas solas 71 %, el
  modelo de las sugerencias 77 %, este 86 % (90 % con 5 experiencias del programa). El uso real lo probó el usuario (29/12). En `Update-Model` el paso ahora se adapta
  (`Pasos`): sumó de 1 a 4 puntos. Darle más peso a la IA, o frenarla según sus aciertos, **se probó y no convino**. Aprende solo de las notas de `Sleeper`: `pronto` (despertado antes de 15 minutos) y
  `trabajo`, en contra; `descanso` (2 horas sin usarse), a favor, también del que se deja despierto. `DormirSi`/`DormirNo` mandan sobre la IA, y
  `$sleepKeep` y Windows no entran en la decisión. También cuenta como trabajar mover más de 1 MB por segundo.
- **La prioridad baja se hereda** (procesador y memoria): lo que abre un programa frenado nace frenado. `GameBooster.Heal` se lo saca, también al juego;
  es lo único que se le toca. Lo destapó GitHub, que corre las pruebas con prioridad baja: probar también así.
- **`[Math]::Max(0, $decimal)` en PowerShell redondea:** usar `0.0`.
- **Probar la ventana entera:** el 19/12 se manejó con un guion, en un escritorio aparte, con el registro, los permisos, el inicio con Windows y el
  portapapeles simulados (se agregan funciones falsas al final de `$motorScript`). El portapapeles no es de cada escritorio: simularlo siempre.
- **Listas en JSON:** `Read-Json` devuelve una lista suelta adentro de otra. Guardar un objeto con la lista adentro, o abrirla al leer.

### 2.10.0: asistente con Gemini

- **Primero se hizo con Ollama y el usuario pidió cambiarlo por Gemini y sacar Ollama** (19/12). No volver a sumarlo salvo que lo pida. La limpieza de modelos de Ollama
  (Sugerencias, carpetas de IA) es otra cosa y sigue.
- **API:** Interactions (`POST /v1beta/interactions`, `Api-Revision: 2026-05-20`), la que recomienda Google ahora. Siempre con `store=false`: si no, guarda la charla en la
  cuenta. Por eso lo anterior viaja como texto en `input`. Los modelos actuales ignoran `temperature`; se regula con `thinking_level`.
- **Servidor** (pedido por el usuario el 19/12, para que nadie tenga que poner una clave): Worker `clean-ia-app`, en `https://clean-ia-app.david-conde2203.workers.dev`, en la cuenta de
  Cloudflare que el usuario eligió. La cuenta anterior tiene otros dos Workers ajenos a este proyecto: no tocarlos. Tope diario gratis: 100.000 pedidos.
- **La clave** está solo en el Worker, como secreto `GEMINI_API_KEY`. La pega el usuario en el panel de Cloudflare. Nunca en la app, el repo ni el chat. Meterla en el programa la dejaría a la vista de cualquiera.
- **Límites:** 8 preguntas por minuto y 40 por día por persona, y 400 por día en total. Se cambian con variables del Worker (`POR_PERSONA_AL_MINUTO`, `POR_PERSONA_AL_DIA`, `TOTAL_AL_DIA`), sin sacar otra versión.
  Los cuenta la base D1 `clean-ia-app-uso` (conexión `USO`). `CLAVE_PAGA=si` habilita Europa, Suiza y Reino Unido: solo con facturación activada en Google.
- **Cambiar el servidor:** editar `servidor\src\index.js`, pasar `servidor\pruebas\pruebas.html` y pegarlo en «Edit code» del Worker. No hay Node ni wrangler en la PC; `wrangler.jsonc` queda como referencia.
  Las instrucciones y los modelos están ahí. Si cambia la lista de acciones, cambiarla también en `Asistente.ps1` (una prueba lo controla). Las versiones ya instaladas siguen usando `/v1/preguntar`: no romperlo.
  `Show-AssistantTerms` cuenta qué se manda y las condiciones de Google, y sin ese sí no se manda nada: no sacar ese texto.
- **No hace nada por su cuenta:** solo puede proponer lo de `$assistantActions`, que abre páginas o análisis con su propia confirmación. El formato de la respuesta
  (`respuesta` y `accion`) se fuerza con un esquema JSON, y lo que no está en la lista se descarta. No sumar acciones que borren o toquen la seguridad.
- **Qué recibe:** `Get-AssistantContext`: frases completas y cuentas hechas, sin rutas, usuario, nombre del equipo ni correos. Sí van nombres de programas, y se avisa.
- **Lo importante no se le confía al modelo:** `Get-InventedFigures` compara las cifras con los datos y repregunta una vez; `Get-DiskWarning` escribe el aviso del disco
  que falla. Salieron de probar con un modelo local, que una vez sugirió guardar las fotos en el disco dañado.
- **Corre aparte** (`Start-Assistant`, no `Start-Work`): la app se puede usar mientras piensa. «Detener» aborta el pedido guardado en `$progress.Pedido`.
- **Pruebas:** `Pruebas\ServidorFalso.cs` es un servidor de mentira en un puerto libre. Sirve también para manejar la ventana entera.
- **`--captura` deja la charla vacía:** Windows no dibuja un `RichTextBox` con `DrawToBitmap`. Para verla, `PrintWindow` con la opción 2.

### 2.10.1: espera del actualizador

- `Wait-Process` vuelve antes de tiempo si el proceso ya se está cerrando: pasó en 25 de 48 intentos, con unos 20 ms de diferencia. El actualizador lo tomaba como «La app no se cerró a tiempo» y
  esa versión quedaba en pausa 3 días. Ahora pregunta con `Get-Process` hasta que no esté, con un tope de 60 segundos. No volver a `Wait-Process`.
- La espera la hace la versión instalada, no la nueva: el arreglo se nota recién en la actualización que sigue a la 2.10.1.
- GitHub da 60 consultas por hora sin cuenta a cada conexión. Si se agotan, la app espera 15 minutos y vuelve a probar: pasó con la 2.10.1. Al probar, usar `gh` (con cuenta) y no `Invoke-RestMethod` a su API.

### 3.3.0: la actualización grande (en marcha, rama `claude/3.3.0`)
La lista para tildar es `PLAN-3.3.0.md`.

**Dónde está (2/1/2027, 8:07).** El PR 103 ya está en `main`, pero **no hay nada publicado**: el armado de la etiqueta `v3.3.0` se canceló porque el usuario sumó dos pedidos. Esa etiqueta apunta al código viejo: antes de publicar hay que moverla al `main` nuevo. Los dos pedidos siguen en la rama `claude/3.3.0`:

- **Sacar la IA propia: hecho.** Era el clasificador de `ia\modelo.json`, con su tarjeta en Ajustes. `SleepHabit` (antes `SleepAI`) guarda solo la cuenta de qué programas se despiertan, en `costumbres.json`. `SleepHabit.DropOldModel` borra la carpeta `ia` al abrir y conserva esa cuenta. Adelantar la limpieza si el disco se llena ahora vale para todos. Lo que la persona deshizo en Optimizar se sigue ofreciendo, pero sin marcar.
- **Ollama con un modelo liviano: código escrito, sin probar con el Ollama verdadero.** Está en `OllamaPropio.cs` (`OwnOllama`) y en «Quién contesta» (`VentanaAsistente.cs`); 3 pruebas con un servidor de mentira, bien. Falta probarlo de verdad, elegir el modelo (hoy dice `qwen3.5:4b`), ajustar los tamaños, ver los diálogos en pantalla y sumarlo a novedades, README y web. Diseño: en «Quién contesta», una opción para instalarlo desde la app. Se usa `ollama-windows-amd64.zip` (versión y suma SHA-256 fijas en el código) y no `OllamaSetup.exe`, porque ese deja un programa fijo en la bandeja. La app abre `ollama serve` oculto al preguntar y lo cierra después; si ya hay un Ollama instalado, usa ese. Candidatos: `qwen3.5:4b` (3,1 GB) y `qwen3.5:2b` (2,5 GB). Razonan antes de contestar: probar con `think: false`. Falta el sí del usuario para bajar unos 7,3 GB y probarlo en su PC.

**Con permiso de administrador, en la PC del usuario (2/1/2027):** microcortes 23 s, sin eventos perdidos, lo peor 244 µs; suspensión leída bien; disco sano en 30 s; archivos de Windows sanos en 700 s. Falta «Windows anterior» con los permisos nuevos.

Archivos nuevos del 2/1/2027, además de los que nombra el plan:
- `Salud.cs`: el renglón de seis temas de Inicio. Junta lo de Diagnóstico y el último `salud.json`; no mide nada.
- `Consumo.cs`: «Cuánta luz gasta». Mide la placa NVIDIA o la batería de un portátil; lo demás es una estimación con mínimo y máximo.
- `AsistenteLocal.cs`: «Quién contesta», con Ollama (11434), solo en 127.0.0.1. LM Studio se sacó a pedido del usuario el 2/1/2027: necesita su ventana y el servidor encendido a mano. Con un modelo propio, Gemini no revisa nada solo. Probado con un servidor de mentira: falta con un modelo de verdad.
- `Perfiles.cs`: un solo perfil por vez, apagados de fábrica. Anota lo anterior en `perfil.json`; los siguen la ventana y el guardián, y el modo juego y el modo trabajo lo sacan antes de empezar.
- `RedCarga.cs`: respuesta de internet en reposo, bajando y subiendo, con el servidor de pruebas de Cloudflare. Hasta 300 MB, se avisa antes.
- **Consultas a Windows:** `WinQuery.Row` pide cada dato derecho al objeto (antes eran tres llamadas por dato) y `Programs.Tree` sale de `ProgramUse.All`. Recorrer las 15 páginas: de 12,5 a 4,5 s de procesador. La memoria quedó igual que en la 3.2.1.
- **Permisos y enlaces:** `icacls /T` entra en los enlaces, también con `/L`. Siempre usar `AppRules.Own`, que los saltea. Pasaba al quitar «Windows anterior» (trae enlaces a las carpetas en uso) y al desinstalar. No se borraba nada del otro lado, pero cambiaban permisos y atributos.

### 3.2.1: «Entendido» y métricas con motor propio (publicada el 2/1/2027, 6:35)

- **«Entendido» en el cartel de Juegos:** `HideFixes` guarda en `ArreglosVistos` lo que faltaba. Vuelve solo si falta algo nuevo (`FixRow.News`); mientras tanto sigue en «Más».
- **Por qué no se veían las métricas:** durante la primera medición de FPS (unos 6 minutos) `game` es null y el panel no se abría. Ahora `FpsMeter.Playing` y `PlayingPath` dicen qué juego se mide, y `PanelId`/`PanelPath` los usan.
- **Pantalla completa exclusiva:** una ventana encima puede no verse. `GamePanel.Alone` lo detecta y, al cerrar el juego, avisa una vez por juego (`PanelAvisado`).
- **Motor propio, decisión del usuario:** nada de dibujar ni contar a través de RivaTuner (se probó y se sacó). La temperatura del procesador sale primero de nuestro lector (`Sensors.Own`, `BoardFans`); Afterburner y Core Temp, solo de respaldo.
- **FPS:** `LiveFrames.Rate` cuenta el último segundo hasta la última imagen (hasta 3 s si hay menos de diez) y da 0 a los 2 s sin imágenes.
- **Comparado en la PC del usuario, 32 s:** la placa coincide con `nvidia-smi`; temperatura del procesador 49,6 contra 49,1 de Afterburner; uso 11,4 contra 10,8 %. La memoria de video cuenta también la reservada, como Afterburner. La velocidad del procesador es el promedio de los núcleos, como el Administrador de tareas. Los FPS se probaron con tiempos armados, no con un juego.

### 3.2.0: escalonado que decide solo, limpieza que se retoma y consejos (publicada el 2/1/2027, 6:02)

Tres pedidos del usuario, con una condición: que la app siga liviana. Nada mide cosas nuevas ni agrega procesos: todo sale de los archivos que ya se guardaban.

- **Escalonar solo (`EscalonadoSolo.cs`, `AutoPace`, opción `EscalonarSolo`, apagada por defecto):** peso = segundos de procesador + MB leídos/400 (SSD) o /40 (rígido), con los ayudantes, mediana de los últimos 5 encendidos de `arranques.json`. Límite: 3 s; 5 si la PC queda libre en 20 s o menos; 2 si tarda 75 o más o el disco es rígido; el doble para lo que se usa mucho. Hasta 6 programas. `Needed` deja afuera ventiladores, teclado, VPN, IA y demás.
- **Aprende y se controla:** `demorados-hoy.txt` anota con `antes` a los que abriste antes de su turno. Con 2 de las últimas 5 sesiones pasa adelante; con 3 vuelve a Windows. Con 3 encendidos de antes y 4 de después, si la mediana no bajó, los devuelve. Los motivos quedan en `escalonado.json` y se ven en «Ver cuánto pesan». El primero abre entre los 30 y los 60 s (`demorados-ritmo.txt`, de texto para que el guardián no cargue nada más).
- **La limpieza automática (`CleanWatch`, en `Fondo.cs`):** se pregunta por cada archivo (`FileTools.Go`), pero mira de verdad una vez por segundo. Corta por juego, porque volviste, o por otros programas usando 50 % o más del procesador 5 segundos seguidos (descontado lo propio). Con el disco casi lleno solo corta un juego. Si fue por juego o programa pesado, retoma a los 10 minutos con la PC libre hace 5; cada corte nuevo duplica la espera, hasta una hora. La Papelera y las sugerencias automáticas también esperan (`Resto`).
- **Consejos (`Consejos.cs`, `Advisor`):** cada 3 días, enchufada y sin uso hace 5 minutos. Medido en la PC del usuario: unos 20 ms. Cada consejo tiene una razón con número; también aconseja apagar el modo juego si nunca hubo partidas. Sale en la tarjeta de Inicio y en el buscador («Qué me conviene activar»). «Más tarde» lo calla 90 días; avisos, uno cada 14 días y nunca el mismo dos veces.

### 3.1.1: «Aplicar recomendados» (publicada el 2/1/2027)

Pedido del usuario. `SystemAnalysis.Advised` da los ajustes de Windows marcados en el plan y sin hacer, menos los de `Rechazados` (lo que deshizo). No toca programas, arranque ni límites: eso es «Optimizar ahora». El botón va junto a ese y se ve solo si queda alguno (`advisedOn`). `ChangeTweaks` es el aviso que comparte con «Aplicar marcados».

### 3.1.0: arranque escalonado, subida, controladores y «Lo que hice sola» (1/1/2027)

Pedido del usuario: de cinco ideas eligió cuatro. La que quedó afuera es «¿Por qué no se duerme la PC?».

- **Arranque escalonado (`Escalonado.cs`, `Paced`):** apaga la entrada en Windows y la anota en `demorados.txt`. Abre entre el minuto 1 y el 4 de la sesión, cuando la PC se calma, y de a uno. `demorados-hoy.txt` evita repetir en la misma sesión; el guardián y la app completa se relevan. No abre lo desinstalado, lo ya abierto ni lo que alguien volvió a encender, y espera si hay algo en pantalla completa. Apagar el modo autónomo avisa que nadie los va a abrir.
- **Límite de subida (`RedLimite.cs`, `UploadLimits`):** directiva de QoS de Windows por programa (`MSFT_NetQosPolicySettingData`), con permiso. Medido en GitHub: con 4 Mbit/s, la subida pasa de 15,7 a 0,65 MB/s y los demás programas no cambian. **No sirve para descargas:** con 8 Mbit/s bajan igual, y con 1 Mbit/s bajan a 15 MB/s. Limitarlas bien exige un controlador de red propio. Con 0,2 Mbit/s el programa no conecta: por eso el mínimo que se ofrece es 1.
- **Copia de controladores (`Controladores.cs`, `DriverVault`):** `pnputil /export-driver *` a `<disco>\NitroSweep\Controladores\<PC>`; quedan las dos últimas. Solo borra y repone carpetas con su marca.
- **Lo que hice sola (`Resumen.cs`, `Deeds`):** sale del registro de siempre, sin anotar nada nuevo.
- **Al desinstalar** corre `--soltar`: devuelve los programas demorados al arranque de Windows y saca los límites. En el `.msi` es la acción `Soltar`, que no corre al actualizar.
- Estas cuatro no están en el motor viejo: las pruebas que comparan con él las dejan afuera. Las propias están en `Pruebas\Extras.Tests.ps1`; la que escribe la regla de red de verdad corre solo en GitHub.

### 3.0.3: nombres claros y menos trabajo de fondo (1/1/2027)

Pedido del usuario: mejorar cada función. Se eligió mirando sus registros reales, no a ojo.

- `Programs.Clear` y `Programs.Tip` (`Procesos.cs`): nombre y consejo para procesos que solo tienen nombre técnico (`qemu-system-*`, `MsMpEng`, `link`…). Valen también para lo ya anotado. Para `svchost`, `SlowWatch.ServicesOf` averigua el servicio y viaja en la ruta del pico como `servicio:Nombre`.
- `AutoClean.Next`: desde cuándo puede tocar limpiar, con las reglas de `Due`. Antes `Watchman.IdleFrom` despertaba a la app completa cada tres horas de PC libre, desde el día siguiente a la última limpieza.
- `BootBook.All` deja un solo renglón por programa: el arranque del 31/12 tenía siete repetidos.
- La limpieza automática **no** está rota: corre a la semana de la última limpieza, también de las hechas a mano, y el usuario limpia cada pocos días.

### 3.0.2: el modo juego no se usa donde anda peor (1/1/2027)

- `FpsBook.Verdict` decide si ayudó, no se nota o anduvo peor; `FpsBook.Worse` mira la última medición de ese juego. Si dio peor, `GameMode.Start` no toca nada (`Descansa` en `juego.json`, `GameState.Resting`) y la partida se sigue igual, para el historial y las métricas. Una medición nueva (sola una vez por mes, o desde Diagnóstico) lo cambia.
- `FpsMeter.Measure` mide el modo juego completo (`test` en `GameMode.Start`): también servicios, memoria y placa. No cierra programas. El orden es sin, con, con, sin (`FpsMeter.Order`), con 8 segundos para asentarse. Al terminar siempre saca el modo juego, y la ventana lo vuelve a poner si corresponde.

### 3.0.1: revisión de errores del código nuevo (1/1/2027)

- **Registro de fallas:** la ventana en C# se tragaba lo que fallaba en otro hilo; el motor viejo lo anotaba. Ahora `Quiet`, `Work`, `Assist` y los relojes llaman a `Fault` (`errores.log`). Antes de esta versión, que `errores.log` esté vacío no prueba que no hubo fallas.
- **Modo juego:** apagarlo con un `Boost` en marcha no deshacía nada, porque `StopMode` usa el mismo nombre de tarea (`juego`) y `Quiet` la descartaba. Lo deshace el final de `Boost`.
- **Suprimir en Juegos** estaba conectado dos veces.
- **Inglés (`Idioma`):** dos frases seguidas, las que empiezan con « · » y las que llevan «: » adentro no se reconocían. `Get-WindowTexts` descartaba los textos de una sola palabra (« archivos»); ahora los pide, y no pide los de `Fault` y `Try_`.
- **Fechas del informe mensual y de las tareas:** pasan por `Idioma.T("d/M/yyyy")`.
- `Aplicaciones.Tests.ps1` da 6 fallas en esta PC con Pester 5.7.1 (desbordamiento al simular `Start-Process`). En GitHub, con Pester 6, pasan.
- `Apertura.Tests.ps1`, «sin animaciones se abre directo», da unos 2300 ms en esta PC en escritorio oculto, también con la 3.0.0. Medido aparte, el cartel se cierra en 0,35 a 0,87 s. En GitHub pasa.

### 3.0.0: toda la app en C# (31/12)

- **El programa ya no carga PowerShell.** `Launcher.cs` abre `MainWindow.Host` (`VentanaBandeja.cs`). `/define:SOLA` marca el programa compilado; las pruebas compilan sin esa marca porque comparan contra el motor viejo. PowerShell queda solo en el guion que reemplaza el archivo al actualizarse (`Updates.Script`) y en el instalador.
- **Medido con copias aisladas, misma PC y mismos datos, contra la 2.36.12:** memoria privada en calma de 215 a **68 MB**; procesador para abrir de 13,3 a **4 s**; quieta en unos 5 s contra 10; en reposo, cero en 30 s. En la bandeja, 24 MB. El `.exe`, de 9,8 a 8,5 MB: 5,1 son el lector de ventiladores.
- **`Bandeja.cs`, `VentanaBandeja.cs`:** ícono, avisos, relevo con el guardián, atajo global, apertura y cierre. **`Actualizador.cs`, `VentanaActualizar.cs`:** buscar, firmar, instalar, volver a la anterior y mudarse a «solo mi cuenta».
- **Registro de versiones:** `Updates.Count` manda una vez por día `{codigo, version}` a `/v1/version`; el código es al azar y vive en `version-avisada.json`, fuera de los ajustes que se exportan. `GET /v1/versiones` da cuántas PC tiene cada versión en los últimos 30 días. El servidor no guarda direcciones y olvida a los 90 días. Se apaga con `ContarVersion`. Las anteriores a la 3.0.0 no se cuentan.
- **Para no abrir ni instalar nada en las pruebas** se reemplazan los campos `installer`, `starter` y `power` de la ventana.
- **`UltimoAnalisis`** se anota al terminar cada análisis: si falta, con la ventana cerrada se repite cada media hora.
- **El `.msi` salía cortado** desde que el programa comprimido pasó de 1,44 MB: `makecab` parte el gabinete como para disquetes si no se le pone `MaxDiskSize=0`. `Compilar-Instalador.ps1` ahora lo desarma y lo compara antes de seguir. La 2.36.12 lo tiene roto; llega bien con la 3.0.0.
- **Capturas de la página web:** la ventana en C# en un escritorio oculto, con datos de ejemplo puestos por reflexión, `SetProcessDPIAware`, sin borde, `Letra` en `Pequena` y `SlimScroll.DrawOver` después de `DrawToBitmap` (si no, se ve una franja junto a las listas). Si algún paso falla hay que cortar: la página queda con los datos reales.
- **Requisitos (31/12):** los dos instaladores piden .NET 4.7.2 (461808), porque `LibreHardwareMonitorLib.dll` es para esa versión, y el `.exe`, Windows 10 1607. `Pruebas/Comprobar-Net.ps1` compila en GitHub contra las referencias de la 4.7.2: si el programa usa algo más nuevo, falla.
- **El servidor se mudó de cuenta de Cloudflare el 31/12** (pedido del usuario: la otra cuenta es de otro proyecto). La 3.0.0 usa la dirección nueva. Hasta la 2.36.12 se usa `clean-ia-app.davidconde36.workers.dev`: no borrar ese Worker mientras queden PC sin actualizar. En la cuenta nueva la clave `GEMINI_API_KEY` la pega el usuario.
- **«Pantalla de carga … se cierra enseguida» falla en esta PC** (2,3 s en el escritorio oculto), también con la 2.36.12. En GitHub pasa.

### 2.36.13: el análisis de fondo, una vez por día (31/12)

- **Qué pasaba:** la fecha se anotaba solo al avisar. Sin 1 GB para mostrar, cada vuelta de fondo repetía el análisis completo, y también después de cada limpieza automática con la ventana cerrada.
- **`UltimoAnalisis`** (ajuste de esta PC, no se exporta) guarda cuándo terminó bien. `Test-SuggestionDue` pide un día desde el análisis y siete desde el aviso; una fecha futura o rota no frena.
- **`Start-IdleRefresh`:** con la ventana cerrada y sin que toque, marca lo cargado como viejo (`$App.Loaded = $false`) para que se mida al abrir.
- **Sale de un análisis externo del código** hecho sobre una versión vieja. Lo demás que proponía ya estaba: guardián en C#, `ShowSignal` en lugar del reloj de 400 ms, relevo al cerrar la ventana y pausa al jugar. Descartado: 3 a 8 MB en la bandeja, .NET solo ya ocupa más.

### 2.36.12: actualizarse sin cupo de GitHub (31/12)

- **Qué pasó:** la PC del usuario no tomó la 2.36.9. La API de GitHub da 60 consultas anónimas por hora a cada conexión, sumando todos los programas, y estaba en cero: contestaba 403. La app no lo decía, volvía el guardián, y ese ya había marcado la versión hasta el siguiente tramo de seis horas.
- **`Get-DirectRelease`:** si la API falla, arma el Release desde `releases/latest` (la redirección no gasta cupo) y la lista `firma.json`, comprobada con la clave del autor. Probado con el cupo en 0: bajó y verificó la 2.36.9 en 2,8 s. Por ese camino no hay notas de la versión.
- **`$App.UpdateMiss`:** una descarga fallida deja el renglón `ocupada` para que el guardián pruebe en una hora.
- **Para mirar el cupo:** `curl -s https://api.github.com/rate_limit` (no gasta).

### Ventana entera en C#: etapas 1 a 3 (31/12)

- **Pedido del usuario:** pasar todo a C# para bajar la memoria con la ventana abierta. Quedan unas 20.000 líneas de PowerShell; la ventana son 9.600.
- **`Ventana.cs`:** marco completo (menú, temas, letra, guardián, ventana angosta) y la página Historial, con el registro y «Qué creció». Se abre con `--nativa [carpeta de datos] [imagen]`, solo lee y nadie llega a ella desde la app.
- **Medido en copias aisladas, ventana abierta en calma:** 214 MB privados la de siempre, **33 MB la nueva** (56 residentes); a la vista en 150 ms y 0,4 s de procesador. PowerShell no se carga. Son 14 páginas menos y sin análisis: va a subir con cada una.
- **Para no cargar PowerShell sin querer:** .NET lo trae al entrar a cualquier función que nombre `PSObject`. Por eso `Painter.Unwrap` va aparte. La prueba con imagen deja un `.txt` con lo que se cargó: ahí no tiene que estar `System.Management.Automation`.
- **`Pruebas/Ventana.Tests.ps1`** compara cada dato con el que da el motor. Cada página nueva suma las suyas.
- **Etapas 2 y 3:** `Data.Update` lee, cambia y guarda en un solo turno, y con el archivo dañado no escribe. `Quarantine` restaura y elimina como el motor; solo borra carpetas con el nombre del elemento adentro de una cuarentena. Con dos páginas, 38 MB.
- **Inicio:** el pronóstico, lo liberado en el mes, las unidades y la actividad dan lo mismo que el motor. Con tres páginas, 42 MB.
- **Pruebas:** todos los archivos cargan los mismos `.cs`, `Ventana.cs` incluido. En GitHub corren en un solo proceso: el primero que carga los ayudantes los fija para el resto.
- **`Limpieza.cs`:** catálogo, medición y limpieza. Comparado en la PC del usuario: 22 orígenes idénticos y el mismo total byte por byte; mide en 0,46 s contra 1,2. Antes de borrar relee los ajustes y vuelve a pasar cada ruta por las tres barreras; con los ajustes dañados no borra. Lo abierto se omite.
- **`Sugerencias.cs`:** búsqueda, puntaje, aprendizaje y paso a la cuarentena. Comparado en la PC del usuario campo por campo: 50 sugerencias iguales. Antes de mover vuelve a comprobar todo, y si no puede anotar algo en la lista de la cuarentena lo devuelve a su lugar.
- **Que no se pierda nada (pedido del usuario, 31/12):** `documentos/PARIDAD.md` lista las 547 cosas de la versión completa (botones, columnas, ventanas, ajustes, mejoras, herramientas), sacadas del código por `Paridad.ps1`. Se marca con una x solo lo completo y probado. `Pruebas/Paridad.Tests.ps1` falla si algo no está en la lista, si algo marcado no está en C# o si se saca la versión completa con algo sin marcar.
- **`Aplicaciones.cs`, `Desinstalar.cs`, `Winget.cs` y `VentanaApps.cs` (etapa 5a):** lista de programas y de la Store, arranque, desinstalador, restos y winget. Lo que pide administrador lo hace el mismo programa: se abre con `--permiso <quitar|restaurar|arranque> <carpeta> <SHA256 de la lista>`, comprueba la huella y hace solo eso (`Raised`); ya no hace falta un PowerShell aparte. La cuarentena guarda los mismos campos que el motor, así que lo quitado con una versión se restaura con la otra. Buscar restos: 9,9 s contra 31 en 11 programas, con los 268 renglones iguales.
- **`Disco.cs` y `VentanaDisco.cs` (etapa 5b):** `WinQuery` le pregunta a Windows (WMI) por objetos COM, sin cargar `System.Management`; se lee con la opción 0, porque con la 48 .NET recibe solo la primera fila. `Disks`, `WindowsSpace`, `VirtualDisks`, `Mover` y `PathGuide` dan lo mismo que el motor: 5 discos, 4 unidades y 237 rutas sin diferencias. Lo que pide permiso va por `Raised` (`optimizar`, `windows`, `compactar`). `Quiet` corre lo de fondo de la ventana con prioridad baja.
- **`Fondo.cs` (etapa 4b, lista):** Windows con permiso, cerrar y reabrir programas, limpieza a fondo y automática. Comparado con el motor sin diferencias y conectado a Limpieza e Inicio. Los trabajos largos nuevos van por `Work` en `Ventana.cs`.
- **`VentanaPares.cs` y `VideoReader` en `Sugerencias.cs` (etapa 4d, lista):** los videos se leen con la biblioteca moderna de Windows, buscada por reflexión: no hay referencia al compilar. Usa los mismos `videos.json` y `fotos.txt` que el motor. Lo encontrado a pedido queda en `twins` entre un análisis y otro.
- **`VentanaBuscar.cs` (etapa 2b, lista):** `Finder` (buscador y atajos), `Gain` (números de «Compartir») y sus ventanas.
- **`Utiles.cs` y `VentanaHerramientas.cs` (etapa 7, lista):** `SaveBook` copia y recupera partidas, `GameDrive` dice qué juego conviene mudar, `SpeedBook` mide y compara, `WorkMode` frena y suelta (con `lock`: el reloj y el botón no se pisan), `Consent`, `OldDrivers`, `Eraser`, `Tidier`, `Chores` (tareas) y `MonthData` (informe). Escriben los mismos archivos que el motor. `toolTimer` late cada 20 s solo si hay tareas o modo trabajo. El campo `power` apaga o suspende de verdad: en las pruebas se reemplaza siempre.
- **`Preferencias.cs` y `VentanaAjustes.cs` (etapa 8, primera parte):** `Preferences` guarda niveles y carpetas, olvida lo aprendido, exporta e importa, y lee `Novedades.txt`. `Verbs` y `RunKey` (clic derecho y arranque) se cambian en las pruebas para no tocar el Windows real. Las casillas salen de `setWords`, que también usa el buscador. `Launcher` y `News` los pone quien abre la ventana. Al final de `VentanaAjustes.cs` quedan las funciones provisorias: atajo global, bandeja.
- **`Asistente.cs` y `VentanaAsistente.cs` (etapa 8, segunda parte):** `Assistant` arma el resumen de la PC, pregunta al servidor y convierte los códigos en un plan (`Plan`, `Run`, `Say`); `AskJob.Stop()` corta el pedido. `Assistant.Server` se cambia en las pruebas. `GeminiReview(tipo, horas, partida)` hace las revisiones solas y `GeminiCard(página)` arma la tarjeta. `Maker.PageLayout` llama a `PageAgain`, que reacomoda la página una sola vez cuando un cartel cambia de alto.
- **`Rendimiento.cs` y `VentanaRendimiento.cs` (etapa 7, lista):** `FanPlan` decide las órdenes al servicio de los ventiladores y explica la refrigeración; `ProgramLimits` frena y suelta los programas con límite. La página usa `PerfMonitor`, que ya estaba en C#, y le pasa a `Painter` los colores de cada pieza (`Hues`). Al cerrar la ventana, lo frenado se suelta y los ventiladores prestados a un juego vuelven a lo suyo.
- **Etapa 6 y Juegos (listas):** `Ajustes.cs` (mejoras de Windows), `Procesos.cs` (qué trabaja de fondo), `Analisis.cs` (análisis de la PC), `Revision.cs` (Diagnóstico) y `Juegos.cs` (modo juego), cada una con su `Ventana…cs`. Los ajustes con sus valores de fábrica salen de `Opciones.cs`.
- **El inglés de la ventana en C#:** no se cambia el código. `Textos.cs` (solo al compilar) lee las sumas de textos y arma frases con huecos: `"Moví " + n + " a la cuarentena"` es «Moví {0} a la cuarentena», y esa es la clave en `en.txt`. Al mostrar, `Idioma.T` reconoce la frase, traduce lo que va en los huecos y, si no la conoce, prueba por oraciones. Las frases con menos de 4 letras fijas no se reconocen, porque aparecen en cualquier texto. Los controles propios, las listas y las ayudas (`Hints`) ya llaman a `Idioma.T`; un control de Windows común, no.
- **6 pruebas de `Aplicaciones` fallan en esta PC** por Pester 5 y sus `Mock` de `Start-Process`; en GitHub pasan. Comprobado el 31/12 corriendo la misma suite sobre el código anterior.
- **Pruebas que usan el motor:** las rutas de datos se cambian en el mismo lugar donde se cargó `Motor.ps1`; con `$script:` dentro de una función de Pester el motor sigue viendo las de verdad y escribe ahí. `Pares.Tests.ps1` muda todas las rutas al empezar y se niega a seguir si alguna quedó afuera. `Aplicaciones.Tests.ps1` tarda más de 80 s y no se puede partir: todos sus bloques usan el mismo programa de mentira.
- **Las páginas se arman con su tamaño real** (`Open`): armadas a 200 píxeles, las tarjetas con botones quedaban a medio acomodar.
- **Pruebas a la vez:** `Ventana`, `Fondo` y `Cierre` comparten el turno `Local\LimpiadorIA.Limpieza`; de esas, una por vez. Las demás se pueden correr juntas.
- **`Fuentes.ps1`:** la lista de los `.cs`, en un solo lugar para `Compilar.ps1` y las pruebas. Un archivo nuevo se suma ahí.
- **Falta del marco:** el buscador, los otros números del menú, «Compartir» y el inglés.
- **Medido también:** las 15 páginas juntas ocupan 24 MB; cargarlas o soltarlas por separado en PowerShell no cambia el total.

### 2.36.11: el guardián reintenta en una hora

- `Save-GuardState` agrega el renglón `ocupada` (`versión|ticks`) cuando la última instalación encontró el programa ocupado. `Guard.AskMark` lo lee: esa versión puede abrir la app desde una hora después del choque, y de ahí en más cada hora. Las demás siguen cada seis.
- **Descartado por no rendir:** recorrer sin tubería los accesos directos en `Get-InstalledApps` (unos 40 ms, lo mismo que varía la medición).

### 2.36.10: accesos directos recordados

- **`Engine.KnownTarget`** (`Ayudantes.cs`) guarda adónde lleva cada `.lnk` mientras no cambien su fecha de modificación, su fecha de creación ni su tamaño. Los que no se pudieron leer se prueban de nuevo.
- Medido con 156 accesos: 133 ms antes, 13 ms desde el segundo análisis. El primero después de abrir la app tarda igual. Mismos accesos, nombres y destinos.
- **Descartado por no rendir:** leer las imágenes de ComfyUI con un búfer más chico (221 a 188 ms: abrir los archivos ya son 137) y filtrar antes las aplicaciones de la Tienda (170 ms igual).
- **`lin.ps1` engaña** con las líneas que tienen `continue`: les carga tiempo que no es suyo. Antes de cambiar algo, medir la función entera.

### 2.36.9: actualización que reintenta y optimizador que no lee dos veces

- **Falla vista en la PC del usuario (31/12, 01:20, de 2.36.7 a 2.36.8):** el instalador terminó con el código 5. A la misma hora, el Administrador de reinicio de Windows intentó cerrar el «Servicio de inventario y
  compatibilidad de proveedores», que tenía abierto `CleanIAApp.exe`. La app lo anotó en `ActualizacionFallida` y no volvía a probar por tres días.
- **`Wait-Free`** (en `$updaterScript`) espera a que el programa quede libre antes de instalar. **`Invoke-Setup`** repite ante el código 5: cuatro intentos, o uno solo si cada intento haría que Windows pida permiso.
- **`Test-FailedUpdate`** decide el descanso: una hora si estaba ocupado (`Ocupado`), tres días lo demás. El guardián pregunta por la misma versión una vez cada seis horas, así que desde la bandeja tarda hasta eso.
- **La primera actualización que lo aprovecha es la que sigue a la 2.36.9:** instala el guion de la versión que ya está puesta.
- **`Get-SystemAnalysis`** revisa los ajustes mientras corre la muestra de medio segundo del procesador; antes los revisaba después. `Get-SystemFacts` acepta el perfil y el reloj ya leídos.
- **Los discos se leen una vez:** `Get-PcProfile` los devuelve en `Discos` y `Get-LimitFacts` se los pasa a `Get-DriveHealth`. No se guardan ni se envían.
- **`Get-CardFacts`:** en NVIDIA la ventana de memoria la dice la placa; las dos consultas largas a Windows quedan para AMD, Intel o si la placa no contesta.
- **Medido, alternando versiones:** de 0,83 a 0,62 s. Plan, consejos, límites y puntajes: iguales. El camino de AMD e Intel es el mismo código de antes, sin probar en una PC así.
- **Lo que queda es espera de Windows:** servicios 0,2 s, tienda 0,1, modo de energía 0,08. Los 3 s de «procesos» son una muestra a propósito.
- **Cobertura del limpiador** (revisada en la PC del usuario el 31/12): lo que no cubre suma poco. `ProgramData\Package Cache` (487 MB) no se toca: hace falta para reparar o desinstalar programas. Los `ScriptCache` de los navegadores
  tampoco: van atados a una base de datos.

### 2.36.8: catálogo de cachés y cartel de carga

- **`FileTools.CleanPaths`** pasa la lista entera de cada entrada por las tres barreras (`SafePath`, `PersonalPath` y «Nunca tocar») en una sola llamada. Usa las mismas funciones; solo recuerda, dentro de esa
  llamada, qué carpetas de arriba ya revisó. `Get-CacheCatalog` baja de 0,59 a 0,47 s. Comparado con la versión anterior, con y sin exclusiones: mismas entradas y rutas.
- **Ninguna carpeta se recorre dos veces** (142 rutas, 0 repetidas o anidadas). Lo que más queda en el catálogo es `FindChromiumProfiles` (0,27 s, disco); al medir, los temporales del usuario.

- **`AppMark.Put`** guarda el fondo y la letra del logo ya ajustados a su lugar y los copia tal cual en cada cuadro. **`AppMark.PutInk`** dibuja solo la parte pintada de la estrella: recorta el lienzo y no la
  imagen, porque recortar la imagen la corría medio punto.
- **Medido por cuadro, a 125 %:** logo quieto de 2,0 a 0,9 ms; entrada animada de 2,5 a 1,7. En la app entera el cartel usa cerca de un 9 % menos: el resto es la ventana, el texto y la espera.
- **Comparado:** 63 cuadros en tres escalas, con una diferencia máxima de 2 sobre 255.
- **Probado y descartado:** dibujar cada cuadro en una imagen propia y copiarla. Se ve idéntico, pero suma 0,3 ms por cuadro.
- **Probado y descartado:** recorrer carpetas con `FindFirstFileEx` (sin nombres cortos y en tandas grandes) en lugar de `GetFileSystemInfos`. Gana entre 10 y 20 %, casi todo el tiempo es Windows, y no
  justifica tocar el código que decide qué se borra.
- **Probado y descartado:** no congelar ni reacomodar la ventana al poner el tema en la apertura. Tarda lo mismo (0,61 s la sección «Inicio de la app»): el primer acomodo hace falta y solo cambia de lugar.
- **El armado de la ventana, sentencia por sentencia** (2,2 s): fuera del tema (0,18) y la primera página (0,15), ninguna pasa de 0,1 s. Bajarlo pide pasar páginas enteras a C#.

### 2.36.7: el análisis en C#, otra parte

- **`Engine.CleanName`**, **`Engine.CompanyToken`** y **`Engine.Identity`** reemplazan el interior de `Get-CleanAppName`, `Get-PublisherToken` y `Get-AppIdentity`. `Get-GonePrograms` junta los registros en listas con tipo.
- **`Get-StoreApps`** pide `InstallLocation` una sola vez por aplicación: Windows la calcula en cada lectura.
- **Medido en caliente, alternando versiones, con 104 aplicaciones:** búsqueda de restos de 0,28 a 0,15 s; inventario de 0,91 a 0,80 s.
- **Comparado con lo anterior:** 611 nombres e identidades, 44 programas desaparecidos y la lista de la Tienda: iguales.
- **Lo que queda del análisis:** `Engine.ModelsUsed` 0,29 s (lee workflows e imágenes), `Engine.StartEntries` 0,18, `Engine.Shortcuts` 0,14 y `Get-AppxPackage` 0,10. Ya es C# o Windows contestando.

### 2.36.6: la ventana abre antes

- **`Build-SettingsPage`** arma las tarjetas de Ajustes la primera vez que se entra (`Switch-Page`) o que se abre el buscador, que lista sus casillas. Hasta entonces `Sync-SettingsPage` y `Update-Shape` no hacen
  nada (`$App.SettingsReady`). Las tarjetas van con `$script:` porque las usan `Update-Shape` y los eventos. `Update-ExplorerLabel` se sigue llamando al abrir, aparte.
- **`Maker.CardFlow`** y **`Maker.ZoomCards`** reemplazan a `Set-CardFlow` y a `$App.CardRows`. El reacomodo de Ajustes baja de 0,26 a 0,11 s.
- **Medido, alternando copias aisladas:** la ventana queda lista en 3,9 s en lugar de 4,3, y su hilo usa 0,35 s menos. La primera entrada a Ajustes tarda 0,52 s; las siguientes, 0,03.
- **`FileTools.SafePath`** y **`FileTools.PersonalPath`** son las barreras de la limpieza; `Test-SafePath` y `Test-PersonalPath` las llaman. Comparadas con las anteriores en 2.135 rutas: iguales, salvo 4 rutas
  inválidas que antes daban error y ahora cuentan como personales. El catálogo de cachés baja de 0,67 a 0,58 s.
- **El análisis al abrir** usa 3 a 4 s de procesador. Por partes, en caliente: cachés 1,2; sugerencias 0,9; aplicaciones 0,7. Lo que más pesa del catálogo es `FindChromiumProfiles` (0,28 s, disco).
- **Quién usa el procesador al abrir** (medido hilo por hilo el 30/12, 11,4 s hasta quedar la ventana lista): el hilo de la ventana 3,6; el del primer análisis, que corre a la vez, 2,3; el cartel de carga 1,4;
  otros hilos cortos, el resto. Antes acá decía que eran unos 3 s de PowerShell compilando bucles: era un error, limitar esos hilos no cambió nada.
- **Probado y descartado:** `ProfileOptimization` de .NET (sin diferencia) y dar el tema a cada lista recién al crearse (el costo solo cambia de momento, y la Papelera de Disco se acomodaba distinto).
- **Dónde se va el tiempo al abrir** (hilo de la ventana, 4,1 s antes de este cambio): carga del motor 1,1; Ajustes 0,36; Inicio 0,3; Optimizar 0,28; Rendimiento 0,17; tema y primera página 0,6.
  `Update-Home` y los encabezados suman 0,3 en total: pasarlos a C# gana poco.

### 2.36.5: las piezas de la ventana en C#

- **`Maker`, al final de `Ayudantes.cs`:** crea etiquetas, botones, tarjetas, cajas, barras y desplegables, y trae los eventos que se disparan al acomodar (`Compact`, `Banner`). Las funciones de
  `Limpiador-IA.ps1` conservan nombre y parámetros y solo lo llaman. `Maker.Scale` se pone junto con `$App.Scale` (al arrancar y en `Set-UiZoom`): si se cambia una, va la otra.
- **Comparado con la 2.36.4 en copias aisladas:** 2.960 controles en 4 tamaños de ventana y 891 con zoom 1,3, zoom 1 y carteles mostrados y ocultos. Mismo lugar, texto, letra y márgenes.
- **Medido:** el hilo de la ventana al abrir, en tres pares: 8,2→7,8, 4,9→4,7 y 5,6→4,5 s. Unos 4 MB menos.
- **`Get-Tweaks $pc $only`:** con una lista revisa solo esos ajustes. Una lista vacía o `@($null)` no devuelve ninguno; `$null` a secas significa todos, así que `Invoke-Tweaks` pasa `@($ids)`.
- **`Get-GamePreparation`** ya no llama a `Get-SystemFacts`: usaba dos datos de ahí. De 0,95 a 0,19 s en la PC del usuario.
- **`Fill-AppList`** no arma nada con otra página a la vista: deja `$App.AppsStale` y `Switch-Page` la llena al entrar. Al sacar capturas se arma siempre.
- **Medido y dejado como está:** medir todas las cachés tarda 0,4 s; armar el catálogo, 0,7 s, en buena parte por `Test-SafePath` y `Test-PersonalPath`, que son las barreras de seguridad y no se tocan.
  Los restos de programas ya comparten la lista de aplicaciones con el análisis: pedirla más tarde no ahorra nada.
- **Cortes con la letra más grande** (ya estaban en la 2.36.4): el alto mínimo de un cartel se guarda ahora sin escala en `Maker.Banner`; el lugar de «Preguntar» sigue al ancho del botón; la barra del disco y
  el aro de Optimizar se corrieron 2 y 4 píxeles. `--captura carpeta --parte zoom`, al 100 % y al 125 %: sin cortes. En Juegos dos botones vuelven con hasta 4 píxeles de diferencia, por redondeo.
- **Requisitos del MSI:** `AppSearch` lee del registro de 64 bits Windows 10, .NET 4.6 y PowerShell 5.1, y `LaunchCondition` frena si falta algo; `Installed OR …` deja desinstalar siempre. La tabla
  `Signature` tiene que existir aunque esté vacía: sin ella `AppSearch` falla y el MSI rechazaría a todas las PC. Lo cuida `Pruebas\Instalador.Tests.ps1`, que arma un MSI y evalúa sus condiciones sin instalar.
- **`--captura` se cortaba en Juegos con tema oscuro** (también en la 2.36.4): el juego de ejemplo no tenía `Ruta`. `Get-GameProfile` sin ruta devuelve ahora el perfil común. `Get-GameFolder` no se tocó:
  si devolviera una carpeta vacía, `StartsWith` daría por parte del juego a cualquier programa.

### 2.36.4: optimizador, limpiador y colores de la ventana

- **`PcLook`** (`Ayudantes.cs`): lecturas rápidas. El uso del procesador sale de dos lecturas de `GetSystemTimes`, sin contar a la app: `LoadPercentage` de
  `Win32_Processor` hace esperar un segundo por consulta, también si se pide la clase entera. Las líneas PCI Express van por `cfgmgr32` (antes, `Get-PnpDeviceProperty`, 300 ms).
- **Tareas programadas** (`Get-TaskState`, `Get-OwnTasks` en `Optimizar.ps1`): con `Schedule.Service`. `Get-ScheduledTask` tarda 350 ms por llamada y queda de respaldo.
- **Medido en la PC del usuario, segunda vuelta:** `Get-SystemAnalysis` de 3,1 a 1,1 s; `Get-Hardware` de 1,1 a 0,04 s; `Get-Launchers` de 0,9 a 0,55 s. Mismo plan y puntaje; 208 tareas
  y 64 programas de arranque iguales.
- **`PcLook.Table`**: lo que usa `ConvertTo-Hashtable` para cada archivo de datos. 28 casos comparados, iguales: de 499 a 17 ms. `Get-Spikes` de 242 a 32 ms y `Get-Diagnosis` de 849 a 386.
- **`Painter`** (`Ayudantes.cs`): colores del tema y márgenes. Comparados 766 controles en los dos temas: ninguno distinto. El hilo de la ventana gasta 0,5 s menos al abrir (dos corridas).
- **Descartado:** agregar los controles con el acomodo frenado (`Add-Stack`). Ganaba 0,2 s y los carteles ocultos arrancaban con otra forma.
- **Limpiador:** `apps:instaladores` (paquete de versiones **anteriores** del navegador y el de Chrome; el `setup.exe` de al lado desinstala y no se toca), `apps:actualizaciones`
  (`*-updater\pending`, 14 días) y `LocalLow\NVIDIA\DXCache`. Una ruta del catálogo ahora puede ser un solo archivo (`FileTools.DeleteFiles`).
- **El paquete de Brave y Vivaldi no es un resto:** el código de Brave (`chromium_src/chrome/installer/setup/unpack_archive.cc`, brave-core PR 31937) le aplica la próxima actualización al
  `chrome.7z` instalado; si falta, ese intento falla con `DIFF_PATCH_SOURCE_MISSING` y hace falta el instalador entero. Chrome abandonó eso y borra el archivo él mismo. Por eso el de la versión
  instalada va en la categoría `paquetes`: `SoloPreguntar`, sin marcar y con el costo escrito. No se probó borrarlo en una PC real.
- **El motor sin los ayudantes:** `Mudar-Instalacion.ps1` carga `Motor.ps1` solo. `ConvertTo-Hashtable` usa `PcLook` si existe y, si no, la versión en PowerShell. Sin ese respaldo `Read-Json`
  tomaba el error por un archivo dañado y devolvía los valores por defecto. Toda función básica que pase a C# necesita lo mismo.
- **Avisos del compilador:** las pruebas compilan con `Add-Type`, que los toma como errores. `Compilar.ps1` no: un campo sin asignar pasa acá y falla en GitHub.

### 2.36.3: primera parte del motor en C#

El usuario aprobó el 30/12 pasar el motor de PowerShell a C# por etapas. Esta es la primera, y solo toca partes que **leen**: qué se puede borrar lo siguen decidiendo `Test-SafePath`, `Test-PersonalPath` y `Test-Excluded`, en PowerShell y con las mismas reglas.

- **`Engine`, al final de `Ayudantes.cs`:** accesos directos (`Shortcuts`), menú Inicio (`StartEntries`; si no devuelve nada se usa `Get-StartApps`), programas abiertos (`Running`), uso de cada app (`UsesOf`), archivos de modelos (`ModelFiles`), qué modelos nombran los workflows y las imágenes (`ModelsUsed`), programas borrados (`Gone`) y nombres reducidos (`Token`).
- **`ModelsUsed`** lee de a un archivo y busca todos los nombres de una pasada. Antes juntaba todo el texto en memoria y lo recorría una vez por modelo.
- **`FindProjects`** lee cada carpeta una sola vez, en lugar de hacer hasta trece consultas.
- **`tamanos.json`** (`Get-KnownFolderSize`): cuánto ocupa la carpeta de cada programa que no dice su tamaño. Vale una semana, o hasta que cambie la fecha de la carpeta. Medirlas era más de un tercio de `Get-AppUsage`: con los tamaños ya guardados baja de 1,4 a 0,7 s.
- **Relevo trabado por un aviso** (`Test-RelayBusy`): después de actualizarse sola, el aviso «Me actualicé…» espera a que haya alguien usando la PC, y mientras tanto la app no le dejaba el lugar al guardián. Visto en la PC del usuario con la 2.36.2: 205 MB, con la PC sin usar hacía una hora. Ahora el aviso viaja en `guardia.txt` con la clave `aviso` y lo da el guardián (`Guard.Tell`); si la completa vuelve antes, se lo devuelve en `guardia-vuelta.txt`. Reproducido en copias aisladas: la anterior sigue entera (221 MB), la nueva queda en 24 MB. En la PC del usuario, la 2.36.3 se instaló sola el 30/12 a las 16:30 y quedó solo el guardián, con 33 MB. Falta ver el globo en pantalla.
- **Al probar el relevo en una copia,** poner `UltimaVersionVista` en sus ajustes: el diálogo de novedades también lo frena.
- **Fechas hacia C#:** van como `Ticks` en `long[]`. Un `DateTime` que viene de PowerShell puede llegar envuelto en `PSObject`, y `is DateTime` da falso.
- **Medido en la PC del usuario:** sugerencias, segunda vuelta, de 1,8 a 0,9 s. Apertura completa en copias aisladas: de 23,9 s de procesador (una corrida) a entre 19,1 y 20,4 s (tres corridas), de los que unos 6 s son armar la ventana.
- **Resultados comparados con el motor anterior:** catálogo, accesos directos, modelos y sugerencias, iguales. En Aplicaciones cambia que ahora reconoce como abiertos programas que antes Windows no dejaba mirar.
- **Para la próxima etapa:** medir la función entera, no envolver cada una: el envoltorio inflaba las que se llaman mucho. Lo que sigue pesando es armar la ventana, el catálogo (0,65 s) y las apps de la Store (0,27 s). Armar la ventana está repartido parejo entre las páginas: no hay una sola parte que arreglar. Unos 7 s no son ni la ventana ni el análisis. Medido en el análisis solo, 1,2 de 4,6 s van en hilos aparte; la explicación probable es que PowerShell compila ahí lo que se repite más de 32 veces, un límite fijo que no se puede cambiar.

### 2.36.2: la app gasta menos

- **Por qué:** el 30/12 NitroSweep era lo que más procesador había gastado en la PC del usuario (98 s en 33 minutos, con dos limpiezas manuales en el medio) y llegó a 563 MB.
- **Memoria con la ventana abierta** (`Request-Trim`, `[Frugal]::Collect`): antes salía sin hacer nada si la ventana estaba a la vista. Ahora junta la memoria al terminar cada tarea, cuando hay 2 s sin tocar nada. `Trim` hace lo mismo y además vacía lo que está en uso: solo escondida.
- **Sin `ClearScriptBlockCache`:** medido con 12 tareas vacías, vaciar la caché de PowerShell costaba 3,8 s de procesador contra 1,6 y dejaba más memoria ocupada (173 MB contra 147). No volver a ponerlo.
- **Relevo trabado** (`$App.Assist.Tuya`): las revisiones automáticas de Gemini se anotan en `Charla`, y con una charla el guardián espera 2 horas. Ahora cuenta solo si la persona escribió. Reproducido con copias aisladas: la 2.36.1 se quedaba entera, la nueva pasa a 24 MB.
- **Después de limpiar cachés elegidas** (`Start-CacheRefresh`, `Merge-CacheRows`): se miden de nuevo solo esas. La limpieza completa y la de a fondo siguen analizando todo, porque también tocan sugerencias.
- **Medido, mismo recorrido con las dos versiones a la vez** (seis páginas y dos limpiezas simuladas, sin borrar nada): pico de 419 a 297 MB, ventana abierta en calma de 355 a 251 MB y procesador de 47 a 33 s.
- **Lo que falta:** abrir la completa sigue costando unos 25 s de procesador. Es casi todo PowerShell: para bajarlo de verdad hay que pasar partes a C#.

### 2.36.1: comparación de FPS a la vista

- **La comparación con y sin modo juego ya existía** (`Measure-GameFps`, desde la 2.14): lo nuevo es mostrarla en «Historial por juego» y explicar por qué falta.
- **Por qué falta** (`Save-FpsMiss`, `Get-FpsNote`): `Motivos` en `fps.json`, por nombre de juego. Se borra al medirlo. Al tercer intento fallido avisa una vez y no insiste. Sin intentos, dice qué lo frena: modo juego apagado, medición apagada o permiso de Windows.
- **Programas de capturas:** están en `$notGames`, que también usa el guardián. `Get-GameLog` esconde del historial lo que se había anotado por error, sin borrarlo de `partidas.json`.
- **Traducciones con datos (`$(…)`):** en `en.txt` no pueden llevar comillas “ ”: PowerShell las toma como cierre del texto y la app en inglés no compila.
- **Pruebas:** no correr a la vez las partes 3 y 4 de 5 de `Optimizar.Tests.ps1`: una mide prioridades y la otra las cambia.

### 2.36.0: informe de la semana

- **De dónde sale:** de `Semana` en `carga.json`, 21 días resumidos (`Get-WeekDay`), con la misma mirada de cada dos minutos: carga de fondo, memoria ocupada, dormidos, memoria recuperada y cuánto usó cada programa. `Dias` sigue igual, con siete días, porque de ahí salen los límites. La primera vez se arma con lo que ya había en `Dias`, sin memoria ni dormidos.
- **El guardián** agrega la memoria ocupada y los dormidos al final del renglón `carga`; un renglón viejo, sin esos datos, se lee igual (`Import-GuardLoad`).
- **Qué cuenta como carga de fondo:** los programas que no están adelante y usan al menos 2 % del procesador o 2 MB/s de disco. «Procesador» es el promedio de toda la semana, no de los ratos en que trabajó.
- **Comparar** (`Get-WeekReport`): solo si las dos semanas tienen tres días y cien miradas. El texto aclara que también influye para qué se usó la PC: no se promete que la diferencia sea del optimizador.
- **Qué hago** (`Get-LoadAction`): lo que la app hace con cada programa según sus reglas de hoy, no un registro de lo que hizo.
- **Aviso semanal** (`ResumenSemanal`, apagado de fábrica): empieza por lo que más cargó y al tocarlo abre el informe, que también ofrece activarlo.

### 2.35.0: perfil por juego, optimizador que decide según la PC y limpieza que se corta y retoma

- **Perfil del juego** (`Get-GameProfile`, `Save-GameProfile`, `Show-GameProfile`): suma `Fuerte`, `Pantalla`, `Vent` (`pNN`) y `Metricas` (`fps`, `todas`, `no`). La ventana esconde lo que esa PC no puede hacer (`$can`).
- **Monitor** (`ScreenRates.Now/Raise/Put`): cambia los Hz sin guardarlos en el registro y no toca nada si el juego maneja la pantalla solo (`Presence.OwnsScreen`). Al salir vuelve solo si sigue como lo dejó la app.
- **Ventiladores prestados** (`VentJuego`, `VentPrestado`): la velocidad del perfil vale durante la partida; sin una elegida, vuelven a automático.
- **Cuándo actuar** (`Sleeper.Plan`): `Weak` es 8 GB o menos, o cuatro núcleos. `SinceLogon` mide desde que nació el escritorio, porque con el inicio rápido el reloj de la PC no vuelve a cero. Los primeros diez minutos revisa seguido.
- **Ceder el paso** (`GameBooster.Cede`, `Sleeper.Courtesy`, `Yielding`): al que usa más de medio núcleo sin ventana se le baja un escalón la prioridad y nada más. No cuenta como dormido ni se cierra. `$yieldNever` son los que no se tocan; los programas de IA están ahí. Vuelve a lo suyo al pasar adelante, al calmarse o al cerrar la app.
- **Adornos** (`Test-AutoTweak`, `$weakTweaks`): transparencias y efectos, solos únicamente si la PC es justa y además está cargada.
- **Agrupar servicios** (`servicios-juntos`, `SvcHostSplitThresholdInKB`): se ofrece con 8,5 GB o menos, nunca se aplica solo.
- **Limpieza que se corta** (`Get-CleaningRule`, `Test-KeepCleaning`): con un juego, siempre; si volviste a la PC, también, salvo que falte lugar. Va de mayor a menor.
- **Limpieza que retoma** (`Pendientes` en `limpiador.json`, `Invoke-PendingCleanup`): lo de más de 100 MB que quedó abierto o cortado. Prueba cada tres horas como mínimo, con la PC libre; el guardián se entera por `Get-GuardIdle`.
- **App más liviana:** el lector de FPS se cierra al terminar la partida, porque no dejaba irse a la completa. En una PC justa la completa le deja el lugar al guardián a los 90 segundos en vez de 5 minutos, y las animaciones van a la mitad de cuadros.
- **Medido el 29/12:** el guardián instalado usó 3,6 s de procesador en 99 minutos y 13 MB en memoria (33 MB privados). Abrir la completa cuesta unos 22 s de procesador repartidos en 12 s: 6 la ventana, 5 el primer análisis, 2,4 las cachés y el resto PowerShell. Arrancar en la bandeja, 4,5 s. Las animaciones no son lo que pesa.
- **Pruebas en partes:** la clave de prueba de `Optimizar.Tests.ps1` lleva el número de proceso, así varias partes corren a la vez. Dos copias de la misma parte no: «Modo juego, con procesos de verdad» cuenta también los procesos de la otra y falla.

### 2.34.0: guardián liviano, uso medido y cierre de lo que no se usa

- **Por qué:** casi toda la memoria de la app en la bandeja es PowerShell, y no la devuelve ni destruyendo la ventana. Medido con una copia aislada: 203 MB privados la app completa, **24 MB el guardián**, con 0,1 s de procesador al arrancar.
- **Guardián** (`Guard.Run`, el mismo .exe con `--guardia`): ícono, menú y atajos, dormir y cerrar lo que no se usa, límites, momentos lentos, programas que acumulan memoria, instalaciones, uso, espacio, arranque y versión nueva. `Launcher.cs` carga PowerShell recién en `OpenFull`; no nombrar nada de `System.Management.Automation` en `Main`, o .NET lo carga igual.
- **Cuándo abre la completa** (`Guard.Call`): al abrirla, limpiar, un juego, una versión nueva, una tarea programada, una instalación, un programa que acumula memoria, un modelo de IA sin usar, y la vuelta de control cada 4 horas o con la PC libre. Trabaja con prioridad baja y se va a los 2 minutos.
- **Cuándo deja al guardián** (`Test-RelayDue`): 5 minutos después de cerrar la ventana, 2 horas si hay una charla del asistente. Después de actualizarse espera a que la persona vuelva y vea el aviso de la versión nueva. En la PC del usuario (29/12, 16:39): 31 MB en lugar de 198.
- **Lo que se pasan:** `guardia.txt` (de la completa al guardián, `Save-GuardState`) y `guardia-vuelta.txt` (al revés, `Import-GuardBack`), renglones «clave, tabulación, valor». Los programas dormidos pasan con `Sleeper.Pack/Unpack`, sin despertarse. Reemplaza a `relevo.json`.
- **Al prender la PC** arranca solo el guardián si `Guard.CanServe`: misma versión y nada a medias (juego, modo trabajo, actualización). Si no, la completa.
- **Indicador** (`Get-GuardHealth`): abajo a la derecha, verde si trabaja, rojo si está apagado o no pudo arrancar.
- **Uso real** (`UseWatch`, `uso-real.txt`): quién pasó adelante, cuándo y cuánto. Antes de siete días de datos no se decide nada; lo que ya sabía `uso.json` cuenta como mucho cuatro.
- **Cerrar lo que no uso** (`CerrarSinUso`, apagado de fábrica; lo ofrece «Optimizar ahora»): `Sleeper.CloseUnused` cierra solo si todo el programa duerme hace 30 minutos, no tiene ninguna ventana y no se usa hace 7 días. Nunca lo de `$sleepKeep`, que suma impresoras (`$printers`) y más nubes (`$clouds`). Dos veces en un día: queda dormido. Tres días distintos: se saca del arranque una sola vez.
- **Aligerar la PC ahora** y **Preparar para jugar** (`Start-Lighten`): duermen en el momento y muestran memoria y procesador medidos antes y después.
- **Coolers a la vista** (`$UI.PerfCoolers`, un segundo `PerfFans` en la tarjeta de abajo de Rendimiento): hasta cuatro, primero los que giran. Con la tarjeta angosta no se muestran.
- **Texto de la refrigeración** (`Get-CoolingText`): si la placa madre no nombra el conector del procesador, cuenta los ventiladores que ve y sus vueltas. Dice que no puede verlas solo si no informa ninguna.
- **Tarjeta de Gemini en Optimizar:** una franja de un renglón (el texto se llama `Fino`), que se abre al tocarla. En las demás páginas sigue igual.
- **Reloj del panel de juegos:** con segundos. `GamePanel.Align` mide apenas cambia el segundo, para no saltear ninguno.
- **Optimizar:** tarjeta de arriba compacta y franjas que se arrastran (`New-Grip`; `AltoResumen` y `AltoDetalle`, doble clic para volver).
- **Optimizar y Juegos siguen separadas:** juntas, la lista perdería el lugar que se pidió, y con el guardián no se ahorra memoria.

### 2.33.1: la versión nueva se ofrece siempre

- **Con `ActualizarSolo` apagado**, `Invoke-UpdateTick` también busca y baja (con la firma comprobada), pero `Install-Update` no la instala sola: muestra el cartel y, desde la bandeja, `Send-UpdateOffer` avisa una vez por día. Antes no buscaba.
- **Una versión en espera** (ajuste apagado o Windows que pide permiso) ya no frena la búsqueda: si sale otra, se ofrece la última. No se cambia la que está en cuenta regresiva ni la que la persona pidió.
- **Relevo:** una versión en espera con el ajuste apagado no lo frena, para no dejar la bandeja con el doble de memoria. `Save-UpdateFile` no baja de nuevo un archivo que ya está y coincide.
- «Más tarde» dice la verdad con el ajuste apagado.

### 2.33.0: limpieza a fondo, memoria de video y sugerencias

- **Limpieza a fondo** (`Get-DeepCleanPlan`, `Invoke-DeepClean`, `Show-DeepClean`): una lista con un consejo por fila: «Conviene» (marcado) y «Elegís vos» (sin vuelta atrás). Por pedido del usuario muestra solo lo que no afecta a programas ni a Windows: la hibernación, los puntos de restauración y la compresión quedan en su tarjeta. Se elige el disco (`Get-DeepDrives`, `Select-DriveCatalog`); fuera del de Windows mira cachés, la Papelera y la carpeta `Temp` de la raíz.
- **Seguridad:** `Test-PersonalPath` rechaza cualquier ruta que sea del usuario o que la contenga, al armar el catálogo y otra vez al borrar. Solo la categoría `apps-ia` puede estar adentro de Documentos o Descargas. `ReadUnit` (Ayudantes.cs) nunca entrega documentos (.docx, .psd, .blend…): entre los temporales pueden ser la única copia. La caché de Go se acepta solo si tiene su forma (`00` y `ff`), porque `GOCACHE` se puede apuntar a cualquier lado.
- **Limpieza automática:** mide una vez por día (`Save-JunkSize`) y limpia si se juntó el 2 % del disco (entre 2 y 10 GB) y nadie usa la PC. `Select-BusyCaches` aprende qué cachés se llenan enseguida y las deja un mes. Se guarda en `limpiador.json`, al lado de `ajustes.json`. Nunca acorta plazos. Con poco lugar espera al menos seis horas entre limpiezas: antes se repetía cada media hora.
- **Memoria de video:** `Clear-VideoMemory` pide a ComfyUI y a Ollama que suelten el modelo si no trabajan. Los programas de IA no se cierran, duermen ni limitan (`Get-ModelFamily`): al jugar se avisa con `GameNotice` (Herramientas.cs), un cartel sobre el juego que no toma el foco, porque los avisos de Windows no se ven en pantalla completa.
- **Frenos ocultos nuevos:** `rebar`, `ranura`, `superposicion` y `modo-energia`. Se ven en Diagnóstico, en Juegos («Lo que falta») y en Optimizar («Sugerencias para mejorar el rendimiento»). Resizable BAR se lee con NVML (`Sensors.CardWindow`) en NVIDIA; en las demás, por la zona de memoria que informa Windows. `Get-BarNotice` lo sugiere cada dos semanas y confirma una vez al quedar activado.
- **Optimizar discos** (`Get-DriveHealth`, `Get-DriveAdvice`, `Read-DriveStatistics`): la fecha y la fragmentación salen de `HKLM\SOFTWARE\Microsoft\Dfrg\Statistics`, sin permiso. El tipo que Windows no sabe se le pregunta al disco (`DiskKind.Spins`). Un disco que falla no se puede marcar. Trabaja con `defrag /O`, y si algo quedó atrasado sale como freno `discos`.
- **Superposición de NVIDIA:** se apaga solo desde NVIDIA App. Probado el 29/12: cambiar `IsShadowPlayEnabledUser` no alcanza, y si se cierra el proceso el servicio lo vuelve a abrir. Por eso la app la sugiere y abre NVIDIA App, sin tocar el registro.

### 2.32.0: carga revisada cada dos minutos, íconos y juegos que se corrigen solos

- **Quién usa qué:** `ProgramUse.Table` (`Diagnostico.cs`) lee todos los procesos con una sola llamada al núcleo (1 ms) y no necesita permiso para los servicios ni el antivirus. `InUse` es el número del Administrador de tareas; `Memory` es lo reservado.
- **`ProcessBoard`** (`Herramientas.cs`): junta los procesos por programa, dice si están abiertos, de fondo o son de Windows, y de dónde sale su ícono. `RefreshAsync` mide aparte; `Measure` espera unos segundos y puede sumar la placa. En Optimizar lo muestra `BoardTimer`, solo con la página a la vista.
- **Revisión cada dos minutos:** `SleepTimer` mide y `GuardTimer` decide 2,5 s después (`Invoke-LoadGuard`). `Get-SweepPlan` elige la fuerza. Con «Optimizar solo», `Add-LoadSample` guarda en `carga.json` siete días de quién trabaja, en reposo y en uso; `Get-ChronicLoad` pide un tercio de las veces en tres días distintos, y `Get-LimitPlan` propone el límite. Los límites que puso la app llevan `Solo = $true`.
- **Con permiso silencioso:** si `Test-ElevationPrompt` dice que Windows no va a preguntar, el optimizador automático también hace los ajustes de `$autoTweaks` que piden administrador.
- **UAC:** el usuario pidió no sugerirlo. Tiene puntaje 0 y queda en «Ver todos» como opcional.
- **Modo juego:** al empezar pide memoria desde el 55 % de uso (antes 80 %), frena las ventanas de las tiendas (`$gameShells`) y para `WSearch`, `SysMain` y `DiagTrack` con `Set-GameService`. No cambia cómo arrancan: si la PC se corta, al prender vuelven. Se anotan en `juego.json` antes de pararlos.
- **Juego lento:** `Add-GameLook` anota cada cinco segundos, solo con el juego adelante. Cada dos minutos, `Get-GameHealth` decide si va lento, con tirones o peor que siempre, y la causa. En la partida, `Start-GameMode … $hard` baja lo demás a la prioridad más baja (`GameBooster.Press`) y pide memoria. Al cerrar, `Complete-GameTuning` pone los ajustes que falten; en la partida siguiente compara y, si dio 15 % menos, los deshace y los anota como rechazados. Queda en `partidas.json`: `Exigente`, `Mejora` y `Salud`.
- **FPS solos:** ajuste `MedirFps`, activado de fábrica. `Test-FpsDue` decide: una vez por mes y por juego, tres intentos, y nunca si Windows va a mostrar su cartel. Para contar durante la partida usa la misma copia con permiso de las métricas (`Sync-GameLink`).
- **Sección de Juegos:** `Get-GameFixes` arma lo arreglado y lo que falta, y `FixBoard` lo dibuja. Con el modo juego y `MedirFps` activados, además pone lo que falta en Windows.
- **En las pruebas** `$gameServices = @()` y `$gameShells = '^$'`: sin eso pararían servicios y frenarían Steam de verdad.
- **Uso real:** probado por el usuario (29/12). Falta mirar, desde el 1/1/2027, los límites que propone `carga.json`.
- **Tamaño que se adapta:** `Get-TextZoom` (`Motor.ps1`) sale de la letra elegida (`Letra`: Pequena 1, Mediana 1,1, Grande 1,25), del tamaño de la ventana y del alto de la pantalla. `$App.Scale` = escala de Windows (`ScreenScale`) × `Zoom`, así `S` ya devuelve todo agrandado. `Set-UiZoom` cambia en vivo lo que está armado con `UiZoom.Apply` (`Ayudantes.cs`), que recuerda la medida original de cada cosa para que ir y volver no la corra. Lo que se guarde en píxeles fuera de un control hay que agrandarlo ahí. Los diálogos se arman cada vez, ya con el tamaño nuevo. La ventana mínima y las métricas del juego usan `ScreenScale`.
- **Tipografía:** se compararon ocho; queda Segoe UI Variable. Es la de Windows 11 y no hay que incluirla.
- **Estilo:** cada página tiene su color en `$pageHues`, para el menú (`NavButton.Hue`) y el título (`HeaderTile`). Los degradés salen de `Shapes.Partner`.
- **Captura rápida del tamaño:** `--captura carpeta --parte zoom` prueba cinco tamaños en cada página y que al volver quede igual. Tarda un minuto.

### 2.31.0: velocidad de los ventiladores

- **Quién la aplica:** el servicio `NitroSweepSensores`, versión 2, no la app. Los mínimos y las protecciones están en `Sensores.cs` (`Knob`, `Drive`), para que ningún programa los saltee: conector del procesador 50 %, bomba 70 %, los demás 30 %. Si un ventilador se frena del todo, su mínimo sube. Procesador a 86 °C o placa de video a 83 °C: a pleno hasta bajar a 76 y 74. Sin temperatura, los de la placa madre no bajan del 70 %.
- **No se escribe en la BIOS**, aunque el usuario lo pidió: Windows no tiene una forma segura y común de hacerlo y un error puede dejar la PC sin arrancar. En su lugar el servicio guarda lo elegido en `velocidades.txt`, pasa a inicio automático y lo aplica al arrancar Windows, sin abrir la app ni iniciar sesión. Hasta ahí manda la BIOS. Sin velocidades elegidas vuelve a arrancar a pedido.
- **Órdenes:** códigos de control, que no dejan pasar otra cosa que un número: 129 a 144 elige el ventilador, 150 a 250 es la velocidad, 251 automático y 252 todos en automático. El servicio contesta en la memoria compartida con renglones `m` (versión) y `c` (cada control).
- **Volver a automático:** al detenerse suelta cada control antes de `Close()`. Si se corta de golpe, Windows lo reabre y repone lo elegido. `manual.txt` avisa que la placa madre quedó en manual: su modo original vuelve recién al reiniciar (`BoardFans.Stuck`).
- **`FullSpeedFirst`:** la biblioteca, al pasar a manual, escribe primero su valor guardado, que sería cero. Así escribe 100 y la bomba no se frena ni un instante. No quitarlo.
- **En la app:** `Show-FanSpeed`. Se guarda en `VentTodos` y `VentUno`; `Get-FanWish` y `Get-FanOrders` (`Motor.ps1`) deciden y `Sync-FanSpeed` manda solo lo que cambió. Con «Tengo refrigeración líquida» el conector del procesador no baja del 70 %. «Rápida solo al jugar» usa `$App.Game`, así que necesita el modo juego.
- **Lector viejo:** no informa controles (`BoardFans.Version` 1) y «Cambiar velocidad» ofrece actualizarlo.
- **Piezas nuevas:** la placa de video necesita `System.Numerics.Vectors.dll` y `System.Buffers.dll`; van en `Compilar.ps1`, `Preparar-Sensores.ps1` y `Launcher.cs`. Medido: 44 MB, 17 ms de procesador por segundo con la página abierta y 7 solo manejando.
- **Probado en la PC del usuario** (B550M, RTX 3070 Ti), solo subiendo: placa de video a 50, 55 y 60 %, procesador a 100 %, vuelta a automático, cierre de golpe y reposición al arrancar.

### 2.30.0: ventiladores, refrigeración y animación por pieza

- **Lector de la placa madre:** servicio propio `NitroSweepSensores` (`Sensores\Sensores.cs`), que arranca a pedido y corre como sistema. Usa LibreHardwareMonitorLib 0.9.6 (MPL-2.0) y el controlador firmado PawnIO 2.2.0 (GPL-2 con excepción); las licencias van en `Sensores\LICENCIAS.txt`. En esa versión solo leía.
- **Compilar:** `Preparar-Sensores.ps1` baja los dos componentes a `Externos\` (fuera de git), con versión y SHA-256 fijos, y `Compilar.ps1` los mete en el `.exe`, que pasa a unos 9 MB.
- **Instalar y quitar:** `CleanIAApp.exe --sensores` (pide permiso) lo copia a `C:\Program Files\NitroSweep Sensores`. Lo ofrecen el instalador Inno, ya tildado, y el botón «Ver los de la placa madre» en Rendimiento. Al actualizar no se instala solo. `NitroSweepSensores.exe --quitar`, también en Aplicaciones instaladas, lo saca; PawnIO, solo si lo puso él (`pawnio-propio.txt`). El desinstalador Inno lo quita, salvo en silencio, porque así también se muda la app.
- **Cómo hablan:** memoria compartida `Global\NitroSweepVentiladores`. La app lo despierta cada 5 lecturas con el código 128 y el servicio se apaga solo a los 20 s sin eso. Medido: 19 MB y menos de 5 ms de procesador por segundo.
- **Solo los conectados:** `PerfMonitor.Sort` no muestra un conector de la placa madre en cero, salvo que haya girado antes: ahí es una falla. Los nuevos aparecen solos. `PerfFans.Area` reparte el lugar; con muchos, los textos pasan al costado (probado hasta 16).
- **Giro:** 45 veces más lento que el real y proporcional. Más rápido, a 30 cuadros por segundo parecería girar al revés.
- **Refrigeración (`Cooling.Judge`):** mira temperatura, uso y si algo que giraba se detuvo. No se puede saber si es líquida: lo dice el usuario con «Tengo refrigeración líquida» (`RefriLiquida`), que cambia los consejos.
- **Animaciones (`PerfScene`):** chip, memoria, figura 3D, bloques y globo. La falla de la turbina de la 2.28.0: al girar borraba pedazos del anillo, con poco uso cambiaba 4 veces por segundo y los cuadros tenían puntos blancos distintos.
- **«Conectar ventiladores»:** `Show-FanGuide`, siete pasos (`$fanSteps`) con dibujos de `FanGuide`. Al agregar un paso hay que cambiar `FanGuide.Steps`.

### 2.29.0: avisos de Windows al actualizar

- **`Show-Toast` (`Motor.ps1`)** muestra un aviso moderno. No depende del ícono de la bandeja, así que sigue a la vista con la app cerrada. Los globos quedan de reserva: el 25/12, después de cuatro actualizaciones con aviso final, Windows no tenía registro de ninguno.
- **Al empezar**, `Install-Update` muestra «Actualizando a la versión…», que se borra solo a los 10 minutos. **Al terminar**, `Send-UpdateNote` lo reemplaza: los dos usan la etiqueta `version`. El final espera si hay un juego o pantalla completa y, desde la 2.30.1, a que el usuario toque el teclado o el mouse (`Test-UserAway`): la app se actualiza justo cuando no la usan.
- **Qué registra, en la cuenta:** `Software\Classes\AppUserModelId\NitroSweep.PCOptimizer` (nombre e ícono) y el enlace `nitrosweep:`, que abre la app sin pasarle nada de lo que diga el enlace. No agregarle `%1`: una página web podría mandarle órdenes. El desinstalador Inno quita las dos; el MSI y la portátil no.
- **Pruebas:** reemplazar siempre `Show-Toast` por una función vacía, o usar otro `$toastId` y `$hidden`. Si no, los avisos aparecen en la pantalla de quien prueba. En un escritorio oculto Windows dice que hay algo en pantalla completa: para probar el aviso final va `NoMolestar` apagado.
- Los demás avisos (limpieza, disco lleno, resúmenes) siguen con `Show-Balloon`.

### 2.28.0: página Rendimiento

- **Medir (`PerfMonitor`, `Herramientas.cs`):** un hilo aparte, una vez por segundo y solo con la página a la vista (`Watch-PerfPage` lo frena al salir, al minimizar o en la bandeja). Guarda 60 lecturas y las borra si pasaron más de 5 s sin medir. Reusa `Sensors`; el disco sale de `IOCTL_DISK_PERFORMANCE` (el más ocupado, sin permisos) y la red, de la conexión que más mueve, para no contar dos veces una VPN.
- **Programas:** cada 2 s, por diferencia (`PerfMonitor.Compare`). La placa por programa cuesta más y se lee solo con «Video» elegido (`Focus`). La red por programa pide administrador: la página lo dice y no inventa.
- **Dibujo (`Ayudantes.cs`):** `PerfTile`, `PerfScene`, `PerfFans`, `PerfChart` y `PerfRows`. `PerfPaint.Curve` es monótona: no dibuja picos que no hubo. Los colores por pieza están en `$perfHues`, medidos para daltonismo; no reordenarlos.
- **El ventilador** (la turbina de la 2.28.0) es una hoja de 24 cuadros en grises (`Icono\Turbina.png`) hecha con `Icono\turbina.py` y `Icono\hoja.py`; la app la tiñe. Blender está instalado desde la Store: se corre con `blender-launcher.exe -b -P`, porque `blender.exe` directo da acceso denegado.
- **Gasto:** 100 ms de procesador por segundo con animaciones, 33 sin ellas y 7 solo midiendo. Antes de acotar el redibujo eran 300: `MotionValue.Pace` limita los cuadros y `slide.Changed` invalida solo la zona que se mueve.
- **`Sensors.Speed`** abre su contador aparte: en frío tardaba más de 5 s y frenaba la primera lectura, también en las métricas en pantalla.
- **Capturas:** usan `$App.PerfSample`, datos inventados.
- **Métricas sobre el juego (`GamePanel`):** se dibujan en una imagen con transparencia por punto y se entregan con `UpdateLayeredWindow`. No volver a `Opacity` ni `TransparencyKey`: transparentaban las letras y les dejaban un borde sucio. Letra Bahnschrift, con Segoe UI de reserva. `widest` guarda el lugar del valor más ancho para que el panel no cambie de tamaño; un dato nuevo tiene que estar ahí. Si nada cambió, no se redibuja.
- **La hora** es el dato `hora`, en minutos desde la medianoche, y se escribe con el formato corto de Windows. Viene sin tildar.

### 2.27.0: frenos ocultos, Gemini en Arranque y Administrador de tareas

- **Ajustes «Reparar»** (`Get-TweakCatalog`, con `SoloSiMal`): memoria virtual apagada, `LargeSystemCache`, `Win32PrioritySeparation`, autotuning de red y tope del procesador en el plan. `Get-Tweaks` los muestra solo si están mal o si los cambió la app. Tipos nuevos en `Set-TweakValue`: `Tope` (powercfg, sin permiso) y `Red` (netsh, con permiso); `PagingFiles` es el único `MultiString` y solo acepta `pagefile.sys`.
- **`Get-HiddenLimits`** no cambia nada: compara velocidad de la memoria con la de fábrica (también la del código de la pieza, porque sin XMP muchos módulos informan la básica), canales, núcleos y memoria limitados desde msconfig, y Hz del monitor (`ScreenRates`, Diagnostico.cs). Sale en Diagnóstico y en los consejos de Optimizar.
- **`FaltaReiniciar`**: un ajuste con `Reinicio = 'equipo'` cambiado después del último arranque de Windows.
- **Administrador de tareas:** la app ya escribía en `StartupApproved`, el mismo lugar. Lo nuevo es enterarse: `StartupState.Read` (unos 8 ms) se compara cada 2 s con la página a la vista, y `Sync-StartupChoices` olvida lo que la app había apagado y ahora está encendido. `Watch-OffPrograms` no vuelve a apagar lo que tiene la marca de encendido a mano (`Test-StartupChosen`): un programa que se anota solo en `Run` no la deja.
- **Gemini en Arranque:** revisión `arranque` (`Get-StartupContext`), a lo sumo cada 6 horas. Usa lo medido en los últimos cinco arranques (`Get-StartupCosts`). Al plan solo entra lo del arranque; lo de seguridad y sonido va sin código. Probado con el servidor real y datos de ejemplo: la primera versión proponía apagar OneDrive, que se usa mucho; el pedido ahora lo excluye.

### 2.26.0: modo juego más efectivo

- **`GameBooster.Yield`** (después de `Quiet`): prioridad de disco baja, prioridad de placa de video por debajo de lo normal y núcleos aparte (`SpareCores`: los de bajo consumo, o un tercio del total; con menos de cuatro no reparte). Las marcas `DidDisk`, `DidVideo` y `DidCores` van en `Prioridad` de `juego.json`, y `Restore` las deshace. Solo lo usa el modo juego: dormir, límites y modo trabajo siguen con `Quiet`.
- **Medido el 24/12** (Ryzen 5 5600X, juego simulado de 5 hilos, medianas de 3, orden rotado). Cuadros por segundo, antes y ahora: fondo de 12 hilos con disco, 394 y 615; 12 hilos, 329 y 821; 5 hilos, 425 y 611; 2 hilos con disco, 641 y 670. Por separado, los núcleos dan los cuadros y la prioridad de disco baja la espera de lectura (1,4 a 0,8 ms). **El efecto en la placa de video no está medido.**
- **`Clear-GameMemory`:** desde 80 % de memoria usada, `EmptyWorkingSet` a los frenados, una vez a cada uno por partida.
- **Repaso** cada 30 segundos en vez de 2 minutos.
- Un programa que se usa en otro monitor durante la partida también queda en esos núcleos; para excluirlo está «Dejar» en el perfil del juego.
- **Cómo repetir la medición:** un programa C# aparte que hace de juego (hilos que se esperan en cada cuadro y leen memoria y disco) y otro que hace de fondo. Comparar solo, `Quiet`, `Quiet` + disco, `Quiet` + núcleos y todo, rotando el orden y con varias cargas. Con una sola carga engaña: con fondo al 40 % los núcleos no sumaban. No correrlo a la vez que las pruebas.
- **Pruebas:** `GameBooster.Shape` devuelve disco, placa, núcleos y prioridad de un proceso; la placa da -1 si el programa no la usa. `PickSpare` recibe los datos de Windows, así se prueban procesadores que no están a mano.
- Avisos de Windows: no se tocan, porque Windows ya los calla solo con un juego a pantalla completa.

### 2.25.0: datos más seguros

- **`Read-Json` / `Write-Json`:** un turno por archivo (`Enter-JsonTurn`, un mutex con nombre) entre todos los hilos y copias de la app, y un temporal por hilo. Antes, con varios hilos, fallaban 413 de 450 guardados y 171 de 450 lecturas volvían vacías; ahora, ninguno.
- **Ocupado no es dañado:** insiste un segundo. Si no lo puede leer devuelve el valor por defecto, y antes de pisarlo deja una copia `.anterior`. `.dañado` queda para el JSON que no se entiende.
- **Tareas largas:** no guardar los ajustes leídos al empezar; volver a pedirlos con `Get-Settings` justo antes de guardar (`Invoke-AutoCleanup` perdía lo cambiado mientras limpiaba).
- **Ventana:** `Ventana` guarda también `X` e `Y`. `Get-WindowPlace` la ubica, y `Show-Ready` la trae a una pantalla que se vea.
- **Singular:** `Get-FilesText`, `Get-ItemsText` y `Get-OldItemsText`.

### 2.24.0: quitar un juego de la lista y más animaciones

**Animaciones** (todas con `Motion`; terminan solas y no gastan procesador en reposo): onda y brillo en `ModernButton` (`DrawLights`), filas y
casillas en `ModernList` (`RowColor`; lo elegido y lo tildado se animan solo con el mouse, para que no titile al volver a llenar la lista), flecha de
`ModernCombo` (dibuja encima, sin `Invalidate`, para que no titile), salto del ícono en `NavButton`, luces de `GameHero`, brillo de `ScoreRing` y menús que se aclaran (`Flourish.Unfold`).

**Quitar juego:** botón «Quitar juego», clic derecho o tecla Suprimir en la página Juegos. `Set-GameHidden` (Optimizar.ps1) guarda la carpeta del juego
en `JuegosOcultos`: `Get-GameList` ya no lo devuelve (salvo con `-Todos`) y `Test-IsGame` no lo toma como juego. No toca sus horas, su
perfil ni `JuegosSi`/`JuegosNo`, así que vuelve como estaba desde «Más», «Juegos quitados», o al agregarlo a mano. La copia de partidas lo
sigue incluyendo. «Cerrar al jugar» pasó a «Más»: con seis botones, la barra se achicaba a íconos.

**Velocidad** (cuatro corridas alternadas contra la 2.23.0): lista en 8,4 s contra 9,2, y cerca de 12 % menos de procesador al abrir y recorrer las páginas.
- `Get-Settings` devuelve una copia de lo ya leído mientras no cambien la hora ni el tamaño del archivo: 1 ms contra 14. Recién escrito (2 s) no se guarda. La lectura es `Read-Settings`.
- `Get-StartEntries` guarda 30 s la lista del menú Inicio (`Get-StartApps` tarda 430 ms).
- `$loadMotor`: las tareas de fondo cargan el motor aparte de su trabajo. Pegados, Windows revisaba el texto entero en cada tarea y la ventana esperaba.
- Para medir: con `DoEvents`, una página que está mostrando la cascada de filas parece trabada medio segundo. No lo está: medir con «Animaciones» apagado.

**Aspecto:** `ModernList.DrawCell` pone dos renglones solo si entran enteros; `Request-UpdateRoom` cambia el alto del cartel después de acomodar; `Update-NavTitles` achica primero el pie del menú; `Format-Age` traduce «hoy», que el traductor no toca porque es una clave.

**Ventana que se acomoda** (mínimo 640 × 520; antes 980 × 640):
- `Update-Rail`: con menos de 950 de ancho, el menú es una tira de íconos (`NavButton.Rail`) con el nombre al pasar el mouse. Con menos de 760, márgenes de 18.
- `Update-Shape <página>`: acomoda la página al ancho (angosta: menos de 650). La llaman `Switch-Page` y el cambio de tamaño. Una página nueva que necesite cambiar se agrega en su `switch`.
- `Set-Grid` cambia las columnas de una tabla; `Set-CardFlow` parte los textos de una tarjeta de Ajustes y corre lo de abajo; `Set-DetailRoom` agranda la tarjeta de explicación; `Set-Banner` pasa los botones abajo.
- `ModernList.Spare`: columnas que se guardan cuando el nombre queda sin lugar. Con lugar de sobra, `DetailColumn` se lleva una parte.
- `--captura` recorre todas las páginas en nueve tamaños y anota lo encimado o cortado en `problemas.txt`.

### 2.23.0: Herramientas

- **`$toolCatalog` (`Limpiador-IA.ps1`)** manda en todo: la lista de la página, el botón, el buscador y `Open-Tool`. Una herramienta nueva se agrega ahí, y su estado en `Get-ToolStates`.
- **Diálogos:** `New-PickCombo`, `New-PickCheck`, `Set-PickList` y `Set-ChoiceList` anotan lo elegido en `$App.Pick`, `$App.Picked` y `$App.Choice` al momento, porque al cerrarse el diálogo el control ya no existe.
- **`$UI.ToolTimer` (20 s)** corre solo si hay límites, modo trabajo o tareas (`Sync-ToolTimer`). Las tareas esperan si estás jugando o si hay otro trabajo.
- **Partidas (`guardados.json`):** `Copy-SavePlace` copia a una carpeta `.copiando` y le cambia el nombre recién cuando `CopyState` dice que está completa. Quedan 5 versiones (2 si pesa más de 500 MB). Restaurar guarda antes lo de ahora y nunca saca la versión elegida (`$protect`).
- **Historial:** las partidas van en `partidas.json`, dentro de cada juego; `Stop-GameMode` las conserva. Compara la mediana de las tres últimas con las anteriores.
- **Modo trabajo (`trabajo.json`):** guarda qué frenó y cómo estaban los avisos de Windows. Si la PC se apaga en el medio, se deshace al abrir. No convive con el modo juego y frena el relevo de la bandeja.
- **Permisos:** a los programas de escritorio Windows solo les quita el acceso a todos juntos (`NonPackaged`). No se puede de a uno: no prometerlo.
- **Borrado seguro:** `Get-EraseBlock` rechaza Windows, programas, carpetas personales enteras y enlaces. No entra en enlaces. En SSD y en discos que no reconoce avisa que pueden quedar restos: no sacar ese texto.
- **Apagar:** cuenta regresiva de 60 segundos; Enter y la barra espaciadora cancelan. Usa `shutdown /s /t 0`, porque con más de 0 Windows fuerza el cierre de lo que tenga cambios sin guardar.
- **Diálogos en pantallas chicas:** `Set-DialogFit` achica la lista y suma desplazamiento si el diálogo no entra.

### 2.22.0: actualizarse sin permiso y Gemini una sola vez

- **El último permiso (`Test-UpdateMoves`):** instalada para todos los usuarios y con Windows pidiendo permiso, la actualización pasa la app a la cuenta (`Mudar`) y las siguientes son silenciosas. Solo si `Test-OnlyUser`: no hay otra persona con carpeta de usuario; las cuentas ocultas (`SpecialAccounts\UserList`, como las que crea Codex) no cuentan y ante la duda dice que no. Tampoco si la vez anterior falló, si es volver a una versión anterior o si es el MSI.
- **Por qué no una tarea programada con permisos altos:** dejaría en la PC algo que instala como administrador sin preguntar. La carpeta de la cuenta no necesita permisos.
- **La PC del usuario ya se actualizaba sola:** tiene `ConsentPromptBehaviorAdmin = 0`, Windows no pregunta, y sigue instalada para todos.
- **`Pruebas\Mudar-Instalacion.ps1`:** instala, falla a propósito, vuelve atrás y se muda, con el instalador real. Solo en GitHub (trabajo `mudanza`, en cada PR).
- **Gemini:** se pregunta en la primera ejecución (`Show-NewsIfUpdated`, sin ajustes previos) y nunca más. `$assistantTerms` ya no bloquea la charla: `Test-AssistantAccepted` pide 2 o más y `Test-AssistantAlone`, 3. Lo que se mande de más en el futuro necesita su propio número y arranca apagado para quien aceptó antes; se prende en Ajustes, donde sí se cuenta.

### 2.21.0: animaciones, errores y escalas

- **Reloj de las animaciones (`Motion`/`MotionValue`):** el tiempo corre desde el primer cuadro, y un cuadro lento cuenta 60 ms como mucho. Antes, abrir Aplicaciones trababa 370 ms en la primera pintada y se comía la animación entera.
- **Cascada (`ModernList.Appear` y `Veil`):** Windows dibuja cada fila dos veces, entera y por columna; el velo tiene que ir en las dos (`OnDrawItem` y `OnDrawSubItem`), si no la segunda pasada lo tapa.
- **Tema (`Dissolve`):** una foto de la ventana se desvanece encima de la nueva. `Set-Colors` la saltea para no pintarla.
- **Errores (`errores.log`):** `Write-ErrorLog` anota 200 como mucho, sin repetidos y sin datos personales; salen en el informe de Diagnóstico. Lo que falla en un botón o un reloj llega por `Application.ThreadException`, no por `launcherErrors`: la app usa `ErrorActionPreference = 'Stop'`. Antes salía la ventana de .NET, con «Salir».
- **Escalas:** `--escala 1.5` junto con `--captura` arma las capturas con otra escala de Windows. `NavButton` toma sus medidas de la letra, y en una pantalla baja el menú se aprieta (`Update-NavTitles`).
- **Páginas que se desplazan (`Set-PageScroll`):** `AutoScrollMinSize` no tiene que contar lo que va contra el borde de abajo, porque Windows lo suma aparte. Con las dos cosas aparecía una barra habiendo lugar.
- **Filmar una animación:** la cámara (`PrintWindow`) va en otro hilo. Desde el hilo que dibuja, `DoEvents` no vuelve hasta que la animación termina y parece que no hubiera.

### 2.20.0: puntaje, buscador, calor y barras

- **Puntaje de Inicio:** `Get-PcScore` (`Diagnostico.ps1`) empieza en 100 y resta por los renglones «Mal» y «Mirar» de Diagnóstico y por el disco. Sin antivirus resta 25, «Mal» 18, «Mirar» 7 y lo que solo conviene (copias, piezas, efecto) 3. Con la ventana abierta, Diagnóstico corre solo una vez después de cargar; en la bandeja, no.
- **Renglón «Antivirus»** (`Get-CareDiagnosis`): Defender, u otro antivirus **encendido** según `root/SecurityCenter2` (bit 0x1000 de `productState`). Si no se puede saber, no aparece.
- **Buscador (Ctrl+K o la lupa):** `$searchActions` tiene las funciones, con otras palabras para encontrarlas; las páginas, los renglones de Diagnóstico, los ajustes, los programas, el arranque y las casillas de Ajustes se suman solos (`Get-SearchIndex`). Una función nueva se agrega a `$searchActions`. El orden lo da `Find-Entries` (`Cuidado.ps1`).
- **Memoria y reposo:** `Measure-Startup` guarda `Usada` y `Reposo` cuando la PC quedó tranquila. `Compare-Boots` pide 3 arranques de cada lado con esos datos; los anteriores a la 2.20 no los tienen.
- **Calor:** `calor.json`, un renglón por día con la placa de video **mientras se juega** (sale de `Send-HeatWarning`, una vez por minuto). `Get-HeatReport` compara los últimos 15 días con lo de hace 60 o más: 3 y 5 días como mínimo, de 10 minutos cada uno. Avisa desde 6 °C. El procesador sigue afuera: pide un controlador.
- **`SlimScroll` (`Ayudantes.cs`):** barra propia encima de la de Windows, que sigue mandando. Escucha los mensajes del control; para saber si se ocultó usa `WM_WINDOWPOSCHANGED`, porque `WM_SHOWWINDOW` llega antes. `Set-Colors` la agrega a listas, paneles con `AutoScroll` y la charla. En las capturas hace falta `DrawOver`: `DrawToBitmap` dibuja al revés lo superpuesto.
- **Primer relevo a los 20 minutos** (`Test-RelayDue`, `Primera`): con 160 MB o más y aunque no se haya abierto la ventana. Medido en una copia aislada con la espera acortada a 4 minutos: 185 MB antes, 126 a 130 después; la copia nueva no repite los trabajos del día. Los siguientes esperan 2 horas, como antes.
- **Dónde se pide el puntaje (`Update-Diagnosis`):** al cargar los datos, al aparecer la ventana y al abrirla desde la bandeja. Hacen falta los tres: los datos suelen llegar detrás del cartel de carga, con la ventana escondida.

### 2.19.0: interfaz

- Menú por grupos: el tercer valor de `$navItems` abre un grupo con ese título. `Update-NavTitles` los esconde (alto 0) si la ventana es baja: en la mínima entran justo las trece páginas.
- `Update-DiagBadge`: número en Diagnóstico con lo de la última revisión de esta sesión. No revisa sola para llenarlo.
- `ModernList`: con `EmptyGlyph` o `EmptyHint`, la lista vacía se dibuja al medio (`DrawEmpty`). Sin ellos queda como antes, que es lo que usan los cuadros chicos.
- Sugerencias usa filas de 42 y `DetailColumn = 1`. Los botones de Cuarentena no se ven si está vacía.
- Atajos en `Get-ShortcutPage` (Cuidado.ps1). Ctrl+Alt queda afuera porque AltGr llega así.

### 2.18.0: ¿sirvieron los cambios?

- **`Get-ChangeEffect` (`Diagnostico.ps1`):** cruza `arranques.json` (ahora guarda 60) con las fechas de `Get-DatedChanges`: ajustes, programas quitados y arranque apagado. Compara la mediana de hasta 5 arranques de cada lado, con 3 como mínimo; menos de 3 s o del 10 % cuenta como igual. Los cambios hechos entre los mismos dos arranques van juntos. Si no hubo tres arranques medidos antes, no muestra el renglón.
- **`Test-DefenderReminder` (`Optimizar.ps1`):** una hora después de apagar Defender desde la app avisa, y repite cada 3 horas como mucho. Mira cada 30 minutos, así que el primer aviso puede llegar a la hora y media. No lo enciende sola porque Windows pide permiso.

### 2.18.0: memoria en la bandeja, medida en la app real

- La 2.17.1 decía «la mitad de memoria», pero eso vale **justo después del relevo o de abrirse** (unos 125 MB reservados). A los 2 minutos corre el piloto y sube: en la PC del usuario, 192 a 197 MB. Sin haber abierto la ventana, el relevo espera 2 horas.
- Medido con copias aisladas durante varios minutos: **el módulo Storage** (`Get-PhysicalDisk`, `Get-Partition`, `Get-Volume`) no se puede descargar. Reemplazado por `Get-StorageItem` (CIM directo, mismos datos, cinco veces más rápido): 213 → 182 MB sin análisis y 242 → 212 con él. Una prueba impide que vuelva.
- `$quietInTurn`: en la bandeja los trabajos callados van de a uno (`Test-QuietTurn`); el pico bajó de 201 a 177 MB.
- **Probado y descartado, no ganó nada:** varias pasadas de `GC.Collect`, compactar con `GC.Collect(…, true, true)`, `HeapSetInformation` y vaciar listas y datos. Lo que queda es un solo bloque de .NET: unos 120 MB reservados con 65 usados. En uso real quedan 6 MB después de cada limpieza.

### 2.17.2: errores encontrados revisando la 2.17

- **Copia de carpetas (`Show-CopyDialog`):** si faltaba el disco elegido, la lista proponía el primero y al copiar lo cambiaba sin avisar. Ahora figura como «no está conectado». Cerrar el diálogo guarda las carpetas y la frecuencia si la copia ya se usaba; sin carpetas no copia ni avisa. `Get-CopyDrives` marca `MismoDisco` con `Get-Partition`.
- **Videos (`Get-SimilarVideos`):** el que no se pudo leer quedaba así para siempre; ahora guarda `Leido` y se vuelve a probar otro día.
- **Relevo:** `[InstallWatch]::Continue()` evita que la copia nueva tome su primera mirada como un hueco y no le anote a nadie lo recién instalado.
- **Inglés:** `Join-Tip` traduce cada parte de los globitos. Lo guardado al quitar un programa queda en el idioma de ese momento.
- **Diseño:** `UpdateBox` crece con el texto del cartel.
- **Al buscar errores en la PC del usuario:** desde la app de Claude se lee una copia vieja de `%LOCALAPPDATA%\LimpiadorIA`; los datos reales se leen desde su terminal. En los reales no hay `errores.log`.

### 2.17.1: relevo en la bandeja

- **Qué ocupa la memoria, medido:** 78 MB antes de cargar el motor, 154 con la app armada, 234 después de abrir, analizar y cerrar. Destruir la ventana y vaciar las listas no devuelve nada: son restos internos de PowerShell.
- **Relevo:** `Start-Relay` mira cada minuto. Si la ventana lleva 10 minutos cerrada, no hay nada en marcha y ocupa 190 MB o más (`Test-RelayDue`), abre otra copia con `--bandeja --relevo`. La nueva carga entera, avisa con el evento `LimpiadorIA.Relevo` y espera el mutex; recién ahí se va la vieja (`Complete-Relay`). Sin abrir la ventana, cada dos horas como mucho. Con una charla del asistente, espera dos horas: la charla vive solo en la memoria.
- **Si la nueva falla** o tarda más de 45 segundos, la vieja la cierra y sigue; no reintenta en 6 horas. Si abrís la ventana en el medio, también sigue la vieja.
- **Lo que se pasan** (`relevo.json`, vale 5 minutos y se lee una vez): seguimiento de programas que acumulan memoria, avisos ya dados y la hora de los próximos controles.
- **Medido en vivo con copias aisladas:** de 255 a 123 MB privados. En el escritorio invisible hay que apagar «No molestar»: ahí Windows siempre figura ocupado y el relevo no corre.

### 2.17.0: cuidado de la PC

Todo está en `Cuidado.ps1` y se ve en Diagnóstico (`Get-CareDiagnosis`), Sugerencias, Disco, Juegos y Ajustes.

- **Punto de restauración:** `New-SystemPoint` corre dentro del mismo pedido de permiso que los cambios (`Invoke-ElevatedRemoval -point`), solo con dos o más que lo necesiten. No enciende la protección del sistema ni cambia el límite de Windows de uno por día: lo dice y sigue.
- **Dispositivos:** los `ROOT\` son virtuales y no cuentan como problema. En la PC del usuario hay uno (código 28) y anda todo bien.
- **Copia de carpetas:** `copias.json`. El disco se reconoce por su número de serie, no por la letra. No borra nada de la copia ni baja lo que está solo en la nube. Compara archivo por archivo después de copiar; si algo faltó, la fecha no avanza. La carpeta `NitroSweep - Copias` no se revisa en busca de duplicados.
- **Vigilar instalaciones:** `InstallWatch` mira cada 4 minutos (unos 100 ms) y solo si algo cambió trabaja PowerShell. Se le adjudica algo a un programa solo si fue el único instalado en ese rato. En la búsqueda de restos sale siempre sin marcar.
- **Videos:** Windows los abre con `Windows.Media.Editing`; en PowerShell 5.1 `Clips.Add` no existe y hay que llamarlo por reflexión. Se comparan cinco momentos; con uno que contradiga, no son iguales.
- **HEIC y WebP:** por WIC, con los códecs de Windows. Pasarle a `WICConvertBitmapSource` un puntero que no sea `IWICBitmapSource` cierra el proceso sin avisar.
- **Archivos grandes:** un hilo por disco y 90 segundos como mucho; dice qué unidad quedó a medias. En esta PC, E: es lenta.
- **Menos recursos:** la app llevaba 1,1 h en la bandeja y tenía 218 MB privados y 122 MB en uso. Solo devolvía la memoria al cerrar la ventana; ahora también al terminar cada tarea de fondo. El reloj de 400 ms para mostrar la ventana es ahora una espera (`ShowSignal`), y el modo juego no vuelve a mirar cada 5 s lo que ya sabe que no es un juego. Se probó también cargar el motor aparte del trabajo: no cambia la memoria, quedó como estaba. Al quedar en la bandeja se vacía la caché de scripts de PowerShell (`Clear-ScriptCache`, interna, 16 MB después de abrir la ventana) y se compacta la memoria grande; `Watch-OwnMemory` devuelve lo que otro reloj haya traído. Medido con dos copias aisladas, 4 minutos en la bandeja después de abrir y cerrar la ventana: 2.16.0, 250 MB privados y de 10 a 60 en uso, subiendo; 2.17.0, 234 y casi siempre 8, con subidas a 64.
- **Medir la app completa sin tocar la del usuario:** copiar el código a otra carpeta, reemplazar `LimpiadorIA` por otro nombre en los `.ps1` y `.cs`, anular `Set-StartWithWindows`, dejar un `ajustes.json` con el piloto, las actualizaciones y el modo juego apagados, y abrirla en un escritorio invisible. Se cierra con `SC_CLOSE`: con `WM_CLOSE` solo, termina en vez de ir a la bandeja.
- **Íconos de Aplicaciones:** `LoadIcons` usa un hilo por disco, vuelve a intentar los que fallaron y relee si cambió el origen. Antes uno trabado frenaba a los demás y un fallo quedaba para siempre. No se pudo reproducir el caso del usuario: con los datos de su PC salían los 103.
- **Instalador:** la página «Lo que necesita» comprueba Windows, .NET 4.6, PowerShell 5.1, multimedia, WebP, HEIC y winget. .NET se baja de Microsoft y se ejecuta solo si está firmado por Microsoft; los códecs, con winget desde la Store. En silencio (actualización automática) no hace nada. El MSI no lo tiene.
- **Probar en paralelo:** `Aplicaciones.Tests.ps1` y `Optimizar.Tests.ps1` usan una clave de registro compartida: partirlas en procesos a la vez da fallas falsas.

### 2.17.0: Gemini acompaña

- **Qué hace:** sin que la persona escriba, la app le pide consejo a Gemini al terminar el análisis de Optimizar (`Start-GeminiReview 'optimizar' 0.5`), al abrir Optimizar o Juegos (cada 6 horas como mucho) y al terminar una partida de 5 minutos o más (`partida`, siempre). La respuesta sale en una tarjeta arriba de la página (`New-GeminiCard`, `Show-GeminiCard`) con «Ver el plan» (el plan de siempre, con casillas y confirmación), «Seguir en el chat» (la revisión queda en la charla) y «Ocultar».
- **Juegos pesa más:** `Get-GameContext` suma, antes que lo demás, la partida que terminó (FPS promedio y en los peores momentos, procesador, memoria y programas frenados, que `Add-GameSample` anota cada 5 segundos en `Invoke-GameTick`), el equipo (`Get-UpgradeFacts`), qué conviene mejorar (`Get-UpgradeAdvice`) y los FPS medidos (`Get-FpsTests`). La pregunta pide primero lo que más FPS da. Si no hubo FPS medidos, lo dice, para que no los invente.
- **Mismo servidor y mismas reglas:** usa `/v2/preguntar` con una pregunta fija (`$assistantReviews`); no hizo falta cambiar el Worker. Gemini sigue sin hacer nada solo: elige códigos y la persona confirma. Cada revisión cuenta para el límite diario (40 por persona).
- **Permiso:** `$assistantTerms` pasó a 3 y las condiciones cuentan que también le pide consejo solo. Se apaga en Ajustes («Que Gemini me ayude solo…», `GeminiAyuda`). Sin permiso o apagado, no se manda nada. En `--captura` no se pregunta: se muestran tarjetas de ejemplo.
- **Carteles al cambiar el tamaño de la ventana:** un cartel (`Set-Banner`) que cambia de tamaño mientras se acomoda la página quedaba montado sobre lo de abajo. `Request-PageLayout` vuelve a acomodar la página una vez, al cambiar el tamaño de la ventana o de página. No hacerlo desde los eventos del propio cartel: se arma un bucle y la app se cuelga (pasó al probarlo).

### 2.11.0: planes de Gemini

- **El modelo no manda órdenes, elige códigos.** `Get-AssistantContext` pone un código entre corchetes a cada cosa que se puede hacer (`c` caché, `s` sugerencias, `r` arranque, `m` ajuste, `j1` modo
  juego, `d1` dormir) y los anota en `$data.Codigos`. Gemini devuelve `accion: plan` y `elementos`; la app descarta lo que no esté en su lista, vuelve a mirar los datos en
  `Get-AssistantPlan`, muestra el diálogo con casillas y recién con el sí usa las funciones de siempre.
- **Sin código, a propósito:** limpieza que pide administrador, sugerencias que no son de confianza alta, arranque marcado «Cuidado», ajustes del grupo Seguridad, Defender, actualizaciones y desinstalar. No sumarlos.
- **Servidor con dos versiones:** `/v1/preguntar` para las 2.10 (instrucciones y formato sin tocar) y `/v2/preguntar` desde la 2.11. Comparten límites. Publicar primero el Worker y después la app.
- **Permiso:** `$assistantTerms` es el número de las condiciones aceptadas (`AsistentePermiso`). Desde la 2.22.0 subirlo no vuelve a preguntar: lo nuevo queda apagado hasta que la persona lo prenda (ver 2.22.0).
- **PowerShell 5.1:** `@($lista)` falla con «Los tipos de argumentos no coinciden» si `$lista` es un `List[object]` con objetos adentro: usar `.ToArray()`.
- `Set-Banner` hace crecer el cartel si el texto ocupa más renglones en la ventana chica.

### 2.12.0: rutas de más de 260 letras

- El ejecutable corre con el límite viejo de .NET (260 letras) y `powershell.exe` no: un error así **no aparece en las pruebas comunes**. Para probarlo hay que usar un ejecutable como el de la app
  (ver «una ruta demasiado larga no corta el análisis», en `Profunda.Tests.ps1`).
- `New-Object IO.DirectoryInfo` y `IO.FileInfo` fallan al crearse si la ruta es larga: siempre adentro del `try`. Lo que está en esas rutas se saltea.

### 2.12.0: Optimizar más fácil y «Quitar procesos»

- `VistaOptimizar` (`Facil` o `Todo`): la fácil muestra el mismo plan que «Optimizar ahora» (`Get-EasyTweaks`) y lo que se puede deshacer. Las casillas se esconden con `HideChecks`.
- Las listas (`ModernList`) podían fallar con «El valor de '0' no es válido para 'index'» si se dibujaban a mitad de un vaciado. Está cubierto en el control; igual conviene vaciar entre `BeginUpdate` y `EndUpdate`.
- «Quitar procesos» (final de `Optimizar.ps1`): `Get-Launchers` junta servicios, tareas y arranque; `Get-RemovablePrograms` arma una fila por programa; `Disable-Programs` guarda cómo estaba cada pieza en
  `apagados.json` y `Enable-Programs` lo devuelve. Lo que pide permiso va en un solo pedido, por `Set-Launcher`, que vuelve a comprobar cada cosa como administrador.
- De los servicios de Windows solo se ofrecen los de `$offWindows` (la lista está repetida dentro de `Set-Launcher`: cambiar las dos). Seguridad, controladores, sonido y antitrampas no aparecen.
- `Watch-OffPrograms` corre cada 30 minutos: lo del usuario que volvió lo apaga de nuevo; si hace falta permiso, avisa una vez por día y nunca lo pide solo.
- Cada parte de `Get-Suggestions` va en su `try`: si una falla, las demás siguen.

### 2.12.1: los procesos a la vista y el aviso de actualización

- La vista fácil suma los grupos «Se abren solos» y «Los quitaste vos» (`Get-EasyTweaks`, `New-ProgramRow`, `Start-ProgramRefresh`, `Switch-SelectedProgram`). El botón de abajo cambia según la fila elegida.
- La memoria de los servicios del sistema se busca por número de proceso: sin ser administrador Windows no da la ruta.
- `Send-UpdateNote` avisa cómo salió la actualización, con la ventana abierta o no. Espera si hay un juego o pantalla completa, y si la bandeja está apagada muestra el ícono 20 segundos, porque sin ícono no hay aviso.

### 2.13.0: nombre nuevo

- Lo que ve la persona dice «NitroSweep» o «NitroSweep PC Optimizer»: ventana, carga, bandeja, menú Inicio, instaladores, clic derecho y Release.
- **No se renombra**, porque las versiones instaladas lo buscan así para actualizarse: `CleanIAApp.exe`, `Setup-Clean-IA-App*`, el campo `Programa` de la firma y de los ajustes exportados, la carpeta del MSI, los identificadores
  internos, el Worker y **el repositorio**. La app solo acepta descargas cuya dirección empiece con `marcoscd2203/clean-ia-app`: renombrar el repo dejaría a las instaladas sin actualizaciones.
- El Release lleva cada archivo dos veces: con el nombre nuevo (para quien la baja) y con el viejo (para actualizar).
- `Update-ExplorerLabel` cambia el texto del clic derecho si ya estaba encendido. «Llevar a otro disco» usa `NitroSweep - Movido` y reconoce la carpeta anterior.

### 2.13.0: ícono, animaciones e Inicio

- **Ícono:** une la N con estela y estrella que pasó el usuario con el anillo del anterior. El original editable es `documentos/imagenes/icono.xcf` (GIMP 3). La app usa tres capas de `Codigo fuente/Icono` (Fondo, Letra y Estrella, de 384 px);
  el anillo lo dibuja `AppMark` entre medio porque se llena en la carga. Por debajo de 40 px usa un dibujo más simple. Si cambian las capas: exportarlas, correr `Crear-Icono.ps1` y compilar.
- **Animaciones** (`Motion`, `MotionValue` y `PageFade`, en `Ayudantes.cs`): un solo reloj de 15 ms que se detiene cuando nada se mueve. Lo que no se ve cambia de una vez. Se apagan en Ajustes (`Animaciones`), en las capturas y en escritorio remoto.
  No siguen el ajuste de Windows a propósito: el optimizador lo apaga, y en la PC del usuario está apagado.
- **Inicio:** cuatro accesos directos a Optimizar, Juegos, Aplicaciones y Asistente. Los colores de los dos temas van a tono con el ícono.

### 2.14.0: Diagnóstico

- `Diagnostico.ps1` (se carga después de `Asistente.ps1`) y `Diagnostico.cs`. `Get-Diagnosis` arma un renglón por tema; la página solo mira, no cambia nada.
- **Momentos lentos:** `SlowWatch` mira cada 10 segundos procesador, disco y memoria, y solo al llegar al límite busca qué programa fue. Se guarda en `picos.json` (dos semanas). El procesador que usa el programa de adelante no cuenta: es lo que estás haciendo.
- **Arranque:** `Measure-Startup` corre solo cuando Windows abre la app al iniciar, hasta que la PC queda tranquila (`arranques.json`). Recién con seis arranques compara los primeros con los últimos. El registro de rendimiento de Windows no se usa: en la PC del usuario no está.
- **FPS:** `Save-FrameTrace` es la única parte con permisos. Graba con `logman` en una carpeta propia y se corta con los archivos `terminar` o `cancelar`. `Measure-GameFps` alterna cuatro tramos sin y con modo juego, y no cierra programas. Menos de 3 % de diferencia se informa como «no cambia nada».
- **Internet:** pings y consultas DNS propias, cortes del registro NetworkProfile (descarta apagados y suspensiones) y uso por programa de las últimas 24 horas. No cambia el DNS.
- **Temperatura:** la de la placa de video. La del procesador no se puede leer sin un controlador: se informa si Windows lo está limitando.
- **Volver todo:** `Get-RestoreList` y `Restore-Everything` deshacen ajustes, procesos quitados, modo juego, dormir y lo apagado del arranque. El arranque se anota desde la 2.14.0 (`ArranqueApagado`): lo apagado antes no figura.
- **Perfil por juego:** `PerfilesJuego`, por carpeta del juego.

### 2.17.0: cartel de carga que no se cerraba

- **Qué pasaba:** `Splash.Open` esperaba 3 segundos a que el cartel se armara y recién ahí lo anotaba. Si tardaba más (la primera vez después de actualizar), nadie lo cerraba y se abría otro.
- **Ahora:** se anota apenas existe, `Close` cierra todos, no se abre otro mientras el primero se arma y se cierra solo a los 60 segundos. `Splash.SlowStart` simula una PC lenta en las pruebas.

### 2.16.0: herramientas

- **Después de actualizar Windows:** `Watch-WindowsUpdate` compara la compilación guardada en `windows.json`. Solo cuenta como «lo cambió Windows» lo que quedó distinto justo después de una actualización; lo que cambiaste vos se respeta. Defender, las actualizaciones y el núcleo quedan afuera.
- **Memoria que crece:** `LeakWatch` mide cada 5 minutos y avisa si un programa sube hora tras hora sin bajar. Reiniciar es cerrar como con la X y volver a abrir; lo de Windows no se toca.
- **¿Qué me conviene mejorar?:** `Get-UpgradeAdvice` usa solo lo medido. Los FPS medidos mandan sobre la potencia estimada de la placa.
- **¿Mi PC corre este juego?:** ficha pública de Steam (`store.steampowered.com/api`), sin clave. Los puntos de placas y procesadores (`$cardPoints`, `$intelPoints`, `$ryzenPoints`) son aproximados: hay que sumar los modelos nuevos. Si no reconoce una pieza, dice «No lo sé».
- **Ping por región:** abre conexiones con centros de datos de Amazon. Es orientativo: el servidor del juego puede estar en otro lado.
- **Métricas en pantalla (página Juegos):** `GamePanel` es una ventana aparte que deja pasar los clics; no entra en el proceso del juego. `PanelLook` guarda qué se ve y cómo. Los FPS los cuenta un segundo proceso con permiso (`CleanIAApp.exe --fps`), que se comunica por `FrameLink`; el permiso se pide solo cuando el usuario toca algo en la ventana, nunca con una tecla en plena partida.
- **De dónde salen las mediciones (`Sensors`):** NVIDIA por NVML; AMD e Intel por D3DKMT y los contadores de Windows, que dan las vueltas del ventilador y no el porcentaje. Windows no informa la temperatura del procesador ni los ventiladores del gabinete sin un controlador: desde la 2.30.0 los da el lector opcional. La del procesador también se lee de la memoria compartida de MSI Afterburner o Core Temp, si están abiertos.
- **Desplazamiento de Ajustes:** `SmoothScrollPanel` (en `Ayudantes.cs`) se desplaza suave, de a lo mismo que Windows por muesca, y sin animación si están apagadas (`Motion.Off`). Toma la rueda con un filtro de mensajes aunque el puntero esté sobre una opción, un número (`ModernNumber`) o una lista desplegable cerrada: antes la página se trababa ahí o cambiaba el número. Las listas con barra propia y una lista desplegable abierta se desplazan solas (`Takes`). `ScrollToControl` no salta al tocar algo que asoma a medias. Sirve para otras páginas largas: hoy solo la usa Ajustes.
- **Animaciones para lo que arma PowerShell (`Flourish`, en `Ayudantes.cs`; desde la 2.17.0):** `Rise` hace que los diálogos de `Show-Dialog` aparezcan subiendo apenas y aclarándose; `Light` enciende desde el color del fondo los mensajes de la barra de abajo que traen resultado o aviso (`Set-Status` con `accent` o `warn`; el progreso cambia directo para no titilar); `Count` hace que los números de Inicio (disco y las cuatro tarjetas) cuenten desde el valor anterior hasta el nuevo y terminen con el texto exacto; `Put` corta la cuenta cuando el texto no es un número («…»). Todas respetan `Motion.Off` y el escritorio remoto.
- **La copia que cuenta los FPS:** `Test-FrameLink` la da por buena si escribe su latido (`Beat`) o si arrancó hace menos de 10 segundos. Si a los 11 segundos no escribió (por ejemplo, Windows le negó el registro de sucesos), vuelve el botón «Activar FPS» y se avisa. Antes, una copia que fallaba al arrancar pasaba por buena para siempre.
- **La copia escondida de la configuración** (`Probe`) mide, pero no cambia qué juego mira la copia con permiso: si no, con una partida abierta los dos paneles se pisaban y los FPS quedaban en 0.
- **Diagnóstico:** los renglones de las herramientas (`Get-ToolDiagnosis`) van en su propio `try`; si fallan, lo demás de la revisión se muestra igual.
- **Cerrar un `GamePanel`:** `Close` y `Dispose` corren los dos; los sensores se sueltan una sola vez y en segundo plano. Soltarlos dos veces dejaba sin datos de NVIDIA a los demás paneles.
- **Teclas:** Ctrl+Shift+F9 activa o apaga, F10 muestra u oculta y F11 cambia de esquina. Se reservan recién cuando el usuario guarda la configuración, y se pueden cambiar. Van en `ajustes.json` como el número de `Windows.Forms.Keys`.
- **Apps que vienen con Windows:** lista cerrada en `$bundledApps`. Se quitan solo de la cuenta del usuario; si Windows ya no guarda los archivos, vuelven desde la Microsoft Store.
- **Compartir:** `ResultCard` arma un PNG de 1200×630 con lo medido. La app no lo sube a ningún lado.

### 2.16.0: la app en inglés

- El código se escribe en español, como siempre. `Compilar.ps1` llama a `Traducir.ps1`, que genera los mismos scripts en inglés con la tabla `Idiomas\en.txt` y los embebe junto a los otros. `Launcher.cs` elige: el ajuste `Idioma` (`auto`, `es`, `en`), y en `auto`, español solo si Windows está en español.
- **Al agregar o cambiar un texto:** correr `.\Traducir.ps1 -Faltan` y sumar lo que liste a `en.txt` («es>» y «en>»; «en> =» queda igual). Una prueba falla si falta alguno.
- Las palabras que el programa también usa por dentro (nombres de páginas, estados, columnas) quedan en español en el código y se traducen al dibujarlas, con `Idioma.T` en C#. Si una de esas palabras va adentro de una frase armada con una variable, hay que escribir `[Idioma]::T(...)`.
- Los textos nuevos de C# que lee una persona van con `Idioma.T("...")`.
- **Novedades:** van en `Novedades.txt` y en `Idiomas\Novedades-en.txt`, con la misma cantidad de renglones. El Release lleva las dos partes y cada app lee la suya.
- **Asistente:** con la app en inglés se agrega a la pregunta que conteste en inglés. El Worker no cambió.
- `--captura <carpeta> --idioma en` saca las capturas en inglés, y `problemas.txt` anota lo que quedó en español.
- **Instalador:** Inno Setup tiene los dos idiomas y toma el de Windows. El MSI sigue en español y desde la 2.36.5 comprueba los requisitos.
- Ojo: en `Limpiador-IA.ps1` ninguna variable puede llamarse `$app`, porque tapa a `$App`. Y una lista de listas necesita coma entre renglones: sin coma, PowerShell la aplana.

## 6. Historia

| Fecha | Qué |
|---|---|
| 23/12/2026 | **2.18.0:** si sirvieron los cambios (arranque antes y después), aviso si Defender quedó apagado y unos 30 MB menos en la bandeja |
| 23/12/2026 | **2.19.0:** menú por grupos, número en Diagnóstico, listas vacías con explicación y atajos de teclado |
| 23/12/2026 | **2.22.0:** actualizaciones sin permiso después de una última vez, y la aceptación de Gemini solo en la primera ejecución |
| 24/12/2026 | **2.23.0:** página Herramientas con las doce funciones que pidió el usuario, y diálogos que entran en pantallas chicas |
| 24/12/2026 | **2.26.0:** modo juego más efectivo: núcleos aparte, disco y placa de video para el juego, y memoria cuando falta |
| 24/12/2026 | **2.27.0:** frenos ocultos en Optimizar y Diagnóstico, Gemini en Arranque y sincronización con el Administrador de tareas |
| 25/12/2026 | **2.28.0:** página Rendimiento, con la turbina 3D, y métricas sobre el juego más legibles, con la hora |
| 25/12/2026 | **2.29.0:** avisos de Windows al empezar y al terminar de actualizar |
| 25/12/2026 | **2.30.0:** ventiladores reales, estado de la refrigeración, una animación por pieza y tutorial de conexión |
| 25/12/2026 | **2.30.1 (PR 56):** el aviso de que terminó de actualizar espera a que el usuario vuelva a la PC |
| 25/12/2026 | **2.31.0 (PR 57):** velocidad de los ventiladores, todos a la vez o uno por uno |
| 29/12/2026 | **2.32.0 (PR 59):** carga revisada cada dos minutos, juegos que se corrigen solos, menú con color por página y tamaño que se adapta a la ventana |
| 29/12/2026 | **2.33.0 (PR 61):** limpieza a fondo de cualquier disco, limpieza automática que aprende, optimizador de discos SSD y rígidos, memoria de video en el modo juego y sugerencias de Resizable BAR y de la superposición de NVIDIA |
| 29/12/2026 | **2.33.1 (PR 65):** la versión nueva se ofrece también con «Actualizarme sola» apagado, y si sale otra mientras una espera, vale la última |
| 29/12/2026 | **2.34.0 (PR 69):** guardián de 24 MB en la bandeja en lugar de 203, uso medido de cada programa, cerrar lo que no se usa, aligerar ahora, Optimizar con más lugar para la lista, coolers girando en Rendimiento y hora con segundos en el juego |
| 29/12/2026 | **2.35.0 (PR 72):** perfil por juego con ventiladores, métricas y monitor, optimizador que decide según la PC y pide ceder el paso, y limpieza automática que se corta y retoma lo pendiente |
| 30/12/2026 | **2.36.0 (PR 74):** informe de la semana con lo que más cargó la PC, qué hace la app con cada programa y la comparación con la semana anterior |
| 31/12/2026 | **2.36.8 (PR 84):** lista de lo que se puede limpiar un 20 % más rápida y cartel de carga más liviano |
| 30/12/2026 | **2.36.7 (PR 83):** restos de programas en la mitad del tiempo, nombres e identidad de aplicaciones en C# |
| 30/12/2026 | **2.36.6 (PR 82):** Ajustes se arma al entrar, la ventana abre antes y las barreras de la limpieza pasan a C# |
| 30/12/2026 | **2.36.5:** piezas de la ventana en C#, preparación para jugar en la quinta parte del tiempo y lista de aplicaciones a pedido |
| 30/12/2026 | **2.36.4:** «Analizar mi PC» en un tercio del tiempo, colores de la ventana en C# y tres limpiezas nuevas |
| 30/12/2026 | **2.36.3:** primera parte del motor en C#: sugerencias, modelos, proyectos y programas borrados. El guardián ya no espera a que se vea el aviso de actualización |
| 30/12/2026 | **2.36.2 (PR 78):** la app gasta menos memoria y procesador, y el guardián ya no queda esperando por una revisión de Gemini |
| 30/12/2026 | **2.36.1 (PR 76):** la comparación de FPS en el historial por juego, por qué no salió, y los programas de capturas dejan de contar como juegos |
| 24/12/2026 | **2.25.0:** datos más seguros cuando un archivo está ocupado, ventana que vuelve a su lugar y ajustes que no se pierden durante la limpieza automática |
| 24/12/2026 | **2.24.0:** «Quitar juego» de la lista de Juegos, con vuelta atrás, más animaciones, más velocidad, ventana que se acomoda al tamaño y arreglos de aspecto |
| 23/12/2026 | **2.21.0:** más animaciones, registro de errores y arreglos para otras escalas de pantalla |
| 23/12/2026 | **2.20.0:** puntaje de la PC, buscador con Ctrl+K, memoria y reposo antes y después, historia de temperaturas, barras propias y primer relevo a los 20 minutos |
| 23/12/2026 | **2.17.2:** arreglos en la copia de carpetas, videos sin leer, vigilancia de instalaciones en el relevo y cartel de versión nueva |
| 23/12/2026 | **2.17.1:** relevo en la bandeja: cerca de la mitad de memoria |
| 23/12/2026 | **2.17.0:** cuidado de la PC, Gemini acompaña, menos consumo, íconos de Aplicaciones, requisitos en el instalador y arreglo del cartel de carga. Reemplaza a la 2.16.1, que no se publicó, y a los PR 36 y 37 |
| 21/12/2026 | **2.16.0:** app e instalador en inglés, y nueve herramientas nuevas, con las métricas en pantalla (PR 34). Fusionada (con el desplazamiento suave de Ajustes), publicada y firmada el 21/12 |
| 21/12/2026 | Licencia MIT, elegida por el usuario. Página verificada en Google Search Console |
| 20/12/2026 | **2.15.0 (PR 31):** entrada animada en la pantalla de carga (`AppMark.DrawIntro`; `Splash.Calm` la apaga si «Animaciones» está apagado). Página web en el repo `nitrosweep/nitrosweep.github.io` (GitHub Pages), aparte porque este repo no se puede renombrar; `sitio/` solo redirige |
| 20/12/2026 | **2.14.0 (publicada, PR 30):** página Diagnóstico, perfil por juego y «Volver todo como estaba» |
| 20/12/2026 | **2.13.0 (publicada, PR 29):** nombre nuevo (NitroSweep PC Optimizer), ícono nuevo, animaciones y accesos directos en Inicio |
| 20/12/2026 | **2.12.1 (PR 28, publicada):** los procesos se ven en Optimizar y aviso de Windows al actualizarse |
| 20/12/2026 | **2.12.0 (PR 27, publicada):** «Quitar procesos», vista fácil de Optimizar, elegir qué deshacer, y una ruta demasiado larga ya no corta el análisis |
| 20/12/2026 | **2.11.0 (PR 26, publicada):** Gemini arma planes con las funciones de la app, sabe más de la PC y tiene un botón en cada página |
| 19/12/2026 | **2.10.1 (PR 24, publicada):** el actualizador espera a que la app se cierre de verdad |
| 19/12/2026 | **2.10.0 (PR 23, publicada):** asistente con Gemini por un Worker propio |
| 19/12/2026 | **2.9.0 (PR 22, publicada):** Optimizar (análisis, automático, dormir programas, seguridad), Juegos y arreglo de la lista de carpetas llevadas a otro disco |
| 17/12/2026 | **2.8.2 (PR 20, publicada):** íconos reales para programas sin dibujo propio, Releases con descargas y requisitos, README con capturas |
| 17/12/2026 | **2.8.1 (PR 18, publicada):** versión de prueba del actualizador, sin cambios en el programa: para ver a la 2.8.0 instalada actualizarse sola |
| 17/12/2026 | **2.8.0 (PR 16, publicada):** se actualiza sola al quedar libre, apertura completa, pantalla de carga e ícono nuevo |
| 17/12/2026 | **2.7.0 (PR 15, publicada):** arreglo de «Llevar a otro disco» con enlaces, mapa del disco, carpetas de IA y reinstalar desde Restaurar |
| 17/12/2026 | **2.6.0 (PR 13, publicada):** Releases firmados, volver a la anterior, proyectos viejos, llevar a otro disco, espacio de Windows, simular, registro, avisos, salud de discos, winget, «¿Qué es esto?», menú del Explorador e interfaz chica |
| 17/12/2026 | **2.5.2 (PR 12, publicada):** sin cambios en el programa. La 2.5.1 instalada se actualizó sola unos 5 minutos después del Release |
| 17/12/2026 | **2.5.1 (PR 11, publicada):** se actualiza sola, cada 5 minutos y con la ventana abierta |
| 16/12/2026 | **2.5.0 (PR 10, publicada):** limpieza profunda, cerrar y volver a abrir, forzar la desinstalación, íconos, cuarentena con carpetas de solo lectura y modo administrador |
| 14/12/2026 | **2.4.0 (PR 8, publicada):** buscador, varias a la vez, deshacer completo, datos de la Store, programas fuera de la lista, Arranque, fotos parecidas y listas unificadas |
| 14/12/2026 | **2.3.0 (PR 7, publicada):** íconos, tres vistas y secciones Programas y Microsoft Store en Aplicaciones |
| 14/12/2026 | **2.2.0 (PR 6, publicada):** desinstalador con uso y recomendaciones, aviso antes de actualizar, comparador de duplicados, historial, novedades y explicación de cada sugerencia |
| 14/12/2026 | **2.1.2 (PR 5, publicada):** cuarentena arreglada y con reparación automática, reintento del actualizador, teclado de los botones, íconos. Repo local ordenado |
| 14/12/2026 | Revisión general. Encontrado y reproducido el bug de la cuarentena, con un arreglo probado en una copia temporal. Creados estos documentos |
| 13/12/2026 | **2.1.1:** el actualizador fallaba si la app se abría desde PowerShell 7 (PR 4) |
| 13/12/2026 | **2.1.0:** actualizador, IA local opcional, mejoras de limpieza, menos consumo. Releases armados por Actions (PR 3) |
| 13/12/2026 | **2.0.0:** modo autónomo, interfaz nueva, nombre nuevo, instalador de Inno Setup (PR 1 y 2) |
| 18/11/2026 | **1.0.0:** primera versión, como «Limpiador de IA» |

## 7. Qué sigue

0. Las capturas del README se rehacen con datos de ejemplo (copia aislada), nunca con los reales. Cómo: en la copia se cambia el texto de `$refreshWork` por uno que devuelve filas inventadas, y las unidades de
   `Update-DrivesCard`, `Update-DriveCombo` y `Update-Home` por unidades inventadas; el historial y el registro se escriben en su carpeta de datos. **Arranque se vuelve a leer al entrar**: hay que reponer la lista
   inventada antes de guardar la imagen, porque si no salen los programas reales. Mirar cada imagen antes de subirla.

1. **Terminar de probar la 2.33.0:** limpieza a fondo, cartel del programa de imágenes sobre un juego, Resizable BAR y optimizador de discos. La lista
   está en la sección 1 de [`PENDIENTES.md`](PENDIENTES.md). Las funciones de las versiones anteriores ya las probó el usuario (29/12).
2. **Capturas del README:** muestran la 2.8.2. Las de la página web ya están al día. Se hacen con una copia del código fuera del repo: otra carpeta de datos en
   `Motor.ps1` y, en el bloque de `--captura`, `CacheRows` y los ajustes de `Tune` y `Tweaks` con ejemplos, y `Suggestions`, `Apps`, `Startup` y `Limits` vacíos. Con
   `--escala 1.25` salen de 1457 × 903.
3. **Motor más liviano (aprobado el 30/12; las primeras partes van en la 2.36.3 y la 2.36.4):** pasar de PowerShell a C# por etapas: análisis y limpieza, optimizador y juegos, y la ventana.
   La app no usa Python. El ahorro grande de memoria llega recién cuando no haga falta cargar PowerShell.
3. **Respaldar la clave de los Releases** fuera de la PC (lo hace el usuario).
4. **Probar en otros equipos:** placas AMD o Intel, portátiles y Windows 10.
5. **Lo que quedó de la sección 5 de PENDIENTES:** modo administrador más seguro, prueba de capturas en GitHub, otras escalas de pantalla y separar `Limpiador-IA.ps1` (ya tiene unas 9.500 líneas). El detalle de lo descartado y por qué
   está en [`PLAN.md`](PLAN.md).
