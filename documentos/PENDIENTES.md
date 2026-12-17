# Pendientes de Clean IA App

Actualizado el **17/12/2026**. Versión publicada: **2.5.2**. El contexto general está
en [`TRASPASO.md`](TRASPASO.md).

## 1. Publicación

La 2.5.1 (17/12) agrega la actualización automática cada 5 minutos y ya está instalada en la PC del usuario.
La 2.5.2 (17/12) no cambia el programa: es para ver al actualizador nuevo trabajar de verdad.
En esta PC no hay Pester: la suite completa corre en el PR.

## 2. Pruebas sin hacer

- [ ] Confirmar que la 2.5.1 instalada pasó sola a la 2.5.2.

- [ ] Desinstalador con aplicaciones reales: MSI, Store, Steam y las que necesitan permiso de administrador. Está probado de
  punta a punta con una aplicación de mentira por usuario, y el proceso con permisos sin el pedido de Windows.
  El 16/12 el usuario quitó con la 2.4.0 un juego real (los restos, 19 GB, fueron a la cuarentena de E:) y una entrada suelta
  del registro: el registro de la app no muestra errores. Falta probar Restaurar con algo real.
- [ ] Cerrar y volver a abrir desde la ventana con apps reales, sobre todo las de la Store (se reabren por otro camino), Firefox,
  Discord y Steam. Probado con programas de mentira y con un Edge de perfil aislado.
- [ ] Forzar la desinstalación con un programa real: MSI (su ficha en Windows Installer), Steam, Store, uno con servicio y uno de
  `Archivos de programa` con el permiso de Windows. Probado con el programa de mentira, abierto y con archivos en uso.
- [ ] Limpieza profunda de verdad: hasta ahora solo se midió, sin borrar nada real. Falta confirmar que NVIDIA App sigue andando
  después de perder sus descargas viejas.
- [ ] Limpieza de Windows con el permiso de Windows de verdad: el pedido, detener Windows Update y DISM. Probado sin permisos,
  contra una carpeta de mentira.
- [ ] «Abrirme siempre como administrador» con el permiso de Windows de verdad, y que las apps que cierro vuelvan a abrirse sin
  ese permiso. Probado sin permisos, incluida la forma de abrir desde el escritorio.
- [ ] «Actualizarme sin pedir permiso» (2.5.1): pasar de «todos los usuarios» a la cuenta. Necesita el permiso de Windows, así que solo
  se revisó el script.
- [ ] Interfaz con otras escalas de pantalla (100 %, 150 %): las capturas se hicieron en la escala de esta PC.
- [ ] Comparador de duplicados con videos reales (con fotos se probó entero).
- [ ] Arranque: apagar algo de «Todos los usuarios» (pide permiso) y una app de la Store. Lo del usuario está probado en la app.
- [ ] Copia de datos de una app real de la Store y su restauración. Está probada con una carpeta de mentira.
- [ ] Deshacer restos de `Archivos de programa`, servicios y tareas programadas con el permiso de Windows de verdad.
- [ ] Pantallas del asistente de Inno Setup y el aviso que ofrece quitar la versión MSI.
- [ ] Texto nuevo del desinstalador sobre la cuarentena de otras unidades (compila; no se vio en pantalla).
- [ ] Actualizar desde la 1.0 (MSI) y actualización automática por MSI: necesitan permisos de administrador.
- [ ] Piloto automático con el paso del tiempo real. Las reglas (semanal, inactividad, pronóstico) tienen pruebas.
- [ ] Compactar discos de WSL o Docker (en esta PC no hay).

## 3. Depende del usuario

- [ ] Certificado de firma de código, en los secretos `FIRMA_PFX_BASE64` y `FIRMA_CLAVE` del repo. Sin él, los
  instaladores salen sin firmar.

## 4. Limitaciones conocidas

- GitHub acepta 60 consultas anónimas por hora por conexión. Buscar versiones no las gasta; bajar una sí, y si se supera la app reintenta en 15 minutos.
- La carpeta `X:\LimpiadorIA.Cuarentena` es común a todos los usuarios de la PC. Por eso el desinstalador no la borra y la
  reparación solo toma lo que es del usuario actual.

- Ningún desinstalador puede garantizar el 100 %: lo que una aplicación guarda con otro nombre y sin apuntar a su carpeta no
  se puede reconocer. Los datos adentro de Documentos no se buscan, para no tocar archivos del usuario.
- El uso de aplicaciones se conoce desde que Windows lo anota (Windows 11 22H2 o posterior). En esta PC, desde el 26/11/2026.
- Restaurar devuelve archivos y registro, pero no vuelve a instalar la aplicación. Los datos de la Store necesitan que esté
  instalada otra vez y cerrada.
- Fotos parecidas: jpg, png, bmp y tiff. No compara heic ni webp, ni fotos casi lisas (hojas escaneadas en blanco).
- Forzar no alcanza a componentes, antivirus ni programas con controladores que se cargan al prender la compu: se niega y dice
  por qué. Un controlador que esté fuera de la carpeta del programa no se detecta.
- Steam se desinstala desde su propia ventana: si se tarda más de 2 minutos en confirmar, la app pregunta si ya terminó.

- Como administrador, la app confía en sus propios archivos de `%LOCALAPPDATA%\LimpiadorIA`, que cualquier programa del usuario
  puede cambiar. Por eso la opción viene apagada. Desde la bandeja arranca siempre sin ese permiso.

## 5. Mejoras propuestas

La firma digital espera el certificado (punto 3). Propuestas **sin aprobar**:

- `C:\Windows.old`: existe en la PC del usuario y no se midió. Borrarla impide volver a la versión anterior de Windows, así que
  necesita su propia pregunta.
- Qué creció en el disco, vigilar instalaciones, resumen semanal y simular una limpieza.

## 6. Terminado

### 17/12/2026 (2.5.1, publicada)

- [x] Se actualiza sola, también con la ventana abierta: busca al abrirse y cada 5 minutos, avisa un minuto antes y tiene «Más tarde».
  Las versiones anteriores siguen esperando el clic, así que el paso a la 2.5.1 es el último a mano.
- [x] Pruebas: 10 más (`Actualizaciones` e `Historial`). La suite completa (217) pasa en GitHub Actions.

### 16/12/2026 (2.5.0, publicada)

- [x] Limpieza: lo que está abierto y se marca se cierra, se limpia y se vuelve a abrir. Avisa antes y nunca fuerza una ventana
  que pregunta algo. La limpieza automática y «Limpiar ahora» siguen omitiendo lo abierto.
- [x] Interfaz: nada se encima ni queda cortado en ventana mínima, normal y grande. Si no entran los botones quedan con su ícono.
  Casillas, listas desplegables y números con el dibujo de la app; la rueda ya no cambia una opción al desplazar Ajustes.
- [x] Aplicaciones: **Forzar**, para lo que no se deja desinstalar. También se ofrece cuando el desinstalador falla. Va a la
  cuarentena con copia del registro, así que Restaurar la devuelve.
- [x] Limpieza profunda. Medido en la PC del usuario el 16/12, sin borrar: 8,7 GB.
  - Temporales: lo que nadie toca hace 2 días se va entero (3,3 GB). Lo que sigue en uso conserva la regla de 7 días.
  - Descargas viejas de NVIDIA App (3,9 GB) y registros de programas de más de 14 días.
  - Más cachés de Chrome, Edge, Brave, Firefox y Steam.
  - Emuladores de Android y versiones de Gradle sin usar hace 7 días: solo como sugerencia, a la cuarentena.
  - Windows: descargas de actualizaciones, registros y componentes viejos. Pide permiso una vez y nunca corre solo.
- [x] Cuarentena: «Acceso denegado» al eliminar carpetas de solo lectura (informado por el usuario). Ahora las borra, un elemento
  con problemas no frena a los demás, y si algo queda la lista muestra solo lo que falta.
- [x] Aplicaciones: en la PC del usuario quedaban 15 de 92 sin ícono y 9 con el del instalador; ahora 3, que llevan sus iniciales.
  La empresa va debajo del nombre.
- [x] Ajustes: «Abrirme siempre como administrador», apagado de fábrica.
- [x] «Nunca tocar» ahora también se respeta cuando la carpeta está adentro de una caché.
- [x] Pruebas nuevas: `Profunda.Tests.ps1` (13), `Cierre.Tests.ps1` (11), el forzado en `Aplicaciones.Tests.ps1` (6), íconos (4) y cuarentena (2). La suite completa (207) pasó en GitHub.

### 14/12/2026 (2.4.0, publicada)

- [x] Aplicaciones: buscador (sin distinguir acentos), orden por uso, nombre, tamaño, último uso e instalación, y varias a la vez.
- [x] Deshacer completo: Restaurar devuelve archivos y registro. Si falta un permiso, lo que no volvió sigue en la cuarentena.
- [x] Copia de los datos de una app de la Store antes de quitarla.
- [x] Quitar un programa que no está en la lista, a partir de su carpeta.
- [x] Página Arranque: encender y apagar lo que se abre con Windows.
- [x] Fotos parecidas, con comparador. Nunca vienen marcadas.
- [x] Todas las listas con el mismo dibujo, casillas y barra oscura. Sin líneas sueltas en las listas vacías.
- [x] Recorrido completo en la app compilada con un programa de mentira. Encontró que el buscador fallaba al escribir: arreglado.
- [x] Pruebas nuevas: `Fotos.Tests.ps1` y más en `Aplicaciones` y `Vistas`. La suite pasó de 151 a 171.

### 14/12/2026 (2.3.0, publicada)

- [x] Aplicaciones en dos secciones: Programas y Microsoft Store.
- [x] Ícono de cada aplicación (75 de 92 en esta PC; el resto no tiene y muestra su inicial).
- [x] Lista más grande y vistas de cuadrícula e íconos grandes, que se recuerdan. Probado con clics en una ventana real.
- [x] Pruebas nuevas: `Vistas.Tests.ps1` (7).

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
- [x] Arrancar con Windows fallaba en silencio en las cuentas que no tienen la clave `Run`. Lo mostraron las pruebas en GitHub.
- [x] Instalada en la PC del usuario con el Setup oficial: mismos ajustes, 68 programas y 24 apps de la Store en la lista.
- [x] Antes se había actualizado sola de la 2.1.1 a la 2.1.2, instalada para todos los usuarios.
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
