# Limpiador de IA

Aplicación para Windows x64 que mantiene el disco limpio sola: borra las cachés que se regeneran, te sugiere lo que conviene revisar y guarda en una cuarentena todo lo que no sea seguro borrar de inmediato.

## Qué hace

- **Tres niveles por categoría.** *Automático* (lo limpia solo), *Sugerido* (te lo muestra para que decidas) y *Nunca*.
- **Detección de cachés por estructura.** Reconoce cualquier app Electron o Chromium por sus carpetas `Cache`, `Code Cache` y `GPUCache`, además de las cachés de navegadores, sombreadores, pip, uv, npm y pnpm. No toca una caché mientras su programa está abierto.
- **Sugerencias con puntaje.** Modelos de Hugging Face y Ollama sin usar, instaladores viejos, archivos grandes sin usar y duplicados en las carpetas que vigila, ordenados por confianza.
- **Cuarentena con deshacer.** Lo que no es caché se mueve a la cuarentena y se borra solo cuando vence (14 días por defecto). Hasta entonces se puede restaurar.
- **Aprende de tus decisiones.** Si siempre aceptás una categoría, te ofrece pasarla a *Automático*. Si siempre la descartás, deja de sugerirla.
- **Piloto automático.** Desde la bandeja mide el espacio libre cada 30 minutos, limpia cuando hace falta o cuando queda poco espacio, y avisa con una notificación. También pronostica cuándo se llenará el disco del sistema.
- **Disco.** Explora carpeta por carpeta qué ocupa espacio y vacía la Papelera por antigüedad.
- **Interfaz** con temas claro y oscuro, que se adapta a la escala de pantalla.

Funciona sin permisos de administrador y solo limpia el perfil del usuario que la abre. Cada acción queda en `%LOCALAPPDATA%\LimpiadorIA\registro-limpieza.log`.

## Descargas

En [Releases](../../releases/latest) están el instalador `Setup-Limpiador-IA.msi` y la versión portátil `Limpiador-IA.exe`. El instalador actualiza las versiones anteriores.

## Línea de comandos

```powershell
Limpiador-IA.exe --auto            # limpieza automática sin ventana (para el Programador de tareas)
Limpiador-IA.exe --auto --forzar   # limpia aunque el modo autónomo esté apagado
Limpiador-IA.exe --bandeja         # arranca minimizado en la bandeja
```

## Compilación

Desde PowerShell en la carpeta del repositorio:

```powershell
& '.\Codigo fuente\Compilar.ps1'
& '.\Codigo fuente\Compilar-Instalador.ps1'
```

Los dos archivos se generan en la carpeta principal.

La versión se toma de `Codigo fuente\version.txt`.
