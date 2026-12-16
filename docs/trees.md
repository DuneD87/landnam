# Árboles

Pinos, olivos, manzanos y almendros salen del generador **Branching** de la extensión
Tree3D (repositorio `~/ProceduralPlanetItems`, `src/BranchingTree.cpp`). Las palmeras siguen
con el generador de palmera de Tree3D y el impostor en aspa de siempre.

## Generador Branching

Tree3D con `shape = 3`. Sustituye a proctree, que bifurcaba siempre en dos con tubos de
4 lados, ponía un ramillete por punta y regeneraba el árbol con menos niveles en cada LOD
(cada LOD tenía otra estructura).

- **Esqueleto** generado una vez por semilla: tronco (con división en líderes a
  `branch_split_height`), ramas principales repartidas por la copa con la envolvente de
  Weber-Penn (`branch_crown_shape`), y ramas secundarias con filotaxis, curvatura y
  gravitropismo.
- **Tronco** con ensanche de raíz, contrafuertes y lóbulos retorcidos (`branch_gnarl`, olivo);
  las ramas nacen dentro del eje del padre; anillos con transporte paralelo; UV de corteza en
  metros (`branch_bark_tile`).
- **Ramilletes**: tarjetas con la textura de ramita, orientadas hacia fuera de la copa. Sus
  normales se mezclan con las de un elipsoide que envuelve la copa (`branch_crown_normal`).
- **LODs** del mismo esqueleto: menos lados y anillos, ramas finas fuera, y menos tarjetas
  pero más grandes (1 / 0,5 / 0,26 / 0,14 de las tarjetas).

Datos horneados por vértice (los leen `tree_bark`, `tree_foliage` y `tree_wind`):

| Canal | Madera | Tarjeta |
|---|---|---|
| COLOR.r | oclusión (base del tronco, interior de la copa) | oclusión de copa |
| COLOR.g | fase de viento de la rama principal | la de su rama |
| COLOR.b | peso de rama (0 tronco, 1 puntas) | el de su rama + su largo |
| COLOR.a | 1 | aleatorio por tarjeta en [0, 0,9) |
| UV2.x | (altura / altura del árbol)² | igual |
| UV2.y | nivel / 2 | posición a lo largo de la tarjeta |

## Sombreado por matas

`TreeCrownShading` (`scripts/planet/tree_crown_shading.gd`) retoca las mallas que devuelve
`bake_lods()` antes de usarlas: en el juego (`planet.gd`), en el horneado de impostores, en
`tree_designer` y en `test_trees`. No cambia vértices ni formato: el coste en GPU es el mismo.
El código del generador Branching no está en `~/ProceduralPlanetItems` (solo el `.so`), por eso
es un postproceso en GDScript.

- **Matas**: k-medias (semilla fija) de los centros de las tarjetas del LOD0, con la vertical
  estirada (`flatten`) para que las coníferas salgan por pisos. La normal de cada tarjeta se
  mezcla (`normal`, 0,6) con la del campo de metabolas de las matas: cada mata tiene su cara al
  sol y su panza en sombra, en vez de iluminarse la copa entera como una bola. Gira las normales
  20-35° de media.
- **Oclusión**: densidad de hoja del LOD0 en una rejilla (16 celdas en el eje mayor), barrida
  desde 13 direcciones del cielo sin contar la celda propia (con ella, la punta densa de la
  picea salía oscura). La oclusión nueva de cada LOD conserva la distribución de la original
  (misma media: el tono y el relevo al impostor no cambian) ensanchada por `ao_contrast` (1,5) y
  repartida según esa visibilidad. Por LOD y no una tabla común: el LOD2 salía más claro.
  Las ramas (no el tronco) toman parte (`wood_ao`).
- Matas y rejilla salen del LOD0 y valen para todos los LODs. Parámetros por especie en
  `TreeCrownShading.SPECIES` (picea 22 matas y `flatten` 1,9, pino 14 y 1,5, abedul 14 y 1,2,
  frondosas 10 y 1,0).
- Coste de carga: ~110-140 ms por variante (~1,7 s las 14). Cambiar parámetros obliga a
  rehornear los impostores, como los presets.
- Medido con `tree_quality_preview --capture` antes y después: brillo medio de las vistas entre
  −1,3 % y −0,2 % (atardecer −3,6 %, escena muy oscura).

## Presets y herramientas

Los parámetros de cada especie y variante están en `tools/vegetation/tree_presets.gd`.
Flujo al cambiar un árbol:

1. Iterar con `tests/vegetation/tree_designer.tscn -- --tag=x [--only=olive_01]`: hoja por
   árbol con LOD0 a mediodía y a contraluz, vista bajo la copa y LOD1-3, y los triángulos.
2. Escribir los presets en las escenas:
   `godot --headless --path . -s res://tools/vegetation/apply_tree_presets.gd`.
3. Rehornear los impostores (necesita renderer):
   `godot --path . res://tools/vegetation/bake_tree_impostors.tscn`. Todos son caducos y
   hornean además el atlas sin hoja del invierno ([seasons.md](seasons.md)).
4. Si se ha tocado el C++: `scons platform=linux target=template_debug` en
   `~/ProceduralPlanetItems` y copiar `demo/addons/Tree3D/libTree3D.linux.template_debug.x86_64.so`
   a `addons/Tree3D/`. La DLL de Windows del repositorio no se ha recompilado.

`height_m: [min, max]` en `planet_earth.json` fija la altura de cada variante en metros.
`planet.gd` calcula la escala uniforme a partir de su LOD0. Al crecer el árbol también
aumentan el ancho de la copa y el diámetro del tronco.

| Zona | Alturas |
| --- | --- |
| Bosque templado | Pinos de 17 a 29 m y olivos de 6 a 10,5 m |
| Frutales | Manzanos de 4,8 a 8,8 m y almendros de 6 a 9,5 m |
| Costa | Palmeras de 9,5 a 18 m |
| Taiga | Piceas de 17 a 35 m según la variante y pinos de 17 a 26 m |
| Abedulares | Abedules de 11 a 18 m |
| Límite del bosque | Piceas de 2,8 a 5,5 m |

## Distribución

La densidad se aplica por variante. Para conservar una cubierta similar al aumentar la
escala, se reduce la densidad aproximadamente en proporción inversa al cuadrado de la
altura media. Se mantienen las máscaras y las semillas que delimitan los bosquetes.
La posición de cada tronco puede cambiar. Las bandas lejanas usan las mismas densidades.

- En `tree_generator_green`, los tres pinos y los dos olivos aportan 0,002 árboles/m²
  cada uno. En las manchas de bosque templado se pasa de 150 a 100 árboles por hectárea
  antes de aplicar los filtros de terreno.
- La taiga usa 0,0035 árboles/m² por variante, los abedulares 0,00275 y el límite
  del bosque 0,002.
- Manzanos y almendros mantienen sus bosquetes independientes de unos 80 m con
  0,00625 árboles/m² por variante ([estaciones](seasons.md)).
- La transición a la arena usa 0,00135 árboles/m² por variante. En arena
  `tree_generator_sand` emite por vértice con densidad 0,045.

El recorte alfa conserva más bordes de las hojas sin añadir geometría. Con follaje
completo, el umbral se multiplica por 0,76 en la malla y por 0,86 en el impostor.
Las tarjetas sin hoja y la sombra de las ramas desnudas conservan el umbral original.
Las palmeras tienen sus propios materiales de hojas.

## LODs y relevo al impostor

`"tree_lods": {}` en el item activa `Planet._register_tree_item`. Cada árbol se registra
**una sola vez**, en la banda 4 del instancer, con el impostor octaédrico, la colisión, la
tala y los posaderos. El instancer crea un `VoxelInstancerRigidBody` por árbol a menos de
`collision_distance_m` (160 m) con el transform exacto de la instancia, y
`TreeDetailRenderer` (`scripts/planet/tree_detail_renderer.gd`) dibuja la geometría en esas
mismas posiciones. El instancer crea cuerpos en todo bloque cuyo punto más cercano esté a
menos de `collision_distance_m` (200 m), así que todos los árboles hasta el relevo tienen
cuerpo y geometría:

| Distancia al árbol | Malla | Fundido |
|---|---|---|
| < 30 m | LOD0 | 28-32 m |
| 30-57 m | LOD1 | 55-59 m |
| 57-150 m | LOD2 | 140-155 m |
| > 150 m | impostor | hasta ~768 m |

Cada relevo es un tramado complementario sobre **el mismo árbol** (`tree_band_fades` /
`tree_band_discard`): el que sale y el que entra se reparten los píxeles, sin huecos ni
solapes. Antes había una banda cercana aparte y el instancer genera posiciones distintas
en cada item (su semilla lleva el id), así que en el relevo unos árboles se desvanecían y
aparecían otros; además el LOD se elegía por centro de bloque.

`TreeDetailRenderer` indexa los cuerpos en `TreeInstanceIndex` (C++, extensión Tree3D).
Al cambiar los cuerpos o desplazarse la cámara 3 m, reparte los árboles cercanos en MultiMesh
por celda y LOD, con 4 m de margen. Las celdas miden 64 m en LOD0 y LOD1, y 128 m en LOD2.
Solo se suben las celdas que cambian. A baja velocidad se reparten entre los fotogramas
siguientes con un presupuesto de 0,35 ms por fotograma. Si la cámara puede agotar el margen
antes de terminar la subida, se sube todo en el mismo fotograma.

Al vaciarse una celda se libera su buffer y el nodo queda disponible para otra celda de la
misma especie y LOD. Así conserva la malla, los materiales y las sombras de ese nivel. El número
de nodos queda limitado por el máximo de celdas simultáneas de cada grupo a lo largo del viaje.

Ajuste al suelo: las instancias salen sobre la malla del LOD 4, que cerca de la cámara se
separa del terreno que se dibuja (LOD 0) entre −1,6 y +1,6 m. Los generadores de árboles
activan `snap_to_generator_sdf` (`"snap_to_sdf"` en el JSON, 4 m de búsqueda): medido en el
bosque, la base queda entre −0,6 y −0,05 m (los 0,4 m de hundimiento previstos).

El renderizador tiene la interpolación física desactivada (el proyecto la activa): un
MultiMesh interpolado mezcla cada instancia con la del mismo índice en el buffer anterior y,
al rehacer una celda, cada índice pasa a ser otro árbol. Se veía como parpadeo: árboles de
otros tamaños a medio camino entre dos árboles durante un fotograma.

Más allá, items solo de impostores en las bandas 5 y 6 (`_register_far_tree_item`, sin
colisión, tala ni sombra) llevan el bosque hasta ~2,2 km. La banda 4 oculta bloques de 256 m
enteros por la distancia a su centro (su borde era escalonado entre ~550 y ~950 m), así que
cada banda se desvanece árbol a árbol antes de que le falte ningún bloque
(`_tree_band_reach`: alcance menos media diagonal del bloque) y la siguiente entra en el mismo
tramo con el tramado complementario: 506-546 m (4 → 5), 1.053-1.093 m (5 → 6) y final en
2.145-2.185 m, con borde redondo.

Las tres bandas dibujan **los mismos árboles** (`Planet._use_tree_lattice`): el generador usa
`EMIT_FROM_SURFACE_LATTICE`, un modo del fork del módulo (rama `mejoras-landnam`), con la misma
`lattice_seed` (escena + generador) y la misma densidad en las tres. Las posiciones salen de una
rejilla fija con ruido sobre una esfera-cubo centrada en el planeta, no de la malla de cada LOD, y
el filtro de ruido, el giro y la escala de cada árbol salen de su punto. Antes cada banda sembraba
al azar sobre los triángulos de su propia malla: en los relevos de ~500 m y ~1,1 km solo
coincidía el 4,5 % de los árboles y el resto se desvanecía para aparecer en otro sitio. Medido
con la sonda de anillos (`get_instance_transforms_in_sphere`, árbol a < 3 m con la misma escala):
99,5 % a 525 m y 100 % a 1.073 m. Solo varía la altura, que cada banda saca de su malla y corrige
el ajuste al SDF.

- Sembrar así cuesta ~20-30 µs por bloque y especie (5-10 µs la siembra antigua), en los hilos
  de generación; el ajuste al SDF de esos árboles cuesta del orden de milisegundos.
- `far_density` < 1 cambia la rejilla de esa banda y ya no repite los árboles (avisa).
- Cambiar a este modo movió una vez todos los árboles del mundo: en partidas guardadas, los
  talados (guardados por bloque) pueden reaparecer y faltar otros.
- Junto a las 12 aristas de la esfera-cubo y en árboles justo en el límite del filtro de
  pendiente (cada LOD la mide con su malla) puede haber alguna discrepancia suelta.
- Sin el modo (motor sin el fork) se usa la siembra de antes.

- La búsqueda de `snap_to_sdf` se dobla en cada banda: su malla se separa el doble del SDF.
- Se registran después de toda la vegetación (`_register_far_tree_items`). Intercalados
  desplazaban los ids de los items siguientes, y con ellos las posiciones de todos los
  árboles; con ids fuera de la secuencia (10000+) el instancer no generaba ninguno.
- `"tree_lods": {"far_bands": N, "far_density": [..]}`: número de bandas lejanas (2 por
  defecto, 0 las quita) y densidad de cada una respecto al bosque (con menos densidad los
  árboles crecen para cubrir lo mismo).
- Coste: ~0,7 ms de GPU con la banda 6 a 2560×1440 (unos 5 fps quieto, 1-3 en movimiento);
  la banda 4 deja de proyectar sombra desde 546 m. La caja de la banda 6 llega hasta la
  cámara: ~390.000 instancias, casi todas colapsadas fuera de su tramo.
- El bosque solo crece hasta 125 m de altura (`max_height` de `tree_generator_green`): las
  laderas altas lejanas quedan sin árboles.

Un solo item por árbol en la banda 4 no es "solo lejos": el instancer genera sus instancias
en los bloques de LOD 4, que llegan hasta la cámara, así que los mismos árboles existen en
todos los anillos y solo cambia la malla con la que se dibujan.

Para que el impostor tenga el mismo tono que la geometría (medido en la misma vista con
`tree_walk_capture --tone`: ±3 % de color medio a mediodía y al atardecer):

- Texturas de ramita con el color de las zonas transparentes rellenado
  (`tools/vegetation/fill_transparent_color.py`). Tenían negro donde alfa = 0 y Godot solo
  rellena unos píxeles junto al borde: los mipmaps pequeños, que usan el horneado y la
  geometría lejana, salían un ~35 % más oscuros.
- En `fragment()`, `MODEL_MATRIX` de un MultiMesh no incluye el transform de la instancia:
  el impostor recibe la base de cada árbol por varyings para girar las normales del atlas.
  Sin ello la copa se iluminaba como si mirase a la cámara.
- La misma función de luz que el follaje y sombra completa del impostor.

Además: las tarjetas del LOD2 miran más hacia fuera,
conservan el 32 % de tarjetas y los planos cruzados; el impostor no hornea la oclusión en
el color (el shader ya la aplica) y oscurece la corteza, que en la geometría queda a la
sombra de la copa.

En el pase de sombras se descarta una fracción de tarjetas (70 % se quedan cerca, 25 % desde
100 m) y las ramas secundarias a más de 12 m (`tree_shadow_skip`).

Desde el LOD2 (55-59 m) la sombra la proyecta el impostor, un quad visto desde la luz, y la
geometría del LOD2 no proyecta (`TreeDetailRenderer.SHADOW_LODS`, `shadow_fade_in_*` del
impostor, con el mismo tramado con que sale la sombra del LOD1). Sus ~4.400 árboles eran
12 M de primitivas en las cascadas y ~0,6 ms de GPU; en la misma vista elevada con sol bajo
no se distingue. Llevar también el LOD1 al impostor solo ahorraba ~0,1 ms más.

## Impostores octaédricos

`TreeOctaImpostor` (`scripts/planet/tree_octa_impostor.gd`): 8×8 vistas del hemisferio
superior de 192 px (horneadas a 384 px) en dos atlas por árbol,
`textures/planet/vegetation/tree/impostors/<escena>_albedo.png` (color, cobertura) y
`_normal.png` (normal de copa octaédrica en RG, oclusión en B, profundidad en A; importado sin
compresión de normal map y sin `fix_alpha_border`, que reescribía el color donde la profundidad
es 0). El shader `tree_octa_impostor` orienta un quad hacia la cámara (hacia la luz en
el pase de sombras), mezcla las cuatro vistas vecinas y se ilumina con el sol real con el
mismo modelo que el follaje, así que el bosque lejano cambia con la hora como el cercano.

### Horneado desde el LOD2 y profundidad

- Se hornea el **LOD2** (`TreeOctaImpostor.SOURCE_LOD`), la malla a la que releva a 150 m, no
  el LOD0. Las tarjetas del LOD2 son más grandes y miran más hacia fuera: con el LOD0 el
  impostor salía un 11-14 % más estrecho y con ~20 % menos de copa, y la copa encogía al
  cruzar el relevo. Ahora el ancho queda entre +0 y +5 %.
- **Profundidad** (A del atlas de normales): 0,5 es el plano del centro y 1 un radio hacia la
  vista; fuera de la silueta vale 0,5. Cada vista se lee donde el rayo de la cámara cruza su
  plano, corregido con la profundidad del punto (paralaje): las cuatro vistas coinciden en vez
  de superponerse desplazadas. La profundidad se lee una sola vez, en la vista que más pesa
  (en las cuatro costaba +22 % en el bosque visto desde arriba). Las bandas lejanas la apagan
  (`depth_parallax`).
- `LIGHT_VERTEX` lleva la luz y la sombra al punto de la copa en el rayo, no al quad. El quad
  visible está adelantado 0,25 radios y el de sombra pasa por el centro: mirando hacia el sol,
  el impostor entero quedaba a la sombra de su propio quad. Con el sol de frente el pino pasó
  de −7 a −1 niveles de brillo respecto a su LOD2.
- Coste (RX 9070, `--perf` en megaciclos con el reloj leído en cada fotograma, 2 rondas
  alternas): +0,04-0,06 Mc en las tres vistas, unas +0,02 ms.
- Queda: el manzano sale como impostor ~10 % más claro que su LOD2 (sus huecos y tarjetas
  interiores muy oscuros se promedian en el atlas).

### Color y detalle de las copas

La malla y el impostor comparten `shaders/lib/tree_leaf_palette.gdshaderinc`.
La inclinación y la oclusión de copa modulan el color de cada especie con un
gradiente continuo. Una pequeña parte de la luz direccional se difunde hacia
el lado en sombra de las hojas. La contribución se atenúa con la oclusión y
desaparece sin hojas o bajo la nieve.

El impostor decodifica cada normal octaédrica **antes** de mezclar las vistas.
Así dos normales próximas que caen a lados opuestos del pliegue de la
codificación no acaban apuntando hacia arriba al promediar sus canales RG.

La malla desplaza el tono por ramillete con el aleatorio de cada tarjeta. En el
impostor, una máscara de detalle varía por árbol y se filtra con mipmaps.
El efecto se atenúa al mirar en vertical para evitar que gire al pasar sobre la copa.
La máscara se aplica antes de los colores de estación y la nieve. Se desactiva sin hoja.

Las tres bandas comparten `leaf_clusters.res` (R8 de 256 × 256 con mipmaps).
Para modificar el dibujo basta con editar y ejecutar
`godot --headless --path . -s res://tools/vegetation/paint_tree_clusters.gd`.
No hace falta volver a hornear los atlas.

Al mezclar las vistas se anulan gradualmente los pesos por debajo de 0,055 y se da
más peso a la dirección dominante. Cuando varias vistas comparten el peso se reduce
el umbral alfa para mantener las ramas finas, sobre todo en invierno. La sombra
sigue usando una sola vista y prescinde de la máscara de pinceladas.

## Shaders

- `vegetation/tree_bark`: corteza con normal y rugosidad, oclusión horneada, musgo en caras al
  cielo y en la base, variación de tono por árbol.
- `vegetation/tree_foliage` (`lib/tree_foliage_body`): doble cara en todos los LODs (muchas
  tarjetas miran arriba y, con una cara, la copa se vaciaba vista de lado), difuso envolvente,
  transmisión que atraviesa en parte la sombra de la copa, oclusión de copa también sobre el
  sol directo.
- `lib/tree_wind`: inclinación del tronco, oscilación por rama principal (ramas y tarjetas
  comparten fase) y aleteo de tarjetas; relevo de bandas; pase de sombras aligerado.

## Coste medido

GPU, RTX 4080 SUPER, Godot 4.6 Forward+.

Moviéndose por el juego, 2560×1440, mismo recorrido en la versión anterior a los árboles
Branching (8d1d984) y en esta: andando 122 → 122 fps, corriendo 101 → 98, volando 87 → 78
(con 0,01 árboles/m² y la hierba hasta 184 m: 119, 91 y 75). Menos árboles dejan más hierba
a la vista: la banda lejana de la hierba era lo más caro de la vegetación (docs/grass_lods.md).
Lo que queda es sobre todo el pre-pase de profundidad (+0,6-0,8 ms: tarjetas con recorte
alfa y MSAA 2x, con ~10 veces más árboles cerca por los bosquetes) y ~0,25 ms de CPU de
render por ~1.000 draw calls más. Los ~11.000 cuerpos del instancer están congelados (0
activos en la física). Moverse cuesta +3,5-4 ms sobre estar quieto en las dos versiones
(streaming del terreno); no viene del detalle de árboles.

Juego (`tests/lighting/lighting_capture.tscn --views=forest --times=noon --perf`, 1920×1080,
misma vista que antes del cambio, aún con 0,01 árboles/m²): fotograma 5,1-5,4 ms antes y 5,9 ms después, con unas
cuatro veces más árboles en el bosque y la geometría hasta 150 m (con el relevo a 90 m eran
5,3 ms). Vegetación del planeta (fotograma menos el mismo con el instancer y el detalle
ocultos): 1,17 → 1,79 ms.

Bosque plano de prueba (`tests/vegetation/tree_quality_preview.tscn -- --perf`, 2560×1440, solo
árboles, sin máscara de bioma: bosque en el ~70 % del terreno hasta el horizonte):

| Vista | Antes (29.052 árboles) | Después (288.029 árboles) |
|---|---:|---:|
| A ras de suelo | 1,30 ms | 2,17 ms |
| Elevada (25 m) | 1,36 ms | 1,29 ms |
| Alta (90 m) | 1,05 ms | 0,50 ms |

Descartado: tarjetas con un polígono de 8 lados ajustado al alfa. Quitaban un 20 % de
píxeles pero costaban 0,4 ms más en el bosque: el coste está en los vértices de miles de
tarjetas, no en los píxeles.

## Pruebas

`tests/vegetation/test_trees.tscn` (headless): forma, presupuesto de triángulos por LOD,
silueta estable, datos por vértice, normales de copa, atlas presentes, registro en una sola
banda y fundidos encadenados LOD0 → LOD1 → LOD2 → impostor. Capturas de comparación:
`tree_quality_preview.tscn` (`--capture`, `--lineup` con figura de 1,8 m, `--relay` con el
LOD2 junto al impostor a 110 m y un recorrido cruzando el relevo) en `build/tree_quality/`.

`tree_walk_capture.tscn` recorre el bosque del juego real en PLAYING (con el origen flotante
activo) y guarda fotogramas en `build/tree_walk/`. En cada uno imprime `DIAG`: árboles a
menos de 88 m sin geometría (`missing`), geometría sin árbol (`ghosts`) y cuerpos que se han
movido; los tres deben ser 0. `EVENTS` lista los cuerpos que el instancer crea y destruye.

## Texturas de corteza

CC0 de Poly Haven (polyhaven.com), 1k, color, normal (OpenGL) y rugosidad: `pine_bark`
(pino), `tree_bark_03` (olivo), `trident_maple_bark` (manzano) y `jolcham_oak_bark_01`
(almendro), en `textures/planet/vegetation/tree/trunk/bark_<especie>_*.jpg`.
