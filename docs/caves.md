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
- La profundidad se mide como en todo lo de cuevas: metros de roca encima contra la superficie sin cuevas
  (`UndergroundDepth`). La capa del vóxel satura en 64 m; para lo más hondo, `Planet.get_rock_depth` le pide
  el SDF a una copia del generador sin cuevas (`get_ground_sdf`), creada al preparar el planeta, antes de que
  el terreno empiece a generar.

## Bajadas

Zonas sueltas (`DESC_*`: suma de seis senos 3D, como las bocas, de 1600 m de longitud de onda) donde la galería
del nivel 1 baja en rampa hasta fundirse con la del 2. Dentro de la zona, `u` va de 0 (borde) a 1 (núcleo).

- **Perfil** (`descent_profile`): baja suave hasta el 40 % del desnivel, se **allana en la sala del
  guardián** (`u` 0,3–0,55: radio ×1,6, unos 28 m de ancho y 20 de alto) y vuelve a bajar hasta el nivel 2.
- **El sello** va en `u` = 0,64, justo pasada la sala, con la galería ya de su tamaño.
- Medido en una zona de prueba de 10 × 21 km (`build/caves/cave_probe.gd`): una zona por cada ~8 km², y
  ~40 % de las galerías que entran en una llegan al fondo; las que se dan la vuelta antes se quedan en la
  sala o un poco más abajo. Pendiente típica de la rampa 20–35°; algún tramo pasa de 50° y se trepa
  (`docs/climbing.md`).
- Fuera de las bajadas, entre los dos niveles quedan ~30 m de roca.

## El mar no entra en las cuevas

El mar es una esfera en todo el planeta: sin más, todo lo que queda por debajo de su radio es agua. Medido
sobre el mapa de la Tierra, el suelo de ~21 % de las galerías del nivel 1 bajo tierra firme y de ~41 % del
nivel 2 queda por debajo del mar (la mitad de la tierra está a menos de 152 m sobre él). Por eso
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

## Pendiente

- El coste de generar y mallar el nivel 2: hay más superficie bajo tierra en todos los LOD. Sin medir en
  partida.
- Nada propio del nivel 2 salvo las gemas: ni roca, ni luz, ni criaturas.
