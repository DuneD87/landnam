# Pozos

Un pozo da agua dulce lejos de los ríos. Se levanta el brocal como una obra y luego se cava la boca con
el pico hasta dar con el agua. Encontrarla es cuestión de sitio: está a entre 5 y 10 m. Una boca más
ancha cuesta más de cavar, pero guarda más agua y se rellena antes.

## Colocarlo

Con el martillo, **B → Pozos** (`WellBuildPanel`) abre las medidas, en bloques del tamaño de celda
elegido arriba:

| Medida | Qué es | Límites |
|---|---|---|
| Ancho (X) y largo (Z) | La **boca**, el hueco que se cava | 1 a 4 m por lado |
| Alto (Y) | El **brocal** | 0,75 a 2 m |

En bloques, lo que quepa en esos metros a cada celda (`WellDesign.inner_limits`, `height_limits`): con
bloques de 0,5 m, la boca de 2 a 8 y el brocal de 2 a 4. Sale con boca de 1,5 m y brocal de 1 m. Al
cambiar de celda se guardan los metros. El panel enseña la vista (se gira arrastrando), lo que mide, el
agua que guardará y lo que cuesta.

El brocal es un muro de **un bloque de grueso** alrededor de la boca, de **piedra seca** (el material
`stone`: cantos sin labrar amontonados, como corresponde a la edad de piedra; se paga en piedra: 1 por
m de lado de bloque, como poco 1 por bloque). Es el material fijo; no se elige. Con bloques de 0,5 m y
la boca de 1,5 m: 32 bloques, 32 piedras.

**Colocar el pozo** cierra el menú y lo pone a colocar como un blueprint (`BlueprintPlacer`), con los
mismos controles (clic izquierdo confirma, derecho cancela, la rueda gira, ctrl + rueda aleja). No sube
ni baja: la base del brocal se asienta en lo más bajo del terreno que tiene debajo (nueve muestras), así
que no queda hueco por debajo y por el lado alto queda medio enterrado. No se puede:

- fuera del terreno;
- en una ladera en la que el suelo bajo el brocal sube más de medio brocal;
- bajo el nivel del mar;
- donde choca con otra construcción o lejos (como cualquier blueprint).

Al confirmar quedan la **obra del brocal** (`BlueprintSite`: E aporta la piedra, el martillo la
levanta; ver [Obras](building.md#obras)) y el **pozo** (`Well`). Construyendo gratis el brocal sale
entero.

## Cavarlo

La boca se cava con el pico, como el terreno, pero el golpe no hace una mella: **baja todo el fondo a
la vez** (`ActionController.dig_well`, `Well.dig`). Como el cavado va ajustado, no hace falta acertar:
cuenta todo golpe que mire hacia la columna de la boca (de la boca y 25 cm más por lado, del fondo a
1 m sobre el brocal) y entre en ella a menos del alcance del pico, dé luego en el brocal, en una pared
o en un fondo que ya queda lejos; y estando de pie dentro del hueco, cualquier golpe (`Well.aimed`). El
hueco sale recto y de la medida de la boca, y se mete 15 cm bajo el brocal por cada lado
(`CARVE_MARGIN`): con los vóxeles de 1 m, si no, las esquinas quedarían redondeadas dentro de la boca.
Cada golpe:

- saca 0,6 m³ con un pico de piedra (más con más fuerza), así que baja el fondo 0,6 m³ / área de la
  boca, entre 8 y 50 cm (`HIT_VOLUME`, `HIT_STEP`). Con la boca de 1,5 m, unos 27 cm por golpe y unos
  20-40 golpes hasta el agua; con la de 3 m, 8 cm y unos 60-125;
- da lo que un golpe de pico en el terreno (piedra, o la mena que haya debajo), y una veta que pide
  mejor pico se desmenuza en piedra igual;
- dice cuánto lleva cavado.

Primero se cava desde fuera, por encima del brocal; pasados unos 2 m hay que bajar al hueco. Para salir
se trepa por las paredes, también nadando (empujar contra ella y E; sin empujar, la E bebe), o se cuelga
una [escala de cuerda](climbing.md#escalas-de-cuerda) del brocal.
Con agua, en el hueco **se nada** como en el mar (`Well.swim_surface`, `PlayerWater._swim_in_well`):
la lámina hace de superficie, se flota, se bucea y uno se ahoga si se queda abajo; si el agua sube
estando en el fondo, se sube con ella. Sin olas ni corriente.
El brocal cuenta siempre como apoyado en el suelo (`Well.anchors`, `PlanetGrid.compute_anchor_cells`):
el hueco no lo derrumba.

**El agua** está a `water_depth` m bajo la base del brocal: entre 5 y 10 (`WATER_DEPTH`). Sale del sitio
(`Well.water_depth_at`), así que quitar el pozo y volver a ponerlo al lado no cambia la suerte:

- un ruido suave del terreno (cambia en unos 90 m) pone la suerte;
- con mar, la altura sobre él tira hacia lo hondo: pesa un 40 %, y a 120 m o más sobre el mar empuja
  hacia los 10 m. En lo bajo y junto a la costa, más cerca.

Al llegar, el fondo baja 1 m más (`WATER_COLUMN`), el golpe avisa de que hay agua y desde ahí el pico ya
no cava en la boca.

Si se desmonta la obra o se quitan todos los bloques del brocal, el pozo desaparece con ella, con su
agua, esté o no cavado (`Well._has_brocal`): el hueco se queda como terreno, que se puede tapar con la
azada o volver a usar con un pozo nuevo encima.

## El agua

El pozo guarda **40 tragos por m² de boca** (`SIPS_PER_M2`): 90 con la boca de 1,5 m y 360 con la de 3.
Lleno, el agua llega **hasta la base del brocal**; al sacarla, la lámina baja por el hueco hasta el
fondo. Empieza vacío al dar con el agua y **se rellena solo**, también lejos del jugador:

- **solo, despacio**: de vacío a lleno en **24 horas de juego** (`PASSIVE_HOURS`; con el día de 1 h,
  una hora real);
- **con lluvia, deprisa**: la más fuerte lo llena además en **1 hora de juego** (`RAIN_HOURS`, unos
  2,5 min reales; la nieve, a la mitad). Como en el bebedero, la lluvia solo cuenta cerca del jugador
  (`WeatherController.get_local_precipitation`), y con ella el agua se riza más.

La lámina se pasa 90 cm de la boca por cada lado (`SURFACE_SPILL`): el hueco de vóxeles de 1 m sale
irregular y a veces más ancho, y así el agua llega a las paredes; lo que sobra queda tapado por la
tierra. En el último metro y medio bajo el brocal solo se pasa lo que tapa el brocal, para no asomar
por el suelo de al lado.

El agua (`well_water.gdshader`) es turbia y opaca. De cada luz (la antorcha, la luna) solo da un
destello pequeño, el reflejo de la llama, que tiembla con el rizado (dos capas de ruido que se
mueven hacia lados distintos; más con lluvia). El cielo lo refleja sintetizado,
como el mar (`sky_reflection.gdshaderinc`: el entorno es el espacio y no hay cielo que reflejar), y solo
lo que se ve de él por la boca desde el agua (`opening_cos`, según lo hondo que esté); fuera de eso,
las paredes y el brocal a la luz del ambiente. De día se ve clara; de noche, oscura.

| Quién | Qué hace |
|---|---|
| El jugador, **E** mirando a la boca | Bebe si tiene sed y llena los odres con lo que tenga; sin agua aún, dice lo cavado |
| El **aguador** (`SettlerWater`) | Si la base tiene pozo con agua, llena allí sus odres antes que en un río y los lleva a los barriles de agua y a los bebederos ([Colonos](villagers.md)) |

El ganado bebe de los bebederos y los colonos de los barriles de agua, no del pozo: el pozo los llena a través
del aguador.

## Guardado

El pozo se guarda como un objeto del planeta: su marco, las medidas, la grid del brocal, lo cavado, la
profundidad del agua, si la tiene y cuánta. El hueco va con el terreno (`VoxelStreamSQLite`) y el brocal
con las grids.

## Comprobaciones

    godot --headless --path . res://tests/world/test_well.tscn

Sobre un terreno de vóxeles llano y con el pozo girado e inclinado: cuánto baja cada golpe, que da con el
agua y ya no cava, a qué se apunta (desde fuera hacia la boca, a otro lado, desde dentro y de lejos),
que la boca queda vacía hasta el fondo, que la tierra de alrededor y la de debajo siguen ahí, que se
sacan tragos enteros, que se rellena sola despacio, deprisa con lluvia y sin pasarse, y que en el
hueco se nada en la lámina (fuera de él o sin agua, no).
