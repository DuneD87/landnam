# Árboles

Pinos, olivos, manzanos, almendros, piceas, abedules y los árboles de la jungla (ceibas, caobas y
yarumos, [más abajo](#jungla)) salen del generador **Branching** de la extensión
Tree3D (repositorio `~/ProceduralPlanetItems`, `src/BranchingTree.cpp`). Las palmeras siguen
con el generador de palmera de Tree3D, pero comparten con ellos shaders, relevos de LOD,
impostor octaédrico y bandas lejanas ([Palmeras](#palmeras)).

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
- **Contrafuertes** (`branch_buttress`, 0 por defecto): el ensanche de la raíz se concentra en un
  tablón fino por lóbulo (`branch_root_lobes`), con alcance (×0,55-1,15) y altura (×0,6-1,1)
  distintos en cada uno; entre tablones queda el tronco casi limpio. La falda hasta
  `branch_flare_height` × 1,1 va en un tubo aparte con 10 / 5 / 3 / 2 lados por tablón según el LOD
  y 12 / 6 / 3 / 2 anillos; su último anillo se apoya en el polígono del tronco de encima, sin
  rendijas. Normales de la superficie real (las aletas se iluminan de lado), no las radiales.
- **Separación de anillos** (`branch_ring_spacing`, 1 por defecto): multiplica la de la madera. Va
  en metros sin escalar, así que en los árboles grandes de ramas largas y rectas se gastaban miles
  de triángulos en anillos que no doblan nada.
- **Lianas y enredaderas** (`branch_lianas` y `branch_climbers`, 0 por defecto), con su propio
  generador aleatorio y añadidas después de calcular la copa, así que el resto del árbol no cambia:
  - Las lianas cuelgan de las ramas principales, entre el 30 y el 85 % de su largo
    (`branch_liana_length` es el largo máximo como fracción de la altura). Salen de lado y caen con
    una S suave.
  - Las que bajan de 0,8 m se clavan en el suelo y su peso de viento baja a 0 abajo.
  - Una de cada tres hace un bucle hasta otra rama. Su comba queda por encima del 45 % de la base
    de la copa.
  - Las enredaderas suben rectas por el hueco entre dos contrafuertes y luego dan vueltas al fuste
    (paso de 2,5-4 m sin escalar) hasta la base de la copa.
  - Las dos llevan tarjetas de hoja: `branch_vine_leaves` por metro, de `branch_vine_leaf_size` m.
    Usan su propio "fuera" (horizontal en las lianas, radial al fuste en las enredaderas) en vez de
    la normal de la copa, que debajo de ella mira al suelo.
  - Tubos de 4 / 3 lados en LOD0 / LOD1, con anillos cada 0,8 m en las colgantes, 0,5 m en los
    bucles y 0,45 m en las enredaderas, y el doble en LOD1. Desde LOD2 no se dibujan: son más finas
    que un píxel. Sus hojas siguen en todos los LODs y en el impostor.
  - Grosor: `branch_liana_radius`, sin pasar del 90 % de la rama de la que cuelgan.
- Con los parámetros nuevos a su valor por defecto la malla es idéntica a la de antes (comprobado
  con un hash de vértices, colores e índices de los 14 árboles del resto de biomas).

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
| Jungla | Yarumos de 15 a 24 m, caobas de 22 a 34 m, ceibas de 38 a 52 m y palmeras de orilla de 10 a 23 m |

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
  `tree_generator_sand` siembra 0,0002 palmeras/m² por variante (una cada ~50 m entre las
  dos). Antes emitía por vértice de la malla de LOD 4 (0,045 por vértice cada 16 m, unas
  0,00018/m²) y no podía usar la rejilla de siembra de las bandas.

El recorte alfa conserva más bordes de las hojas sin añadir geometría. Con follaje
completo, el umbral se multiplica por 0,76 en la malla y por 0,86 en el impostor.
Las tarjetas sin hoja y la sombra de las ramas desnudas conservan el umbral original.
Las palmeras usan el mismo `tree_foliage` con su textura de fronda (umbral 0,5).

## Jungla

Bosque amazónico en las regiones `jungle` ([terrain_generation.md](terrain_generation.md)), por
pisos:

- **Dosel**: `mahogany_01` y `mahogany_02` (caoba).
  - Fuste alto y limpio, con musgo y contrafuertes cortos (`buttress` 0,6).
  - La copa empieza a 2/3 de la altura. Es ancha y plana, de hoja pinnada brillante y oscura
    (`twig_mahogany.png`), con las hojas en racimos al final de las ramas (`leaf_start` 0,5).
  - Seis lianas y dos enredaderas.
  - `jungle_canopy`, 0,0017 árboles/m² por variante desde 10 m sobre el mar: con copas de ~20 m
    de ancho el dosel queda cerrado. Sustituyen a los olivos que había de forma provisional.
- **Emergentes**: `kapok_01` y `kapok_02` (ceiba), fuste recto, liso y gris, tablones de raíz de
  hasta ~6 m (`buttress` 0,85, `root_flare` 4, seis o cinco tablones) y copa en sombrilla ancha y
  plana muy por encima del dosel, de hoja oscura (`albedo_tint` 0,6 / 0,74 / 0,58). Lleva nueve
  (siete) lianas largas y dos enredaderas. `jungle_emergent`, 0,00011/m² por variante (unas dos
  por hectárea), pendiente hasta 22°.
- **Yarumo** (cecropia), `cecropia_01` y `cecropia_02`: el pionero de los claros.
  - Fuste delgado, blanquecino y anillado, sin ramas hasta el 60 % de la altura.
  - Seis o siete ramas en candelabro que se curvan hacia el cielo (`l1_gravity` 1,5). En cada
    punta lleva una roseta de hojas peltadas en estrella con el envés plateado
    (`twig_cecropia.png`).
  - Copa abierta: se ve el cielo entre las rosetas.
  - Sin lianas.
  - Generador `jungle_cecropia`: 0,0016/m² por variante en manchas de ruido (frecuencia 0,012),
    desde 4 m sobre el mar.
- **Palmeras**: solo en la orilla, entre 1 y 14 m sobre el mar (`jungle_palms`, 0,003/m² por
  variante); el perfil costero es suave y la franja de cota es una franja de costa.
- **Perennes**: `deciduous` falso en follaje y corteza; no tienen atlas de invierno.
- **Madera al talarlos**:

  | Árbol | Vida | Madera |
  |---|---:|---:|
  | Ceiba | 250 | 10-16 |
  | Caoba | 160 | 6-10 |
  | Yarumo | 90 | 3-6 |

- Diseñados a 16, 13 y 12 m y escalados por `height_m`. El generador cuenta los anillos en metros
  sin escalar.
- La ceiba lleva `ring_spacing` 2,4 para que quepan las lianas: la madera de las ramas finas era la
  mayor parte de sus triángulos.
- Triángulos por LOD, dentro del presupuesto de `test_trees`:

  | Árbol | LOD0 | LOD1 | LOD2 | LOD3 |
  |---|---:|---:|---:|---:|
  | Ceiba | ~10 500 | 3 650 | 1 150 | 440 |
  | Caoba | 8 100-9 600 | 3 000-3 400 | 1 050-1 250 | 420-450 |
  | Yarumo | ~2 400 | 950 | 290 | 80 |
- Ramitas pintadas por código (`tools/vegetation/paint_tropical_twigs.gd`, como
  `paint_cold_twigs.gd`):
  - ceiba: hojas palmeadas de 5-7 folíolos en ramos;
  - caoba: hojas pinnadas;
  - yarumo: roseta de hojas peltadas de 8-10 lóbulos, escorzadas, con el haz oscuro y el envés
    plateado en las que cuelgan.

  Después, `fill_transparent_color.py`.
- `tree_designer` añade una toma de la base de cerca para las especies con contrafuertes.

## LODs y relevo al impostor

`"tree_lods": {}` en el item activa `Planet._register_tree_item`. Cada árbol se registra
con un item principal en la banda 4 del instancer, con el impostor octaédrico, la colisión, la
tala y los posaderos. El instancer crea los cuerpos de los bloques cuyo punto más cercano
está a menos de `collision_distance_m` (200 m). `TreeDetailRenderer` dibuja la geometría
con la transformación exacta de cada `VoxelInstancerRigidBody`. Las distancias se miden
desde la cámara hasta la base del árbol.

| Malla que sale | Fundido nominal | Desplazamiento por árbol | Intervalo total |
|---|---:|---:|---:|
| LOD0 | 25–35 m | ±6 m | 19–41 m |
| LOD1 | 51–63 m | ±11 m | 40–74 m |
| LOD2 | 132–163 m | ±26 m | 106–189 m |
| Impostor de la banda 4 | 285–325 m | ±32 m | 252–357 m |
| Impostor de la banda 5 | 609–649 m | ±65 m | 544–714 m |
| Impostor de la banda 6 | 1.258–1.298 m | ±130 m | 1.129–1.428 m |

El **intervalo total** abarca los cambios de todos los árboles. Cada copa conserva
la duración del fundido nominal. Antes, al volar, los árboles a la misma distancia
cambiaban a la vez y se veían círculos en expansión. Ahora `tree_lod_phase` calcula
un valor entre −1 y 1 con el giro y la escala de la instancia. Se conserva al mover
el origen flotante o reconstruir un MultiMesh. El tronco, las hojas, el impostor y
la sombra usan ese mismo valor. Se multiplica por `TreeDetailRenderer.LOD_SPREAD`
o por el 10 % del extremo nominal de la banda lejana (`Planet.FAR_TREE_SPREAD`).

**LOD0 → LOD1 → LOD2: la hoja se transforma** (`TreeCrownShading._bake_morph`, `lod_morph` en
`tree_foliage_body`). El generador deja en cada LOD un subconjunto exacto de las tarjetas del
anterior: mismo ancla, dirección y aleatorio, más grandes y algo giradas sobre su eje. Cada vértice
de LOD0 y LOD1 guarda dónde acaba en el siguiente (CUSTOM0 desplazamiento y turno, CUSTOM1 normal y
fase del aleteo, CUSTOM2 oclusión y pesos de viento). En el tramo, las tarjetas que siguen crecen y
las que sobran se recogen por turnos en su rama. Las mallas se cambian al final, cuando ya son
iguales: 0,0 % de la copa cambia más de 12 niveles en ese fotograma (≤ 0,5 % con viento 1,5; manzano,
picea, ceiba y yarumo). Solo se dibuja una de las dos mallas de hojas.

La madera, las palmeras (cada LOD tiene otras frondas), la última sombra de geometría y el paso al
impostor usan un tramado complementario sobre **el mismo árbol** (`tree_band_fades` /
`tree_band_discard`): el que sale y el que entra se reparten los píxeles, sin huecos ni solapes.

El `discard` del tramado va **después** de leer las texturas. Antes iba al principio: al
descartar un píxel del bloque de 2 × 2, las derivadas de los vecinos quedaban sin definir, el
impostor leía el mipmap más pequeño y su alfa no pasaba el corte. A mitad del relevo de 147 m la
copa perdía el 57 % de sus píxeles y el árbol parecía desaparecer y volver. Ahora conserva el
99-100 %. Afectaba a todos los relevos del impostor, también a su sombra y a las bandas lejanas.

Antes había una banda cercana aparte y el instancer genera posiciones distintas
en cada item (su semilla lleva el id), así que en el relevo unos árboles se desvanecían y
aparecían otros; además el LOD se elegía por centro de bloque.

`TreeDetailRenderer.LOD_FADES` sitúa los centros nominales de los tres relevos en 30, 57 y
147,5 m. Al avanzar directamente hacia el tronco a 45 m/s, los fundidos duran 0,22,
0,27 y 0,69 s (unos 13, 16 y 41 fotogramas a 60 Hz). Antes duraban unos 5, 5 y 20
fotogramas. Las celdas, el tronco, las hojas y la entrada de la sombra del impostor
usan los mismos límites. Al ensanchar el tramo se dibujan ambas mallas durante más
tiempo y el tramado puede apreciarse de cerca.

La primera prueba comparó el pino y el manzano antes de escalonar los cambios.
Se mantuvieron fijos el encuadre y el viento y se desplazó el fundido en pasos de 0,75 m. En capturas de
640 × 480, el pico de píxeles que cambiaron más de 12 niveles de luminancia entre
dos fotogramas bajó un 58 % en LOD0 → LOD1, un 65 % en LOD1 → LOD2 y un 49–50 %
en LOD2 → impostor. Este ensayo aísla el cambio de malla del movimiento de cámara.

Con la RX 9070 y la sonda de `cave_test_02` descrita abajo, la mediana de GPU del
fotograma completo pasó de 7,804 a 7,846 Mc en la ladera, de 9,667 a 9,837 Mc en el
bosque y de 9,626 a 9,788 Mc desde arriba. Coincidieron las 36.564 posiciones del
muestreo de la ladera. Las bandas lejanas mantienen su fundido de 40 m.

Al escalonar los cambios se repitió la prueba con las mismas 36.564 posiciones.
En la ladera había 924 árboles de la banda 4 entre 106 y 189 m. Se calculó en cada
uno la variación de `smoothstep` entre su distancia −0,5 m y +0,5 m y se sumó por
franjas de 4 m con origen en 147,5 m. La franja más cargada pasó del 19,6 % al
10,1 % del cambio total de LOD2 a impostor. Esa medida indica cuánto se concentra
el cambio en un radio. En las capturas con cámara fija (`--rings`), el pico total
de píxeles que variaron más de 12 niveles quedó parecido (42.119 y 42.375).

En la RX 9070 las medianas de GPU pasaron de 7,846 a 8,082 Mc en la ladera
(+3,0 %), de 9,837 a 10,307 Mc en el bosque (+4,8 %) y de 9,788 a 9,971 Mc desde
arriba (+1,9 %). En el vuelo de 780 m, las nueve comprobaciones con el intervalo
ampliado dieron cero árboles en bloques ocultos. A 45 m/s con límite de 100 FPS
se registraron 1.723 fotogramas frente a 1.684 antes. El límite impide deducir
de este último dato el coste de GPU.

`TreeDetailRenderer` indexa los cuerpos en `TreeInstanceIndex` (C++, extensión Tree3D).
Al cambiar los cuerpos o desplazarse la cámara 3 m, reparte los árboles cercanos en MultiMesh
por celda y LOD. `lod_range` cubre el intervalo total más 4 m de margen. El LOD2
llega así a 193 m, dentro de los 200 m de los cuerpos. El shader descarta la geometría
fuera de su intervalo individual antes de calcular el viento y el clima.
Las celdas miden 64 m en LOD0 y LOD1, y 128 m en LOD2.
Solo se suben las celdas que cambian. A baja velocidad se reparten entre los fotogramas
siguientes con un presupuesto de 0,35 ms por fotograma. Si la cámara puede agotar el margen
antes de terminar la subida, se sube todo en el mismo fotograma.

Al vaciarse una celda se libera su buffer y el nodo queda disponible para otra celda de la
misma especie y LOD. Así conserva la malla, los materiales y las sombras de ese nivel. El número
de nodos queda limitado por el máximo de celdas simultáneas de cada grupo a lo largo del viaje.

La malla del LOD 4 se separa del terreno cercano (LOD 0) hasta 1,6 m en el bosque.
Los generadores de árboles activan `snap_to_generator_sdf` (`"snap_to_sdf"` en el JSON)
para ajustar las bases al suelo antes de aplicar el hundimiento del tronco.

El renderizador tiene la interpolación física desactivada (el proyecto la activa): un
MultiMesh interpolado mezcla cada instancia con la del mismo índice en el buffer anterior y,
al rehacer una celda, cada índice pasa a ser otro árbol. Se veía como parpadeo: árboles de
otros tamaños a medio camino entre dos árboles durante un fotograma.

### Relevos en vuelo

Las bandas 5 y 6 añaden impostores sin colisión ni tala. `_tree_band_reach` reserva
40 m para el fundido nominal. Con bloques de 512 m en la banda 4, su extremo se
calcula como 48 × 16 − 512 × √3 / 2 = 324,6 m. La última banda también se desvanece
cuando se reduce la opción de distancia del bosque.

El alcance de diseño de 768 m y el corte del instancer eran distintos. Con Clipbox y
detalle medio, el motor usa `lod_distance + secondary_lod_distance × 2^banda`, es decir,
496, 944 y 1.840 m al **centro** del bloque. El ratio 1 con `hide_beyond_max_lod`
ocultaba a la vez los cuatro slots de malla de todos los árboles de ese bloque. Los
datos seguían presentes en `get_instance_transforms_in_sphere`. En el vuelo sobre
`cave_test_02` el centro del bloque (19, 14, −17) cruzó los 944 m en la banda 5.
Los de (39, 28, −34), (38, 28, −34) y (39, 27, −34) cruzaron los 496 m en la banda 4.
En los cuatro casos apareció una zona entera de bosque de un fotograma al siguiente.

`Planet._set_tree_block_range` usa `mesh_lod_range_from_bounds` del fork voxel. El
motor mide hasta el punto más cercano de la caja del bloque. El alcance en metros
cubre el fundido más tardío de la banda, el ajuste a la superficie y 8 m para
el barrido del instancer. Los cuatro slots usan el mismo impostor y ratio 1. Con
motores anteriores se suma media diagonal para medir desde el centro. Si el ratio
necesario supera el máximo de 2 se deja el corte al shader. El quad comparte sus
cuatro vértices y el shader omite clima, vistas y paralaje fuera de la banda.

`Planet._use_tree_lattice` usa `EMIT_FROM_SURFACE_LATTICE` del fork `mejoras-landnam`.
La semilla de la escena y el generador y la densidad determinan los puntos de una rejilla
sobre la esfera. Los filtros, el giro y la escala usan aleatorios por punto. La rejilla
por sí sola fija la dirección del tronco, pero cada malla corta el rayo a una altura y
con una normal distintas. En laderas, el filtro de superficie descartaba puntos antes
de ajustar la altura y el umbral de pendiente aceptaba árboles distintos a cada lado.

Con `snap_to_sdf` el módulo ajusta el punto sobre el rayo radial **antes** de evaluar
el grafo de densidad. Las muestras están ancladas a radios múltiplos de 4 m. La búsqueda
de 4, 8 y 16 m se amplía a 6, 10 y 18 m para cubrir el redondeo, con 4, 6 y 10 muestras.
Para los candidatos que pasan el filtro, el módulo estima la pendiente del SDF con
cuatro muestras en tetraedro, a la misma escala en todas las bandas. El trabajo ocurre en los hilos de generación de bloques. Los impostores usan
la banda de siembra del árbol principal al construir el grafo, incluidos los claros
de sendas y poblados. El LOD de dibujo y el alcance de búsqueda del SDF sí varían.

- Con `far_density < 1` cambia la rejilla y se pierde la correspondencia.
- Los bloques modificados de partidas anteriores pueden conservar la distribución previa.
  Al regenerar un bloque, algunos árboles cambian de sitio o pasan el filtro de otra forma.
- Pueden quedar diferencias junto a las aristas de la esfera-cubo, en superficies con
  varios cruces del rayo, fuera del alcance de búsqueda o cerca de un umbral de filtrado.
- Sin el modo (motor sin el fork) se usa la siembra de antes.

- Los items lejanos se registran después de toda la vegetación (`_register_far_tree_items`). Intercalados
  desplazaban los ids de los items siguientes, y con ellos las posiciones de todos los
  árboles; con ids fuera de la secuencia (10000+) el instancer no generaba ninguno.
- `"tree_lods": {"far_bands": N, "far_density": [..]}`: número de bandas lejanas (2 por
  defecto, 0 las quita) y densidad de cada una respecto al bosque (con menos densidad los
  árboles crecen para cubrir lo mismo).
- El límite de 125 m de `tree_generator_green` solo se aplica al bosque templado.
  La taiga tiene su propio límite de 650 m.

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

En el relevo de 51–63 m (±11 m) el impostor recoge la sombra con un quad visto desde la luz.
La geometría del LOD2 no proyecta (`TreeDetailRenderer.SHADOW_LODS`, `shadow_fade_in_*` del
impostor, con el mismo tramado con que sale la sombra del LOD1). Sus ~4.400 árboles eran
12 M de primitivas en las cascadas y ~0,6 ms de GPU; en la misma vista elevada con sol bajo
no se distingue. Llevar también el LOD1 al impostor solo ahorraba ~0,1 ms más.

## Palmeras

`palm_01` y `palm_02` (Tree3D, `shape = 1`) van por el mismo camino que los Branching:
`"tree_lods": {}` en sus cuatro entradas (arena y transición), detalle LOD0-2 por árbol con
los relevos tramados, impostor octaédrico horneado desde su LOD2 y bandas 5 y 6. Antes
cambiaban de malla por bloque a 270, 460 y 768 m con el impostor en aspa, sin relevos por
árbol y sin bandas lejanas: en la costa se veían saltar y desaparecer donde el resto del
bosque seguía hasta ~1,3 km.

- **Datos por vértice**: el generador de palmera solo da posición, normal y UV.
  `PalmVertexData` (`scripts/planet/palm_vertex_data.gd`, llamado desde
  `TreeCrownShading.bake_lods`) añade los canales de la tabla de arriba: oclusión
  (pie del tronco 0,62, tronco bajo el penacho 0,68, base de cada fronda 0,5 hasta 1 en la
  punta, frondas que cuelgan bajo el ápice ×0,8), fase por fronda según su rumbo (las
  frondas de dos LODs que apuntan al mismo sitio se mueven igual en el relevo), peso de
  viento t^1,5 a lo largo de la fronda, aleatorio por fronda y UV2. Cada fronda es una
  componente conexa; en las plegadas (LOD0-1) se unen además las dos mitades, que duplican el
  vértice del raquis. El tronco sale con los triángulos al revés que la corteza Branching
  (el material viejo llevaba `cull_mode = front`) y se invierten.
- **Materiales**: `tree_bark` con `bark_default.jpg` un poco más cálida y sin musgo;
  `tree_foliage` perenne con `shadow_card_keep_near/far = 1`: son pocas frondas y grandes, y
  quitar el 30-75 % de tarjetas de la sombra dejaba huecos enteros.
- **Textura** `palm_leaf.png`: el fondo no era transparente sino alfa 10-100 con un azul
  ruidoso. Con el recorte a 0,42 pasaban motas del fondo y en los mipmaps el azul y su
  cobertura se mezclaban con la hoja. Ahora solo queda la hoja (componente conexa desde su
  núcleo opaco y 6 px de borde), con el color de los bordes rellenado desde la hoja y recortada
  a su ancho: el 31,8 % central de la imagen, a 512 × 1024. `palm_frond_width` pasa de 3,0 a
  0,955 (×0,318) para que la fronda mida lo mismo; cada tarjeta descarta un 70 % menos de
  píxeles.
- **Forma**: las frondas caían casi a plomo (`palm_frond_droop` 0,8 y 0,92, `tilt_spread`
  1,45 y 1,3, y en `palm_01` `age_droop` 0,6): las viejas bajaban hasta 1,3 veces su largo bajo
  el ápice y de lado la copa parecía mustia. Ahora salen hacia arriba, se arquean
  (`palm_frond_arch` 0,2) y caen por la punta: `droop` 0,45 y 0,5, `tilt_spread` 0,6 y 0,7,
  `age_droop` 0,5 en `palm_01`; `palm_02` con `tilt` 0,3, `age_spread` 0,6 y 14 frondas (10).
- **LODs**: `PalmVertexData.LOD_QUALITY` = 1 / 0,6 / 0,45 / 0,15. Con el 0,35 de
  `bake_lods()` el LOD2, del que se hornea el impostor, se quedaba con 4-5 frondas ensanchadas
  ×1,6 y de lejos parecían palas. Ahora 7-8 frondas, ~180 triángulos, con `lod_twig_scale_2`
  1,25.
- **Colisión**: cilindro desde el suelo como los Branching, hasta media altura (el estípite
  se curva 2-3 m hacia el ápice).
- **Impostores**: `bake_tree_impostors` recorre `Presets.impostor_scenes()` (los Branching y
  `PALM_SCENES`). Sin los atlas de `palm_0x` la palmera cae al aspa vieja, que no tiene
  relevos y se vería encima del detalle.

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
  (en las cuatro costaba +22 % en el bosque visto desde arriba). El parámetro
  `depth_parallax` permite desactivarla en las bandas lejanas.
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

## Caché de los árboles generados

Crear un Branching cuesta unos 1,3 s: la extensión lo genera al instanciar la escena
(~0,4 s) y otra vez al duplicarla (~0,7 s), y luego va el sombreado por matas (~0,14 s).
`scripts/planet/tree_cache.gd` guarda el resultado (LODs, materiales, colisión y escena de
tala) en `user://maps/trees/<escena>-<huella>.res` y las cargas siguientes lo leen en ~2 ms.
Son 22 ficheros y 7 MB. Los posaderos se calculan en cada carga a partir de la malla.

La huella incluye el contenido de la escena, la librería de Tree3D, `tree_crown_shading.gd`,
`palm_vertex_data.gd` y la versión del motor. Al cambiar cualquiera se genera otra vez y se
borra el fichero anterior. Si cambia lo que guarda `Planet._build_tree_packed_scene`, hay que
subir `TreeCache.VERSION`. Borrar la carpeta es seguro. Prueba:
`tests/planet/test_load_caches.tscn`.

Medido el 22 de diciembre de 2026 en `NewVillageTest`: preparar las mallas de los 125 items
de vegetación pasa de 36,6 s (sin caché) a 1,4 s.

## Grafos de densidad en hilos

Compilar un grafo de densidad recorre enteras todas sus imágenes (relieve, ríos, claros de
sendas y poblados): 0,2-0,7 s cada uno. `Planet._compile_density_graphs` monta los de toda la
vegetación antes de registrar el primer item y los compila en el `WorkerThreadPool`.
`_build_generator` espera al suyo y lo asigna con `set_precompiled_noise_graph`. Los items se
registran en el mismo orden, con los mismos ids y semillas.

El LOD solo cambia el grafo de los generadores con `trail_clearance`; los demás comparten uno
en todas sus bandas (`_density_graph_key`). Si otra opción pasa a depender del LOD en
`_build_density_graph`, tiene que entrar en esa clave. Los grafos que siguen siendo el recurso
del disco (setas y musgo de cueva, sin imágenes) y los motores sin el fork se compilan como antes.

Medido el 22 de diciembre de 2026 en `NewVillageTest`, con las otras cachés ya hechas: de 113
compilaciones a 84, la vegetación de 26,8 a 8,1 s y el primer frame de 46,4 a 29,7 s. Las dos
versiones acaban con las mismas 321 610 instancias, iguales en cada uno de los 218 items.
Prueba: `tests/planet/test_planet_definition.tscn`.

## Coste medido

### Optimización de carga e impostores (16 de diciembre de 2026)

En `cave_test_02` los 60 generadores de árboles usan siete grafos de densidad.
`Planet` conserva el grafo por nombre de generador y banda de siembra durante una
carga. El fork voxel (`66993f27`) lo comparte con `set_precompiled_noise_graph`.
Cada item conserva su propio generador con su semilla, escala y ajuste al SDF.
Con motores anteriores se sigue compilando por item. Preparar los 60 generadores en
la misma partida costó 20,13 s sin caché y 2,40 y 2,33 s con ella. Estos tiempos
cubren solo la construcción de los generadores. Coincidieron las 36.564 posiciones
de las tres bandas muestreadas en un radio de 700 m en la ladera.

El shader transmite una sola celda del atlas y reconstruye las tres vecinas en
el fragmento. Para las sombras elige la vista de mayor peso en el vértice y solo
calcula las coordenadas de esa vista. Conserva las cuatro vistas para el color.
Comparación alternando los dos shaders en la misma partida con la RX 9070, 1920 × 1080
a escala 0,65. Mediana de tres series de 200 fotogramas por vista y versión.

| Vista | Antes (Mc) | Después (Mc) | Variación |
|---|---:|---:|---:|
| Ladera | 7,953 | 7,732 | −2,8 % |
| Bosque | 9,987 | 9,711 | −2,8 % |
| Alto | 9,873 | 9,634 | −2,4 % |

Se repitieron los 781 fotogramas sobre la cresta y el valle y el vuelo a 45 m/s.
Las nueve muestras de bloques dieron cero árboles ocultos dentro de su tramo.

### Vuelo en cave_test_02 (16 de diciembre de 2026)

Godot 4.6 Forward+, RX 9070, 1920 × 1080 con escala 0,65. Se comparó `ed9ed2ca`
y el módulo `9165f023` con el ajuste de siembra `6f7f6e89` y de bloques `f6135127`.
Ambas pruebas conservaban el cambio local de sombra y paralaje de la banda 5.
Cada valor es la mediana de tres medianas de 200 fotogramas con la cámara fija,
tras 35 de calentamiento por serie. Megaciclos por fotograma del viewport completo,
`ms GPU × MHz / 1000`, leyendo `freq1_input` de la GPU por fotograma. Para esta
comparación se excluyó la repetición que coincidió con el enlazado LTO del editor.

| Vista | Antes (Mc) | Después (Mc) | Variación |
|---|---:|---:|---:|
| Ladera | 7,831 | 7,985 | +2,0 % |
| Bosque | 9,961 | 10,079 | +1,2 % |
| Alto | 9,926 | 9,863 | −0,6 % |

Ampliar el corte por centro en media diagonal costaba 8,200 Mc en la ladera.
La prueba de GPU en pausa no mide el trabajo adicional de CPU al generar bloques.

En la ladera se buscaron parejas de la misma semilla a menos de 3 m sobre la esfera.
En el relevo 4 → 5 quedaron sin pareja 93 de 606 árboles antes y 0 de 570 después.
En sentido inverso quedó 1 de 571, fuera de pantalla. En el 5 → 6 se pasó de
332 de 1.439 a 0 de 1.239. Forzando cada extremo del fundido en el mismo encuadre,
el mayor cambio absoluto de luminancia media en cuadros de 30 × 30 píxeles bajó
de 38,69 a 1,65 sobre 255 en el 4 → 5 de la ladera y de 37,47 a 1,62 en el 5 → 6
del bosque. El de LOD2 → impostor en la ladera se mantuvo en 8,8.

En 781 fotogramas de vuelo se comprobaron los bloques cada 90 m. Antes se hallaron
entre 3.633 y 8.947 árboles dentro de su tramo en bloques ocultos por muestra,
contando todas las direcciones. Después fueron cero en las nueve muestras. Para
aislar el corte se repitió la ruta con la siembra ya alineada y la cámara en la
misma posición. En las zonas afectadas se contaron cuadros de 24 × 24 píxeles
con más de 8 niveles de cambio de luminancia media entre fotogramas de 960 × 540.

| Avance en la toma alineada | Zona (coordenadas en píxeles) | Corte por centro | Corte por caja |
|---|---|---:|---:|
| 319 → 320 m | y de 120 a 335 | 24 | 0 |
| 477 → 478 m | y de 120 a 335 | 12 | 0 |
| 527 → 528 m | x ≥ 480, y de 336 a 527 | 58 | 0 |
| 587 → 588 m | x < 384, y de 336 a 527 | 35 | 2 |

Los dos cuadros del último tramo también cambian en los fotogramas anterior y
posterior. El punto de partida de la cámara puede variar unos metros al cargar.
En el vuelo original los mismos cruces fueron a los 314, 472, 522 y 585 m.

### Mediciones anteriores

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

Para repetir la prueba de `cave_test_02` con el editor del fork y **ventana**, desde la
raíz del proyecto, ejecutar lo siguiente y conservar `build/tree_bands/` entre variantes.

```bash
timeout 420 /home/drive/godot-build/godot/bin/godot.linuxbsd.editor.x86_64 \
  --path . --audio-driver Dummy --windowed --resolution 1920x1080 --max-fps 100 \
  res://tests/vegetation/tree_band_capture.tscn -- --load=cave_test_02 --flight --ridge --live
```

La opción `--load=cave_test_02` precarga el terreno correcto aunque se haya jugado a
otra partida. Cargar una partida cambia la selección de «Continuar». Para evitarlo,
usar una copia aislada de los datos de usuario con `XDG_DATA_HOME`.

La sonda espera a que las tres bandas tengan árboles a menos de 700 m. Toma tres
vistas fijas, fuerza ambos extremos de cada relevo con la cámara
inmóvil y guarda las capturas y `trees.csv`. Si encuentra el reloj de la GPU imprime
`BENCH`. Las opciones de recorrido se pueden combinar o quitar.

- `--rings` mantiene la cámara fija en la ladera y desplaza el relevo LOD2 → impostor
  de −10 a +10 m en pasos de 1 m. Guarda 21 imágenes con radio común y otras 21
  con el desplazamiento de cada árbol en `phase_*_*.png`.
- `--flight` atraviesa el relevo de la ladera con pasos de 0,75 m y el mundo en pausa.
- `--ridge` recorre 780 m de cresta y valle con el juego en marcha y guarda un fotograma
  por metro. Cada 90 m consulta `debug_get_block_infos` en coordenadas del instancer.
  Cuenta los árboles con `mesh_lod == 4` y la base dentro del intervalo total de la banda, en
  todas las direcciones. Si encuentra alguno o la muestra está vacía, termina con error.
- `--live` vuela a 45 m/s en tiempo real por la misma ruta sin descargar imágenes.

`tests/vegetation/test_trees.tscn` (headless): forma, presupuesto de triángulos por LOD,
silueta estable, datos por vértice, normales de copa, atlas presentes, registro en tres
bandas y fundidos encadenados LOD0 → LOD1 → LOD2 → impostor. Capturas de comparación:
`tree_quality_preview.tscn` (`--capture`, `--lineup` con figura de 1,8 m, `--relay` con el
LOD2 junto al impostor a 110 m y un recorrido cruzando el relevo) en `build/tree_quality/`.

`tree_walk_capture.tscn` recorre el bosque del juego real en PLAYING (con el origen flotante
activo) y guarda fotogramas en `build/tree_walk/`. En cada uno imprime `DIAG`: árboles a
menos de 88 m sin geometría (`missing`), geometría sin árbol (`ghosts`) y cuerpos que se han
movido; los tres deben ser 0. `EVENTS` lista los cuerpos que el instancer crea y destruye.

## Texturas de corteza

CC0 de Poly Haven (polyhaven.com), 1k, color, normal (OpenGL) y rugosidad: `pine_bark`
(pino), `tree_bark_03` (olivo), `trident_maple_bark` (manzano), `jolcham_oak_bark_01`
(almendro), `chinese_hackberry_bark` (ceiba) y `japanese_hackberry_bark` (caoba), en
`textures/planet/vegetation/tree/trunk/bark_<especie>_*.jpg`. La del yarumo
(`bark_cecropia_*`) sale de la de la ceiba con `tools/vegetation/make_cecropia_bark.py`:
la aclara, alisa el relieve y le suma nueve anillos ondulados por repetición.
