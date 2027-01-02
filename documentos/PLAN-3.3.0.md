# Plan de la 3.3.0: una sola etapa, una sola publicación

Pedido del usuario del 2/1/2027: 22 funciones y 13 mejoras, todas en una única actualización, sin versiones intermedias. Parte de la 3.2.1. La 3.2.0 ya salió, así que el número es 3.3.0.

**Estado:** aprobado por el usuario el 2/1/2027 y en marcha, en la rama `claude/3.3.0`.

## Cómo se trabaja

- Una rama, `claude/3.3.0`, desde `main`. Nada se publica hasta que esté todo.
- Cada punto se cierra con lo mismo: código, prueba en Pester, textos en inglés, deshacer si cambia algo, y medición de memoria y procesador. Si la app gasta más, se corrige antes de seguir.
- Nada nuevo queda abierto siempre: sigue habiendo un solo guardián. Lo pesado se abre a pedido o con la PC sin usar.
- No se pierde ninguna función, animación ni ajuste guardado. Sin dependencias nuevas.

## Lista de trabajo, en orden

### Medir y corregir
- [x] (ventana quieta 67 MB, con las 15 páginas 104; guardián 33 MB y 0,01 %; recorrida, 11,7 s de procesador) Guardar los números de la 3.2.1: memoria, procesador, disco, apertura y arranque; en la bandeja, con la ventana abierta y con métricas.
- [x] (leído todo lo que borra, mueve, cierra o cambia permisos, y el código nuevo; un error viejo corregido: `icacls /T` entraba en los enlaces al quitar «Windows anterior» o un programa. Lo que solo muestra datos quedó sin leer entero) Leer línea por línea lo que quedó sin revisar (lista en `PENDIENTES.md`) y corregir errores y código repetido.

### Base liviana
- [x] (medido: quieta gasta 0,00 % y el guardián 0,01 %; juntar los lectores no daba nada medible y agregaba riesgo) 33 Mediciones compartidas: un solo lugar lee los sensores y reparte (`Sensors`, `LoadMeter`, `PerfMonitor`).
- [x] (lo pesado va de a uno, `Turns`; los relojes quedan, por lo mismo que el 33) 30 Coordinador: una tarea pesada por vez, con prioridad y pausa. Reemplaza los relojes sueltos que se pueda.
- [x] (limpieza, tareas y actualización esperan; `Ritmo.cs`. Con la IA generando la limpieza sigue, sin cerrar programas: decisión del usuario) 23 Consumo mínimo: al jugar, generar con IA, grabar, transmitir o renderizar. Al terminar, retoma de a poco.
- [x] (`SelfWatch`) 24 Autocontrol: la app se mide y baja su ritmo si se pasa de la meta.
- [x] (las consultas a Windows gastan 7 veces menos y la lista de programas pasó de 956 a 8 ms; recorrer las 15 páginas, de 12,5 a 4,5 s de procesador) 31 Análisis incremental: recordar lo ya revisado y mirar solo lo que cambió.
- [x] (cada página se arma al abrirla; medido: soltarlas no devuelve nada, la memoria propia son 5 MB) 32 Abrir cada herramienta recién cuando se usa y soltarla al salir.
- [x] (con `Turns` y `Activity.Hold`) 34 Mantenimiento sin uso: ya está; pasa al coordinador.

### Registro de cambios, del que dependen varias
- [x] (`Cambios.cs`) 1 ¿Qué cambió en mi PC? Ampliar `InstallBook`, `DatedChange` y `ChangeEffect`. Página Diagnóstico.
- [x] (ya estaba: `InstallBook` anota y `Desinstalar.cs` lo usa) 12 Seguimiento de instalaciones: foto antes y después; lo usa `Desinstalar.cs`. Página Aplicaciones.
- [x] (`Restorer.Sessions` y `Some`, en «Volver todo como estaba») 3 Deshacer por sesión: agrupar `Restorer` por fecha y operación, y avisar si algo cambió después. Página Historial.
- [x] (en «¿Sirvieron los cambios?»: si empeoró, «Volver atrás» y no se recomienda más) 6 Beneficio real y 29 Optimización adaptativa: medir antes y después, ofrecer volver atrás y no recomendar más lo que empeoró. Página Optimizar.
- [x] (en «Cuelgues y pantallas azules», con `ChangeLog.Near`) 27 Registro de fallos: cruzar `CrashBook` y `ErrorBook` con los cambios recientes. Página Diagnóstico.

### Diagnóstico
- [x] (`DeepClean.Choose`, en «Limpieza a fondo») 2 Liberar X GB: elegir la combinación de menor riesgo y separar lo liberado de lo que queda en cuarentena. Página Limpieza.
- [x] (`Tirones.cs`; probado con tiempos armados, falta una partida real) 4 Tirones: tiempos de cuadro de `LiveFrames` cruzados con procesador, placa, memorias, disco y programas. Página Juegos.
- [x] (`Suspension.cs`; probado con permiso en la PC del usuario) 7 ¿Por qué no se suspende? `powercfg` y el registro de Windows, a pedido.
- [x] (`RedCarga.cs`, con el servidor de pruebas de Cloudflare; medido de verdad: 29 ms en reposo, 23 bajando y 26 subiendo) 8 Internet bajo carga: respuesta en reposo, bajando y subiendo, a pedido; propone el límite de `UploadLimits`.
- [x] (`Conflictos.cs`, solo avisa) 11 Conflictos: otros optimizadores, control de ventiladores, superposiciones y planes de energía.
- [x] (`Discovida.cs`, NVMe sin permisos; SATA solo como administrador) 15 SSD: desgaste, escrituras, horas, temperaturas y errores, con su historia. Página Disco.
- [x] (`Latencia.cs`; probado con permiso: 23 s, lo peor 244 µs) 19 Microcortes de audio: latencias DPC e ISR, a pedido y con permiso.
- [x] (placa y procesador ya estaban; sumado el SSD) 25 Alertas de temperatura, sobre `HeatBook` y `Cooling`.
- [x] (ya estaba: `LeakWarning`, `SlowWatch` y `ChronicLoad` avisan) 26 Procesos descontrolados, sobre `LeakWatch`, `ChronicLoad` y `LoadDiary`.
- [x] (`Salud.cs`) 28 Panel de salud, en Inicio: junta lo anterior sin medir de nuevo.

### IA y actividades
- [x] (`IaCola.cs`, herramienta «Cuando termine la IA»; la suspensión queda afuera por pedido del usuario; falta verlo con una cola real) 5 Modo IA: detectar trabajo real, cola, memoria de video, evitar la suspensión y elegir qué hacer al terminar. A ese programa no se lo frena ni se lo cierra.
- [x] (`Workflows.cs`; también lee el workflow de un PNG; probado con seis imágenes reales) 10 Workflows de ComfyUI: modelos y nodos que faltan, y dónde están si se movieron. Herramientas.
- [x] (`Perfiles.cs`; grabación, llamada, render, IA y batería se eligen; falta verlos en uso real) 13 Perfiles: juego, IA, trabajo, grabación, videollamada, render, batería y mantenimiento. Si coinciden varias, manda una sola: el orden se define con pruebas.
- [x] (`Consumo.cs`) 14 Consumo: la placa se mide; el resto se estima y se dice. El costo usa la tarifa que cargue la persona.
- [x] (`AsistenteLocal.cs`; falta probarlo con un modelo de verdad) 17 Asistente local: Ollama (LM Studio se sacó por decisión del usuario), solo en la propia PC; el modelo se carga al preguntar.

### Reparar y respaldar
- [x] (`Reparar.cs`; probado con permiso: disco y archivos de Windows, sanos) 9 Reparar Windows: de a una, a pedido, comprobando el resultado.
- [x] (`Verificar.cs`; partidas, carpetas y controladores) 16 Verificar copias: comparar por suma y restaurar una muestra en una carpeta aparte.
- [x] (`TechReport` en `Equipaje.cs`) 18 Informe técnico: HTML y JSON; PDF desde la impresión de Windows. Oculta datos personales.
- [x] (`Luggage` en `Equipaje.cs`; falta probar el regreso en un Windows recién instalado) 20 Preparar para formatear: programas por winget, controladores, partidas, ajustes, workflows y nodos, con verificación y guía de regreso.

### Ajustar lo que ya hay
- [ ] 21 y 22: revisar el escalonado solo y los consejos con datos de uso real.
- [ ] Juegos, Limpieza, Optimizar y Diagnóstico: las mejoras de la lista del usuario. Solo entra lo que muestre una mejora medida.
- [x] Limpieza más rápida, pedido del usuario: `DeleteBatch` borra de a cuatro. 4000 archivos: de 813-854 ms a 235-301 ms en la prueba de laboratorio, con casi el mismo procesador.
- [x] Navegadores que vuelven como estaban (`AppDoor`), pedido del usuario. Tres pestañas de Edge, comprobado. Falta una extensión real, varios perfiles y Firefox de verdad.
- [x] Sin vaciar la memoria a la fuerza: Windows tiene que volver a leer todo del disco.

### Sumado por el usuario el 2/1/2027, antes de publicar
- [x] Sacar la IA propia que aprendía de las decisiones (`ia\modelo.json` y su tarjeta).
- [ ] Instalar Ollama con un modelo liviano desde la app, y probarlo como asistente.

### Cierre
- [x] (`WinQuery.Row` y `Programs.Tree`) 35 Segunda pasada de optimización.
- [ ] Todas las suites, acá y en GitHub; actualización desde la 3.2.1; deshacer y restaurar.
- [x] (ventana quieta 67 y 68 MB; con las 15 páginas 104 y 100; guardián 33 y 33 MB, 0,01 % las dos; recorrida 11,7 y 4,5 s de procesador. Sin la app, falta con un juego y con ComfyUI) Comparar sin la app, con la 3.2.1 y con la 3.3.0.
- [ ] README, TRASPASO, PENDIENTES, web y capturas.
- [ ] Firmar, publicar una sola vez y contar las PC.

## Metas

| Estado | Memoria | Procesador |
|---|---|---|
| Segundo plano | 15-25 MB | menos de 0,1 % |
| Jugando sin métricas | 15-25 MB | menos de 0,2 % |
| Ventana abierta, quieta | 50-80 MB | menos de 0,5 % |
| Métricas de juego | 30-50 MB | menos de 1 % |

Medido el 2/1/2027 con la 3.2.0 en la bandeja, recién abierta, 50 segundos: 23,5 MB en uso y 0,018 %.

## Lo que necesita al usuario
- Jugar unos minutos y generar imágenes con ComfyUI, con y sin la app.
- Equipos con Windows 10, placa AMD o Intel, dos placas o portátil. Lo que no se pueda probar se publica marcado como «sin probar».
