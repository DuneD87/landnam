# Calzadas

Una calzada es un camino de tierra pisada como las calles de las villas, que hace el jugador. Primero se
traza punto a punto sobre el terreno. Luego se abre con el pico, tramo a tramo: cada golpe corta lo que
sobra y rellena lo hundido hasta que el tramo queda llano de lado y suave a lo largo, y el terreno lo
pinta como una calle. No cuesta materiales, solo trabajo.

| Pieza | Qué hace |
|---|---|
| `RoadBuildPanel` (`scripts/ui/menu/road_build_panel.gd`) | B → **Calzadas**: el ancho y «Trazar la calzada» |
| `RoadPlacer` (`scripts/building/road_placer.gd`) | El trazado punto a punto, con la franja y el panel |
| `Road` (`scripts/world/road.gd`, `scenes/world/road.tscn`) | La calzada: el perfil, los tramos, el golpe de pico, la pintura y el guardado |
| `ActionController.dig_road` | El golpe de pico en un tramo (`dig_ahead` lo manda allí), con lo que da |
| `RoadGuide` (`scripts/player/road_guide.gd`) | El replanteo: los tramos por hacer marcados, con el pico o el martillo en la mano |
| `SettlementStreets`, `settlement_streets.gdshaderinc` | La pintura, en la misma textura que las calles de las villas |

## Trazarla

Con el martillo, **B → Calzadas** elige el ancho (de 2 a 6 m, de medio en medio metro; sale con 3).
**Trazar la calzada** cierra el menú y empieza el trazado:

| Tecla | Qué hace |
|---|---|
| Clic izquierdo | Pone un punto donde se mira (a menos de 60 m de los pies: `POINT_REACH`); otra vez en el último (a menos de 1,2 m), la termina |
| E o Intro | Termina la calzada |
| Clic derecho | Quita el último punto; sin puntos, nada |
| Rueda | El ancho |
| Supr | Quita el tramo de calzada que se mira (en rojo); si está en medio, la calzada se parte en dos, cada una con lo hecho (`Road.remove_piece`). Lo cavado se queda en el terreno |
| Mayúsculas + Supr | Quita la calzada entera que se mira |
| Esc dos veces | Descarta el trazado |

**El trazado a medias no se pierde.** Al soltar el martillo, al colocar otra cosa (una casa, un pozo,
un blueprint) o al empezar otro trazado, se aparca (`hold`): se sigue viendo, sin la mirada, pero no
recoge teclas, así que se puede, por ejemplo, cavar con el pico mirándolo. Con el martillo en la mano y
nada más entre manos, se vuelve a él solo (`PlayerController._resume_trace`). Volver a pedirlo desde
el menú también sigue con él, con las medidas nuevas. Solo se descarta con **Esc dos veces**: el primero
avisa y el segundo, antes de 3 s, lo descarta. No se guarda con la partida.

Una franja enseña la calzada sobre su perfil (se ve a través del terreno): en verde lo que vale y en rojo
los tramos que no. Un poste marca cada punto y un aro del ancho de la calzada, donde iría el siguiente
(rojo si está lejos). Arriba, un panel dice lo que mide, el ancho, los tramos, los golpes de pico que
costará (con uno de piedra) y por qué no se puede. Se puede ir andando según se traza: cada lado se mide
al poner su punto (`Road.sample`), porque luego, lejos, su terreno puede no estar cargado al detalle. El
lado hasta donde se mira se vuelve a medir según se mueve la mirada (cada 0,12 s).

**El perfil** (`Road.profile`): cada lado se parte en tramos iguales de 2 m como mucho (`PIECE`). En cada
extremo de tramo se mide el suelo en el eje y a cada lado (al 40 % del ancho), buscándolo hasta 40 m por
encima y por debajo de la recta entre los puntos (`GROUND_SEARCH`), y se queda con la mediana de los tres.
A lo largo, esas alturas se suavizan (cuatro pasadas de [1, 2, 1] / 4, con los extremos fijos) y no pasan
de un 35 % de pendiente (`MAX_GRADE`, `Road._limit_grade`): donde se pasa, el bulto se rebaja y el hoyo
de al lado se rellena, la mitad cada uno, hasta que no se pasa ningún tramo (también en los extremos:
una cuesta empinada se queda en zanja arriba y en terraplén abajo). De lado, la calzada es llana. Un
bulto suelto o una duna no impiden trazarla: cuestan más golpes.

No se puede trazar si algún tramo:

- no tiene suelo debajo, o el suelo no está cargado;
- pasa bajo el nivel del mar;
- obliga a cortar o rellenar más de 3 m (`MAX_CUT`). Si es porque el suelo de antes pasaba del 35 %,
  avisa de que es demasiado empinada (las laderas largas se suben en zigzag); si no, de lo que habría
  que mover;
- queda pasados los 400 m de calzada (`MAX_LENGTH`): donde acaba se empieza otra.

Construyendo gratis (`BuildingSystem.free_build`) sale entera al trazarla, en lo que esté cargado.

## Abrirla con el pico

Un golpe de pico que da en el suelo de un tramo trabaja ese tramo (`Road.aimed`: el tramo y 0,5 m más por
los lados, hasta 4 m por encima o por debajo del perfil; el que tenga el eje más cerca). Se puede
trabajar en cualquier orden.

- **Cuánto cuesta:** lo que hay que mover, medido al trazarla (en los dos extremos del tramo, el eje y
  los lados contra el perfil), y como poco un desbroce de 12 cm por el área del tramo (`MIN_WORK`). Cada
  golpe con un pico de piedra mueve 0,6 m³ (`HIT_VOLUME`); con más fuerza, más. En llano, un tramo de 2 m
  y 3 de ancho son 2 golpes, unos 10 cada 10 m; en ladera, más.
- **Cada golpe** acerca el suelo del tramo a su perfil la parte que le toca de lo que le falta, así que
  el último lo deja justo en él (`Road._brush`). El pincel es el de la explanada de las casas
  (`TerrainLeveling._pad_graph`): llano dentro y en talud de 1 m por metro fuera (`BANK`), que corta la
  ladera por arriba y la rellena por abajo y se funde con el terreno entre 2 y 3 m del borde (`FADE`).
  La forma es una cápsula, de punta redonda: los tramos seguidos y los quiebros empalman sin huecos.
  Quien está encima sube con el suelo si le rellena bajo los pies, y lo construido que se quede sin
  apoyo se viene abajo, como al excavar.
- **Lo que da:** con la probabilidad de la parte del tramo que es corte, lo que un golpe de pico en el
  terreno (piedra, o la mena de debajo; una veta que pide mejor pico da piedra). Cada golpe da la
  experiencia de cavar.
- **Lo que estorba:** un árbol, una roca, un mueble o algo construido encima del tramo (lo que choca y no
  es el terreno, mirado cada metro, como al arar: `PlayerFarming.blocked_at`). Hasta quitarlo, el golpe
  no hace nada y lo avisa.
- **Un tramo terminado:** el golpe lo repasa: lo que se haya hundido o amontonado encima vuelve al perfil.
  El pico no cava hoyos en una calzada.

Cada golpe dice cómo va: lo hecho del tramo, los tramos terminados y los golpes que faltan.

**El replanteo** (`RoadGuide`, `scripts/player/road_guide.gd`): con el pico o el martillo en la mano, los
tramos sin terminar a menos de 80 m se marcan sobre su perfil como un camino estacado: un velo del ancho
del tramo, de ámbar (sin empezar) a verde (casi hecho), sus bordes y una estaca de 0,7 m en cada esquina.
El velo va a la altura a la que quedará el suelo: donde el terreno lo tapa hay que cortar (a través del
terreno se ve más tenue) y donde flota hay que rellenar. Con el pico, el tramo que trabajaría el golpe
(mirado como él) se resalta, con el velo más fuerte y el borde claro, aunque esté terminado (el golpe lo
repasaría). Los terminados ya los pinta el terreno. La guía se actualiza cada 0,15 s incluso si no
hay marcas visibles, y al instante al activarse o al entrar o salir del trazado. Trazando una calzada se ven
todas las de alrededor, también lo terminado (tenue), y el tramo que se mira va en rojo: es el que quitaría
Supr.

## Cómo se ve

El terreno pinta la calzada con el material de las sendas, como las calles de las villas (ver
[Poblados](settlements.md#la-villa)): el mismo borde con ruido, la misma mezcla con el suelo de al lado,
mojada con la lluvia y bajo la nieve. No hay malla. Un tramo a medias se pinta con lo hecho (en la fila 1,
`w`, de la textura `settlement_streets`) y la hierba se va de él a partir de la mitad.

`Road._paint` pasa a `SettlementStreets.set_roads`, cada 0,5 s y en cuanto cambia algo, los tramos de las
calzadas a menos de 450 m de la cámara (`PAINT_REACH`), de la más cercana a la más lejana. Cada racha de
tramos terminados va simplificada como las calles (un punto solo si la aparta más de 0,25 m de la
recta), así que un tramo recto, por largo que sea, es un tramo; los que están a medias van uno a uno. Las
calles de las villas van primero; entre todas, 192 tramos como mucho (`SettlementStreets.MAX`).

## Al pisarla

Por las calzadas terminadas, las calles de las villas y las sendas del mundo (`Road.on_path`):

- se va un 15 % más deprisa (`Road.PATH_PACE`, en `Movement.path_scale`), andando, corriendo y
  esprintando, con las animaciones al mismo ritmo para que los pies no patinen; se mira cada 0,25 s con
  los pies en el suelo y el ritmo cambia en 0,6 s (`PlayerController._update_path_pace`);
- las pisadas suenan a tierra pisada (`SurfaceAudio.PATH_MATERIAL`, `dirtyground`), salvo con nieve o
  agua.

## Guardado

La calzada se guarda como un objeto del planeta: el ancho, los extremos de los tramos (en el marco del
terreno, a la altura del perfil), el trabajo de cada tramo, su parte de corte y lo hecho. Lo cavado va
con el terreno (`VoxelStreamSQLite`).
