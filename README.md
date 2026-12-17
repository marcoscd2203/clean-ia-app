# Clean IA App

*Antes «Limpiador de IA».*

Aplicación para Windows x64 que mantiene el disco limpio sola: borra las cachés que se regeneran, te sugiere lo que conviene revisar y guarda en una cuarentena todo lo que no sea seguro borrar de inmediato.

## Qué hace

- **Tres niveles por categoría.** *Automático* (lo limpia solo), *Sugerido* (te lo muestra para que decidas) y *Nunca*.
- **Detección de cachés por estructura.** Reconoce cualquier app Electron o Chromium por sus carpetas `Cache`, `Code Cache` y `GPUCache`, además de las cachés de navegadores, sombreadores, pip, uv, npm y pnpm. Encuentra ComfyUI y Stable Diffusion WebUI en cualquier unidad y limpia sus temporales, y también los kernels compilados de CUDA, Triton y PyTorch. No toca una caché mientras su programa está abierto.
- **Sugerencias con puntaje.** Modelos de Hugging Face y Ollama sin usar, entornos de Python (`venv`) olvidados, instaladores viejos, archivos grandes sin usar y duplicados en las carpetas que vigila, ordenados por confianza.
- **Modelos repetidos sin perder nada.** Si el mismo modelo (`.safetensors`, `.ckpt`, `.gguf`…) está copiado en ComfyUI, WebUI, LM Studio o Descargas, reemplaza la copia por un enlace duro: las dos rutas siguen funcionando y el archivo ocupa lugar una sola vez.
- **Cuarentena con deshacer.** Lo que no es caché se mueve a la cuarentena y se borra solo cuando vence (14 días por defecto). Hasta entonces se puede restaurar.
- **Aprende de tus decisiones.** Si siempre aceptás una categoría, te ofrece pasarla a *Automático*. Si siempre la descartás, deja de sugerirla.
- **IA local, liviana y opcional.** Se instala y desinstala desde **Ajustes › IA local**. Es un modelo chiquito (regresión logística) que aprende de lo que aceptás y descartás: categoría, tipo de archivo, carpeta, tamaño y antigüedad. Desde la octava decisión ordena las sugerencias según lo que solés aceptar y te muestra qué probabilidad le da a cada una. También adelanta la limpieza automática si el disco se va a llenar y la hace cuando no estás usando la compu. Ocupa menos de 50 KB, corre adentro de la app, no descarga nada y no manda datos a ningún lado. Al desinstalarla se borra lo que aprendió y la limpieza vuelve a ser semanal.
- **Casi no consume.** En la bandeja le devuelve la memoria a Windows (unos 15 MB) y no usa CPU entre chequeos. Las limpiezas automáticas corren con prioridad baja de CPU, disco y memoria, así que si estás usando la compu vas primero.
- **Piloto automático.** Desde la bandeja mide el espacio libre cada 30 minutos, limpia cuando hace falta o cuando queda poco espacio, y avisa con una notificación. Pronostica cuándo se llenará el disco del sistema y, si va a ser en menos de dos semanas, limpia antes. Prefiere hacerlo cuando no estás usando la compu, y no limpia ni avisa mientras jugás, presentás o tenés algo en pantalla completa. Cada mes te cuenta cuánto liberó.
- **Se actualiza sola.** Al abrirse y cada 5 minutos se fija si hay una versión nueva en [Releases](../../releases/latest). Si la hay, la descarga, comprueba que el SHA-256 coincida con el que publica GitHub y, si tu copia está firmada, que la nueva tenga la misma firma. Con la ventana abierta te avisa un minuto antes, con *Más tarde* por si no es buen momento; desde la bandeja instala sola la versión nueva con el mismo instalador que usaste (o reemplaza el `.exe` portátil) y se vuelve a abrir. Si la instalaste para todos los usuarios, Windows pide permiso en cada versión; con *Actualizarme sin pedir permiso* pasa a tu cuenta y no lo pide más. Después te cuenta qué cambió. Si una actualización falla, no vuelve a intentarla hasta dentro de 3 días. Se desactiva en *Ajustes → Actualizaciones*, donde también está el botón *Buscar ahora* y el enlace a este repositorio.
- **Aplicaciones.** En dos secciones, Programas y Microsoft Store, con el ícono de cada una y tres vistas: lista, cuadrícula e íconos grandes. Se puede buscar, ordenar y marcar varias para desinstalarlas una atrás de otra. Te muestra cuáles usás más y cuáles menos, y te recomienda desinstalar las que casi no abrís (podés ignorar la sugerencia). El uso sale de lo que ya anota Windows y de qué programas ve abiertos la app desde la bandeja; no sale de tu PC. Nunca recomienda controladores, componentes ni programas con servicios. Al desinstalar abre el desinstalador propio de la aplicación y después busca lo que dejó: carpetas, accesos directos, registro, tareas, servicios, firewall y PATH. Te lo muestra con el motivo de cada cosa; los archivos van a la cuarentena y del registro guarda una copia en `%LOCALAPPDATA%\LimpiadorIA\respaldos`. *Restaurar*, en Cuarentena, devuelve las dos cosas juntas. De las apps de la Store guarda antes una copia de sus datos, y si un programa no está en la lista podés elegir su carpeta.
- **Arranque.** Muestra qué se abre solo con Windows y lo apaga o lo vuelve a encender, igual que el Administrador de tareas, sin desinstalar nada.
- **Comparador de duplicados.** Muestra las dos fotos o los dos videos lado a lado para que elijas con cuál quedarte. También busca la misma foto en otro tamaño o con menos calidad.
- **Historial.** Gráficos del espacio libre de cada unidad y de lo liberado por mes.
- **Explica cada sugerencia.** El botón *¿Por qué?* cuenta qué encontró y dónde. También detecta restos de programas que ya no están instalados.
- **Disco.** Explora carpeta por carpeta qué ocupa espacio y vacía la Papelera por antigüedad. Si usás WSL o Docker Desktop, compacta sus discos virtuales (`.vhdx`), que nunca se achican solos.
- **Atajo global.** `Ctrl+Alt+L` la abre desde cualquier lado.
- **Exportar e importar** ajustes y lo aprendido, para llevarlos a otra computadora.
- **Interfaz** con temas claro y oscuro, que se adapta a la escala de pantalla.

Funciona sin permisos de administrador y solo limpia el perfil del usuario que la abre. Cada acción queda en `%LOCALAPPDATA%\LimpiadorIA\registro-limpieza.log`.

## Descargas

En [Releases](../../releases/latest) hay tres opciones:

- `Setup-Clean-IA-App-x.y.z.exe`: instalador recomendado. Instala solo para tu usuario y no pide permisos de administrador; también podés elegir instalarlo para todos. Si la app está abierta, la cierra antes de actualizar. Si encuentra la versión MSI, ofrece desinstalarla. Al desinstalar pregunta si borrar tus datos (ajustes, historial y cuarentena).
- `Setup-Clean-IA-App.msi`: instalador MSI para todos los usuarios, pensado para despliegues.
- `CleanIAApp.exe`: versión portátil.

Los dos instaladores actualizan las versiones anteriores.

## Línea de comandos

```powershell
CleanIAApp.exe --auto            # limpieza automática sin ventana (para el Programador de tareas)
CleanIAApp.exe --auto --forzar   # limpia aunque el modo autónomo esté apagado
CleanIAApp.exe --bandeja         # arranca minimizado en la bandeja
```

## Compilación

Desde PowerShell en la carpeta del repositorio:

```powershell
& '.\Codigo fuente\Compilar.ps1'
& '.\Codigo fuente\Compilar-Setup.ps1'        # instalador de Inno Setup 6.5 o posterior
& '.\Codigo fuente\Compilar-Instalador.ps1'   # instalador MSI
```

Todo se genera en la carpeta principal. Para el instalador `.exe` hace falta [Inno Setup](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`).

La versión se toma de `Codigo fuente\version.txt` y lo que cambió, de `Codigo fuente\Novedades.txt`: cada versión necesita sus novedades escritas (hay una prueba que lo comprueba).

### Pruebas

Las pruebas de los filtros de seguridad (qué rutas se pueden tocar, exclusiones, borrado de cachés y medición del disco) usan [Pester 5](https://pester.dev) en Windows PowerShell 5.1:

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -SkipPublisherCheck
& '.\Codigo fuente\Pruebas\Ejecutar-Pruebas.ps1'
```

### Firma

`Codigo fuente\Firmar.ps1` firma los binarios con `signtool` si la variable `CLEAN_FIRMA_PFX` apunta a un certificado de firma de código (`.pfx`) y `CLEAN_FIRMA_CLAVE` tiene su contraseña. Sin certificado no hace nada.

### Publicación automática

GitHub Actions (`.github/workflows/compilar.yml`) corre las pruebas en cada push y pull request. Al subir una etiqueta `vX.Y.Z` que coincida con `version.txt`, compila los tres binarios, los firma si están configurados los secretos `FIRMA_PFX_BASE64` (el `.pfx` en base64) y `FIRMA_CLAVE`, y los sube al Release de esa etiqueta.
