# Revisión de rendimiento del bosque — 5 de octubre de 2026

La limitación de esta vista se reparte entre CPU y GPU. Las sombras tienen un coste
medible, pero optimizar solamente las sombras de los impostores deja otros costes
que limitan los FPS, también con la cámara quieta.

## Condiciones de la medición

- Godot 4.6 custom, Forward+, RX 9070 (RADV).
- Posición de la partida guardada, mirando al norte local, a 1,7 m sobre el terreno.
  Dos puntos del mismo recorrido: 37,5 m y 7,5 m desde la posición inicial.
- Cámara quieta, terreno ya cargado, sol fijo a 24° sobre el horizonte local;
  calendario inicial del arnés (día 8,5, verano del norte).
- Ventana efectiva de 2560×1440, escala 3D 0,5, FSR2, MSAA 2x. El servidor gráfico
  limita la ventana solicitada de 3840×2160 a 2560×1440: estas cifras corresponden
  a la resolución efectiva que imprime el arnés.
- Densidad y distancia de hierba en nivel 1, detalle de terreno en nivel 1, fauna
  en nivel 1; demás ajustes leídos de `settings.cfg`.
- Mediana de 180 fotogramas por variante, calentamiento entre variantes y vuelta
  al estado inicial. Copia temporal de los datos de usuario.

## GPU y fotograma completo

En el punto de 37,5 m:

| Cambio aislado | GPU | Fotograma completo |
|---|---:|---:|
| FSR2 + MSAA 2x | 7,26 ms | 9,51 ms |
| FSR2 sin MSAA | 7,10 ms | 9,15 ms |
| FSR1 + MSAA 2x | 5,73 ms | 8,93 ms |
| Vuelta a FSR2 + MSAA 2x | 7,25 ms | 9,45 ms |

Los timestamps nativos atribuyen ~1,06 ms a las sombras, ~1,13 ms al pre-pase de
profundidad y ~2,43 ms al pase de movimiento. Ocultar la hierba reduce ese último
pase a ~0,74 ms. El pase de movimiento **no equivale a 2,43 ms adicionales por
FSR2**: con FSR1 parte de ese dibujo se realiza en el pase opaco. La diferencia
total medida entre FSR2 y FSR1 es ~1,5 ms de GPU en este punto.

En una tanda separada, apagar las sombras reduce la GPU de 7,34 a 6,18 ms.
Ocultar los impostores reduce la GPU de 7,34 a 6,99 ms. Se mantiene el cambio
anterior del shader de impostor; quitar más trabajo de ese pase tiene un margen
limitado frente al resto del fotograma.

El tiempo real del fotograma baja menos que el tiempo de GPU. La fase de scripts
idle ronda 2,4 ms, además de la preparación de render (~0,9 ms) y el render de CPU
(~2,7 ms). Estas fases no deben sumarse sin considerar la partición del frame y
la sincronización con la GPU. Las lecturas de `Performance.TIME_PROCESS` y
`TIME_PHYSICS_PROCESS` no se han usado para sumar fases: se usan las sondas de
`DebugStats` y el intervalo real entre dibujos.

## Corrección de CPU

La sonda por scripts localizó ~0,63 ms por fotograma en `Underwater`, incluso en
tierra firme. `UnderwaterRenderPass.update_material()` empaquetaba los cuatro
arrays de 128 interiores aunque `interior_count` fuese cero: 512 vec4 que ningún
consumidor podía leer.

Ahora empaqueta únicamente los interiores activos. Se conserva el tamaño y la
disposición del buffer; las plazas sin usar permanecen a cero en cada snapshot
nuevo. El cambio no depende de estar fuera del agua: también funciona nadando
sin barcos y conserva los datos necesarios en barcos con compartimentos secos.

Comparación de 500 actualizaciones con el material real y cero interiores:
**0,582 → 0,090 ms por actualización**. En la sonda de juego, `Underwater` pasa
de ~0,63 a ~0,16 ms por fotograma.

En dos parejas alternas del punto más cargado, el fotograma completo pasa de
9,02/8,98 a 8,41/8,38 ms: aproximadamente **111 → 119 FPS**. El punto de 7,5 m
varía más por las frecuencias de GPU y la distribución de ticks de física;
no se toma una sola pareja allí como una mejora o regresión general. Los ciclos
aproximados de GPU permanecen prácticamente constantes con el cambio de CPU;
una bajada de milisegundos GPU por mayor frecuencia no es ahorro de shader.

Validación del snapshot: 0, 1, 2 y 128 interiores activos,
vuelta de 128 a 0, exclusión de interiores inactivos, conservación de los demás
arrays y desactivación con material nulo. Resultado: cero fallos en el proyecto
aislado sin GPU.

## Límites y registros

La mejora de CPU es moderada; no elimina el coste de render de vegetación ni el
de FSR2. El perfilado restante señala animaciones (~0,49 ms en 14 AnimationTree),
actualización de planetas (~0,33 ms) y VoxelInstancer (~0,25 ms), además del render.
Cambiar FSR2 por FSR1 es una opción de calidad, no la corrección aplicada.

El descarte temprano de hierba fuera de su banda se probó en memoria: ahorra algo
de GPU, pero no produjo una mejora consistente de FPS. No se incorporó al shader.
El culling en serie se conserva: el commit `9c322aa7` documenta picos de espera
con el culling paralelo en esta versión del motor.

Registros locales de la revisión (artefactos ignorados por Git):

- `build/ab/performance_review_native3.log`: aislamiento de grupos y timestamps.
- `build/ab/performance_variants.log`: FSR, MSAA, shader experimental y sondas.
- `build/ab/cpu_review3.log`: comparación alterna antes/después de la corrección.

Las mediciones corresponden a estos dos puntos en verano, con la cámara quieta;
no cuantifican otros biomas, el invierno ni el streaming durante el movimiento.

## Partida de otoño en la zona nevada

Commit de control solicitado antes de esta segunda revisión: `5c57596`.
Se mide una copia de `main_save`, con el día 19,203801 del año, clima despejado,
posición canónica (21585,6875; 15315,9971; 803,0516) y distancia de cámara 3,2 m.
La cámara conserva el encuadre guardado; el sol y el calendario siguen avanzando.

Ajustes actuales: ventana efectiva 2560×1440, bilineal, escala 0,75 (3D a
1920×1080), MSAA 2x, densidad/distancia de hierba, fauna y detalle de terreno en
nivel 1. Se conservan las sombras, incluido el alcance de 1500 m del sol.

### Cambios conservados

- `PlanetMaterials.update()` envía el centro, viento y velocidad únicamente cuando cambian.
  Inicializa materiales nuevos o sustituidos y conserva las actualizaciones del
  sol para shaders antiguos que realmente declaran `light_direction`. El include
  moderno usa `LIGHT` y deja de declarar ese uniform sin uso; el registro del
  equipo reconoce `planet_position` y sigue admitiendo shaders antiguos.
  Se invalida la consulta de uniforms al cambiar el código de un shader.
- Celdas de árboles de 64/64/128 m en lugar de 32/32/64 m: mismas posiciones,
  mallas, densidad, distancias de LOD y sombras, agrupadas en menos MultiMeshes.
  En esta vista se reducen unas 650–700 llamadas de dibujo.
- Caché de defaults del shader en el snapshot del agua. Los overrides del
  material siguen leyéndose en cada actualización; cambiar el shader o su código
  invalida la caché. Evita consultas repetidas al servidor de render.

### Comparación final

El arnés mide FPS medios con el tiempo real de 400 fotogramas por variante,
alternando el estado anterior y el optimizado dentro de la misma partida, con
controles y física activos. El estado anterior restaura las celdas de 32 m y los
envíos de uniforms por frame; conserva las comprobaciones del código nuevo.

| Pareja | Estado anterior | Optimizado |
|---|---:|---:|
| 1 | 84,12 FPS / 11,888 ms | 106,99 FPS / 9,347 ms |
| 2 | 86,00 FPS / 11,628 ms | 109,38 FPS / 9,142 ms |
| 3 | 88,85 FPS / 11,255 ms | 111,90 FPS / 8,936 ms |
| 4 | 88,51 FPS / 11,298 ms | 110,12 FPS / 9,081 ms |

La preparación de render baja aproximadamente de 1,2–1,4 a 0,3–0,4 ms en las
muestras de control. La frecuencia de GPU también sube al aliviar la CPU.
Las mediciones del arnés quedan en 107–112 FPS; el usuario confirma **120 FPS y
algo más en el juego** tras los cambios. Son observaciones de ejecuciones
distintas: las comparaciones alternas cuantifican la mejora y la comprobación
del usuario valida el objetivo en su partida.

### Validación y limpieza

Validación: prueba de actualización de materiales (sol, rebase, viento, clima,
velocidad de especie, sustitución/recarga, equipo, shader moderno y cambio de
shader en vivo), cero fallos; prueba existente de árboles, cero fallos; snapshot
del agua con 0/1/2/128 interiores y transición a cero, cero fallos sin GPU; defaults,
overrides y sustitución de shader, cero fallos con OpenGL.
Se retiran las pruebas y los arneses temporales añadidos durante esta revisión
a petición del usuario; se conservan los tests existentes.

Registros locales ignorados por Git: `build/ab/save_paired.log` (comparación final),
`build/ab/planet_material_updates_final.log`, `build/ab/tree_tests_after.log` y
`build/ab/snapshot_final_{headless,gpu}2.log` (validación).

## Girona, 13 de diciembre de 2026

Ryzen 5 5600, Radeon RX 9070 con RADV, Godot 4.6 con Voxel Tools parcheado y
Forward+. Se tomó como control el juego en `4a48c671`. Las dos pasadas usan la
misma prueba de vuelo corregida, con el clima fijado y tiempos entre señales
`frame_post_draw`. El delta de simulación sigue guiando el recorrido, pero puede
suavizar los tirones si se usa para medir los fotogramas.

### Preparación del planeta y consultas de profundidad

| Trabajo aislado | Control | Optimizado |
|---|---:|---:|
| Crear el generador sin cuevas con el relieve ya cargado | 3,28 s | 1,62 s |
| Consultar la distancia al terreno en un vóxel | 8,31 µs | 4,47 µs |
| Registrar 24 variantes de rocas y ramas | 3,83–4,05 s | 1,35–1,36 s |

Las dos primeras filas son medianas de tres tandas por versión. Se compararon
20.000 puntos de profundidad y una imagen de alturas de 512×256, con resultados
idénticos. El generador auxiliar carga el grafo directamente en su función principal
para aislar los ruidos antes de compilar. Solo necesita la distancia al terreno, por
lo que se quitan las salidas de materiales de la copia. El grafo del mundo mantiene
sus cuevas y materiales.

Al regenerar desde el mismo relieve, las cachés de los 5.448 tramos de río, las
246 sendas y los 303 poblados resultaron idénticas byte por byte a las del control.

La tercera fila corresponde a dos tandas por versión. Las 24 entradas conservan su
id, densidad y escala, con ocho generadores compartidos dentro de la misma carga.
Las variantes que ajustan la escala a la altura de su malla quedan fuera de la caché.
Los tiempos de la tabla miden esas operaciones por separado. El arranque incluye
otros trabajos, entre ellos la carga asíncrona de la vegetación.

### Vuelo por el bosque

```sh
godot --path . --audio-driver Dummy res://tests/vegetation/tree_walk_capture.tscn -- \
  --flybench --weather=clear --day=8.5 --speeds=0,20,80 --pingpong=250
```

Con una copia de los ajustes locales en ventana de 1920×1080, escala 3D del 65 %,
FSR 1 y MSAA 2×. Hierba, fauna, detalle y material del terreno y atmósfera en nivel 1.
Sombras y nubes en nivel 2. Cámara a 30 m del suelo, sol a 24°. Cada tramo dura
12 s de simulación y se descarta el primer segundo. Los FPS medios se calculan
dividiendo los fotogramas por el tiempo real de la muestra. El p99 indica el tiempo
que no supera el 99 % de los fotogramas.

| Velocidad | FPS medios antes → después | p95 antes → después | p99 antes → después | GPU mediana antes → después |
|---|---:|---:|---:|---:|
| 0 m/s | 119,4 → 119,8 | 10,4 → 10,3 ms | 12,2 → 11,3 ms | 4,8 → 4,8 ms |
| 20 m/s | 110,9 → 110,8 | 13,5 → 14,1 ms | 20,1 → 23,3 ms | 5,1 → 5,0 ms |
| 80 m/s | 83,7 → 86,1 | 26,2 → 24,7 ms | 35,4 → 34,3 ms | 5,8 → 5,8 ms |

Una pasada por versión da una referencia para Girona. El p99 subió a 20 m/s y bajó
a 80 m/s. La variación de la carga de bloques y de la fauna aconseja repetir varias
veces antes de atribuir un cambio global de FPS a estas optimizaciones.

Al detener la cámara al final del vuelo, en otros ocho segundos con las sondas de
`DebugStats`, el coste medio de `agua:rociones` pasó de 0,213 a 0,136 ms por fotograma.
La búsqueda de crestas consulta la misma profundidad y el mismo hielo que antes,
pero omite el cálculo de las olas en las muestras ya descartadas. Las salpicaduras
de barcos y nadadores conservan su propio cálculo.

### Girona a pie junto a la muralla

La segunda prueba usa una copia de una partida con 15 animales de granja.
Se comparan dos cargas independientes, ambas con las mejoras de preparación
del planeta y de los rociones. Se mantiene la cámara guardada, con el sol fijo,
cielo despejado, la interfaz visible y la simulación en marcha. La ventana de
prueba solicitó 3840×2160 y Godot midió **3840×2006**. Escala 3D del 65 %,
FSR 1, MSAA 2×, sin VSync ni límite de FPS.

Tras estabilizarse las tareas de terreno se activa el modo de andar del jugador.
Se mide en reposo, a la derecha y a la izquierda, se repite la secuencia y se
termina en reposo. Cada tramo descarta 0,35 s y cuenta los fotogramas de
proceso durante 200 pasos de física, unos 3,33 s. El jugador recorre entre
3,8 y 4 m por tramo de marcha. Cada cifra es la media de los FPS de los tramos
del mismo tipo. La fauna se mueve libremente y puede variar entre pasadas.

- El gestor de mallas del océano solo escribe la prioridad cuando difiere de
  cero. Reasignarla obligaba a Godot a actualizar las dependencias de todos
  los parches. En tres parejas alternas en la misma vista, este cambio por
  separado redujo la fase de dibujo de 5,00–5,04 a 3,74–3,79 ms.
- Los aros de las orbes se redibujan al cambiar de tamaño, color o destello.
  El minimapa conserva el aro y los rótulos hasta que cambien las lecturas o
  la escala. El rumbo, los marcadores y las sendas siguen al jugador cada
  fotograma.
- El ganado fuera de cámara acumula el tiempo entre poses y lo recupera al
  entrar en vista. Las monturas conservan su propio reloj. En reposo a más
  de 12 m con un único apoyo sobre terreno voxel, se comprueba ese apoyo cada
  seis pasos de física. Se mantienen los ciclos de alimentación, cría y
  decisión de movimiento. Un cambio de suelo bajo un animal en reposo puede
  tardar hasta cinco pasos adicionales en detectarse.

| Tramos | FPS antes | FPS después | Tiempo medio antes | Tiempo medio después |
|---|---:|---:|---:|---:|
| Quieto (3) | 90,3 | 129,2 | 11,08 ms | 7,74 ms |
| Andando (4) | 88,1 | 127,0 | 11,35 ms | 7,88 ms |

Andando, la fase de dibujo pasó de 4,90 a 3,50 ms y la de trabajo diferido
de 1,94 a 1,24 ms. En 120 fotogramas con el reloj y los indicadores estables
no se redibujaron el aro de vida ni la capa de rótulos del minimapa. Al cambiar
el color y la lectura se redibujaron. Los registros locales de estas cargas
están en `build/girona/reference.log` y `build/girona/after.log`.

## Tirones al correr y volar, 20 de diciembre de 2026

Ryzen 5 5600, RX 9070 con RADV, Godot 4.6 con Voxel Tools parcheado. Copia de
la partida con temporal, sol y evento meteorológico fijos, viewport de 3840×2160
al 65 %, FSR 1 y MSAA 2×, sin VSync ni límite de FPS. Se mide el tiempo real
entre señales `frame_post_draw`. Cada comparación alterna cuatro pasadas a
20 m/s por el mismo tramo, dos en cada sentido.

| Cambio aislado | Tramo por pasada | p99 antes | p99 después |
|---|---:|---:|---:|
| Mantener la textura global de lluvia | 120 m | 37,1 y 36,7 ms | 13,2 y 11,1 ms |
| Buscar cauces por celda, con la textura ya corregida | 240 m | 20,3 y 20,5 ms | 11,1 y 11,0 ms |

Con el temporal, a esa velocidad se completaba un barrido de techos cada
16 pasos de física (0,27 s). `WeatherOcclusionField` actualiza la imagen en
el sitio. Reasignar el mismo sampler global en cada barrido ponía en cola
todos los materiales que lo leen. `RainGlobals` ahora lo asigna solo al cambiar
de textura. El centro y los ejes siguen actualizándose en cada barrido. En
las dos pasadas de control hubo 46 fotogramas de más de 25 ms en total y
en las dos corregidas, ninguno.

Cerca de ríos, `fauna:muestreo/CoastalFish` aún consumía unos 14 ms cada
10,7 m de vuelo. `RiverField.index_channels` agrupa los 18.116 tramos al
cargar el planeta (unos 29 ms). Para alcances de hasta 64 m se comprueban
solo los candidatos de la celda, en el orden de la red. Con 300 consultas
de 3, 32 y 64 m junto a tramos de la partida, el resultado fue idéntico
y la mediana pasó de 14,86 a 0,036 ms. El índice se reconstruye en memoria
tanto al generar el planeta como al cargar la caché.

Con ambos cambios, en 400 m de ida y vuelta (40 s de vuelo en total), el
p99 fue de 10,5 ms. De 6.179 fotogramas, uno superó los 25 ms (44,8 ms al
iniciar la vuelta, justo después de guardar el registro de la ida). En los
primeros 5 s corriendo, antes de que el terreno frenara al jugador, el p99
fue de 12,7 ms y el máximo de 16,4 ms. Son mediciones locales de estos tramos.
