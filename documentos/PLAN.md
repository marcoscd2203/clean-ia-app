# Plan de trabajo de la 2.6.0

Pedido por el usuario el **17/12/2026**: aplicar las mejoras y funciones de la sección 5 de [`PENDIENTES.md`](PENDIENTES.md),
con refinamiento de la interfaz. Cada etapa se compila, pasa las pruebas y se revisa con capturas antes de la siguiente.
Este documento dice qué se hace, qué se descartó y por qué. Al terminar cada etapa se marca acá.

**Estado (17/12/2026): las 8 etapas están hechas, compiladas y probadas en la PC; publicada el mismo día (PR 13).**
Pruebas: 260 pasan; las 6 que fallan son las de siempre con Pester 5 (ver abajo). Capturas sin problemas de diseño en
claro, oscuro, chica y grande, más los diálogos nuevos (salud, espacio de Windows, «¿Qué es esto?» y registro).

## Decisiones del usuario (17/12)

- **Firma de los Releases:** la clave privada vive en su PC, nunca en GitHub. Actions crea el Release como **borrador**; el
  script `Firmar-Release.ps1` lo firma y recién ahí lo publica. Si la clave se pierde, las apps ya no aceptan versiones
  nuevas: hay que respaldarla.
- **Sin espera** antes de instalar sola: las versiones siguen llegando en 5 minutos. Por eso no hace falta canal de pruebas.
- Pester 5.7.1 bajado a una carpeta temporal para correr las pruebas acá. Con Pester 5, 6 pruebas de `Aplicaciones` fallan
  por un desbordamiento de los `Mock` de `Start-Process` (ya pasaba antes; en GitHub, con Pester 6, pasan).

## Etapas

### 1. Actualizaciones seguras

- [x] Firma propia: `firma.json` (versión y SHA-256 de cada archivo) y `firma.sig` (RSA-SHA256) en cada Release. La app trae
  la clave pública y rechaza un Release sin firma válida o con otra versión.
- [x] `Firmar-Release.ps1`: crea la clave la primera vez (y avisa que hay que respaldarla), baja los archivos del borrador,
  firma, sube la firma y publica.
- [x] `compilar.yml`: el Release se crea como borrador.
- [x] Volver a la versión anterior (Ajustes): baja la versión anterior publicada, la instala y no vuelve a instalar sola la
  versión actual hasta que salga otra más nueva. No disponible para la instalación MSI (Windows Installer no baja de versión).

### 2. Liberar más espacio

- [x] **Proyectos de programación viejos** (categoría nueva). Cada sugerencia dice el nombre del proyecto, su carpeta, la
  fecha del último cambio en su código y hace cuánto quedó abandonado, y qué comando lo vuelve a crear. Busca
  `node_modules`, `target`, `bin`/`obj`, `.next`, `build`/`.gradle` y `__pycache__` en proyectos sin cambios hace más de los
  días de «sin uso» de Ajustes. El código del proyecto no se toca.
- [x] **Llevar a otro disco:** desde Disco, una carpeta pasa a otra unidad y queda un enlace en su lugar. Se copia, se
  comprueba, y recién ahí se quita el original. «Traer de vuelta» lo deshace.
- [x] **Espacio de Windows** (en Disco, con el permiso de Windows): hibernación (apagar o achicar), puntos de restauración
  (dejar solo el último), `C:\Windows.old` (con su advertencia) y CompactOS.
  Hecho con un solo pedido de permiso para todo lo marcado; nada viene marcado. La hibernación solo se apaga (achicarla
  rompe el inicio rápido en algunas PCs y no valía la pena).
- [x] **Capturas de pantalla viejas** y **comprimidos ya descomprimidos** como sugerencias.

### 3. Confianza

- [x] Simular la limpieza automática: qué haría y cuánto liberaría, sin tocar nada.
- [x] Detalle al terminar una limpieza: qué se limpió, qué no y por qué (abierta, en uso, sin permiso).
- [x] Registro de limpiezas en Historial, con todo lo que se hizo, de dónde y cuánto.

### 4. Prevenir

- [x] Aviso en la bandeja cuando, al ritmo actual, C: se llena en menos de 30 días (el pronóstico ya se muestra en Inicio).
- [x] Qué creció: medición semanal de las carpetas grandes del usuario y un resumen de lo que más aumentó, en Historial.
- [x] Salud de los discos (estado de Windows): en Disco, y aviso si alguno tiene problemas.
- [x] Resumen semanal en la bandeja (opcional en Ajustes; hoy es mensual).

### 5. Aplicaciones

- [x] Actualizaciones de programas con winget: cuáles tienen versión nueva, y actualizarlas desde la app.
- [x] Arranque: marcar lo que se abre solo pero casi no usás. Ya se marcaba; se sumó «Apagar los que sobran», con un solo
  pedido de permiso para los de todos los usuarios.

### 6. Archivos, fotos e IA

- [x] Modelos de ComfyUI que ningún workflow usa hace meses. Se busca el nombre del modelo en los workflows guardados
  (`user\...\*.json`) y en el texto de las últimas 3.000 imágenes de `output` (ComfyUI guarda el workflow en el PNG). Solo
  se sugiere lo que llegó a la PC hace más de los días de «sin uso», porque Windows no anota bien cuándo se leyó un archivo.
  En la PC del usuario: 39 de 83 modelos aparecen en sus imágenes; los otros son de diciembre y todavía no se sugieren.
- [x] «¿Qué es esto?» en el explorador de Disco: explica qué es una carpeta conocida y si se puede borrar. Son reglas, no
  un modelo de lenguaje: la IA local de la app es un clasificador que aprende de tus decisiones, no conversa.

### 7. Interfaz

- [x] Arreglar los 4 problemas de la ventana chica (Inicio y Aplicaciones). Inicio y Disco se desplazan para que las listas
  de abajo conserven su alto; la tarjeta de salud de Disco aparece solo si un disco tiene problemas (si no, botón «Salud»).
- [x] Columna «Por qué» de Sugerencias: el texto completo al pasar el mouse y en el detalle.
- [x] Menú del botón derecho del Explorador: «Analizar con Clean IA App» (opcional en Ajustes). Va en
  `HKCU\Software\Classes\Directory\shell\LimpiadorIA` y `...\Drive\shell\LimpiadorIA`, y abre la app con
  `--analizar <carpeta>` (si ya está abierta, le pasa la carpeta por `abrir.txt`).
- [x] Nombres accesibles para lectores de pantalla en botones y controles propios.
- [x] `--informe <archivo>`: medición de cachés y sugerencias en un archivo de texto, sin ventana.

### 8. Cierre

- [x] Pruebas nuevas de cada función, suite completa, capturas en claro, oscuro, chica y grande.
- [x] Novedades, versión 2.6.0, documentos y memoria.

## Descartadas o postergadas, con motivo

- **Espera antes de instalar y canal de pruebas:** el usuario eligió sin espera.
- **Versiones retiradas:** sin espera, la forma de frenar una versión mala es publicar otra; las apps la toman en 5 minutos.
- **Mapa del disco con rectángulos:** postergado; el explorador ya ordena por tamaño y porcentaje.
- **Interfaz en inglés:** obliga a sacar unos 1.500 textos a un archivo. Postergada hasta que haya usuarios que la pidan. _Hecha en la 2.16.0 (21/12), a pedido del usuario: se traduce al compilar, sin tocar el código en español._
- **Separar `Limpiador-IA.ps1` por página:** cambia el lanzador y no le suma nada al usuario. Postergado.
- **Fotos parecidas con HEIC y WebP y videos parecidos:** necesitan decodificadores que Windows no siempre trae. Postergado.
- **Reinstalar desde Restaurar, vigilar instalaciones y extensiones de navegadores:** postergados a una versión siguiente.
- **Exportar e importar ajustes:** ya existía.
- **Confirmación extra para forzar:** ya existía (`Confirm-ForcedRemoval`).
