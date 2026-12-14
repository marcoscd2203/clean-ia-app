# Pendientes de Clean IA App

Actualizado el **14/12/2026**. Versión publicada: **2.2.0**. El contexto general está
en [`TRASPASO.md`](TRASPASO.md).

## 1. Después de publicar la 2.2.0

- [ ] La app instalada para todos los usuarios sigue en la 2.1.1. Se actualiza cuando no haya nada en pantalla completa (o
  con «Buscar ahora») y Windows pide permiso: lo tiene que aceptar el usuario.

## 2. Pruebas sin hacer

- [ ] Desinstalador con aplicaciones reales: MSI, Store, Steam y las que necesitan permiso de administrador. Está probado de
  punta a punta con una aplicación de mentira por usuario, y el proceso con permisos sin el pedido de Windows.
- [ ] Comparador de duplicados con videos reales (con fotos se vio en pantalla) y elegir «Quedarme con esta» a mano.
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

- Ningún desinstalador puede garantizar el 100 %: lo que una aplicación guarda con otro nombre y sin apuntar a su carpeta no
  se puede reconocer. Los datos adentro de Documentos no se buscan, para no tocar archivos del usuario.
- El uso de aplicaciones se conoce desde que Windows lo anota (Windows 11 22H2 o posterior). En esta PC, desde el 26/11/2026.
- Steam se desinstala desde su propia ventana: si se tarda más de 2 minutos en confirmar, la app pregunta si ya terminó.

## 5. Mejoras propuestas

No queda ninguna: las cinco propuestas el 14/12 están en la 2.2.0.

## 6. Terminado

### 14/12/2026 (2.2.0, publicada)

- [x] Página Aplicaciones: uso de cada una, recomendaciones, ignorar y volver a sugerir.
- [x] Desinstalación con búsqueda de restos (carpetas, registro, accesos directos, arranque, tareas, servicios, firewall, PATH).
- [x] Aviso antes de actualizar. Probado con el `.exe`: con la ventana abierta espera; desde la bandeja se instala y reabre.
- [x] Comparador de duplicados, y fotos y videos repetidos desde 1 MB.
- [x] Página Historial. Las mediciones se guardan un año (después de 90 días, una por día).
- [x] Novedades de cada versión y explicación de cada sugerencia. Restos de programas que ya no están.
- [x] El nombre de la fila elegida se veía negro en tema oscuro.
- [x] Actualizador online comprobado con la versión oficial. El primer intento no se instaló porque había algo en pantalla
  completa y «No molestar» lo hacía esperar sin decirlo.
- [x] Pruebas nuevas: `Aplicaciones.Tests.ps1` e `Historial.Tests.ps1`. La suite pasó de 70 a 144.

### 14/12/2026 (2.1.2, publicada)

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
