<p align="center">
  <img src="documentos/imagenes/icono.png" width="112" alt="Ícono de NitroSweep">
</p>

<h1 align="center">NitroSweep PC Optimizer</h1>

<p align="center">
  <b>Limpiador y optimizador de PC gratis para Windows 10 y 11, con modo juego.</b><br>
  Limpia y acelera la PC sola, sin miedo a borrar algo importante.<br>
  Pensada para quienes usan IA local: ComfyUI, Stable Diffusion, Ollama, LM Studio, Hugging Face, Python.
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/marcoscd2203/clean-ia-app?label=versi%C3%B3n&color=1f8f6a" alt="Última versión"></a>
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4" alt="Windows 10 y 11">
  <img src="https://img.shields.io/badge/permisos%20de%20administrador-no%20hacen%20falta-1f8f6a" alt="Sin permisos de administrador">
  <img src="https://img.shields.io/badge/tus%20archivos-no%20salen%20de%20tu%20PC-1f8f6a" alt="Tus archivos no salen de tu PC">
</p>

<p align="center">
  <a href="../../releases/latest"><b>⬇️ Descargar la última versión</b></a> ·
  <a href="https://nitrosweep.github.io/">Página web</a> ·
  <a href="#instalación">Instalación</a> ·
  <a href="#requisitos-mínimos">Requisitos</a> ·
  <a href="#qué-hace">Qué hace</a>
</p>

<p align="center">
  <img src="documentos/imagenes/inicio.png" width="860" alt="Pantalla de inicio: espacio libre, lo que está listo para limpiar, sugerencias y actividad reciente">
</p>

🇬🇧 **NitroSweep is also in English.** A free PC cleaner and optimizer for Windows 10 and 11, with game mode. The app and the installer follow your Windows language, and you can change it in Settings. [Download the latest version](../../releases/latest).

*Antes se llamaba «Clean IA App» y «Limpiador de IA». Las capturas usan datos de ejemplo.*

---

## Qué hace

### 🧹 Limpia sola lo que se vuelve a generar

Borra las cachés que los programas recrean solos: navegadores, sombreadores de la placa de video, pip, uv, npm, pnpm, los kernels compilados de CUDA, Triton y PyTorch, y los temporales de ComfyUI y Stable Diffusion WebUI en cualquier unidad. Reconoce cualquier app hecha con Electron o Chromium por sus carpetas, aunque no la conozca. Si un programa está abierto, no toca su caché; o te ofrece cerrarlo, limpiar y volver a abrirlo.

Cada origen tiene tres niveles: **Automático** (lo limpia sola), **Sugerido** (te pregunta) y **Nunca**.

**Limpieza a fondo:** elegís un disco, o cuánto espacio necesitás, y ves en una sola lista lo que se puede borrar sin afectar a tus programas ni a Windows, con lo que ocupa y un consejo en cada fila. Tus documentos, fotos, descargas y partidas nunca cuentan como caché.

La limpieza automática mide una vez por día y trabaja cuando se juntó bastante y no estás usando la PC. Si una caché se vuelve a llenar enseguida, la deja un tiempo. Si volvés a la PC, abrís un juego u otro programa necesita la máquina, se corta. Lo que quedó lo retoma cuando la PC está libre: si fue por un juego o un programa pesado, a partir de los diez minutos.

<p align="center"><img src="documentos/imagenes/limpieza.png" width="760" alt="Página Limpieza con las cachés agrupadas por tipo"></p>

### 💡 Te sugiere lo que probablemente ya no usás

Modelos de IA que no abrís hace meses, entornos de Python (`.venv`) olvidados, modelos repetidos, instaladores viejos, comprimidos que ya descomprimiste, archivos duplicados, fotos parecidas, capturas de pantalla viejas y restos de programas que ya desinstalaste. Cada sugerencia dice **por qué** la hace y con cuánta confianza.

Nada se borra enseguida: va a una **cuarentena** por 14 días, y hasta entonces se restaura con un clic.

<p align="center"><img src="documentos/imagenes/sugerencias.png" width="760" alt="Página Sugerencias con modelos sin usar, duplicados e instaladores viejos"></p>

### 🧠 Pensada para IA local

- **Modelos repetidos sin perder nada:** si el mismo `.safetensors`, `.ckpt` o `.gguf` está en ComfyUI, WebUI, LM Studio y Descargas, deja una sola copia y las demás rutas siguen funcionando (enlace duro).
- **Carpetas de IA a otro disco:** lleva los modelos de ComfyUI, Hugging Face u Ollama a otra unidad. Los programas los siguen encontrando donde estaban, y lo que bajes después también va ahí.
- **Modelos de ComfyUI sin usar:** los que ningún workflow ni imagen tuya menciona.
- **Revisar workflows de ComfyUI:** qué modelos y nodos le faltan a cada uno, y dónde está el modelo si lo moviste.
- **Cuando termine la IA:** mira la cola de ComfyUI y, al terminar, te avisa, libera la memoria de video o apaga la PC.

<p align="center"><img src="documentos/imagenes/carpetas-ia.png" width="620" alt="Diálogo Carpetas de IA para llevar modelos a otra unidad"></p>

### 📦 Aplicaciones y arranque

Lista tus programas y los de la Microsoft Store con su ícono, cuánto los usás y cuánto ocupan. Te recomienda desinstalar los que casi no abrís (nunca controladores ni componentes), los actualiza con winget y, al desinstalar, busca lo que dejaron: carpetas, accesos directos, registro, tareas y servicios. Todo eso va a la cuarentena, así que se puede deshacer.

En **Arranque** apagás lo que se abre solo con Windows, sin desinstalar nada. Va junto con el Administrador de tareas: lo que cambies en uno se ve en el otro. Si querés, Gemini revisa la lista y te dice qué conviene desactivar y qué dejar activado. Con **Abrir después**, un programa no se abre junto con Windows: lo abre la app cuando la PC queda tranquila, de a uno. Con **Escalonar solo** los elige la app: mide cuánto pesa cada uno al prender, según tu PC y lo que más usás, y comprueba después si sirvió. Si no, los devuelve a Windows. En «Ver cuánto pesan» dice por qué eligió o dejó cada uno.

<table>
  <tr>
    <td><img src="documentos/imagenes/aplicaciones.png" alt="Página Aplicaciones con el uso de cada programa"></td>
    <td><img src="documentos/imagenes/arranque.png" alt="Página Arranque con los programas que se abren con Windows"></td>
  </tr>
</table>

### ⚡ Optimizar Windows

Analiza la PC (memoria, procesador, discos, arranque y programas de fondo), le pone un puntaje y propone qué mejorar según para qué la uses: juegos, internet, oficina o todo a la vez. Revisa unos 50 ajustes de Windows 10 y 11 y separa lo que **te conviene** de lo que es **a gusto tuyo**. Cada uno dice qué hace y qué se pierde. Cambia solo lo que marques, con un único pedido de permiso, y **Deshacer** devuelve cada valor exactamente a como estaba.

Al entrar ves solo lo que te conviene y un botón, **Optimizar ahora**. **Aplicar recomendados** hace de una todos los ajustes de Windows que te convienen, sin marcar uno por uno. «Ver todos» muestra los ajustes completos para elegir uno por uno.

**Quitar procesos**: lista los programas y servicios que trabajan solos y dice qué se pierde sin cada uno. Los que marques se cierran y se apaga todo lo que los levanta (servicio, tarea programada y arranque). Si uno se vuelve a activar por su cuenta, la app lo apaga de nuevo o te avisa. Los mismos procesos se ven en la lista de la página: tocás uno para quitarlo o volver a activarlo. No desinstala nada. El antivirus, los controladores y lo esencial de Windows no aparecen.

También optimiza los discos con la herramienta de Windows (TRIM en los SSD, desfragmentar en los rígidos): muestra cuándo se hizo por última vez, cuánto está fragmentado cada uno y qué conviene. Y muestra qué usa la memoria.

**Sugerencias para mejorar el rendimiento:** lo que frena la PC y se arregla afuera de la app, como Resizable BAR en el BIOS o la superposición de NVIDIA, con lo que ganás y los pasos.

**Optimizar solo** (opcional): cada dos minutos mira la carga y frena lo que no usás, con más fuerza si abrís algo pesado, si queda poca memoria, si la PC recién prende o si tiene pocos recursos. A lo que trabaja fuerte sin ventana, como un emulador, le pide que te ceda el paso sin frenarlo. A un programa que carga la PC varios días seguidos le pone un límite que queda. Y una vez por día, con la PC enchufada y sin usar, analiza con prioridad baja y aplica lo que no quita funciones; lo que necesita permiso, solo si Windows lo da sin preguntar. Lo demás queda anotado para que lo decidas vos, y lo que deshacés no vuelve.

En **Seguridad** elegís vos cómo se actualiza Windows (todo, solo seguridad, a mano o nada), y si Defender está encendido. Para un programa que detecta por error, la app te guía hasta las exclusiones de Windows. Cada opción riesgosa lo avisa antes. El análisis nunca propone bajar la seguridad, y la «Protección contra alteraciones» de Windows se apaga a mano: la app no la esquiva.

**Dormir lo que no uso** (opcional): los programas sin ventana a la vista pasan al modo de eficiencia de Windows, sin cerrarse, y se despiertan en cuanto los abrís. Quedan afuera Windows, las descargas, las copias, las llamadas, los programas de IA y todo lo que esté trabajando fuerte. La IA local elige a quién conviene dormir y aprende sola: si tuviste que despertar a un programa enseguida, lo deja; si pasa horas sin usarse, lo duerme. «Qué trabaja de fondo» muestra cada programa, cuánto usa y por qué se lo deja o no, y ahí podés cambiar la decisión.

**Cerrar lo que no uso** (opcional): mide qué programas usás de verdad y cierra los que no tienen ninguna ventana y no usás hace una semana, con un aviso. Nunca impresoras, escáneres, la nube, descargas, copias, juegos, chats ni algo abierto.

**Aligerar la PC ahora**, en Optimizar y en Rendimiento: duerme en el momento lo que no estás usando y muestra la diferencia de memoria y procesador, medida.

No trae trucos sin efecto como «liberar RAM» o limpiar el registro.

### 🩺 Diagnóstico

Te dice qué le pasa a tu PC, en un renglón por tema, y qué podés hacer:

- **Estado de la PC,** en Inicio: velocidad, temperatura, discos, estabilidad, seguridad y copias, de un vistazo.
- **¿Qué cambió en mi PC?** Programas, controladores y actualizaciones con su fecha, también al lado de cada cuelgue.
- **¿Sirvieron los cambios?** Compara antes y después de cada ajuste. Si uno empeoró algo, te ofrece volver atrás y no lo recomienda más.
- **¿Por qué anda lenta?** Cuándo llegaron al límite el procesador, el disco o la memoria, y qué programa fue.
- **Arranque:** cuánto tarda la PC en quedar tranquila y quién la demora.
- **Frenos ocultos:** si la memoria, el procesador o el monitor trabajan por debajo de lo que pueden, y cómo arreglarlo.
- **FPS antes y después:** compara un juego con y sin modo juego en la misma partida, y te dice si no cambia nada. Si en un juego anda peor, ahí no lo usa. Queda en el historial de cada juego y, si no se pudo medir, te explica por qué.
- **Internet:** respuesta, cortes, DNS y qué programas usaron la conexión.
- **Tirones en los juegos:** cuántas veces se trabó cada partida y qué pasaba en la PC en ese momento.
- **Conflictos:** otros optimizadores, controles de ventiladores o superposiciones que se pisan entre sí.
- **Temperatura, controlador de video, cuelgues y batería**, en palabras simples.
- **Después de actualizar Windows:** te avisa si cambió ajustes tuyos y los deja como estaban con un clic.
- **Memoria que no para de crecer:** qué programa pide cada vez más, y lo reinicia si querés.
- **¿Qué me conviene mejorar?** Qué pieza vale la pena cambiar según lo que midió, y cuándo no hace falta gastar.

También arma una **imagen para compartir** con lo que ganó tu PC, y quita las **apps que vienen con Windows** que no usás (las recuperás cuando quieras).

**Volver todo como estaba** deshace de una vez los cambios que hizo la app en Windows.

### 🧰 Herramientas

- **Historial por juego:** horas, FPS y temperatura de cada uno, y aviso si alguno empieza a andar peor.
- **Copia de partidas:** encuentra las partidas guardadas y las copia solas a otro disco. Guarda cinco versiones y vuelve a la que elijas.
- **Mover juegos entre discos:** muestra cuáles están en un disco lento y los lleva a otro; la tienda los sigue encontrando.
- **Prueba de velocidad:** procesador, memoria y disco en menos de un minuto, comparados con antes de tus cambios.
- **Modo trabajo** y **límite por programa:** lo tuyo va primero, lo demás espera sin cerrarse, y todo vuelve a como estaba.
- **Límite de subida:** un tope de internet para los programas que elijas, así la nube o las copias no te suben el ping. Windows no deja limitar así las descargas.
- **Cámara, micrófono y ubicación:** quién los usó, cuándo, y un botón para quitarle el acceso.
- **Controladores con problemas:** lo que falla o quedó viejo, con el enlace oficial.
- **Copia de controladores:** los guarda en otro disco y los repone después de reinstalar Windows.
- **Verificar las copias:** lee enteras tus copias de partidas, carpetas y controladores, y busca archivos dañados.
- **Preparar para formatear:** guarda en otro disco la lista de programas, las partidas, los controladores y lo de ComfyUI, con una guía para volver.
- **Reparar Windows:** sus archivos, el disco, la conexión o los íconos, de a una y comprobando cómo quedó.
- **Internet con la conexión ocupada:** cuánto tarda en contestar mientras baja y sube algo, y qué tope poner.
- **Microcortes de audio:** qué controlador le saca tiempo al procesador.
- **Cuánta luz gasta:** la placa de video se mide; lo demás es una estimación, y la app lo dice.
- **Perfiles por actividad** (opcional): cambia Windows mientras grabás, estás en una llamada, renderizás, genera la IA o usás la batería, y después vuelve a como estaba.
- **Borrado seguro:** escribe encima antes de borrar. En un SSD no se puede asegurar, y la app lo dice.
- **Ordenar Descargas y Escritorio:** por tipo o por mes, viendo todo antes y con deshacer.
- **Programar tareas** (limpiar, revisar, copiar, suspender o apagar) e **informe mensual** para guardar o imprimir.
- **Lo que hice sola:** todo lo que hizo por su cuenta en los últimos 30 días y cuándo toca la próxima limpieza.
- **Informe de la semana:** qué programas cargaron más la PC, qué hace la app con cada uno, cuánta memoria se recuperó y la comparación con la semana anterior.

### 💬 Asistente (opcional)

Preguntale en palabras qué conviene limpiar o por qué anda lenta la PC, o pedile que limpie, que optimice, que ordene el arranque o que la prepare para jugar. Contesta Gemini, de Google, por internet, o un modelo de **Ollama** que tengas en tu PC, sin que nada salga de ella: se elige en «Quién contesta». Para Gemini no hace falta ninguna clave ni cuenta: la primera vez te cuenta qué manda y te pide permiso. Google pide ser mayor de 18 años.

Con cada pregunta se manda lo que escribís, lo último de la charla y un resumen de la PC que incluye nombres de programas y de juegos, pero no rutas, nombres de archivos ni tu usuario. **Qué ve** lo muestra entero. Va al servidor de NitroSweep (un Worker de Cloudflare, con el código en [`servidor`](servidor/src/index.js)), que se lo pasa a Gemini. El servidor no guarda lo que preguntás: solo cuenta las preguntas del día, con un código que cambia en lugar de tu dirección de internet. Google puede usar lo que recibe para mejorar sus productos y lo pueden leer personas. Hay un límite de preguntas por día, y no está disponible en Europa, Suiza ni Reino Unido.

Cuando hace falta hacer algo, arma un **plan** con lo que la app ya sabe hacer: lo revisás, destildás lo que no quieras y confirmás una sola vez. Nunca hace nada por su cuenta, y al plan no entran el antivirus, las actualizaciones, los ajustes de seguridad ni desinstalar programas. El botón **Gemini** está también en Limpieza, Sugerencias, Aplicaciones, Arranque, Optimizar, Juegos y Disco.

La app controla las cifras que da y agrega ella misma el aviso si un disco puede fallar; igual, como todo modelo de lenguaje, puede equivocarse.

### 🎮 Modo juego

Detecta cualquier juego (Steam, Epic, Xbox, GOG o suelto) y, mientras está abierto, los demás programas le ceden procesador, memoria, disco y placa de video, y trabajan en unos pocos núcleos aparte. No toca el proceso del juego, y cierra solo los programas que vos elijas. «Preparar Windows» hace en un paso los ajustes que ayudan a los juegos. Discord, OBS, la música y los programas de la placa, el sonido y los periféricos siguen igual. Al salir, todo vuelve a como estaba.

Si ComfyUI u Ollama dejaron un modelo en la memoria de la placa y no están trabajando, les pide que lo suelten. A tu programa de imágenes con IA no lo cierra: si quedó abierto, te avisa sobre el juego que así no va a andar de manera óptima.

**Perfil por juego:** para cada uno elegís qué programas cerrar o no tocar, los ventiladores, las métricas en pantalla, el monitor a su frecuencia más alta y frenar todo lo demás al máximo. Se aplica solo al abrirlo y vuelve atrás al salir.

Antes de jugar podés ver el **ping por región** y si **tu PC corre un juego**, comparado con lo que pide en Steam. 

**Métricas en pantalla:** mientras jugás, la app puede mostrar la hora con segundos, los FPS, el uso, la temperatura, el ventilador, la velocidad y el consumo de la placa, y el uso del procesador y de la RAM. En Juegos › Configurar elegís cuáles se ven, en qué esquina, el tamaño, el color y el fondo.

| Teclas (se pueden cambiar) | Qué hacen |
|---|---|
| Ctrl+Shift+F9 | Activan o apagan las métricas |
| Ctrl+Shift+F10 | Las muestran u ocultan |
| Ctrl+Shift+F11 | Las cambian de esquina |

Para contar los FPS, Windows pide permiso una vez por sesión. Las mediciones son de la propia app. La temperatura del procesador la da su lector, que se instala desde Rendimiento; sin él, se toma de MSI Afterburner o Core Temp si están abiertos. Si un juego en pantalla completa exclusiva tapa las métricas, ponelo en «ventana sin bordes».

### 💽 Disco, historial y salud

- **Mapa del disco:** cuanto más grande el rectángulo, más ocupa. Doble clic para entrar; clic derecho para llevarlo a otra unidad o preguntar «¿Qué es esto?».
- **Espacio que guarda Windows:** versión anterior, hibernación, puntos de restauración viejos y compresión.
- **Discos virtuales de WSL y Docker:** los compacta, porque nunca se achican solos.
- **Salud de los discos:** te avisa si Windows dice que uno anda mal, y muestra el desgaste, las horas y lo escrito en los SSD.
- **Historial:** cómo cambió el espacio libre, lo que liberó cada mes y qué carpetas crecieron.

<table>
  <tr>
    <td><img src="documentos/imagenes/disco.png" alt="Página Disco con el mapa de una carpeta"></td>
    <td><img src="documentos/imagenes/historial.png" alt="Página Historial con el espacio libre y lo liberado por mes"></td>
  </tr>
</table>

### 🤖 Piloto automático

En la bandeja queda un guardián de unos 25 MB, y la app completa se abre solo cuando hay algo para hacer. Abajo a la derecha se ve si está trabajando, en verde, o no, en rojo.

Desde la bandeja mide el espacio libre cada media hora, pronostica cuándo se llena el disco y limpia antes de que haga falta, cuando no estás usando la PC. No molesta mientras jugás, presentás o mirás algo en pantalla completa, y trabaja con prioridad baja para que vos vayas primero.

Una **IA local opcional** (menos de 50 KB, sin descargas ni conexión) aprende de lo que aceptás y descartás para ordenar las sugerencias.

<p align="center"><img src="documentos/imagenes/ajustes.png" width="760" alt="Página Ajustes con el modo autónomo"></p>

### 🔄 Se actualiza sola

Busca versiones nuevas cada 5 minutos. Cuando hay una, la baja, comprueba la **firma del autor** y el SHA-256 de cada archivo, y la instala apenas la app queda libre: si está trabajando o la estás usando, espera a que termine. Si una versión trae problemas, en Ajustes podés volver a la anterior.

Si preferís decidir vos, apagá «Actualizarme sola» en Ajustes: te aviso igual cuando sale una versión y la instalás con un botón.

---

## Instalación

1. Entrá a **[la última versión](../../releases/latest)** y bajá `Setup-NitroSweep-x.y.z.exe`.
2. Abrilo. Si Windows muestra «Windows protegió tu PC», tocá **Más información** y después **Ejecutar de todas formas** (pasa porque el instalador no tiene un certificado comercial; la app comprueba su propia firma al actualizarse).
3. Seguí los pasos. Se instala para tu usuario y **no pide permisos de administrador**; si querés, podés elegir instalarla para todos.
4. Al terminar se abre sola, con una pantalla de carga en el centro.

<p align="center"><img src="documentos/imagenes/carga.png" width="240" alt="Pantalla de carga con el ícono"></p>

| Archivo | Para quién |
|---|---|
| `Setup-NitroSweep-x.y.z.exe` | **Recomendado.** Para tu usuario, sin permisos de administrador. Si la app está abierta, la cierra antes de actualizar. |
| `Setup-NitroSweep.msi` | Para todos los usuarios de la PC o para instalar en varias PCs. |
| `NitroSweep.exe` | Portátil: se abre sin instalar, desde cualquier carpeta o un pendrive. |

Los dos instaladores actualizan cualquier versión anterior. Para desinstalarla, andá a **Configuración › Aplicaciones**; te pregunta si querés borrar también tus datos (ajustes, historial y cuarentena).

## Requisitos mínimos

| | |
|---|---|
| **Sistema** | Windows 10 (versión 1607 o posterior) o Windows 11, de 64 bits |
| **Componentes** | .NET Framework 4.7.2 o posterior y, solo para actualizarse, PowerShell 5.1: ya vienen con Windows (.NET 4.7.2, desde la versión 1803 de Windows 10). El instalador `.exe` lo comprueba, baja .NET de Microsoft si falta y ofrece agregar lo opcional: fotos WebP y HEIC, winget y el lector de ventiladores |
| **Espacio** | Unos 10 MB en el disco |
| **Equipo** | Cualquier PC que mueva Windows 10. No necesita placa de video |
| **Permisos** | Los de tu usuario. Solo pide permiso de administrador para lo de Windows (por ejemplo, componentes viejos o algunos ajustes de Optimizar), y siempre te pregunta antes |
| **Internet** | Para buscar actualizaciones y contar las PC de cada versión. Lo opcional que la usa: actualizar programas con winget y el Asistente |

## Privacidad y seguridad

- Todo pasa en tu PC. Salen dos cosas: lo que le preguntes al Asistente, si lo aceptás, y una vez por día el número de versión con un código al azar, para saber cuántas PC están al día. No lleva nada tuyo ni de tu PC, el servidor no guarda la dirección de internet y se apaga en **Ajustes › Actualizaciones**. El uso de las aplicaciones sale de lo que ya anota Windows.
- Solo limpia el perfil del usuario que la abre. Lo que no es caché va a la cuarentena, nunca directo a la basura.
- Cada acción queda anotada en `%LOCALAPPDATA%\LimpiadorIA\registro-limpieza.log`, y se ve desde **Historial › Registro**.
- Solo instala actualizaciones firmadas por el autor.

## Línea de comandos

```powershell
CleanIAApp.exe --auto              # limpieza automática sin ventana (para el Programador de tareas)
CleanIAApp.exe --auto --forzar     # limpia aunque el modo autónomo esté apagado
CleanIAApp.exe --bandeja           # arranca minimizada en la bandeja
CleanIAApp.exe --analizar <carpeta> # abre Disco en esa carpeta
```

`Ctrl+Alt+L` abre la app desde cualquier lado.

---

## Para desarrolladores

<details>
<summary>Compilar, probar y publicar</summary>

### Compilar

Desde PowerShell, en la carpeta del repositorio:

```powershell
& '.\Codigo fuente\Compilar.ps1'
& '.\Codigo fuente\Compilar-Setup.ps1'        # instalador de Inno Setup 6.5 o posterior
& '.\Codigo fuente\Compilar-Instalador.ps1'   # instalador MSI
```

Todo se genera en la carpeta principal. Para el instalador `.exe` hace falta [Inno Setup](https://jrsoftware.org/isinfo.php) (`winget install JRSoftware.InnoSetup`). La versión sale de `Codigo fuente\version.txt` y las novedades, de `Codigo fuente\Novedades.txt`: cada versión necesita las suyas (hay una prueba que lo comprueba).

### Pruebas

Usan [Pester 5](https://pester.dev) en Windows PowerShell 5.1:

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser -SkipPublisherCheck
& '.\Codigo fuente\Pruebas\Ejecutar-Pruebas.ps1'
```

`CleanIAApp.exe --captura <carpeta>` guarda una imagen de cada página en tema claro y oscuro, y anota en `problemas.txt` los controles que se cortan o se enciman.

### Publicar una versión

GitHub Actions (`.github/workflows/compilar.yml`) corre las pruebas en cada push y pull request. Al subir una etiqueta `vX.Y.Z` que coincida con `version.txt`, compila los tres archivos y crea el Release **en borrador**, con las novedades, las descargas y los requisitos. El autor lo firma y lo publica desde su PC con `Codigo fuente\Firmar-Release.ps1 -Version X.Y.Z`: las apps instaladas no aceptan una versión sin esa firma.

`Codigo fuente\Firmar.ps1` firma además los binarios con `signtool` si `CLEAN_FIRMA_PFX` apunta a un certificado de firma de código y `CLEAN_FIRMA_CLAVE` tiene su contraseña (en Actions, los secretos `FIRMA_PFX_BASE64` y `FIRMA_CLAVE`). Sin certificado no hace nada.

</details>

## Licencia

[MIT](LICENSE): podés usarlo, copiarlo y modificarlo, siempre que conserves el aviso de autoría.
