# Pendientes de Clean IA App

Actualizado el **14/12/2026**. Versión publicada: **2.1.1**. Lista para publicar: **2.1.2**. El contexto general está
en [`TRASPASO.md`](TRASPASO.md).

## 1. Para publicar la 2.1.2

- [ ] Commit, PR a `main` y etiqueta `v2.1.2`, cuando el usuario lo pida. Hasta entonces la app instalada (2.1.1) sigue
  con el bug de la cuarentena: no mandar más de un elemento.
- [ ] Después de publicar, comprobar que la app instalada para todos los usuarios se actualiza sola (Windows pide permiso).

## 2. Pruebas sin hacer

- [ ] Pantallas del asistente de Inno Setup y el aviso que ofrece quitar la versión MSI.
- [ ] Texto nuevo del desinstalador sobre la cuarentena de otras unidades (compila; no se vio en pantalla).
- [ ] Actualizar desde la 1.0 (MSI) y actualización automática por MSI: necesitan permisos de administrador.
- [ ] Piloto automático con el paso del tiempo real. Las reglas (semanal, inactividad, pronóstico) tienen pruebas.
- [ ] Compactar discos de WSL o Docker (en esta PC no hay).

## 3. Depende del usuario

- [ ] Certificado de firma de código, en los secretos `FIRMA_PFX_BASE64` y `FIRMA_CLAVE` del repo. Sin él, los
  instaladores salen sin firmar.

## 4. Limitaciones conocidas

- GitHub acepta 60 consultas anónimas por hora por conexión. Si se supera, la app reintenta en una hora.
- La carpeta `X:\LimpiadorIA.Cuarentena` es común a todos los usuarios de la PC. Por eso el desinstalador no la borra y la
  reparación solo toma lo que es del usuario actual.

## 5. Mejoras propuestas (sin decidir)

1. **Avisar antes de actualizar con la ventana abierta.** Hoy una actualización automática cierra la app mientras la estás
   usando. Mejor: mostrar «Hay una versión nueva» con un botón, e instalar sola solo si está en la bandeja.
2. **Buscar duplicados en las carpetas que elijas**, con vista previa de imágenes y videos.
3. **Novedades de cada versión** dentro de la app, después de actualizar.
4. **Restos de programas desinstalados:** ampliar la categoría que ya existe con un detalle de por qué se sugiere cada uno.
5. **Historial visual:** gráfico de espacio libre y de lo liberado por mes.

## 6. Terminado

### 14/12/2026 (en la 2.1.2, sin publicar)

- [x] **Cuarentena:** perdía del índice todos los elementos menos el último. Arreglado, y las listas dañadas se leen bien.
- [x] **Reparación de la cuarentena** al abrir la app y en cada limpieza: vuelve a anotar los archivos que quedaron fuera de
  la lista, busca en el registro de dónde salieron y les da un plazo nuevo completo.
- [x] Restaurar avisa si los archivos ya no están, en lugar de decir que restauró.
- [x] **Actualizador:** si la búsqueda falla, reintenta en una hora y no en seis. Mensaje claro si GitHub limita las consultas.
- [x] **Teclado:** un botón podía activarse al soltar Enter o Espacio apretados en otra ventana.
- [x] Íconos del menú con un punto de más y un símbolo roto en el estado del piloto. El estado avisa si la limpieza
  automática está apagada.
- [x] El desinstalador aclara que la cuarentena de otras unidades no se borra.
- [x] «Orígenes vacíos en una unidad distinta de C:»: era el selector de unidad de la 1.0, que ya no existe desde la 2.0.
- [x] Pruebas nuevas: `Cuarentena.Tests.ps1` e `Interfaz.Tests.ps1`. La suite pasó de 51 a 70.
- [x] Comprobado con la app corriendo: atajo Ctrl+Alt+L y reparación de una lista dañada.
- [x] Repo local: dueño de la carpeta corregido, `main` al día, worktree y rama `claude/project-review-808b0f` quitados.

### 13/12/2026

- [x] 2.1.1: el actualizador no instalaba si la app se abría desde PowerShell 7.
