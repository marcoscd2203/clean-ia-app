# Pendientes de NitroSweep PC Optimizer (antes Clean IA App)

Actualizado el **2/1/2027**. Versión publicada: **3.2.1** (2/1, 6:35), con la página web y sus seis capturas al día. La 3.0.3 no salió suelta: va adentro. El contexto general está
en [`TRASPASO.md`](TRASPASO.md).

**Pruebas (29/12):** el usuario confirmó que ya probó todas las funciones de las versiones anteriores a la 2.33.0. Esas casillas están marcadas
«Probado por el usuario»; no hay detalle de cada prueba, así que una falla que aparezca se anota como bug nuevo. Sigue abierto:

- **La 2.33.0**, en su lista de abajo.
- **Lo que necesita otro equipo:** placas AMD o Intel, portátiles, Windows 10, dos placas de video u otra placa madre.
- **Lo que necesita tiempo:** los límites de `carga.json` (desde el 1/1/2027), `limpiador.json` y la historia de temperaturas.
- **Tareas:** capturas nuevas del README, respaldo de la clave, certificado y las mejoras de la sección 5.

## 0. RETOMAR ACÁ (corte del 31/12/2026, por cambio de cuenta)

**Pedido vigente del usuario:** terminar toda la mudanza a C# (ventana y motor, sin PowerShell) en una sola tanda y recién entonces publicar **una única actualización grande**. No perder ninguna función ni la interfaz: se controla con `PARIDAD.md` (**549 de 549**, 31/12). La 2.36.13 no salió suelta: va adentro de la **3.0.0**. La versión publicada sigue siendo la 2.36.12.

**Pedido del usuario del 31/12, en este orden:** terminar la mudanza; hacer todas las pruebas necesarias; aligerar el programa lo más posible **sin tocar interfaz, animaciones ni funciones**, midiendo antes y después; publicar la versión nueva, y comprobar que las PC tomaron la actualización (la suya, por la versión instalada; las demás, por las descargas del Release).

**Sumado por el usuario el 31/12: registro de versiones.** Que se pueda saber cuántas PC tienen el programa y cuántas están en la última versión. Plan: la app manda una vez por día, al Worker propio, un código al azar y su versión, nada más: ni nombre, ni usuario, ni dirección guardada. Hay que cambiar lo que promete el README («no manda datos», y la insignia), contarlo en «Qué trae» y dejar cómo apagarlo. El Worker lo pega el usuario en Cloudflare. Hasta que todas tengan esa versión, las viejas no se ven.

**Plan grande pedido por el usuario el 2/1/2027 (35 puntos):** se le propuso repartirlo en 3.3 (base liviana), 3.4 (qué cambió y cómo volver), 3.5 (diagnóstico), 3.6 (IA y perfiles) y 3.7 (reparar y respaldar). El usuario lo quiso en una sola actualización, la 3.3.0: la lista vigente es `PLAN-3.3.0.md`, en la rama `claude/3.3.0`.

**3.3.0 (2/1/2027, pedido del usuario): la actualización grande.** Falta verla en uso real:
- [ ] **Sin publicar todavía.** Falta, en orden: probar de verdad Ollama con un modelo liviano (el código ya está; detalle en `TRASPASO.md`; espera el sí del usuario para bajar unos 7,3 GB), PR nuevo a `main`, mover la etiqueta `v3.3.0`, firmar, publicar, web y contar las PC.
- [x] Sacar la IA propia que traía la app (pedido del usuario): hecho, con sus pruebas.
- [x] Con permiso de administrador: reparar Windows (disco y archivos), microcortes de audio y quién impide la suspensión. Todo bien en la PC del usuario.
- [ ] «Windows anterior» con los permisos nuevos (`AppRules.Own`).
- [ ] La cola de ComfyUI con imágenes de verdad, y el asistente con un modelo de Ollama (en la PC del usuario no está instalado).
- [ ] Una partida con tirones, y los perfiles mientras se graba, se llama o se renderiza.
- [ ] «Preparar para formatear»: el regreso en un Windows recién instalado.
- [ ] Un navegador con extensiones, varios perfiles y Firefox, cerrados y vueltos a abrir por la limpieza.

**3.2.1 (2/1/2027, pedido del usuario): «Entendido» y métricas con motor propio.** Publicada el 2/1/2027, 6:35. Falta verlo en uso real:
- [ ] Las métricas en Resident Evil 4 (pantalla completa exclusiva), desde la primera partida y en ventana sin bordes.
- [ ] Los FPS de la app contra los de otro contador, en el mismo juego.

**3.2.0 (2/1/2027, pedido del usuario): escalonado que decide solo, limpieza que se retoma y consejos.** Detalle en `TRASPASO.md`. Falta verlo en uso real:
- [ ] «Escalonar solo» activado durante cuatro encendidos: a quiénes pasa, y si se corrige cuando no sirve.
- [ ] Una limpieza automática cortada por un juego, y que siga después.
- [ ] El primer consejo en Inicio.

**3.1.0 (1/1/2027, pedido del usuario): cuatro funciones nuevas.** Qué hace cada una y qué se midió: `TRASPASO.md`. Falta verlas en uso real:
- [ ] Un arranque de Windows con programas en «Se abren después».
- [ ] Un límite de subida puesto desde la app, mientras algo sube.
- [ ] Hacer una copia de controladores con permiso, y reponerla.
- [ ] Idea sin elegir: «¿Por qué no se duerme la PC?».

**¿El modo juego da FPS? (1/1/2027, pedido del usuario).** En su PC no hay ningún `fps.json`: nunca se midió con un juego real. Prueba propia con carga simulada, solo procesador, en escritorio oculto (Ryzen 5 5600X): con poco fondo no cambia (173 y 172 FPS); con fondo medio, +17 %; con 12 hilos de fondo a pleno, de 37 a 1405. Con cuadros muy cortos (más de 1500 FPS) y poco fondo, el promedio bajó 7 %. No se probó nada de la placa de video, el vaciado de memoria ni los servicios. Falta:
- Medir con un juego real, y ver ahí que la medición completa termine bien. En las pruebas automáticas no se corre: necesita un juego adelante.

Corregido en la 3.0.2, aprobado por el usuario: ver `TRASPASO.md`.

**Revisión de errores del código nuevo (1/1/2027, pedido del usuario): 3.0.1**, publicada el 1/1/2027 a las 18:00 (PR 94), con la página web al día. Lo corregido está en la sección 3.0.1 de `TRASPASO.md`.

- [ ] Queda por leer línea por línea lo que no entró en la revisión: `Ajustes.cs` (salvo la lista de valores), `Disco.cs`, `Aplicaciones.cs`, `Sugerencias.cs`, `Rendimiento.cs` y el resto de `Ventana*.cs`. Sus suites pasan.

**Dónde está todo:** rama `claude/ventana-csharp`, PR 88 en borrador. Copia de trabajo `D:\Clean App\.claude\worktrees\strange-bassi-d83c71`. La carpeta `.codex/` es ajena: no se toca ni se sube.

**Listo y probado:** Inicio, Limpieza, Sugerencias, Aplicaciones, Disco, Cuarentena, Arranque e Historial. Disco: 123 comprobaciones bien y los mismos resultados que el motor en 5 discos, 4 unidades y 237 rutas; 59 MB con las ocho páginas.

**Etapa 4b, lista y probada (31/12, más tarde): `Fondo.cs`.** Limpieza cierra y vuelve a abrir programas, limpia lo de Windows con permiso y tiene «Limpieza a fondo»; Inicio limpia de verdad y muestra «¿Qué limpiaría?»; F5 anda. En la PC del usuario dio lo mismo que el motor en todo: 5 discos, 264 líneas de comandos, 960 casos de cachés que se vuelven a llenar y 673 de «¿toca limpiar?». Pruebas: `Pruebas/Fondo.Tests.ps1` (20).

**Etapa 4d, lista y probada (31/12): `VentanaPares.cs` y lo nuevo de `Sugerencias.cs`.** Restos de programas que ya no están, fotos parecidas, videos repetidos, comparar lado a lado y ofrecer que una categoría se maneje sola. En la PC del usuario dio lo mismo que el motor: 44 programas que ya no están, 2 restos, 117 fotos (5 parecidas) y 4 videos (ninguno repetido). Pruebas: `Pruebas/Pares.Tests.ps1` (57). De paso se arregló que la lista perdía las tildes al cambiar el tamaño de la letra; le pasaba también a la versión publicada.

**Etapa 2b, lista y probada (31/12): `VentanaBuscar.cs` y el inglés.** Buscador (Ctrl+K y la lupa) con las 37 acciones de la versión completa, Ctrl+1 a 9 y Ctrl+Tab, «Compartir» con los mismos números que el motor, y las ocho páginas en inglés. Las acciones de páginas que todavía no pasaron avisan que están en la versión completa: al hacer cada etapa, hay que ponerles su función en la tabla de `SearchIndex`. Del menú solo falta el número de Diagnóstico (etapa 6). Memoria en inglés: 59 MB con todo abierto. Pruebas: `Pruebas/Buscar.Tests.ps1` (37).

**Etapa 6 y Juegos, listas (31/12): Optimizar, Diagnóstico y Juegos en C#** (`Ajustes.cs`, `Procesos.cs`, `Analisis.cs`, `Revision.cs`, `Juegos.cs` y sus `Ventana…`). Pruebas: `Ajustes` 35, `Procesos` 59, `Revision` 24 y `Juegos` 21, todas bien. De paso se arregló «Agrupar los servicios de Windows», que fallaba siempre.

**Herramientas, lista y probada (31/12): `Utiles.cs` y `VentanaHerramientas.cs`.** Las 14 herramientas, sus diálogos, las tareas programadas y la copia de partidas al terminar de jugar. Lo que anota la ventana nueva lo lee el motor, y al revés. Pruebas: `Pruebas/VentanaHerramientas.Tests.ps1` (29). Se abrieron con datos los diálogos de Optimizar, Diagnóstico y Herramientas, y se marcaron en `PARIDAD.md`. La copia de partidas «una vez por día» falta llamarla desde la bandeja: `AutoSaves()`.

**Asistente, listo y probado (31/12): `Asistente.cs` y `VentanaAsistente.cs`.** Charla, «Qué ve», permiso, planes, botón «Gemini» en nueve páginas y las revisiones solas en Optimizar, Arranque, Juegos y al terminar una partida. Pruebas: `Pruebas/VentanaAsistente.Tests.ps1` (35), letra por letra contra el motor y con el servidor de mentira. Sin probar: una pregunta al servidor real y una partida real. Sigue la bandeja.

**Ajustes, lista y probada salvo lo que depende de la bandeja, el Asistente y las actualizaciones (31/12): `Preferencias.cs` y `VentanaAjustes.cs`.** Pruebas: `Pruebas/VentanaAjustes.Tests.ps1` (11), comparadas con el motor. En `PARIDAD.md` quedan sin marcar el atajo global, la bandeja, abrirme como administrador, Gemini solo, el clic derecho, buscar versiones, volver a la anterior y los dos botones que abren el registro y la carpeta.

**Rendimiento, lista y probada (31/12): `Rendimiento.cs` y `VentanaRendimiento.cs`.** Medición en vivo de las seis piezas, ventiladores, guía para conectarlos, velocidades, lector de la placa madre, refrigeración líquida y «Límite por programa». Mide solo con la página a la vista. Las órdenes a los ventiladores dieron lo mismo que el motor en 960 combinaciones, y los textos de la refrigeración, en 180. Pruebas: `Pruebas/VentanaRendimiento.Tests.ps1` (7). Lo de los botones de Gemini va con el Asistente y «Prueba de velocidad», con Herramientas.

**Sin probar de verdad**, porque borra o pide permiso: una partida real con el modo juego, medir FPS, subir los Hz, cambiar de verdad la velocidad de un ventilador, instalar el lector, limpiar lo de Windows (descargas, controladores, componentes) y «Limpiar lo marcado» de la limpieza a fondo sobre el disco real.

**Próximos pasos, en orden:**
- [x] Bandeja, relevo con el guardián, actualizaciones y registro de versiones en C#. El programa compilado ya no carga PowerShell; solo lo usa el reemplazo del archivo al actualizarse.
- [x] Ensayo del salto 2.36.12 a 3.0.0 con copias aisladas, con ventana y desde la bandeja, y de la 3.0.0 buscando, bajando, comprobando la firma e instalando sola.
- [x] Servidor nuevo en la otra cuenta de Cloudflare (31/12): Worker `clean-ia-app` y base `clean-ia-app-uso`, sin registros. `GET /v1/versiones` ya responde.
- [x] Clave de Gemini puesta por el usuario en el Worker nuevo (31/12) y probada con dos preguntas de ejemplo.
- [ ] Antes de publicar: vaciar la tabla `versiones` de la base nueva. Tiene una fila de una prueba de GitHub; desde ahora las pruebas no cuentan (`CI=true`).
- [x] «Qué ve» en inglés (31/12): entra en la 3.0.0. A Gemini el resumen le llega siempre en español; `Assistant.Shown` traduce solo lo que se muestra.
- [x] Hecho el 31/12, a las 16:37: rehacer las seis capturas de la página web (rendimiento, optimizar, juegos, diagnóstico, limpieza y herramientas; muestran 2.33.1 y 2.34.0) con datos de ejemplo, nunca reales, a 1457 × 903.
- [ ] No borrar el Worker de la cuenta anterior mientras queden PC con la 2.36.12 o antes.
- [x] 3.0.0 publicada y firmada (31/12), con la página web al día. La PC del usuario pasó sola de la 2.36.12 a la 3.0.0 a las 16:37, nueve minutos después.
- [ ] Mirar `/v1/versiones` en los próximos días. La fila de la prueba de GitHub ya se borró (31/12): el número es el real.
- [ ] Cuando no queden PC en la 2.36.12 o antes: borrar el Worker de la cuenta vieja y sacar los `.ps1` que el programa ya no usa.
- [ ] Después: sacar la ventana y el motor en PowerShell del repositorio. Hoy no van en el programa, pero las pruebas comparan contra ellos y el Release usa `Motor.ps1`.

**Contarle al usuario en el cierre** qué sirvió del análisis externo que pegó: se corrigió el análisis completo repetido (2.36.13); el agente en C#, liberar la interfaz al cerrar, las señales en lugar del reloj y la pausa al jugar ya estaban; se descartaron los 3-8 MB en la bandeja (.NET solo ya ocupa más) y el modo de eficiencia (ganancia sin comprobar).

## 1. Publicación

- [ ] **2.36.13** (rama `claude/analisis-una-vez`): el análisis de fondo, una vez por día como mucho. No sale suelta: el usuario pidió una sola actualización grande con el motor nuevo (31/12). Ya está unida a `claude/ventana-csharp`.
- [x] **2.36.12** (rama `claude/actualizar-sin-cupo`): actualizarse aunque GitHub no dé más consultas. Publicada y firmada el 31/12 (PR 89), con la web al día.
- [ ] Averiguar qué programa de la PC gasta las 60 consultas por hora de GitHub.

**Pasar la ventana y el motor a C#** (pedido del 31/12; rama `claude/ventana-csharp`). Cada etapa se compara con la de siempre antes de reemplazarla, y la app actual sigue entera hasta el final:

- [x] 1. Marco y Historial, solo lectura: 33 MB contra 214.
- [x] 2. Guardar ajustes con el turno compartido, letra al cambiar el tamaño, número de Cuarentena.
- [x] 2b. Inglés, buscador, «Compartir», atajos de teclado y números del menú. El de Diagnóstico va con la etapa 6 y el cambio de idioma desde Ajustes, con la 8.
- [x] 3. Cuarentena: 38 MB con las dos páginas. Desde la etapa 5 restaura también el registro, los datos de la Store y lo que pide permiso.
- [x] 3b. Inicio: 42 MB con las tres páginas. Quedan en «—» lo listo para limpiar, las sugerencias y la nota de la PC, hasta pasar Limpieza y Diagnóstico.
- [x] 4. Limpieza: mismo catálogo y mismos tamaños que el motor; 43 MB con las cuatro páginas y el análisis hecho.
- [x] 4b. Lo de Windows (pide permiso), cerrar un programa para limpiarlo, «Limpieza a fondo», «¿Qué limpiaría?» y la limpieza automática. Falta que la bandeja la llame sola: va con la etapa 8.
- [x] 4c. Sugerencias: mismas reglas, puntajes y aprendizaje que el motor; 0,6 s contra 1,8 con el disco ya leído.
- [x] 4d. Restos de programas desinstalados, fotos parecidas, videos repetidos, comparar dos archivos lado a lado y ofrecer volver automática una categoría. De Sugerencias queda solo el botón de Gemini, que va con el Asistente (etapa 8).
- [x] 5a. Aplicaciones y Arranque, con desinstalar, forzar, restos, winget y volver a instalar: 55 MB con las siete páginas. En la PC del usuario, las 104 aplicaciones, los 14 del arranque y los restos de 11 programas dan lo mismo que el motor.
- [x] 5b. Disco: lista, mapa, papelera, salud, optimizar discos, archivos grandes, espacio de Windows, WSL y Docker, llevar a otra unidad y «¿Qué es esto?». 59 MB con las ocho páginas.
- [x] 6. Optimizar y Diagnóstico.
- [x] 7. Juegos, Rendimiento y Herramientas.
- [x] 8. Ajustes y Asistente, y las tareas de la bandeja que hoy abren la app completa.
- [x] 9. Reemplazar la ventana de siempre y sacar PowerShell del programa (3.0.0).

La **2.36.11** se publicó el 31/12 (PR 87) y trae: si una actualización choca con el programa ocupado, el guardián reintenta en una hora y no en seis.

La **2.36.10** (PR 86, rama `claude/motor-csharp-8`) está en marcha: los accesos directos del menú Inicio se recuerdan entre análisis. Falta pasar las pruebas en GitHub y publicar.

La **2.36.9** (PR 85, fusionada el 31/12; falta firmar el Release) trae: el análisis del optimizador tarda menos. Cómo está hecha y lo medido: TRASPASO, «2.36.9».

- [x] Discos leídos una sola vez, placa NVIDIA sin consultas de más y ajustes revisados durante la muestra del procesador: de 0,83 a 0,62 s, con el mismo resultado.
- [x] Si Windows tiene ocupado el programa al actualizar, espera y reintenta en lugar de dejarlo para dentro de tres días. Pasó en la PC del usuario con la 2.36.8.
- [ ] Pasar las pruebas en GitHub y publicar.
- [ ] Ver que la PC del usuario se actualice a la 2.36.9: la 2.36.8 no entró.

La **2.36.8** (31/12, PR 84) está publicada y firmada, y la página web la ofrece: comprobada en vivo a la 01:15. Gasta menos procesador al abrir. Cómo está hecha y lo medido: TRASPASO, «2.36.8».

- [x] El cartel de carga copia el logo ya armado en lugar de ajustarlo en cada cuadro: 63 cuadros comparados, iguales a la vista.
- [x] Catálogo de cachés: las barreras de seguridad revisan la lista entera en una llamada, de 0,59 a 0,47 s con el mismo resultado.
- [x] Pasar las pruebas en GitHub y publicar.
- [ ] Armado de Inicio y Optimizar en C#: suman 0,6 s, se recupera solo una parte.

La **2.36.7** (30/12, PR 83) está publicada y firmada, y la página web la ofrece: comprobada en vivo a las 23:44. Acelera el análisis. Cómo está hecha y lo medido: TRASPASO, «2.36.7».

- [x] Nombres, identidad de cada aplicación y programas desaparecidos en C#: 611 comparaciones, iguales.
- [ ] Atajos del menú Inicio (0,14 s) y lista de aplicaciones de Windows (0,18 s): casi todo es espera de Windows.
- [x] Pasar las pruebas en GitHub y publicar.

La **2.36.6** (30/12, PR 82) está publicada y firmada, y la página web la ofrece: comprobada en vivo a las 23:15. Acelera la apertura de la ventana. Cómo está hecha y lo medido: TRASPASO, «2.36.6».

- [x] Ajustes se arma recién al entrar o al usar el buscador: la ventana queda lista 0,4 s antes.
- [x] El reacomodo de sus tarjetas en C#: 997 controles comparados, iguales.
- [x] `Test-SafePath` y `Test-PersonalPath` en C#: 2.135 rutas comparadas con las reglas anteriores.
- [ ] Seguir con el análisis que corre al abrir (3 a 4 s de procesador): aplicaciones, sugerencias y catálogo de cachés.
- [ ] Carga del motor (0,8 a 1,1 s) y armado de Inicio, Optimizar y Juegos.
- [x] Pasar las pruebas en GitHub y publicar.

La **2.36.5** (30/12, PR 81) está publicada y firmada, y la página web la ofrece: comprobada en vivo a las 21:28. Cómo está hecha y lo medido: TRASPASO, «2.36.5».

- [x] Preparar la PC para jugar revisa solo sus nueve ajustes: de 0,95 a 0,19 s, con los mismos resultados.
- [x] La lista de Aplicaciones se arma al entrar a su página.
- [x] Piezas de la ventana en C# (`Maker`), comparadas control por control con la versión anterior: iguales.
- [x] El MSI comprueba Windows, .NET y PowerShell antes de instalar; probado sin instalar, con una PC al día y con cada cosa faltante.
- [x] Las capturas ya no se cortan en Juegos con tema oscuro.
- [x] Con la letra más grande no se corta ningún botón: Gemini en Optimizar, «Preguntar» y la barra del disco.
- [x] Pasar las pruebas en GitHub, firmar, publicar y ver la página web en vivo.

La **2.36.4** (30/12, PR 80) está publicada y firmada. Acelera el optimizador, suma tres limpiezas y pinta la ventana en C#, a pedido del usuario. Cómo está hecha y lo medido: TRASPASO, «2.36.4».

- [x] Comparar plan, puntaje, tareas, programas de arranque y colores con la versión anterior: iguales.
- [x] Pasar las pruebas en GitHub, firmar y publicar.
- [x] Ver la 2.36.4 en la página web: comprobada en vivo a las 20:29 del 30/12. Un incidente de GitHub la tuvo más de tres horas en cola.
- [x] Ver que la PC del usuario se actualice sola: a las 17:17, con el guardián solo y 35 MB.
- [x] Comprobar lo de Brave: su `chrome.7z` no es un resto, lo usa para actualizarse. Ya no se limpia solo; se ofrece aparte y sin marcar.
- [ ] Limpiar de verdad los sombreadores de `LocalLow\NVIDIA` (175 MB medidos).
- [ ] Si el usuario borra el paquete de Brave (549 MB), ver que la próxima actualización entre bien: su código no muestra el reintento, que lo decide el servidor.

La **2.36.3** (30/12, PR 79) está publicada y firmada; la página web no llegó a ofrecerla. Pasa a C# la primera parte del motor. Cómo está hecha y lo medido: TRASPASO, «2.36.3».

- [x] Comparar los resultados con el motor anterior en la PC del usuario: iguales, salvo programas abiertos que antes no se veían.
- [x] Ver en la PC del usuario que, después de actualizarse sola, quede solo el guardián: visto el 30/12 a las 16:31, con 33 MB.
- [ ] Ver que el aviso de la versión aparezca al volver a usar la PC.
- [x] Publicarla, firmarla y actualizar la página web.

La **2.36.2** (30/12, PR 78) está publicada y firmada, la PC del usuario se actualizó sola a las 06:57 y la página web ya la ofrece. Baja lo que gasta la propia app, a pedido del usuario. Cómo está hecha y lo medido: TRASPASO, «2.36.2».

- [x] Medir la versión anterior y la nueva con copias aisladas: pico de 419 a 297 MB y procesador de 47 a 33 s en el mismo recorrido.
- [x] Reproducir el relevo trabado por la revisión de Gemini y comprobar el arreglo.
- [ ] Ver en la PC del usuario que el guardián quede solo a los cinco minutos de cerrar la ventana, después de entrar a Optimizar.
- [x] Decisión del usuario: pasar el motor de PowerShell a C# por etapas. Aprobado el 30/12.

La **2.36.1** (30/12, PR 76) está publicada y firmada, la PC del usuario se actualizó sola a las 04:50 y la página web ya la ofrece. Muestra la comparación de FPS en el historial por juego, dice por qué no salió y deja de contar a los programas de capturas como juegos. Cómo está hecha: TRASPASO, «2.36.1».

- [ ] Ver «FPS antes y después» con un juego de verdad en la PC del usuario: unos seis minutos con el modo juego activado y sin cambiar de ventana. Al 30/12/2026 no había ninguna medición ni intento guardado (`fps.json` no existía).

La **2.36.0** (30/12, PR 74) está publicada y firmada, la PC del usuario se actualizó sola a las 03:04 y la página web ya la ofrece. Suma el informe de la semana, a pedido del usuario. Cómo está hecha: TRASPASO, «2.36.0».

- [ ] Ver el informe con datos de verdad en la PC del usuario. La comparación con la semana anterior aparece cuando las dos tengan tres días medidos.
- [ ] Que llegue el aviso semanal y que al tocarlo se abra el informe.

La **2.35.0** (29/12, PR 72) está publicada y firmada, la PC del usuario se actualizó sola a las 23:27 y la página web ya la ofrece. Completa el perfil por juego, hace que el optimizador decida según la PC y mejora la limpieza automática, a pedido del usuario. Cómo está hecha: TRASPASO, «2.35.0».

- [ ] Armar un perfil para un juego de verdad y ver ventiladores, métricas y Hz al abrirlo y al salir. Cambiar los Hz se probó solo con datos armados.
- [ ] Ver con el emulador trabajando de fondo si la tarjeta dice «te cede el paso» y si la PC se siente más suelta.
- [ ] Mirar en `limpiador.json` si `Pendientes` se vacía después de cerrar el navegador.
- [ ] Probar «Agrupar los servicios de Windows» en una PC con 8 GB o menos: en la del usuario no se ofrece.
- [ ] Medir la app en una PC con pocos recursos de verdad.

La **2.34.0** (29/12, PR 69) está publicada y firmada, la PC del usuario se actualizó sola a las 16:14 y la página web ya la ofrece. Aligera la app en la bandeja (24 MB en lugar de 203), mide qué programas se usan, suma «Cerrar lo que no uso» y «Aligerar la PC ahora», y le da más lugar a la lista de Optimizar, a pedido del usuario. Cómo está hecha: TRASPASO, «2.34.0».

- [ ] Ver en la PC del usuario el texto de la refrigeración («Ventilador 2 gira a … rpm») y el reloj con segundos durante una partida.
- [ ] Que el usuario active «Cerrar lo que no uso» y ver qué cierra: necesita siete días de uso medido, así que empieza cerca del 1/1/2027.
- [ ] Abrir un juego de verdad con el guardián en la bandeja y ver que el modo juego se active.
- [x] Que el tiempo de arranque quede anotado al reiniciar: el 30/12 a las 15:11, 35 s y 15 programas.
- [ ] Ver que después de reiniciar arranque el guardián solo.

La **2.33.1** (29/12, PR 65) está publicada y firmada, y la PC del usuario se actualizó sola a las 07:43. La página web ya la ofrece. A pedido del usuario, ofrece la versión nueva también a quien apagó «Actualizarme sola». Cómo está hecha: TRASPASO, «2.33.1».

- [ ] Ver el globo desde la bandeja con el ajuste apagado cuando salga la versión siguiente: el que avisa es el programa ya instalado, así que se nota recién después de la 2.33.1.

La **2.33.0** (29/12, PR 61) está publicada y firmada, y la PC del usuario se actualizó sola a las 06:43. Mejora a fondo la limpieza de todos los discos, el modo juego y el optimizador, y suma el optimizador de discos SSD y rígidos, a pedido del usuario. Cómo está hecha: TRASPASO, «2.33.0».

- [ ] Que el usuario active Resizable BAR en el BIOS («Above 4G Decoding» y «Re-Size BAR») y ver que la app lo confirme: detectarlo encendido se probó solo con datos armados.
- [ ] Abrir un juego con el programa de imágenes con IA abierto y ver el cartel sobre el juego.
- [ ] Usar «Limpieza a fondo» de verdad: el 29/12 encontró unos 12,5 GB en C (11,2 GB son compilaciones de Go), pero solo se leyó, no se borró nada.
- [ ] Quitar controladores viejos de verdad: en la PC del usuario hay 1,4 MB. Solo se probó encontrarlos.
- [ ] Desfragmentar un disco rígido de verdad con «Optimizar discos» y ver el antes y el después: los del usuario están al día.
- [ ] Ver el modo de energía en una portátil o en una PC con un solo plan.
- [ ] Mirar en unas semanas si `limpiador.json` encontró cachés que se llenan enseguida, y si dejarlas tiene sentido.
- [x] Superposición de NVIDIA apagada en la PC del usuario el 29/12, desde NVIDIA App. Copia de lo anterior: `%USERPROFILE%\.clean-ia-app\nvidia-superposicion-antes.reg`.

La **2.30.0** (25/12, PR 54) está publicada y firmada. Suma los ventiladores reales, el estado de la refrigeración, una animación por pieza y el tutorial para conectar los del gabinete, a pedido del usuario. Cómo está hecha: TRASPASO, «2.30.0».

La **2.32.0** (29/12, PR 59) está publicada y firmada, y la PC del usuario se actualizó sola a las 04:36. Adapta la interfaz a la ventana y a la pantalla, revisa la carga cada dos minutos, muestra los procesos con su ícono y corrige los juegos que van mal, a pedido del usuario. Cómo está hecha: TRASPASO, «2.32.0».

- [x] Jugar una partida de verdad: ver que cuenta los FPS sola, que la comparación automática termina y que los tres servicios vuelven al salir. _Probado por el usuario (29/12)._
- [x] Ver con un juego lento qué corrige y si en la partida siguiente cambia algo. _Probado por el usuario (29/12)._
- [ ] Mirar a los tres días si `carga.json` encontró programas que cargan siempre, y si el límite que propone tiene sentido. El 30/12 llevaba dos días: todavía no propone nada, y a los programas de IA los deja trabajar.
- [x] Ver «Programas abiertos» con ventanas de verdad: probado con datos armados. _Probado por el usuario (29/12)._
- [x] Menú lateral renovado, más estilo, letra a elección y tamaño que se adapta a la ventana y a la pantalla.
- [x] Cambiar la resolución de Windows con la app abierta: el aviso está conectado, falta verlo en una pantalla de verdad. _Probado por el usuario (29/12)._

La **2.31.0** (25/12, PR 57) está publicada y firmada, y la PC del usuario se actualizó sola a las 23:37. Revisado el 29/12: sin errores anotados. El servicio de ventiladores está detenido porque no hay ninguna velocidad elegida: es lo esperado.

- [x] **2.31.0:** velocidad de los ventiladores, todos a la vez o uno por uno. Publicada el 25/12.
- [x] Reiniciar la PC con una velocidad elegida y ver que se aplica sola. Se probó cerrando y abriendo el servicio, no con un reinicio. _Probado por el usuario (29/12)._
- [x] Probar «Rápida solo al jugar» en una partida, y suspender la PC con una velocidad fija. _Probado por el usuario (29/12)._
- [x] Ver el lector con juegos que traen antitrampas: no se probó si alguno rechaza PawnIO. _Probado por el usuario (29/12)._
- [x] Ver la fila del lector en la ventana del instalador: compila, falta mirarla. _Probado por el usuario (29/12)._
- [ ] Probar los ventiladores en otra placa madre, con placa AMD o Intel y en una portátil.
- [ ] Conectar un ventilador nuevo y ver que aparece solo.

La **2.29.0** (25/12, PR 53) está publicada y firmada. Avisa por Windows cuando la app empieza a actualizarse y cuando termina, a pedido del usuario. El aviso del comienzo lo da la versión que se va: se ve recién al pasar de la 2.29.0 a la siguiente.

- [x] Ver los dos avisos en pantalla. Al pasar a la 2.30.0 Windows los recibió bien (20:43 del 25/12), pero el usuario no estaba frente a la PC. Por eso la **2.30.1** hace esperar el del final. _Probado por el usuario (29/12)._

La **2.28.0** (25/12, PR 51) está publicada y firmada. Mejora la lectura de las métricas sobre el juego, les agrega la hora y suma la página Rendimiento, con animaciones y una turbina hecha en Blender, a pedido del usuario. Cómo está hecha: TRASPASO, «2.28.0».

- [ ] Ver la página en una PC con placa AMD o Intel y en una portátil: probada solo con NVIDIA.
- [x] Mirarla durante un juego de verdad, en otro monitor. _Probado por el usuario (29/12)._
- [x] Ver las métricas nuevas, con la hora, sobre un juego de verdad: probadas en un escritorio oculto y sobre imágenes. _Probado por el usuario (29/12)._

La **2.27.0** (24/12, PR 50) está publicada y firmada, y la PC del usuario se actualizó sola a las 05:24. Suma frenos ocultos, Gemini en Arranque y la sincronización con el Administrador de tareas, a pedido del usuario. Cómo está hecha: TRASPASO, «2.27.0».

- [x] Encender y apagar algo en el Administrador de tareas de verdad con Arranque a la vista: probado escribiendo la misma marca en el registro. _Probado por el usuario (29/12)._
- [ ] Arreglar en una PC que los tenga: memoria virtual apagada, red limitada y tope del procesador. Acá están bien, y los que piden permiso solo se comprobaron sin escribir.
- [ ] Ver «Frenos ocultos» en una PC con la memoria sin XMP o un monitor por debajo de su máximo: probado con datos armados.
- [ ] El servidor de Gemini a veces tarda más de 55 s (4 de 6 intentos del 24/12). La app espera hasta 90 s de fondo; mirar si se repite.

La **2.26.0** (24/12, PR 49) está publicada y firmada, y la PC del usuario se actualizó sola a las 04:28, sin errores anotados. Hace más efectivo el modo juego. Cómo está hecha y lo medido: TRASPASO, «2.26.0».

- [x] Medir con un juego de verdad («FPS antes y después»), incluido uno con antitrampas: sobre todo la prioridad de la placa de video, que no se pudo medir con el juego simulado, y un video en otro monitor mientras se juega. _Probado por el usuario (29/12)._
- [x] Ver la memoria que se libera durante una partida con la PC casi llena: probado con un proceso chico. _Probado por el usuario (29/12)._
- [ ] Probar los núcleos aparte en un procesador con núcleos de bajo consumo: probado con datos armados.

La **2.25.0** (24/12) cuida mejor los datos cuando un archivo está ocupado y abre la ventana donde quedó. Cómo está hecha: TRASPASO, «2.25.0».

- [x] Ver en la PC del usuario que la ventana vuelva a su lugar, también con dos monitores: probado con pantallas simuladas. _Probado por el usuario (29/12)._

La **2.24.0** (24/12) suma «Quitar juego» en la página Juegos y más animaciones, a pedido del usuario. Cómo está hecha: TRASPASO, «2.24.0».

La **2.23.0** (24/12) suma la página Herramientas con las doce funciones que pidió el usuario el 24/12. Cómo está hecha: TRASPASO, «2.23.0». La opción de Defender queda como está, por pedido del usuario: no volver a proponerla.

- [x] Ver con juegos de verdad el historial, el aviso de que uno anda peor y las partidas que encuentra: probado con carpetas y datos armados. _Probado por el usuario (29/12)._
- [x] Copiar y recuperar una partida con un disco externo real. _Probado por el usuario (29/12)._
- [x] Mover un juego entre dos discos y abrirlo desde su tienda. _Probado por el usuario (29/12)._
- [x] Quitar el acceso a la cámara a una app de verdad: la escritura se probó en una clave propia del registro. _Probado por el usuario (29/12)._
- [x] Apagar y suspender de verdad desde una tarea: se probó todo menos la orden final. _Probado por el usuario (29/12)._
- [x] Borrado seguro en un disco rígido real. _Probado por el usuario (29/12)._

La **2.16.0** (21/12, PR 34) está publicada y firmada. Suma la app y el instalador en inglés, el aviso después de una actualización de Windows, las métricas en pantalla, «¿Mi PC corre este juego?», el ping por región, los programas que se tragan la memoria, «¿Qué me conviene mejorar?», quitar apps de Windows, el resultado para compartir y el desplazamiento suave de Ajustes. Cómo está hecha: TRASPASO, «2.16.0».

- [x] Ver las métricas sobre un juego de verdad, con sus FPS (el usuario tiene que aceptar el permiso de Windows) y las tres teclas. _Probado por el usuario (29/12)._
- [ ] Probar las métricas en una PC con placa AMD o Intel. Acá se probó con NVIDIA; el camino de Windows se comprobó con esa misma placa.
- [x] Probar la temperatura del procesador con Core Temp. Con MSI Afterburner anda; con Core Temp solo se probó con datos simulados. _Probado por el usuario (29/12)._
- [x] Quitar y recuperar una app de Windows de verdad: se probó simulado, y en la PC del usuario no se quitó nada. _Probado por el usuario (29/12)._
- [ ] Ver el aviso después de una actualización real de Windows, y uno de memoria que crece durante horas: probados con datos armados.
- [ ] Que alguien que hable inglés de nacimiento lea la app: los textos los tradujo Claude.
- [x] Preguntarle a Gemini con la app en inglés: el pedido de contestar en inglés no se probó con el servidor real. _Probado por el usuario (29/12)._
- [ ] El MSI sigue en español; el instalador recomendado (Inno Setup) está en los dos idiomas.
- [ ] La página web y el README principal siguen en español.
- [x] Revisión antes de publicar (21/12): suite completa con Pester 5 (636 pasan; fallan las 6 de siempre, las que necesitan permisos o archivos en uso), capturas en los dos idiomas sin textos de la app en español (solo quedan datos del usuario: registro, nombres de programas y archivos) y las herramientas probadas con la PC real y los datos en una carpeta temporal: hardware, «¿Qué me conviene mejorar?», Steam con Counter-Strike 2, ping por región, apps de Windows (solo leer), sensores de NVIDIA y Diagnóstico.
- [x] Arreglado en esa revisión: si la copia que cuenta los FPS no arrancaba, la tarjeta de Juegos lo daba por bueno para siempre; con la configuración abierta durante una partida, los FPS quedaban en 0; y un error en los renglones nuevos de Diagnóstico tiraba abajo toda la revisión.
- [x] **2.17.0, por ver en la PC del usuario:** que se actualice sola, que el cartel de carga se cierre, los íconos de Aplicaciones y cuánta memoria usa después de una hora en la bandeja (la 2.16.0 usaba 218 MB privados y 122 MB en uso). _Probado por el usuario (29/12)._
- [x] **2.17.0, sin probar de verdad:** crear un punto de restauración (pide permiso), copiar a un disco externo real, un programa instalado con la vigilancia encendida, elegir placa en una PC con dos, y que el instalador baje .NET o instale los códecs en una PC que no los tenga. _Probado por el usuario (29/12)._ Queda ver, en otros equipos, la elección de placa con dos y el instalador en una PC sin .NET ni códecs.
- [x] El MSI comprueba los requisitos, como el instalador `.exe`: 2.36.5.
- [x] Bajar más la memoria en la bandeja: 2.17.1, con el relevo (de 255 a 123 MB). Destruir la ventana, que era la idea, no devolvía nada.
- [x] Revisión de errores de la 2.17 (23/12): copia de carpetas con el disco desconectado, videos sin leer, vigilancia durante el relevo, cartel de versión nueva cortado y globitos en español en la app en inglés. Va en la 2.17.2.
- [x] Probar la copia de carpetas con un disco externo real, desconectándolo antes de abrir el diálogo. _Probado por el usuario (29/12)._
- [x] Ver en la PC del usuario que el relevo corra solo: a los 10 minutos de cerrar la ventana, unos 125 MB privados. _Probado por el usuario (29/12)._
- [x] La PC del usuario se actualizó a la 2.17.0 y a la 2.17.1 (23/12).
- [ ] Prueba que falla a veces: «frena el de fondo, no toca el juego…» (`Optimizar.Tests.ps1`, procesos de verdad) dio el juego en `BelowNormal` 3 veces en unas 40 corridas del 21/12, todas en el mismo rato; antes y después pasó 25 seguidas, también con el código de `main`. Ningún cambio de la 2.16 toca prioridades: parece algo de afuera (otro programa o Windows) que en ese momento frenaba procesos nuevos. Si vuelve a pasar, anotar la prioridad del juego antes y después de `Start-GameMode`.
- [ ] Capturas en un escritorio aparte (con `CreateDesktop` y `CreateProcess`, guion de la sesión, fuera del repo): abriendo el `.exe` directo, termina al instante con código 0 y sin capturas; pasándolo por `cmd /c "<exe>" --captura …` anda. No se averiguó por qué.

La **2.14.0** suma la página Diagnóstico, el perfil por juego y «Volver todo como estaba». Está publicada y firmada (20/12, PR 30), con Defender sin detecciones en los tres archivos. Cómo está hecha: TRASPASO, «2.14.0: Diagnóstico».

La **2.15.0** (20/12, PR 31) está publicada y firmada, con Defender sin detecciones; la PC del usuario se actualizó sola a las 19:25. Suma una entrada animada en la pantalla de carga (un cometa recorre la estela y dibuja la N, la estrella se enciende y aparece el anillo). Dura 1,5 segundos, no demora la apertura y no se muestra con las animaciones apagadas.

- [x] Ver la entrada animada en la PC del usuario. _Probado por el usuario (29/12)._
- [x] Arreglo de `Pruebas/Diagnostico.Tests.ps1` _(subido a la rama `claude/optimizar` el 20/12; pasa a main con la próxima versión)_: sus pruebas de «Volver todo» escribían en el registro real del usuario, porque no cambiaban `$logFile`. El 20/12 se sacaron los 23 renglones de prueba de su `registro-limpieza.log`; el archivo anterior quedó respaldado fuera del repo. Toda prueba nueva tiene que apuntar a `TestDrive` todas las rutas de `$dataFolder`, no solo las que usa.

**Página web** (20/12): https://nitrosweep.github.io/ . Vive en el repo `nitrosweep/nitrosweep.github.io` (organización gratuita creada por el usuario) y se publica sola al subir a su `main`. Las dos direcciones anteriores solo redirigen: `marcoscd2203.github.io/nitrosweep/` (repo `marcoscd2203/nitrosweep`) y `/clean-ia-app/` (carpeta `sitio/` de este repo). `nitrosweep.com` estaba libre el 20/12; el usuario prefirió la gratuita. El botón baja el instalador de la última versión. El repo tiene ahora descripción, temas y la página como sitio.

- [x] Textos de la página web al día (30/12): sección «Lo último» con lo importante hasta la 2.36.0. En cada versión con funciones importantes, sumarlas ahí.
- [x] Capturas de la página web rehechas con la 2.33.1 y datos de ejemplo (29/12): Rendimiento, Optimizar, Juegos, Diagnóstico, Limpieza y Herramientas. Cómo: TRASPASO, sección de próximos pasos.
- [x] Alta en Google Search Console: `https://nitrosweep.github.io/` verificada por el usuario el 21/12 con la etiqueta HTML de `index.html` (no sacarla).
- [ ] Ver si Google ya muestra la página (`site:nitrosweep.github.io`). El usuario envió `sitemap.xml` y pidió la indexación el 21/12. El mapa figuraba «No se ha podido obtener», sin lectura todavía; el archivo responde bien. Si sigue así después del 4/1/2027, revisarlo.
- [x] Capturas de Inicio, Limpieza y Aplicaciones con datos de ejemplo. _Hechas el 30/12 en una copia aislada con un análisis inventado; las de `--captura` siguen mostrando datos reales y no se pueden usar._
- [x] Medir los FPS de un juego de verdad: necesita que el usuario acepte el permiso de Windows. Lo demás de esa función está probado con datos armados. _Probado por el usuario (29/12)._
- [x] Ver la medición del arranque después de reiniciar la PC con la 2.14.0 instalada. _Probado por el usuario (29/12)._
- [ ] Ver la batería en una notebook: se probó con un informe de ejemplo.

La **2.13.0** cambia el nombre a **NitroSweep PC Optimizer** (elegido por el usuario el 20/12). Está publicada y firmada (20/12, PR 29), con Defender sin detecciones en los tres archivos. La PC del usuario se actualizó sola desde la 2.12.1. Qué cambia y qué no: TRASPASO, «2.13.0: nombre nuevo».

- [ ] Opcional: pegar en Cloudflare el Worker con el nombre nuevo en sus instrucciones. Si no se pega, no se rompe nada.
- [x] Ver el ícono, las animaciones y el menú Inicio en la PC del usuario después de actualizarse: Windows puede mostrar el ícono viejo hasta renovar su caché. _Probado por el usuario (29/12)._
- [x] Rehacer las capturas del README con datos de ejemplo. _Hecho el 30/12: las diez, con el nombre nuevo._
- [ ] Revisar los registros de marcas. Solo se buscó en la web, en GitHub y en los dominios: `nitrosweep.com` y `.app` figuraban sin registrar el 20/12.
- [ ] Para que se encuentre en Google: sitios de descargas. _Descripción, etiquetas y página propia: hechas el 20/12._

La **2.12.1** (20/12, PR 28) está publicada y firmada, con Defender sin detecciones en los tres archivos. El usuario no encontraba los procesos para quitar: ahora se ven en la página Optimizar, y «Quitar procesos» abre la lista directo.
Además, siempre avisa con una notificación de Windows cuando se actualiza.

- [x] Ver la notificación de Windows en una actualización de verdad: en las pruebas el globo está simulado. _Probado por el usuario (29/12)._

La **2.12.0** (20/12, PR 27) está publicada y firmada, con Defender sin detecciones en los tres archivos. Arregla un error que el usuario vio en otra PC: una ruta de más de 260 letras en las
descargas de Windows Update cortaba todo el análisis. Suma la vista fácil de Optimizar, elegir qué deshacer y «Quitar procesos».

- [ ] Confirmar en esa otra PC que el análisis termina.
- [x] Probar «Quitar procesos» con un programa real, reiniciar, ver que no vuelve y volver a activarlo. Solo se probó con servicios y tareas simulados; la lista real se miró sin cambiar nada. _Probado por el usuario (29/12)._

La **2.11.0** (20/12, PR 26) está publicada y firmada, con Defender sin detecciones en los tres archivos. Une a Gemini con el resto de la app: arma un plan con códigos que pone la app (limpieza, sugerencias de confianza alta, arranque, ajustes, modo juego y dormir), la persona
lo revisa y confirma una vez. Suma más datos y el botón «Gemini» en siete páginas. El Worker ya atiende `/v2/preguntar` y sigue con `/v1/preguntar` para las 2.10.

- [x] Probado con Gemini real y una PC de ejemplo (20/12): 12 pedidos. Los planes eligieron lo que correspondía, respetó «no toques Spotify», se negó a apagar el antivirus y el UAC, e ignoró una orden escondida en el nombre de un programa. Una respuesta falló por «saturado», del lado de Google.
- [x] Hacer un plan de verdad en la PC del usuario, con sus datos: hasta ahora se probó con datos de ejemplo y con las acciones simuladas. _Probado por el usuario (29/12)._
- [ ] Si «saturado» se repite, sumar en el Worker un segundo intento o un tercer modelo.

La **2.9.0** (19/12) está publicada (PR 22, 424/424 pruebas en GitHub) y firmada. Se instaló sola en la PC del usuario a las 20:45, apenas no hubo nada en pantalla completa; ejecutable igual al firmado y Defender sin detecciones. Trae Optimizar (análisis con puntaje, automático, dormir programas, seguridad y actualizaciones), Juegos, y arreglo de la lista de carpetas llevadas
a otro disco (con dos o más se leían como una sola, y «Traer de vuelta» no las encontraba bien).

La **2.10.1** (19/12, PR 24) está publicada y firmada, con Defender sin detecciones. Arregla el actualizador: la 2.9.0 había fallado al instalar la 2.10.0 con «La app no se cerró a tiempo».
Se instaló sola en la PC del usuario el 20/12 a las 00:12, con el ejecutable igual al firmado.

- [x] Ver que la próxima versión se instale sola: será la primera vez que trabaje la espera nueva. _Probado por el usuario (29/12)._

La **2.10.0** (19/12, PR 23) está publicada y firmada, con Defender sin detecciones en los tres archivos. Suma la página Asistente con Gemini. Se había hecho con Ollama y después con la clave de cada persona;
el usuario pidió un Worker de Cloudflare que tenga la clave, así nadie tiene que poner una. El Worker `clean-ia-app` ya está publicado.

- [x] Clave puesta en el Worker por el usuario y probado con Gemini real (19/12): 11 preguntas con datos de ejemplo, todas bien, entre 2 y 6 segundos. El límite por minuto corta como debe.
- [x] Usarlo en la ventana de verdad con los datos reales de la PC, ahora que la 2.10.1 está instalada. _Probado por el usuario (29/12)._
- [ ] **Condiciones de Google:** piden 18 años y hablan de uso profesional «no de consumo». En Europa, Suiza y Reino Unido solo dejan ofrecerlo con facturación activada: el Worker lo corta hasta poner `CLAVE_PAGA=si`.
- [ ] Mirar el uso después de publicar: si 400 preguntas por día quedan cortas, subir `TOTAL_AL_DIA` en el Worker, siempre que la cuota de Gemini alcance.

La 2.5.1 (17/12) agrega la actualización automática cada 5 minutos y ya está instalada en la PC del usuario.
La 2.5.2 (17/12) no cambia el programa: es para ver al actualizador nuevo trabajar de verdad.

La **2.6.0** (17/12) está publicada (PR 13) e instalada en la PC del usuario, que se actualizó sola. Es la primera
con Releases firmados: Actions crea el Release como borrador y `Codigo fuente\Firmar-Release.ps1 -Version 2.6.0` lo firma y
lo publica (ver TRASPASO, «Publicar una versión»). Las apps hasta la 2.5.2 no miran la firma, así que la 2.6.0 les llega igual.

Pester 5.7.1 se bajó a la carpeta temporal de la sesión para correr la suite acá (no se instaló en el sistema).

La **2.7.0** (17/12) está publicada (PR 15), firmada e instalada en la PC del usuario (la actualizó a mano: no se instalaba sola). Arregla un error de la
2.6.0 por el que «Llevar a otro disco» perdía los enlaces que la carpeta tenía adentro (uniones y enlaces simbólicos, como los de
pnpm o Hugging Face) y daba la copia por buena. En la PC del usuario no se había movido ninguna carpeta.

La **2.8.0** (17/12) está publicada (PR 16, 286/286 pruebas en GitHub) y firmada; la firma la acepta el código de la 2.7.0. Arregla la actualización automática: con la app en la
bandeja e instalada para todos los usuarios, esperaba un permiso que Windows no iba a pedir (en esta PC `ConsentPromptBehaviorAdmin`
es 0) y nunca se instalaba. Suma apertura completa, pantalla de carga e ícono nuevo. Instalada en la PC del usuario el 17/12 a las 21:36: la 2.7.0 bajó el instalador sola a las 20:17
pero no lo instaló hasta que se abrió la ventana (el error que arregla esta versión). Ejecutable igual al firmado.

La **2.8.1** (17/12) no cambia el programa: es para ver a la 2.8.0 instalada actualizarse sola desde la bandeja. **Funcionó:**
publicada a las 21:50, se instaló sola a las 21:51:55 (el registro dice «, sola»), ejecutable igual al firmado.

La **2.8.2** (17/12) está publicada (PR 20, 289/289 pruebas en GitHub), firmada e instalada sola en la PC del usuario (22:31, 1 minuto después del Release): íconos reales para los programas que no traen dibujo propio (Xbox, Visual Studio,
la consola; las siglas quedan solo si no hay nada), búsqueda de la carpeta del programa por su nombre (solo para el ícono, no para
los restos) y Releases con descargas y requisitos (`New-ReleaseBody`; la app corta las notas en `<!-- fin de novedades -->`).
README nuevo con capturas de datos de ejemplo en `documentos/imagenes` (se hacen con una copia aislada: las reales muestran
discos, descargas y programas del usuario y **no van al repo**). Las páginas de la 2.6.0 a la 2.8.1 también se rehicieron con la plantilla (con aviso de que no son la última). Las apps hasta la 2.8.1 no cortan en la marca: en «Qué trae
la versión» de la 2.8.2 ven también el principio de las descargas.

## Ideas para seguir (19/12)

Optimizar y Juegos:

- [x] **Punto de restauración** de Windows antes de aplicar varios cambios que piden permiso.
- [x] **Antes y después** del arranque: 2.18.0. La memoria y el procesador en reposo, 2.20.0.
- [x] **Volver a medir tras una actualización de Windows** y avisar qué ajustes volvió a cambiar.
- [x] **Defender apagado por un rato:** _Descartado el 24/12: el usuario quiere la opción de Defender como está._ La 2.18.0 avisa que sigue apagado.
- [x] **Memoria en la bandeja:** después del primer pase del piloto quedan 180 a 210 MB reservados (6 MB en uso). Lo que falta es un solo bloque de .NET; ver TRASPASO, 2.18.0, con lo que ya se probó. _Hecho en la 2.20.0: primer relevo a los 20 minutos, de 185 a 130 MB en la prueba. Falta verlo en la PC del usuario._
- [ ] **2.20.0, por ver en uso real:** la historia de temperaturas necesita dos meses de juego para comparar; la memoria antes y después, tres arranques de cada lado con esta versión.
- [x] **2.21.0:** ver las animaciones en la PC del usuario; se filmaron en un escritorio invisible. Si hay errores anotados, revisarlos: Diagnóstico → informe. _Probado por el usuario (29/12)._
- [x] **2.20.0:** usar el buscador con teclado y mouse de verdad: se probó en la app andando, pero en un escritorio invisible y con las teclas simuladas. _Probado por el usuario (29/12)._
- [x] **Qué demora el arranque:** Windows ya lo anota en su registro de diagnóstico; mostrar los programas que más lo retrasan.
- [x] **Quitar apps que vienen con Windows**, de una lista segura y reinstalables desde la Store: 2.16.0. Falta quitar una de verdad (sección 1).
- [x] **Modo juego por juego:** elegir la placa de video en portátiles con dos, cerrar los programas que elijas y ver temperatura y cuadros.
- [x] **Programas con pérdida de memoria:** avisar cuando uno crece día tras día sin bajar.

Resto de la aplicación:

- [x] **Controladores:** avisar si falta alguno o falla, con el enlace al fabricante.
- [x] **Explicar pantallazos y cierres:** leer el visor de eventos y contarlo en palabras simples.
- [x] **Informe de la PC** en un archivo, sin datos personales, para pedir ayuda.
- [x] **Copia de seguridad** de carpetas importantes a otro disco, con aviso si hace mucho que no se hace.
- [x] **Qué programa usa internet** y cuánto.
- [x] **Buscar archivos grandes** en todas las unidades a la vez.
- [x] **Varias PC:** exportar los ajustes de Optimizar y aplicarlos en otra.

## 2. Pruebas de uso real

Lo nuevo de la 2.9.0. Las pruebas automáticas aplican y deshacen en una clave del registro de mentira; en la PC del usuario solo se leyó:

- [x] **Aplicar y deshacer ajustes de verdad**, sobre todo los que piden permiso (Mantenimiento automático, servicios, plan de energía). _Probado por el usuario (29/12)._
- [x] **Seguridad:** cambiar el modo de las actualizaciones, apagar y encender Defender, con el permiso real, y seguir la guía de exclusiones. _Probado por el usuario (29/12)._
- [x] **Modo juego** con juegos de verdad, incluido uno con antitrampas. En las pruebas se usan dos procesos de mentira. _Probado por el usuario (29/12)._
- [x] **Dormir lo que no uso:** dejarlo activado unos días y ver que nada quede lento al volver, y que la IA elija bien. _Probado por el usuario (29/12)._
- [x] **Optimizar solo:** dejarlo activado unos días y mirar qué hizo en el registro. _Probado por el usuario (29/12)._
- [x] **Optimizar discos** de verdad (TRIM y desfragmentar) con el permiso de Windows. _Probado por el usuario (29/12)._
- [ ] Windows 10 y portátiles: los ajustes propios de cada uno salen bien en las pruebas, pero no se vieron en una PC así.
- [ ] Captura de Optimizar con datos de ejemplo para el README.
- [x] En la ventana chica, Inicio cortaba el texto «Estoy midiendo cómo cambia tu espacio…» : ahora sigue en un segundo renglón (2.24.0).
- [x] Pruebas (19/12): pasan 315, se saltea 1 y fallan las 6 de siempre con Pester 5. En GitHub todavía no corrieron. Capturas revisadas.

- [x] La 2.5.1 instalada pasó sola a la 2.5.2 (17/12, 01:27, unos 5 minutos después del Release) y quedó abierta.

- [x] Desinstalador con aplicaciones reales: MSI, Store, Steam y las que necesitan permiso de administrador. Está probado de
  punta a punta con una aplicación de mentira por usuario, y el proceso con permisos sin el pedido de Windows.
  El 16/12 el usuario quitó con la 2.4.0 un juego real (los restos, 19 GB, fueron a la cuarentena de E:) y una entrada suelta
  del registro: el registro de la app no muestra errores. Falta probar Restaurar con algo real. _Probado por el usuario (29/12)._
- [x] Cerrar y volver a abrir desde la ventana con apps reales, sobre todo las de la Store (se reabren por otro camino), Firefox,
  Discord y Steam. Probado con programas de mentira y con un Edge de perfil aislado. _Probado por el usuario (29/12)._
- [x] Forzar la desinstalación con un programa real: MSI (su ficha en Windows Installer), Steam, Store, uno con servicio y uno de
  `Archivos de programa` con el permiso de Windows. Probado con el programa de mentira, abierto y con archivos en uso. _Probado por el usuario (29/12)._
- [x] Limpieza profunda: el 17/12 el usuario borró con ella 4,2 GB de descargas viejas de NVIDIA App y 3 GB de temporales, según el
  registro de la app. Después, sus servicios y su panel
  siguen corriendo sin errores en el registro de Windows; falta verla abrir después de reiniciar la PC. _Probado por el usuario (29/12)._
- [x] Limpieza de Windows con el permiso de Windows de verdad: el pedido, detener Windows Update y DISM. Probado sin permisos,
  contra una carpeta de mentira. _Probado por el usuario (29/12)._
- [x] «Abrirme siempre como administrador» con el permiso de Windows de verdad, y que las apps que cierro vuelvan a abrirse sin
  ese permiso. Probado sin permisos, incluida la forma de abrir desde el escritorio. _Probado por el usuario (29/12)._
- [x] «Actualizarme sin pedir permiso» (2.5.1): desde la 2.22.0 GitHub la prueba con el instalador real en cada PR.
- [ ] La misma mudanza en una PC donde Windows muestre la pregunta, diciendo que sí y diciendo que no.
- [x] Interfaz con otras escalas de pantalla (100 % y 150 %): recorrido completo el 30/12, unas 330 imágenes en cada una, con todos los diálogos.
- [x] Comparador de duplicados con videos reales (con fotos se probó entero). _Probado por el usuario (29/12)._
- [x] Arranque: apagar algo de «Todos los usuarios» (pide permiso) y una app de la Store. Lo del usuario está probado en la app. _Probado por el usuario (29/12)._
- [x] Copia de datos de una app real de la Store y su restauración. Está probada con una carpeta de mentira. _Probado por el usuario (29/12)._
- [x] Deshacer restos de `Archivos de programa`, servicios y tareas programadas con el permiso de Windows de verdad. _Probado por el usuario (29/12)._
- [x] Pantallas del asistente de Inno Setup y el aviso que ofrece quitar la versión MSI.
- [x] Texto nuevo del desinstalador sobre la cuarentena de otras unidades (compila; no se vio en pantalla). _Probado por el usuario (29/12)._
- [ ] Actualizar desde la 1.0 (MSI) y actualización automática por MSI: necesitan permisos de administrador.
- [ ] Piloto automático con el paso del tiempo real. Las reglas (semanal, inactividad, pronóstico) tienen pruebas.
- [x] Compactar discos de WSL o Docker. La tarjeta muestra 2 discos (48,2 GB) en esta PC, pero no se compactaron. _Probado por el usuario (29/12)._

Lo nuevo de la 2.6.0 que falta probar de verdad (todo tiene pruebas automáticas o se probó solo leyendo):

- [x] `Firmar-Release.ps1` de punta a punta con GitHub (17/12): firma válida en los tres archivos. Se firmó con `-SinPublicar`, se
  verificó y se publicó aparte. La 2.5.2 instalada pasó sola a la 2.6.0 unos 5 minutos después.
- [x] **Entre dos versiones firmadas** (17/12): la 2.6.0 instalada aceptó la 2.7.0 y el ejecutable quedó igual al firmado,
  pero la instaló el usuario a mano: sola no lo hacía (arreglado en la 2.8.0).
- [ ] Que la app instalada rechace un Release real sin firma. El rechazo de una firma alterada se probó en la PC con el código de la 2.6.0.
- [x] **Volver a la versión anterior** con la app instalada (ya se puede: la 2.6.0 está firmada). _Probado por el usuario (29/12)._
- [x] **Espacio que guarda Windows** con el permiso de Windows: borrar `C:\Windows.old` (del 26/11 en esta PC), apagar la
  hibernación, puntos de restauración y CompactOS. Probado sin permisos, contra carpetas de mentira. _Probado por el usuario (29/12)._
- [x] **Llevar a otro disco** una carpeta real de un programa (por ejemplo, modelos) y abrir el programa. Probado con carpetas
  de prueba en D:, también con un archivo en uso. _Probado por el usuario (29/12)._
- [x] **winget:** actualizar una aplicación real. Solo se leyó la lista (6 actualizaciones en esta PC). _Probado por el usuario (29/12)._
- [x] **Arranque, «Apagar los que sobran»** con algo de «Todos los usuarios» (pide permiso). _Probado por el usuario (29/12)._
- [x] **Menú del Explorador** encendido de verdad y «Analizar con Clean IA App» con la app abierta y cerrada. _Probado por el usuario (29/12)._
- [ ] **Avisos de la bandeja** nuevos (disco lleno en menos de 30 días, disco con problemas, resumen semanal) con el paso del
  tiempo real. Las reglas tienen pruebas.

Lo nuevo de la 2.7.0:

- [x] **Volver a instalar desde Restaurar:** la búsqueda en winget se probó de verdad; instalar, no. _Probado por el usuario (29/12)._
- [x] **Carpetas de IA:** llevar los modelos reales de ComfyUI (38 GB en F:) y abrirlo. La mudanza está probada con carpetas de prueba. _Probado por el usuario (29/12)._
- [ ] **Enlaces simbólicos al mover:** esta cuenta no puede crearlos, así que su prueba se saltea acá; en GitHub corre
  y pasa. Falta con una carpeta real.

Lo nuevo de la 2.8.0:

- [x] **Actualizarse sola desde la bandeja, con la app instalada de verdad** (17/12): de la 2.8.0 a la 2.8.1, 1 minuto y medio después del Release. Antes, probado de
  punta a punta con una copia aislada: bajó la versión mientras trabajaba y se instaló 1 segundo después de terminar.
- [x] **Pantalla de carga y apertura en el escritorio real.** Se midió y se revisó en un escritorio aparte, con capturas. _Probado por el usuario (29/12)._

## 3. Depende del usuario

- [ ] Certificado de firma de código, en los secretos `FIRMA_PFX_BASE64` y `FIRMA_CLAVE` del repo. Sin él, los
  instaladores salen sin firmar.
- [ ] **Respaldar la clave de los Releases** (`%USERPROFILE%\.clean-ia-app\clave-releases.xml`) fuera de la PC, por ejemplo en
  un pendrive. Si se pierde, las apps desde la 2.6.0 no aceptan ninguna versión nueva y hay que reinstalarlas a mano.
  Nunca va al repo ni a GitHub.

## 4. Limitaciones conocidas

- GitHub acepta 60 consultas anónimas por hora por conexión. Buscar versiones no las gasta; bajar una sí, y si se supera la app reintenta en 15 minutos.
- La carpeta `X:\LimpiadorIA.Cuarentena` es común a todos los usuarios de la PC. Por eso el desinstalador no la borra y la
  reparación solo toma lo que es del usuario actual.

- Ningún desinstalador puede garantizar el 100 %: lo que una aplicación guarda con otro nombre y sin apuntar a su carpeta no
  se puede reconocer. Los datos adentro de Documentos no se buscan, para no tocar archivos del usuario.
- El uso de aplicaciones se conoce desde que Windows lo anota (Windows 11 22H2 o posterior). En esta PC, desde el 26/11/2026.
- Restaurar devuelve archivos y registro, pero no vuelve a instalar la aplicación. Los datos de la Store necesitan que esté
  instalada otra vez y cerrada.
- Fotos parecidas: jpg, png, bmp, tiff, heic y webp; las dos últimas necesitan los códecs de Windows. No compara fotos casi lisas (hojas escaneadas en blanco).
- Forzar no alcanza a componentes, antivirus ni programas con controladores que se cargan al prender la compu: se niega y dice
  por qué. Un controlador que esté fuera de la carpeta del programa no se detecta.
- Steam se desinstala desde su propia ventana: si se tarda más de 2 minutos en confirmar, la app pregunta si ya terminó.

- Como administrador, la app confía en sus propios archivos de `%LOCALAPPDATA%\LimpiadorIA`, que cualquier programa del usuario
  puede cambiar. Por eso la opción viene apagada. Desde la bandeja arranca siempre sin ese permiso.

## 5. Mejoras propuestas

Lista completa del 17/12/2026. El usuario pidió aplicarla el mismo día: lo hecho está marcado con su versión, y el plan
con lo descartado y por qué está en [`PLAN.md`](PLAN.md). Antes de armarla se revisó el código para no repetir lo que ya existe
(exclusiones, carpetas vigiladas, plazo de la cuarentena, temas, atajo, aviso de poco espacio, carpetas de modelos de IA).
Prioridad: 🔴 primero, 🟡 conviene, ⚪ cuando haya tiempo.

### Orden por versiones

1. **2.6.0:** actualizaciones y seguridad (5.1). Va primero porque desde la 2.5.1 todo Release llega a todos en 5 minutos.
2. Antes de la 2.7.0: las pruebas reales de la sección 2, sobre todo lo que borra (limpieza profunda, forzar, Restaurar).
3. **2.7.0:** liberar espacio y confianza (5.2 y 5.3, lo 🔴 y 🟡).
4. **2.8.0:** prevenir y aplicaciones (5.4 y 5.5).
5. El resto, según el uso.

### 5.0 Ideas nuevas (20/12, hechas en la 2.14.0)

- [x] 🔴 **Antes y después:** medir FPS y tirones de un juego, y cuánto tarda en arrancar Windows, para mostrar si lo que hizo la app sirvió.
- [x] 🔴 **«¿Por qué anda lenta?»:** anota los picos de procesador, memoria y disco, y dice qué programa los causó y a qué hora.
- [x] 🔴 **Un perfil por juego:** qué cerrar, qué plan de energía usar y qué dejar abierto.
- [x] 🟡 **Qué demora el arranque:** los segundos que suma cada programa, según lo que anota Windows.
- [x] 🟡 **Internet:** latencia, pérdida y DNS más rápido, y qué programa está usando la conexión.
- [x] 🟡 **Temperaturas:** avisar si el procesador o la placa bajan de velocidad por calor.
- [x] 🟡 **Controlador de video viejo:** avisar y abrir la página oficial, sin instalar nada.
- [x] 🟡 **Cuelgues y pantallas azules:** resumen en palabras de lo que anotó Windows.
- [x] 🟡 **Volver todo como estaba:** un botón que deshace ajustes, procesos quitados y arranque.
- [x] ⚪ **Batería de notebooks:** desgaste. _Qué programa la gasta más, no: Windows lo anota solo con permisos._

### 5.1 Actualizaciones y seguridad

- [x] 🔴 **Firma propia de los Releases.** _Hecho en la 2.6.0._ Hoy el SHA-256 sale del mismo Release que el archivo: detecta una descarga rota, pero
  no un Release falso. Firmar con una clave que nunca se sube a GitHub; la app trae la clave pública y rechaza lo que no esté
  firmado con ella. No necesita el certificado del punto 3.
- [ ] 🔴 **Espera antes de instalar sola:** _Descartada el 17/12: el usuario eligió sin espera._ unas horas, salvo una versión marcada urgente, para retirar un Release con errores.
- [x] 🔴 **Volver a la versión anterior** _Hecho en la 2.6.0 (baja la anterior firmada; no anda con el MSI)._ desde Ajustes, guardando el instalador anterior.
- [ ] 🟡 **Versiones retiradas:** _Descartada el 17/12: sin espera, una versión mala se arregla publicando otra._ archivo en el repo con las versiones con errores. Si la instalada figura, se actualiza aunque
  haya algo en pantalla completa.
- [ ] 🟡 **Canal de pruebas:** _Descartado el 17/12, por lo mismo._ el usuario recibe primero las versiones nuevas, antes que el resto.
- [ ] 🟡 **Modo administrador más seguro:** que no confíe en archivos de `%LOCALAPPDATA%` (limitación del punto 4).
- [ ] ⚪ **Firma Authenticode** de los instaladores, cuando esté el certificado.

### 5.2 Liberar más espacio

- [x] 🔴 **Llevar a otro disco:** _Hecho en la 2.6.0, desde Disco; se trae de vuelta desde ahí, no desde la cuarentena._ mover una carpeta pesada (modelos de ComfyUI u Ollama, juegos, Hugging Face) y dejar un enlace
  en su lugar. Se deshace desde la cuarentena.
- [x] 🔴 **Proyectos de programación viejos:** _Hecho en la 2.6.0, con nombre, fecha del último cambio y hace cuánto._ `node_modules`, `target`, `bin`/`obj`, `.next` y `__pycache__` sin tocar hace
  meses. Hoy el motor los saltea.
- [x] 🟡 **Hibernación:** _Hecho en la 2.6.0 (solo apagar)._ apagar o achicar `hiberfil.sys` (40 % a 75 % de la RAM).
- [x] 🟡 **Puntos de restauración:** _Hecho en la 2.6.0._ cuánto ocupan y dejar solo el último.
- [x] 🟡 **`C:\Windows.old`:** _Hecho en la 2.6.0._ existe en la PC del usuario y no se midió. Su propia pregunta: borrarla impide volver atrás.
- [x] 🟡 **Cachés de IA en otra unidad:** _Hecho en la 2.7.0 con enlaces («Carpetas de IA», en Disco), no con variables._ `HF_HOME`, `OLLAMA_MODELS` y la caché de pip.
- [x] ⚪ **CompactOS** _Hecho en la 2.6.0._ (2 a 5 GB, se deshace).
- [x] ⚪ **Más programas en el catálogo de cachés:** Adobe, Spotify, Teams, Discord, Unity, Unreal (revisar cuáles faltan).
- [x] ⚪ **Archivos grandes sin abrir hace un año**, como sugerencia y nunca marcados.

### 5.3 Confianza y control

- [x] 🔴 **Simular una limpieza:** _Hecho en la 2.6.0: «¿Qué limpiaría?» en Inicio._ qué borraría y cuánto liberaría, sin tocar nada.
- [x] 🟡 **Por qué no se borró algo:** _Hecho en la 2.6.0: «Detalle» en Limpieza._ en uso, excluido o fuera del nivel.
- [x] 🟡 **Informe de cada limpieza** _Hecho en la 2.6.0: «Registro» en Historial._ desde el Historial: qué, de dónde y cuánto.
- [x] ⚪ **Confirmación extra** _Ya existía._ para forzar la desinstalación y la limpieza de Windows.

### 5.4 Prevenir en vez de limpiar

- [x] 🟡 **Aviso por tendencia:** _Hecho en la 2.6.0._ «al ritmo actual, C: se llena en 18 días», con los datos del Historial.
- [x] 🟡 **Qué creció en el disco** _Hecho en la 2.6.0, semanal, en Historial._ desde la medición anterior.
- [x] 🟡 **Vigilar instalaciones:** anotar qué crea cada programa nuevo, para encontrar sus restos completos al quitarlo.
- [x] 🟡 **Salud del disco (SMART):** _Hecho en la 2.6.0 con el estado que da Windows; desgaste y temperatura solo como administrador._ avisar si un disco empieza a fallar.
- [x] ⚪ **Resumen semanal** _Hecho en la 2.6.0, opcional._ en la bandeja.

### 5.5 Aplicaciones

- [x] 🟡 **Actualizaciones de programas** _Hecho en la 2.6.0._ con `winget upgrade`.
- [x] 🟡 **Reinstalar desde Restaurar** _Hecho en la 2.7.0._ cuando el programa está en winget (hoy vuelven los datos, no el programa).
- [x] ⚪ **Programas que piden demasiado:** _Ya se marcaban; la 2.6.0 suma «Apagar los que sobran»._ se abren solos y casi no se usan (Arranque cruzado con uso).
- [x] ⚪ **Extensiones de navegadores** sin usar, solo para listar.

### 5.6 Archivos y fotos

- [x] ⚪ **Fotos parecidas con HEIC y WebP.**
- [x] ⚪ **Videos parecidos:** el mismo video en otra resolución o recortado.
- [x] ⚪ **Capturas de pantalla viejas** _Hecho en la 2.6.0._ como sugerencia.
- [x] ⚪ **Descargas ordenadas:** _Instaladores ya existía; la 2.6.0 suma comprimidos ya descomprimidos._ instaladores, comprimidos ya descomprimidos y documentos viejos.

### 5.7 Interfaz y uso diario

- [x] 🟡 **Menú del botón derecho** _Hecho en la 2.6.0: «Analizar con Clean IA App», opcional. Mover a la cuarentena, no._ del Explorador: «¿Qué ocupa esta carpeta?» y «Mover a la cuarentena».
- [x] 🟡 **Mapa del disco** _Hecho en la 2.7.0._ con rectángulos proporcionales en el explorador.
- [x] 🟡 **Exportar e importar ajustes.** _Ya existía._
- [x] ⚪ **Accesibilidad:** _En parte, en la 2.6.0: los botones propios se anuncian como botones con su texto._ nombres para lectores de pantalla en los controles propios (hoy casi no hay) y teclado completo.
- [x] **Interfaz en inglés:** hecha en la 2.16.0.
- [x] ⚪ **Más comandos:** _`--informe` y `--analizar` en la 2.6.0._ `--medir`, `--informe`, `--cuarentena-vaciar`.

### 5.8 IA local (la propia se sacó en la 3.3.0)

- [x] 🟡 **Preguntarle a la IA por una carpeta:** _Hecho en la 2.6.0 como reglas («¿Qué es esto?»), no como IA: la IA local clasifica, no conversa._ «¿Qué es esto y se puede borrar?», con la respuesta marcada como opinión.
- [x] ⚪ **Modelos de IA sin usar:** _Hecho en la 2.6.0._ checkpoints y LoRAs que ningún workflow de ComfyUI usa hace meses.

### 5.9 Calidad del código

- [x] 🟡 **Pester 5 en esta PC** _Hecho: en la carpeta temporal de la sesión._, para correr las 171 pruebas sin esperar al PR.
- [ ] 🟡 **Separar `Limpiador-IA.ps1`** (unas 9.500 líneas al 29/12) en un archivo por página.
- [ ] 🟡 **Prueba de capturas** en GitHub: comparar las 12 páginas entre versiones.
- [x] ⚪ **Pruebas con otras escalas de pantalla** (100 %, 150 %): hechas a mano con `--captura --escala` el 30/12; no corren en GitHub.

## 6. Terminado

### 17/12/2026 (2.8.0, publicada)

- [x] La actualización se instala sola apenas la app queda libre, también instalada para todos si Windows no pregunta. El registro
  dice si fue «sola» o «a pedido».
- [x] La ventana aparece completa, con una pantalla de carga centrada desde el primer instante (0,4 s). Lista en unos 9,3 s; antes, 11,1.
- [x] Con la app en la bandeja, el acceso directo la muestra sin volver a cargar PowerShell (eran 2 s).
- [x] Ícono nuevo (`Crear-Icono.ps1`). Pruebas: 9 más. Acá fallan solo las 6 de siempre con Pester 5. Capturas sin problemas.

### 17/12/2026 (2.7.0, publicada)

- [x] «Llevar a otro disco» conserva los enlaces de adentro, o se niega sin cambiar nada. Al deshacer no entra en los enlaces.
- [x] Mapa del disco, carpetas de IA a otra unidad y reinstalar con winget al restaurar.
- [x] winget se lee en UTF-8: un nombre con acentos corría las columnas.
- [x] Pruebas: 11 más. Acá pasan 270, se saltea 1 y fallan las 6 de siempre con Pester 5; en GitHub pasan las 277. Capturas sin problemas de diseño.

### 17/12/2026 (2.6.0, publicada)

- [x] Releases firmados con una clave propia (RSA 3072) y `Firmar-Release.ps1`; Actions deja el Release en borrador.
- [x] Volver a la versión anterior y no reinstalar sola la que se dejó.
- [x] Proyectos de programación viejos, llevar a otro disco, espacio que guarda Windows, capturas viejas, comprimidos ya
  descomprimidos y modelos de ComfyUI sin usar.
- [x] Simular la limpieza automática, detalle de la última limpieza y registro en Historial.
- [x] Aviso de disco lleno, qué creció, salud de los discos y resumen semanal.
- [x] winget, «Apagar los que sobran», «¿Qué es esto?», menú del Explorador, `--informe` y `--analizar`.
- [x] Ventana chica sin problemas de diseño (antes había 4) y diálogos nuevos en las capturas.
- [x] Pruebas nuevas: `Espacio.Tests.ps1` (18), `Proyectos.Tests.ps1` (11), `Mudanzas.Tests.ps1` (4), `Winget.Tests.ps1` (3) y
  15 más en `Actualizaciones`. Suite completa acá: 260 pasan; 6 fallan solo con Pester 5 (ver TRASPASO). En GitHub pasan las 266.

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
