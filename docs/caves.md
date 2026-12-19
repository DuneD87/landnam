# Cuevas: niveles, bajadas y el guardián

Las cuevas se tallan en el generador del terreno (`data/graph_functions/cave_field_v2.tres`, construido por
`tools/build_terrain_v2.gd -- caves`). Las constantes están en `CaveLevels` (`scripts/planet/cave_levels.gd`),
que además repite en GDScript las cuentas del grafo para saber en el juego dónde cae cada cosa sin leer
vóxeles.

## Dos niveles

- **Nivel 1**: una red de galerías casi horizontales (los bordes de un Voronoi sobre la esfera, ruido celular
  F2-F1 de periodo 900 m) a **50 ± 9 m** bajo la superficie sin cuevas, de 17 m de ancho y 12 de alto. En las
  zonas de boca sube en rampa hasta fuera. Tiene las gemas del nivel 1 (35–85 m de roca encima).
- **Nivel 2**: la **misma red** a **110 ∓ 8 m** (sube donde el 1 baja), más ancha (21 m). Comparte el ruido
  caro, el celular, así que cuesta un término más en la expresión y no otro ruido. Solo se llega por las
  bajadas. Tiene las gemas del tier 2 (92 m de roca o más).
- **Bocas**: zonas de simplex de una octava, periodo 1550 m, umbrales 0,52–0,80 (`MOUTH_Q0`/`MOUTH_Q1`).
  Son **cuatro campos** con semillas distintas (`MOUTH_SEEDS`; ruidos `cave_mouth_noise`,
  `cave_mouth_2_noise`…`cave_mouth_4_noise`) juntados con `max` antes del suavizado: más bocas sin acortar
  la rampa (pendiente mediana ~30 %). La zona de boca ocupa el 42 % del suelo. Entradas por km² (las que da
  `CaveLevels.find_mouths`, antes de quitar el mar, los poblados y las sendas): 0,46 con un solo campo y
  umbrales 0,58–0,84 (hasta 2026-12-19), ~1,0 con dos y **~1,6 con cuatro**. Bajar el periodo también da
  más, pero la rampa pasa al 48–59 %.
- `find_mouths` solo cuenta como boca la galería que, siguiendo su eje hacia fuera, asoma de verdad (centro
  a menos de 5 m, `MOUTH_OPEN_DEPTH`, en 48 m). Con varios campos hay galerías que corren a 8–9 m de hondura
  por una cresta de la zona sin salir nunca.
- En partidas ya empezadas, los bloques que el jugador ha tocado (guardados) conservan la forma de antes.
  Cambiar el grafo de cuevas cambia la huella del generador (`relief_fingerprint`): la primera carga vuelve a
  calcular ríos, sendas, poblados y mapa (sale lo mismo).
- La profundidad se mide como en todo lo de cuevas: metros de roca encima contra la superficie sin cuevas
  (`UndergroundDepth`). La capa del vóxel satura en 64 m; para lo más hondo, `Planet.get_rock_depth` le pide
  el SDF a una copia del generador sin cuevas (`get_ground_sdf`), creada al preparar el planeta, antes de que
  el terreno empiece a generar.

## Bajadas

La galería del nivel 1 baja en rampa hasta fundirse con la del 2. Dentro de la zona, `u` va de 0
(borde) a 1 (núcleo). Campos de simplex de una octava sobre la esfera sitúan las bocas
(cuatro de periodo 1550 m, ver arriba) y las bajadas (2700 m). `CaveLevels` lee los ruidos del propio grafo para
que el guardián encuentre la misma galería que talla el terreno. Las constantes y los umbrales
están en `scripts/planet/cave_levels.gd`. Tras cambiarlos hay que regenerar el grafo con
`godot --headless --path . -s res://tools/build_terrain_v2.gd -- caves`.

- **Perfil** (`descent_profile`): baja suave hasta el 40 % del desnivel, se **allana en la sala del
  guardián** (`u` 0,3–0,55: radio ×1,6, unos 28 m de ancho y 20 de alto) y vuelve a bajar hasta el nivel 2.
- **El sello** va en `u` = 0,64, justo pasada la sala, con la galería ya de su tamaño.
- Fuera de las bajadas, entre los dos niveles quedan ~30 m de roca.

## El mar no entra en las cuevas

El mar es una esfera en todo el planeta: sin más, todo lo que queda por debajo de su radio es agua. Las galerías
pueden quedar por debajo de esa cota incluso en tierra firme. Por eso
`Planet.is_sea_blocked(pos)` dice dónde no llega el mar: con 4 m o más de roca encima (SDF del terreno sin
cuevas, `get_ground_sdf`) y la superficie de encima a 1 m o más sobre el mar. Las cuevas bajo el fondo del
mar siguen inundadas. Va en caché por celdas de 2 m (~6 µs la consulta nueva).

Lo usan el nado, los pies mojados, el oxígeno y el sonido bajo el agua del jugador (`PlayerController`), el
nado de los compañeros (`Companion`, `AnimalCompanion`) y de los esbirros (`Minion`), el agua que esquiva la
IA (`AIController.is_in_water` / `_probe_in_water`), las pisadas mojadas (`SurfaceAudio`), la lluvia
apagada al bucear (`WeatherController`), beber (`SurvivalActions.water_here`) y, con la cámara en una cueva
(`OceanSystem._update_cave_view`, hasta 150 m sobre el mar), la vista bajo el agua (`UnderwaterRenderPass`),
el polvo (`UnderwaterDust`) y la lámina del mar (`cave_view` en `water_shader.gdshader`: no se dibuja donde
el mapa del planeta pone tierra firme). Este último recorte va solo en cuevas: el mapa es grueso y fuera
quitaría el agua al pie de los acantilados.

Tampoco hay vida marina en esas galerías: los peces, la fauna marina y las aves de agua no salen ni nadan
donde el mar no llega (`WaterFaunaHabitat.sea_blocked`, en `FishHabitat`, `MarineFaunaHabitat` y
`WaterBirdHabitat`), y la flora sumergida (pradera, kelp, gorgonias y coral) lleva la compuerta de
superficie `data/graph_functions/seabed_surface.tres` (`seabed_graph_path`): la de la vegetación de tierra
(`earth_terrain_surface.tres`) sin el claro de los ríos, para que no brote en los suelos de las cuevas.

## El guardián (CaveGuardian)

`scripts/monsters/cave_guardian.gd`, lo crea `PlanetLoader`. Mientras vive:

- **Sellos**: con el jugador bajo tierra (25 m de roca) dentro de una zona de bajada, se sigue la galería
  desde él hasta el sitio del sello (`CaveLevels.trace_down`, en un hilo: 2–20 ms) y se cuelga ahí un
  `ObsidianSeal` (`scripts/world/obsidian_seal.gd`): una losa de obsidiana atravesada en la galería, más
  ancha que ella por los dos lados y de 26 m de alto (lo que sobra queda dentro de la roca), con cristales
  que destellan con la antorcha
  (`data/resources/rocks/obsidian_seal.tres`, el shader de las gemas). Cada celda de 24 m del recorrido
  del jugador se mira una vez. Los sellos a más de 650 m se quitan y vuelven al volver.
- **El jefe**: con el jugador a 70 m de un sello sale el Terror Alado de Obsidiana (`docs/monsters.md`) a 14 m
  del sello, sala arriba, ruge y va a por él. Uno a la vez; si el jugador se aleja 170 m o sale de la cueva,
  se quita y la próxima vez vuelve entero.
- **El pico** no entra en la roca con más de 72 m encima (`CaveLevels.DIG_LOCK_DEPTH`, por debajo del suelo
  más hondo del nivel 1) ni a 32 m de un sello: sin eso se podría cavar alrededor del sello o hasta el
  nivel 2. Avisa con `CAVE_ROCK_SEALED`.

Cuando muere, todos los sellos se rompen (caen en pedazos, temblor y estruendo) y ya no se ponen más: el paso
queda abierto para siempre. Es lo único que se guarda (`defeated`, en `planet.json` como
`cave_guardian_<planeta>`). Una partida anterior a esto carga con el guardián vivo.

### Consola

`guardian` (o `guardian status`): si vive, la roca encima (con y sin el tope de 64 m), dónde estás de la
bajada (`u`), los centros de los dos niveles ahí, la distancia al eje de la galería, los sellos y el jefe.
`guardian find`: a cuánto está la bajada más cercana (hasta 3 km) y si llega al fondo. `guardian tp`: te
lleva a su sala (te sujeta en el aire hasta que carga el suelo). `guardian wake` lo saca delante del sello
más cercano, `guardian kill` lo mata (y rompe los sellos) y `guardian reset` lo devuelve a la vida.

### Prueba

`tests/monsters/test_obsidian_terror.tscn` (headless): el grafo compila; en una bajada real el sello cae en el
eje y en aire, la sala está rampa arriba y el fondo se abre al nivel 2; fuera de las bajadas hay roca entre
los niveles; el sello cierra el paso y se rompe en pedazos; y el jefe (clips, tamaño, persecución, ataque y la
onda del golpe doble).

Las galerías son más anchas que su radio: la distancia del grafo (|F2-F1| · 900) no crece un metro por
metro, y en una bajada de la partida medía 38 m de pared a pared con radio nominal de 15. El ancho del sello
se mide en el espejo (`CaveLevels.half_width`: hasta donde la distancia pasa del radio más la rugosidad
mayor) y no se supone.

## Cristales luminosos

Cúmulos de prismas hexagonales que brillan por dentro y alumbran la galería alrededor, para que la cueva
se pueda recorrer a medias sin antorcha: se va de un charco de luz al siguiente, y entre medias hay
tramos negros donde hace falta el fuego (y donde esperan los espectros).

- **Dónde.** Tres generadores de `data/planet/planet_earth.json` con el grafo de las gemas
  (`cave_gem_graph_path` y su banda `cave_depth`, ver `docs/rocks.md`), por área (`EMIT_FROM_FACES`,
  `density` 0,004) en suelo, paredes **y techos** (`max_slope_degrees` 180, alineados a la normal: en el
  techo cuelgan hacia abajo). Cada color tiene su ruido 3D de periodo ~100 m (`frequency` 0,01): las
  manchas de luz y los tramos oscuros se alternan a lo largo de la galería.

| Color | Generador | Roca encima | `chance` | Manchas (`threshold`) |
|---|---|---|---|---|
| Azul | `glow_crystal_blue_generator` | 16–200 m (bocas hondas y los dos niveles) | 0,14 | 0 (media galería) |
| Violeta | `glow_crystal_violet_generator` | 30–200 m | 0,09 | 0,25 (más sueltas) |
| Verde | `glow_crystal_green_generator` | 92–220 m (solo el nivel 2) | 0,14 | 0 |

- **La escena** (`scenes/planet/planet_items/rocks/glow_crystal_*.tscn`, `instance_as_scene` en la banda
  de LOD 1, como las gemas): un `StaticBody3D` con `GlowCrystal` (`scripts/planet/glow_crystal.gd`), la
  malla, una colisión convexa y una `OmniLight3D`. La forma es una de 6 variantes, elegida por la posición
  (cada cúmulo sale siempre igual): un prisma alto en el centro (hasta ~1,9 m), otros más cortos y
  abiertos alrededor y puntas pequeñas por fuera, con la base 0,3 m dentro de la roca. Mallas y
  colisiones se hacen una vez y las comparten los tres colores.
- **La luz.** Sin sombra (lo que cuesta de una luz en Forward+ es la sombra), alcance 13 m a escala 1
  (energía 1,7), 1 m por delante de la roca, y se apaga de 42 a 56 m (`distance_fade`): de lejos solo queda la malla
  brillando, así que solo cuentan las luces de cerca. El instancer escala la escena (0,75–1,3) y el
  sombreado no escala el alcance con el nodo (los clústeres sí): `GlowCrystal` deja la luz a escala 1 y
  multiplica el alcance por la del cúmulo. Uno de cada cinco cúmulos alumbra poco (×0,35) y el resto
  varía ±15 %. Sin sombra, la luz cruzaría la roca, pero 13 m no llegan de una galería a otra ni a la
  superficie (16 m de roca como mínimo).
- **El material** (`shaders/caves/glow_crystal.gdshader`, `data/resources/caves/glow_crystal_*.tres`):
  emisión que sube de la base a la punta (`COLOR.r` de la malla), brillo propio de cada prisma
  (`COLOR.g`) y de cada cara, borde de Fresnel y un pulso lento con la fase de cada cúmulo. La luz no
  late. El cuerpo es oscuro y liso: la antorcha le saca reflejos.
- **No se pican**: son decorado con colisión. Los bloques del instancer ya guardados en una partida no
  regeneran: en una zona ya tocada no salen hasta una zona nueva.
- **Prueba**: `tests/planet/test_glow_crystal.tscn` (headless): mallas con las caras hacia fuera,
  colisión, luz a escala 1 con el alcance escalado y el registro en el JSON.

## Pendiente

- El coste de generar y mallar el nivel 2: hay más superficie bajo tierra en todos los LOD. Sin medir en
  partida.
- Nada propio del nivel 2 salvo las gemas y los cristales verdes: ni roca propia ni criaturas solo
  suyas (los espectros salen desde 70 m de roca, lo hondo del nivel 1 incluido; los trasgos, más
  arriba: docs/monsters.md).
- Cristales luminosos: densidad y brillo sin afinar en la partida; picarlos (¿una piedra de luz?).
