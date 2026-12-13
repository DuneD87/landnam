# Rocas del planeta

Las rocas grandes, las piedras sueltas que se recogen, los afloramientos de mena y los bloques de
hielo (`scenes/planet/planet_items/rocks/*.tscn`) se generan con `ProceduralRock`
(`scripts/planet/procedural_rock.gd`) y, salvo el hielo, se pintan con
`shaders/planet_rock.gdshader`. Sustituyen a `Rock3D` del addon `Tree3D`, que era una icoesfera
estirada con bultos de ruido muy suaves: salía un óvalo, y con la mitad bajo tierra.

## Forma

`ProceduralRock` es un `Node3D` con la misma interfaz que tenía `Rock3D` (`get_rock_instance()`,
`material_rock`), así que `Planet._build_rock_packed_scene` la hornea igual en una escena con solo
la malla y su colisión convexa. La malla se hace al pedirla y la comparten las escenas con los mismos
parámetros; en el editor se rehace al tocar cualquier parámetro (`@tool`).

1. **Icoesfera**. Las piedras sueltas tienen dos subdivisiones (320 triángulos).
   Las rocas grandes tienen tres (1280 triángulos), salvo el bloque estratificado
   `rock_05`, que tiene cuatro (5120) para conservar las repisas. El generador
   aplica el estiramiento `size`, la variación por semilla `size_variance` y los
   bultos de ruido de `lump_amount` y `lump_frequency`.
2. **Cortes** (`facet_count`, `facet_depth`, `facet_variance`, `facet_upward`): planos repartidos
   alrededor que se comen una fracción de lo que la roca sobresale en su dirección. Lo que queda fuera
   se lleva al plano por su rayo desde el centro, así que salen caras planas y aristas sin pliegues y
   la roca sigue estrellada desde su centro, que es lo que supone `RockFracture`. Son lo que hace que
   se lea como roca.
3. **Estratos** (`strata_layers`, `strata_inset`, `strata_terrace`, `strata_tilt`): capas a lo alto
   que entran o salen un poco y se aplanan en repisas. El estrato de arriba se aplana entero.
4. **Grietas** (`crack_depth`, `crack_frequency`): surcos donde un ruido cruza el cero.
5. **Base**: la fracción `sink` de la altura queda bajo y = 0, porque el instancer planta la escena
   por su origen.

La malla lleva en `COLOR.r` la oclusión de las cavidades (cuánto se hunde cada vértice respecto a sus
vecinos) y en `COLOR.g` si la cara es de fuera, curtida. Genera sus LOD (`ImporterMesh.generate_lods`)
a partir de 3 subdivisiones. El radio de cada roca común conserva el volumen de su
caja envolvente a escala unidad con un margen del 0,1 %. `RockMining` usa esta medida
para calcular el trabajo, los trozos y la cantidad de piedra.

| Escena | Forma | Material |
|---|---|---|
| `rock_04` | losa baja | `rock_stone` |
| `rock_05` | bloque en estratos | `rock_stone` |
| `rock_06` | bloque de aristas marcadas | `rock_stone` |
| `rock_07` | menhir inclinado | `rock_stone` |
| `small_rock_01` | piedra suelta, la que se recoge | `rock_pebble` |
| `outcrop_flint_*` | bolos de sílex | `outcrop_flint` |
| `outcrop_copper_*` | roca parda, una en estratos | `outcrop_copper` |
| `outcrop_obsidian_*` | muchas caras, cortes hondos | `outcrop_obsidian` |
| `ice_block_01` | bloque de caras planas | el suyo, `opaque_planet_material` |

## Material

Los materiales están en `data/resources/rocks/` y los comparten todas las escenas de un tipo.

- **Triplanar en los ejes de la roca y en metros** (`texture_scale`, repeticiones por metro, con la
  escala de la instancia). No estira como el UV esférico de antes y cada roca lleva su dibujo pegado.
- Las rocas comunes y los guijarros activan `painted_stone`. Comparten la textura
  `bumpy_worn_ground` y las funciones de `shaders/lib/stone_planes.gdshaderinc` con las
  laderas. La escala de la veta se ajusta en metros con `macro_size` y su contraste
  con `macro_variation`. La misma veta recorta el musgo. La rugosidad se lee del mapa
  empaquetado y con `normal_strength` a cero se usan las normales de la malla.
- El acabado de las piezas se guarda en `rock_stone.tres` y `rock_pebble.tres`.
  La opción `painted_ground` del planeta solo controla el suelo.
- **Sin translucencia, rim ni especular.** Las dos primeras eran del follaje y aclaraban la roca a
  contraluz y en el contorno. Con `SPECULAR > 0`, la cara al sol sale quemada a blanco (a los
  afloramientos de antes, con `specular` 0,4-0,75, les pasaba lo mismo); el `light()` planetario no
  calcula especular y el juego no tiene reflejos, así que no se pierde nada.
- Los afloramientos conservan su propio color y envejecido. Con `painted_stone`
  desactivado, `streak_strength` y `streak_size` controlan los chorreones.
- **Tierra al pie** (`base_color`, `base_height` en metros, `base_strength`) y **musgo** en lo que mira
  arriba (`moss_amount`, con la textura y el factor de la pradera, para que case con la hierba),
  solo en la cara curtida.
- **Nieve** del clima frío, como `opaque_planet_material` (`climate_snow_amount`). Los afloramientos
  la llevan a 0,3: un polvo que deja ver la mena.

Al picar una roca, `RockFracture` conserva el `COLOR` en los trozos y deja las caras del corte con
`CUT_COLOR`: limpias, sin tierra ni musgo. Cada trozo guarda en el meta `rock_offset` dónde estaba
dentro de la roca entera, y `RockFracture.mesh_instance` se lo pasa al shader (`instance uniform`),
así que la textura no salta al cambiar la roca por sus trozos.

## Vetas de gemas (cuevas, nivel 1)

Rocas que se pican como las de la superficie, pero solo dentro de las cuevas y con gemas dentro
(`scenes/planet/planet_items/rocks/gem_*_01.tscn`). Salen con **35 m o más de roca encima**: las
galerías van a 50 ± 9 m bajo la superficie (`CaveLevels.L1_DEPTH`, ver `docs/caves.md`; techo a ~44 m
y suelo a ~56 m), así que no hay vetas en las rampas de las bocas y aparecen al final de la bajada,
cuando ya se entra en la galería. Con la primera franja (10–40 m) solo cabían las rampas y salían en
la boca. Los espectros salen antes, desde 10 m (`WraithDirector.UNDER_DEPTH`).

| Gema | Veta | Se ve | Gemas por veta | `chance` | Una veta cada (estimado) |
|---|---|---|---|---|---|
| Cristal de roca | punta alta de muchas caras | celdas blancas azuladas | 3–8 | 0,4 | ~150 m de galería |
| Amatista | baja y ancha, como una geoda | violeta | 3–6 | 0,2 | ~300 m |
| Cornalina | nódulo redondeado, pocas caras | naranja, mate de cera | 3–6 | 0,2 | ~300 m |
| Granate | bloque de caras marcadas | rojo oscuro, granos pequeños | 1–4 | 0,08 | ~750 m |

**Lo escaso va con `chance`, no con `density`.** Por área (`EMIT_FROM_FACES`) el módulo no sortea:
suma el área de los triángulos de cada bloque de malla y pone una instancia cada `1/density` m², con la
cuenta a cero en cada bloque. Un bloque de LOD 1 de galería tiene ~2000-3000 m², así que una densidad
por debajo de ~1/2000 no da ninguna: con 0,0001-0,0005 el granate, la amatista y la cornalina no salían
nunca y el cristal casi nunca. Las cuatro van con `density` 0,004 (una candidata cada 250 m²) y
`"chance"` es la probabilidad de quedarse con cada una (`Planet._with_chance`: la salida del grafo por
√chance, porque el módulo se queda con cada instancia con probabilidad salida²). Las manchas de ruido
también sortean (dentro de una mancha queda ~1/3) y el filtro de pendiente quita el techo.

- **Dónde.** `data/planet/planet_earth.json`, generadores `gem_*_generator`, por área
  (`EMIT_FROM_FACES`), en suelo y paredes (`max_slope_degrees` 100, sin techos), alineadas a la normal
  y pegadas al SDF del generador (`snap_to_sdf`). Cada gema tiene su ruido 3D (manchas de ~70 m), así
  que una galería puede tener amatistas y la siguiente nada.
- **Profundidad.** El grafo `data/graph_functions/cave_gem_field.tres` es el de las setas de cueva
  (relieve sin tallar, ríos y poblados) con una banda en vez de su ruido: nodos `cave_depth_lo` y
  `cave_depth_hi`. El JSON fija la banda por generador con `"cave_depth": {"min", "max", "soft"}`
  (`Planet._with_cave_depth`). Los niveles siguientes son otros generadores con otra banda.
- **Material.** `shaders/planet_gem.gdshader`: la roca madre de las rocas grandes, más oscura, y
  cristales en celdas de Voronoi 3D en metros de la roca. Por fuera asoma `crystal_amount` de las
  celdas, y en las caras del corte `core_amount`: al partirla sale el interior lleno, como una geoda.
  Cada cristal ladea su cara (`facet_tilt`) y tiene destello propio con las luces que no son el sol
  (la antorcha), porque el `light()` del planeta no calcula especular. `glow` es una brasa muy floja
  para intuir la veta en la oscuridad. Materiales en `data/resources/rocks/gem_*.tres`.
- **Reflejo de la antorcha de lejos.** La luz de la antorcha no pasa de 12 m (19 m alzada) y la galería
  queda negra, así que una veta a 20 m no recibía luz ni destellaba. El jugador publica cada fotograma
  dónde lleva el fuego, en cualquiera de las dos manos (global de shader `torch_light`: xyz la posición
  y w el brillo, 0 sin fuego; `PlayerController._publish_torch_light`). Con eso cada cristal emite el
  reflejo hacia la cámara: un destello por cara (`torch_glint`, `torch_glint_power`) más el tono de la
  gema a todo brillo (`torch_catch`), que cae a la mitad a `torch_reach` m (22). De lejos se ven puntos
  de color que centellean al moverse, y la roca de alrededor sigue negra. Al alzar la antorcha el
  fuego brilla 1,8 veces más y las vetas también. Las antorchas clavadas en la pared no cuentan.
- **Lo que dan.** `Item.mining_max` pone tope a lo que suelta: con tope, `RockMining` da de 1 al tope
  según el tamaño, en vez del mínimo de 20 piedras. Las gemas (`data/items/material/`) son del grupo
  «Gemas» y valen 6 el cristal de roca, 10 la cornalina, 12 la amatista y 20 el granate
  (`ItemValue`). Sus piezas de mano son de `SurvivalMeshes.ore_chunk` (puntas hexagonales de cuarzo,
  dodecaedros de granate), horneadas con `tools/combat/bake_weapons.gd`.
- **Nivel 2 (tier 2).** Pasado el sello del guardián (`docs/caves.md`), con 92 m de roca o más: zafiro
  (barriles de corindón azul, 1–5 por veta, `chance` 0,3, vale 30), esmeralda (prismas de berilo en su roca,
  1–4, 0,22, vale 35), rubí (tablas hexagonales, 1–4, 0,16, vale 40) y diamante (un octaedro, 1–2, 0,06, vale
  60). Las del nivel 1 llegan hasta 85 m, así que abajo solo salen estas. Mismo shader y mismas reglas; los
  iconos de las cuatro son provisionales (el del granate recoloreado) hasta hornearlos con
  `tools/combat/bake_weapons.gd -- --only=sapphire,emerald,ruby,diamond` (con ventana).
- **Partidas.** Los bloques del instancer que ya se guardaron en una partida (porque se tocó algo en
  ellos) no se vuelven a generar: ahí no salen vetas hasta una zona nueva.

## Revisión

- `tests/world/test_procedural_rocks.tscn` (headless): cada escena da su malla plantada por la base,
  estrellada y con `COLOR`; los trozos conservan el color, las caras del corte salen limpias y saben
  dónde estaban.
- `tests/world/rock_review.tscn` (con ventana): las rocas a su escala de juego sobre la pradera y la
  roca de ladera del terreno, a mediodía y con el sol bajo. `-- --capture=<carpeta>` saca las fotos y
  se cierra; `-- --old=<carpeta>` pone detrás, para comparar, escenas de otra carpeta con el mismo
  nombre (por ejemplo las de antes, sacadas de git).

## Escollos en alta mar

`Planet._register_sea_rocks` añade tres `VoxelInstanceLibrarySceneItem` a la Tierra.
Los ids 250–252 son fijos porque el generador de instancias los usa como semilla.
Cambiar la calidad de la hierba mantiene las mismas rocas. Cada variante comparte
una malla y una colisión triangular estática entre todas sus instancias. Los canales
entre macizos quedan abiertos. Los escollos son obstáculos para la navegación y
quedan fuera de la minería y del terreno editable.

En `planet_earth.json`, `reef_settings` controla la distribución. El instancer
elige vértices del fondo a 5–45 m de profundidad en la banda 4. `rock_spacing` en
metros controla la densidad aproximada antes de filtrar, sin imponer una distancia
mínima. Cada celda de 64 m admite un único perfil para que dos variantes no
ocupen el mismo vértice. `SeaRocks` consulta el relieve de ese planeta para descartar cuevas y dejar
`shore_clearance` metros de agua alrededor de la hilera. La raíz pertenece al bloque
del lecho. Su hijo sitúa el cero de la malla en el radio del mar, compensando la
escala. El oleaje cubre y descubre las puntas más bajas.

Los perfiles, la inclinación común de las lajas y la semilla de forma se aplican
al crear la biblioteca. `rock_reef.tres` usa el material de piedra con la franja
mojada en torno a la cota cero. El grafo del terreno termina en las cuevas y deja
de generar los antiguos mapas de forma y altura. Los bloques que una partida ya
haya guardado en disco conservan su geometría.

Prueba de grafos, biblioteca y colisiones en distintas latitudes y profundidades

```sh
godot --headless --rendering-method gl_compatibility --path . res://tests/planet/test_sea_rocks.tscn
```
