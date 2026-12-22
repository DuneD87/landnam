# Relieve y ríos de la Tierra

El juego carga `data/graph_functions/earth_terrain_v2.tres`. Sobre el relieve continental talla
los ríos, hunde las sendas, aplana los poblados y abre las [cuevas](caves.md). El grafo también
produce los pesos de las menas y las sendas, y la profundidad de roca.

## Jungla y regiones volcánicas

En `data/planet/planet_earth.json`, `climate_settings.regions` admite hasta ocho centros
de cada tipo. Cada fila de `jungle` contiene latitud norte y longitud este en grados
con signo, más el radio de influencia en metros. Las filas de `volcanic` añaden la
cota nominal del borde de la caldera, relativa al radio planetario. El mar está a −50 m.

| Región | Centros |
|---|---|
| Jungla | 4° N 131° O · 6° S 40° E · 1° S 33° O · 2° S 179° E |
| Volcánica | 20° S 112° O · 16° N 67° O · 5° S 89° E |

Cada centro se convierte a coordenadas cartesianas sobre la esfera. El radio menos
la distancia 3D da el margen interior. Se toma el máximo por tipo y las dos octavas
del clima desplazan el borde. Así la jungla de 179° E continúa hacia el oeste del
mapa. La jungla representa tierras bajas húmedas, con una transición hacia el
suelo habitual entre 160 y 285 m de cota. En los solapamientos domina el basalto.

`ClimateField.region_weights` devuelve los pesos de jungla y basalto en ese orden.
`ClimateGraph` aplica el mismo cálculo a los generadores con campo `climate`.
Las plantas regionales usan `region` en la configuración del generador. La vegetación
habitual cede el sitio en los núcleos. Las especies de ribera se mantienen en
la jungla. Los helechos y plantas de hoja ancha tropicales usan una siembra única.
La jungla tiene un dosel cerrado de caobas con ceibas emergentes, lianas colgando de las ramas
y enredaderas por los fustes, manchas de yarumos blanquecinos, palmeras solo en la orilla,
helechos arborescentes, heliconias y orejas de elefante por debajo, y clapas de hierba
verde amarillenta que llega a la cintura ([árboles](trees.md#jungla),
[sotobosque](understory.md#jungla), [hierba](grass_lods.md#hierba-alta-de-la-jungla)).
El terreno calcula los pesos por vértice, con los materiales de barro vegetal y
roca angulosa. El mapa, el minimapa y el impostor usan el mismo shader compartido
de regiones.

`PlanetRelief` levanta los conos sobre una copia en memoria del relieve base antes de
calcular los ríos, las sendas y los poblados. El radio del cono es el 55 % del radio
de la región. Las aldeas se apartan de esa zona. El calor alrededor de la boca
reduce la nieve visible. La caldera alimenta cuatro coladas y las rocas expulsadas
dejan marcas de ceniza y brasas en las laderas. Los detalles del material, los
impactos y el daño se describen en [volcanes activos](volcanoes.md).
Cambiar los centros volcánicos invalida las cachés derivadas del relieve.

Las pruebas `tests/climate/test_climate_graph.gd` y `tests/climate/test_climate_field.gd`
comparan las máscaras del grafo y de la GPU con la CPU. La segunda necesita renderizado.

## Continentes y montañas

En `earth_terrain_base.tres` tres ruidos simplex independientes deforman las coordenadas del
ruido continental de 10 km. Cada eje tiene dos escalas y una amplitud de 600 m. La deformación
en 3D da continuidad al cruzar el meridiano de cierre del mapa. El perfil costero reduce la
pendiente en torno a la cota del mar de esta Tierra, 50 m por debajo del radio de referencia.

`PlanetRelief` hornea ese cálculo y las dos primeras octavas celulares de montaña. Una vez
estabilizada la altura, `_with_ridges` añade crestas de simplex con períodos de 1400, 596 y
254 m sobre la esfera nominal. La contribución empieza a 75 m sobre el mar y llega a su
intensidad máxima a 340 m. La curva `140 n + 56 n²` acentúa las puntas y deja valles más
anchos. Las cumbres pueden ganar hasta 196 m sin añadir evaluaciones de ruido por bloque.

Al explorar, el generador lee las alturas y añade el detalle de la roca a 99, 41 y 17 m
según la máscara de montaña. Los máximos de `FRACTAL_RIDGED` se restan al SDF para que las
aristas sobresalgan. Para regenerar solo esta función se puede ejecutar
`godot --headless --path . -s res://tools/build_terrain_v2.gd -- relief`.
Las claves de caché de ríos, sendas, poblados y mapa incluyen también la base horneada.

## Ríos

La Tierra activa `water_levels` y `river_water` en `data/planet/planet_earth.json`. El
océano cubre el tramo final. El resto del cauce tiene una superficie propia.

- La hidrología calcula el drenaje sobre 1024 × 512 celdas. La lluvia pondera la cuenca
  acumulada. A partir de 0,235 km² se admiten afluentes en las cuencas seleccionadas
  para desembocar, de al menos 0,55 km². El caudal guía la anchura y el trazado en
  cada confluencia. La lluvia favorece las zonas templadas húmedas. La posición de
  los árboles se decide después de generar los ríos.
- `RiverLevels` busca el fondo de cada valle transversalmente sobre el terreno sin
  cuevas. Mide las dos orillas, comparte los nodos de confluencia y propaga las cotas
  aguas abajo. Si una divisoria no permite respetar el límite de corte sin elevar el
  cauce más de 4 m sobre su perfil, se permite una garganta más profunda.
- La red une los ejes, así que un afluente puede recorrer cientos de metros dentro del
  cauce que lo recibe. `RiverLevels._join_banks` pone un nodo donde su eje llega a la
  orilla (a menos de un píxel del mapa de cotas) y desde ahí le da la cota del río. Si
  llega alto, el desnivel queda en un salto en la misma orilla. Los tramos interiores
  siguen excavando, y antes de la orilla el afluente conserva su anchura.
- Cada nodo sin afluentes aguas arriba recibe una laguna de cabecera. El radio de
  referencia es de 30 m (`source_pool_radius`, 0 para desactivarlas). Se prueban
  cinco orientaciones sobre el relieve y se evitan las orillas bajas y los cauces
  vecinos. La laguna se estrecha en las pendientes fuertes. Dos tramos adicionales
  forman la cubeta de agua tranquila y la salida hacia el cauce original.
- `RiverField` guarda la distancia al borde en 16384 × 8192 píxeles R8 y la altura del
  agua sobre el mar en 8192 × 4096 píxeles RF. Esta segunda imagen ocupa 128 MiB.
  Cada píxel toma la cota del cauce con el borde más próximo. Al elegir por el eje, un
  arroyo imponía su cota en la orilla de un río ancho.
  En tramos que pierden al menos 10 m y superan el 25 % de pendiente se concentra el
  desnivel en un salto. Para que la interpolación entre píxeles tampoco remonte, se
  propagan mínimos por las aristas de las celdas que cruza el eje del río.
  Las cuatro esquinas de cada celda del eje central de la laguna comparten cota.
- El tallado parte de esa superficie local, con 3,5 m de profundidad nominal en el
  fondo plano y una ribera de 2,8 m. Dos octavas de ruido de periodo base 16 m
  forman entrantes y salientes en la ribera. El efecto se anula en el fondo plano
  y se desvanece al subir por la ladera. La ladera se empina hacia fuera hasta
  fundirse con el terreno original. El grafo puede omitir el perfil en bloques alejados.
- `RiverWater` descarta las celdas secas y agrupa las restantes en sectores de
  1,5 km. Cada vértice guarda en el alfa la distancia al borde del fondo plano.
  El shader interpola esa distancia y desvanece agua y espuma dentro de la
  ribera, antes de que el terreno vuelva a bajar por el lado exterior. En curvas
  se añade un vértice central para aproximar la interpolación bilineal. Las celdas de
  los saltos se parten en 6 × 6 cuadros y miden la orilla contra los cauces.
  Los ríos y el océano comparten el [material de agua](ocean_water.md#desembocaduras-y-corriente).
  Las cascadas siguen el terreno. Cerca de la cámara se subdivide y deforma
  la superficie para dar [relieve a la caída](ocean_water.md#relieve-de-las-cascadas).
  `RiverField.surface_at` permite consultar el agua sin recorrer la red. El mapa
  mundial etiqueta los afluentes elevados sin modificar las alturas del terreno.
- Las mallas de `RiverWater` (con sus rociones y los pies de los saltos) se guardan en
  `user://maps/<planeta>_river_water.bin` (zstd, 40 MB). La clave lleva la de los ríos y el
  contenido de `river_water.gd`, `river_detail.gd` y `river_field.gd`: tocar cualquiera las
  rehace en la siguiente carga. Hacerlas cuesta 11,8 s y leerlas 0,8 s. Prueba:
  `tests/planet/test_load_caches.tscn`.

## Instancias de ribera

En `planet_earth.json`, `river_band.height_m` mide la altura del suelo sobre
el agua local y `bank_widths` mide la distancia al borde del fondo plano en
anchos de ribera. Las dos máscaras usan los mapas del tallado a resolución
completa.

Las cintas sumergidas crecen entre 0,94 y 2,8 m de profundidad. Las eneas
cruzan la línea del agua, los sauces ocupan la orilla y los abedules aparecen
más arriba. Las rocas con musgo admiten pendientes de hasta 56°. El ruido
de cada especie distribuye los grupos a lo largo del cauce.

Con `understory_lods.single_band`, el instancer siembra cada mata una vez
en la banda de mayor alcance permitida. Las eneas y los sauces se ajustan
al suelo del generador. El shader simplifica la misma mata desde LOD 0 y
estrecha las hojas y los tallos al final del recorrido sin variar su altura.
El fundido va de 60 a 88 m con distancia media o alta, y de 22 a 40 m con
distancia corta. Las cintas sumergidas usan siempre la distancia corta.

## Vegetación de cuevas

Las setas luminosas y el musgo usan `underground_only`. El generador de instancias
filtra los vértices por el peso de la capa 15 (`UndergroundDepth`), calculado tras
tallar los valles, las sendas y los poblados y antes de abrir las cuevas. Así se
conserva la vegetación de una galería que pase bajo una ribera. El grafo
`cave_vegetation_field.tres` solo determina la distribución de manchas de vegetación.

## Comprobaciones

```sh
godot --headless --path . -s res://tests/world/test_river_profile.gd
godot --headless --path . -s res://tests/world/test_world_map_rivers.gd
godot --headless --path . -s res://tests/water/test_water_access.gd
godot --headless --path . res://tests/fauna/test_shore_fish.tscn
godot --headless --path . res://tests/vegetation/test_river_items.tscn
godot --headless --path . res://tests/planet/test_planet_definition.tscn
godot --headless --path . res://tests/planet/benchmark_terrain.tscn
```

Las pruebas cubren el perfil de ambas orillas al nivel del mar y a 125 m de altura,
el mapa mundial, el acceso al agua dulce y la pesca. La última escena prepara la
Tierra con una caché propia (`bench_terrain`). Mide la mediana de tres pasadas de
1024 bloques de 16³ por nivel de detalle, repartidos por la esfera. Comprueba cinco
puntos por tramo en el grafo sin cuevas y en la superficie interpolada. Verifica
la conexión y el nivel de cada laguna. Contrasta el recorte de los vértices y
centros de los triángulos de agua con el perfil del cauce, salvo en los saltos. Muestrea mallas de las dos orillas y del
subsuelo cada 97 tramos y contrasta el filtro de profundidad con el grafo sin cuevas. La medición
de CPU excluye el horneado, el mallado, las colisiones, la vegetación y el renderizado.

## Medición del 18 de diciembre de 2026

Godot 4.6 con el módulo del proyecto, en modo headless. Se comparó la versión inicial
(`d034f767`) con el nuevo generador en la misma máquina. Cada versión utiliza su propio
relieve en las mismas 1024 direcciones, de modo que la mezcla de biomas puede variar.

| Nivel de detalle | Inicial, µs/bloque | Montañas y ríos al nivel del mar | Ríos a distintas cotas | Con lagunas |
| --- | ---: | ---: | ---: | ---: |
| 0 | 802,5 | 550,1 | 550,2 | 558,3 |
| 2 | 822,9 | 571,5 | 571,1 | 579,6 |
| 4 | 1167,7 | 705,6 | 718,1 | 717,3 |
| 6 | 2001,5 | 970,3 | 1013,7 | 994,2 |

La pendiente mediana pasó de 24° a 34° al añadir las aristas al mapa de alturas. Se compararon
los mismos 925 513 puntos que superaban los 250 m sobre el mar antes de añadirlas, en las
filas 1024 a 3071. Se usaron diferencias centrales ajustadas a la proyección esférica.
La cumbre más alta del mapa quedó a 1311 m sobre el mar.

Se mantuvieron los 17 256 tramos originales. Las 549 lagunas de cabecera añaden
1098 tramos. De los 18 354 tramos, 12 682 empiezan más de 10 cm sobre el mar.
De estos, 3064 tienen menos de 6 m de semianchura nominal en el inicio. En la superficie
interpolada, 814 tramos pierden al menos 10 m con pendiente media del 25 % o más.
Varios tramos consecutivos pueden formar un único salto.

De las 91 770 muestras, seis tenían un saliente sobre el eje del río.
En las seis había paso por un mismo lado a 1, 2 y 3 m del eje, tanto en el
terreno como en la consulta del agua. No se detectaron remontes de más de
5 cm entre muestras consecutivas de un tramo. La cota máxima muestreada fue de
433,3 m sobre el mar. El horneado inicial de los ríos tardó 26,2 s y se conserva
en caché. El recorte redujo las celdas de la malla de 321 844 a 287 427. Crear
las mallas de agua costó 2,8 s en la carga de prueba. El recorte dejó visibles
las 600 902 muestras dentro del cauce y ocultó las 198 688 exteriores a la ribera.

En los niveles de detalle 0, 1 y 2, el filtro de vegetación de cuevas descartó los
1 144 589 vértices muestreados a menos de 3 m de la superficie y admitió 61 722
con más de 12 m de roca. Son candidatos previos al filtro de densidad y pendiente.

Los cambios desplazan cauces, sendas y poblados. Para evaluar el mapa completo
conviene empezar una partida nueva.
