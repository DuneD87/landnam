# Casas

Una casa entera, de la edad del hierro: muros de piedra seca, un tejado de bálago con un tronco en la
cumbrera, lajas de piedra por las limatesas y el alero desgreñado, puerta de madera curtida, ventanucos
hondos con marco y hogares de verdad. Se elige su forma y su medida, se coloca como un blueprint y se
levanta con el martillo, como el brocal de un [pozo](wells.md).

Hay cinco formas (`HouseDesign.SHAPES`):

| Forma | Qué es |
|---|---|
| **Casa larga** (`long`) | La de siempre: rectángulo con tejado a cuatro aguas y chimeneas contra el muro de atrás |
| **Casa en L** (`ell`) | La casa larga con un ala de su mismo ancho que sale hacia delante desde el testero de +X, alrededor de un patio; el tejado dobla la esquina con una limahoya |
| **Redonda** (`round`) | Un círculo de piedra seca bajo un cono de paja. De un piso, la casa redonda con el hogar en el centro; de más, la torre redonda. Con almenas, en vez de tejado, una azotea |
| **Torre cuadrada** (`tower`) | Varios pisos bajo una pirámide de paja, o con almenas |
| **Iglesia** (`bell`) | Una nave de una planta con la puerta y, al fondo, la torre del campanario con el altar en su planta baja; la torre es lo que se elige; la campana se tañe con E y llama a los colonos a la base |

El modelo es la «Iron Age House 04» de CGTrader (solo como referencia visual): la casa tiene sus
propios materiales, hechos a imagen de ella y no los de siempre del juego (ver
[Materiales de las casas](building.md#materiales-de-las-casas-y-carpintería)):

- **piedra seca** (`drystone`): lajas grises de canto casi recto en hiladas desiguales, sin mortero;
- **bálago** (`straw`): paja larga gris y parda, en manojos, con capas de briznas sueltas que le dan
  bulto;
- **madera curtida** (`weathered`): tablas grises de intemperie, para los forjados, la escalera, la hoja
  de la puerta (`WoodenDoor`, con el estado `"finish": "weathered"`), los marcos y el tronco.

## Colocarla

Con el martillo, **B → Casas** (`HouseBuildPanel`) abre la forma y sus medidas
(`HouseDesign.fields`), con la vista de la casa (se gira arrastrando), lo que mide y lo que cuesta:

| Medida | Formas | Qué es | Límites |
|---|---|---|---|
| Largo (X) | larga, L | Por fuera de los muros, a lo largo de la cumbrera | 7 a 25 m; la L, a lo menos su ancho + 4 (`ELL_FRONT`), que quede fachada para la puerta |
| Ancho (Z) | larga, L | Por fuera de los muros; impar, para que la cumbrera caiga en una fila de bloques | 5 a 11 m (7 con dos pisos o más: rellano y escalera); en la larga, no más que el largo |
| Ala (Z) | L | Lo que sale el ala hacia delante de la fachada | 3 a 15 m |
| Diámetro | redonda | Impar, para que la puerta quede en el centro | 7 a 17 m (9 con escalera: dos pisos o almenas) |
| Lado | torre, iglesia | Impar; en la iglesia, el de la torre | 5 a 11 m (7 con escalera; la torre de la iglesia siempre la tiene) |
| Pisos | todas | Cada uno de 3 m; en la iglesia, los de la torre | 1 o más, sin tope (las flechas llegan a 99; se puede escribir más). La torre de la iglesia lleva además la sala de la campana y tiene a lo menos los que la suben sobre la nave (`church_floors`: 3; 4 con 11 m de lado) |
| Chimeneas | larga, L | Cada una con su hogar | hasta 4, una por cada 4 m de largo que deje libre la escalera (`max_chimneys`): de un piso, 1 con 7 m, 2 con 9, 3 con 13, 4 con 17; con escalera, algo menos |
| Remate | redonda, torre | Tejado de paja o almenas | |

Sale la casa larga de 11 × 7 m, un piso y una chimenea; al cambiar de forma se ponen sus pisos de
partida (`SHAPE_FLOORS`: la torre y la iglesia, 3; las demás, 1) y las medidas que comparten se
quedan. Va siempre en **bloques de 1 m**, sea cual sea la celda del
martillo: las piezas del tejado y los pisos están hechos a esa medida.

**Colocar la casa** cierra el menú y la pone a colocar como un blueprint (`BlueprintPlacer`), con los
mismos controles (clic izquierdo confirma, derecho cancela, la rueda gira, ctrl + rueda aleja). La
puerta mira de entrada hacia el jugador (hacia la cámara: el frente +Z de cualquier blueprint sale
mirándote; la rueda lo gira).

**La explanada.** La casa va sobre un terreno llano: el fantasma enseña, además de la casa, la lámina
de lo que se va a allanar (la caja de la planta con los aleros y 0,75 m más por cada lado). Sale a la altura de la mediana del
terreno bajo ella (medido cada 2 m), así que en una ladera se corta lo de arriba y se rellena lo de
abajo a medias; **mayúsculas + rueda** la sube o la baja de 25 en 25 cm (`HOUSE_HEIGHT_STEP`). El suelo
de piedra queda 15 cm por encima de la explanada (`HOUSE_FLOOR_LIFT`), como un zócalo.

Al confirmar se allana el terreno (`TerrainLeveling.level_pad`): plano bajo la casa y, alrededor, en
talud (1 m de alto por metro) que corta la ladera por arriba y la rellena por abajo, hasta fundirse con
el terreno de antes a unos 5 m. Gratis, como la azada; se guarda con el terreno. Si deja a alguien
enterrado, lo saca arriba. No se puede:

- si habría que cortar o rellenar más de 3 m (`HOUSE_MAX_CUT`): se sube, se baja o se busca un sitio más
  llano;
- si el terreno de ahí aún no está cargado (se coloca desde más cerca);
- fuera del terreno o bajo el nivel del mar;
- donde choca con otra construcción o lejos (como cualquier blueprint).

El modo colocación no se cierra al confirmar: el fantasma se queda para poner otra igual, hasta
cancelarlo con clic derecho o Esc. No deja ponerla encima de otra obra, aunque aún esté vacía.

Al confirmar quedan la **obra** (`BlueprintSite`: E aporta los materiales, el martillo la levanta; ver
[Obras](building.md#obras)) y la **casa** (`House`). Construyendo gratis sale entera.

Lo que cuesta sale de sus bloques: piedra los muros, el suelo y las chimeneas; fibra el bálago; madera
los forjados y la escalera; madera y piel la hoja de la puerta. Los remates (marcos, escalón, tronco,
lajas, flecos) no cuestan aparte.

## Cómo es

`HouseDesign` hace el blueprint, en celdas desde 0, de la **planta** de cada forma (`footprint`): un
rectángulo, dos (la L) o un círculo (las celdas cuyo centro cae dentro), de 1 a lo que mida en X y en Z.

- **El suelo**, una fila de piedra bajo toda la planta (fila 0).
- **Los muros**, de piedra seca, un bloque de grueso: las celdas de la planta que tocan lo de fuera
  (`walls`; en la L también por la esquina, que el rincón quede cerrado), hasta la fila 3 × pisos.
- **Lo redondo** va escalonado en bloques normales, y en cada rincón de un escalón (`notches`: una
  celda de fuera con la planta a dos lados que se tocan) lleva una **rampa de pie**: la rampa de piedra
  girada 90° sobre Z queda como medio bloque cortado en diagonal, con lo lleno hacia la planta
  (`notch_basis`), del suelo al alero. Así el muro sale redondeado, con tramos rectos y en diagonal.
- **Los pisos**: el piso i tiene el aire en las filas 1 + 3i a 3 + 3i. El forjado del de encima es una
  losa de tablas en la mitad de arriba de la última fila: 2,5 m de techo libre. Arriba del todo, el
  desván queda abierto al tejado, como en las casas largas.
- **La escalera** (`stair_flights`): un tramo de tres rampas de madera por piso contra un testero (en
  las torres y lo redondo, en la primera columna de cada lado donde caben el rellano, las tres rampas y
  la salida), que sube hacia la fachada (+Z) desde z = 3 (`STAIR_Z`): la celda de z = 2, entre el muro de atrás y el pie
  de la rampa, es su rellano, para llegar a ella de frente sin saltar. Lleva un hueco de 2 × 2 en el
  forjado de encima (sobre las dos primeras rampas y la columna de al lado): por encima de cada rampa quedan dos filas libres y no hay
  que agacharse. Arriba se sale por la tercera rampa, de frente o de lado. Los tramos alternan de
  testero (el primero contra el de -X, el segundo contra el de +X…), así que el de encima nunca queda
  sobre la cabeza: se cruza la casa de un piso a otro.
- **El tejado**, de paja, con un alero de un bloque por cada lado: la planta crecida un bloque y, en
  cada celda, una pieza en la fila de su anillo (cuántos bloques hay hasta lo de fuera). En la casa
  larga es a cuatro aguas: faldones en los lados, limatesas en las esquinas y la cumbrera arriba con
  sus remates; en la L, la cumbrera dobla la esquina con una limahoya en el rincón; en lo redondo, un
  cono escalonado que acaba en punta; en las torres, una pirámide (ver
  [Tejados de paja](building.md#tejados-de-paja)). Sobre muros de un piso, el alero arranca a 3 m, justo
  encima de la puerta.
- **La puerta**, una hoja de madera curtida (`wooden_door`) en el centro del muro de +Z: de 1 × 2, o de
  2 × 2 si el largo es par, para que quede centrada. En la L, en el centro de la fachada que deja libre
  el ala. Se abre con E como cualquier puerta
  ([Puertas y trampillas](building.md#puertas-y-trampillas)).
- **Las ventanas** (`HouseDesign.windows`), huecos sin cristal (estamos en la edad del hierro) en la
  fila del medio de cada piso: en la casa larga, a los lados de la puerta cada tres bloques, en el muro
  de atrás, encima de la puerta en los pisos de arriba y en el centro de los testeros; en las demás, en
  los tramos rectos de muro cada tres bloques contando desde el centro, sin tocar la puerta. Su marco hondo de madera las
  deja en ventanucos de medio metro (ver Los remates).
- **Las chimeneas** (casas larga y en L), pegadas al muro de atrás (fila z = 2, `CHIMNEY_Z`): una sola, en el centro,
  frente a la puerta; varias, repartidas a lo largo, a lo menos 4 bloques una de otra y lejos de la
  escalera (`chimney_range`: de x = 5 con escalera, y hasta length - 3 con tres pisos o más). Cada
  una es un **hogar** en el suelo entre dos jambas de piedra de 2 m, con el muro detrás, la campana
  encima (tres bloques) y el cañón de un bloque que sube por todos los pisos arrimado al muro y sale
  por el faldón de atrás, una fila por encima de él. En el muro de atrás no hay ventanas detrás de una
  chimenea.

- **El hogar de la casa redonda** (de un piso, con tejado): en el suelo, en el centro, sin chimenea; el
  humo sale por la punta del tejado, como en las casas redondas de verdad.
- **Las almenas** (torre redonda o cuadrada): en vez de tejado, la losa de tablas del último piso hace
  de azotea, y encima va el parapeto: una fila entera de piedra y, sobre ella, almenas a saltos (en las
  esquinas de lo cuadrado, almena). Un tramo más de escalera sube a la azotea, con su hueco.

La grid cuenta siempre como apoyada en el suelo (`House.anchors`, `PlanetGrid.compute_anchor_cells`),
como el brocal de un pozo: por el lado bajo puede quedar en el aire. Se apoyan el bloque más bajo de cada
columna y lo que tiene encima una columna entera de bloques hasta él (los muros: `standing_columns`), así
que el alcance desde el suelo no se acaba a media torre. El tejado, escalonado, se sostiene porque las
piezas inclinadas (rampas, paja, esquinas...) se apoyan también por las aristas
(`GridSplitAnalyzer.support_data`, "leaning"): cada anillo solo toca al de abajo por la arista. Quitar o
poner un bloque (que lanza la revisión de apoyo) no tira el tejado; quitar los muros, sí.

## La iglesia

Dos cuerpos, cada uno con su tejado (`HouseDesign.roofs`):

- **la nave**, de una planta (3 m de muro), delante: 2 m más ancha que la torre (`NAVE_SPARE`) y 4 m
  más larga que ancha (`NAVE_LONGER`): con la torre de 7 m, 9 × 13 m. Tejado de paja a cuatro aguas con
  su tronco en la cumbrera, la **puerta** en el centro de la fachada (la que mira al jugador al
  colocarla) y ventanas cada tres celdas;
- **la torre del campanario**, al fondo y centrada, con el muro de delante en el de atrás de la nave (lo
  comparten). Es lo que se elige: su lado (7 a 11 m) y sus pisos. Un **arco** de 3 × 2 (`ARCH`,
  `arch_cells`) en el muro compartido abre la nave a la planta baja de la torre, donde está el **altar**
  de piedra, contra el muro de atrás y bajo su ventana, a la vista desde la puerta (la torre sobre el
  presbiterio); a los lados arranca la escalera. La paja de la nave corre hasta el muro de la torre (lo
  que caería dentro de la torre no se pone).

Sobre los pisos de la torre, la **sala de la campana**: tres filas más (`BELFRY`), con el suelo de
tablas y un tramo de escalera hasta él. En cada muro, lejos de las esquinas, **vanos** de dos filas con
un antepecho de media losa de piedra (`belfry_opening`; con 9 m o más, con un machón en el centro), y
encima el dintel, una fila entera. La sala queda siempre por encima de la cumbrera de la nave
(`church_floors`). El tejado de la torre es una pirámide de paja rematada por una **cruz** de madera.

**La campana** (`TowerBell`, de bronce, con su yugo de madera curtida) cuelga en el centro de la sala de
una viga de muro a muro, y su **soga** baja por el centro de la torre, atravesando los forjados, hasta
1,1 m sobre el suelo de la planta baja. **E** en la campana, arriba, o en la soga, en cualquier piso, la
tañe: se balancea y da tres toques, que se oyen hasta a 600 m (`bell_toll`, sintetizado por
`tools/audio/build_bell_sound.py`). Mientras suena no se vuelve a tañer.

Al tañerla, **los colonos que viven a menos de 400 m** (`TowerBell.CALL_REACH`) dejan lo que hacen
(también los que comen o duermen) y van a la iglesia: entran y **se sientan en los bancos** de la nave
un par de minutos, y vuelven a su trabajo (ver [Colonos](villagers.md)). Los que no caben se juntan en
corro a 4 m delante de la puerta (`HouseDesign.muster_spot`) y esperan allí 90 s mirando a la campana.
En la barra sale cuántos acuden. La campana la pone la casa al acabarse la obra; no se guarda aparte.

**Los bancos** (`HouseDesign.pew_rows`, `pew_seats`) llenan la nave a los dos lados de un pasillo de
una celda en el centro, que va de la puerta al arco: una fila por celda, mirando al altar, desde la
segunda celda tras el arco hasta dejar dos libres detrás de la puerta (con la torre de 7 m, 8 filas de
3 sitios a cada lado: 48). Son de madera curtida: asiento a 49 cm (a la medida de la pose sentada:
las caderas 13 cm sobre la tabla, y las nalgas y los muslos apoyan justo en ella; los de piernas largas
llegan con los pies al suelo y los de cortas casi; `ChurchSeat.HIPS`). La cadera se mide con las
articulaciones de cada cuerpo (`CompanionSeating.hips_in_body`, con lo que mueve `BodyProportions`): sin ellas,
los de piernas cortas se sentaban hundidos en la tabla y con los pies metidos en el suelo,
respaldo echado atrás hasta 1 m, una tabla de canto en cada punta y otra debajo en cada junta. Los dibuja la casa
acabada (`House`), como los remates, y les pone choque en su propia capa (`PhysicsLayers.FURNITURE`),
que solo tiene el jugador: los colonos (y sus caminos) pasan entre ellos para llegar a su sitio. Cada
sitio es un `ChurchSeat`, una bancada (`RowingBench`) que no se planta, no se guarda y no es de las de
«A los bancos».

## Los hogares

Al acabarse la obra, `House` pone en cada hogar (en cada chimenea o, en la casa redonda, en el centro)
una **hoguera de verdad** (`Campfire`, marcada como
`hearth`): se le echa leña, se enciende, asa en sus ocho huecos, alumbra y calienta como cualquier
hoguera ([Objetos](items.md)), y el cocinero de los colonos la puede usar. No se puede desmontar: es
parte de la casa. Si se quita el suelo bajo un hogar, ahí no se pone.

- **El calor llena la casa.** Fuera, una hoguera calienta a pie de fuego y su calor se va en 6 m. En un
  refugio caldea además el aire hasta 12 m (`SurvivalNeeds.FIRE_ROOM_SHARE`); dentro de una casa
  (`House.contains`, sobre la planta y del suelo a la punta del tejado), toda la casa, por grande que sea y en
  cualquier piso. El refugio lo mide cada vez (`_measure_shelter`): con la puerta cerrada, una casa
  cuenta casi entera.
- **El humo.** Encendida, su chimenea (en la casa redonda, la punta del tejado) echa humo por arriba (`GPUParticles3D` en el marco de la casa),
  hacia donde sopla el viento del planeta. Si se quita la última piedra del cañón, no.

## Los remates

`House` dibuja lo que no son bloques (sin choque), con los materiales de la casa:

- un **tronco** de madera curtida a lo largo de la cumbrera (casas larga y en L, nave de la iglesia; en
  la L dobla la esquina), por tramos, en cada pieza de cresta;
- **lajas de piedra** a trechos desiguales por las cuatro limatesas (tejados a cuatro aguas sobre un
  rectángulo: casa larga, torre, y la nave y la torre de la iglesia);
- un **pináculo**, un palo curtido con su remate, en la punta de los tejados que acaban en una sola
  celda (torres, casa redonda); en la torre de la iglesia, una **cruz**;
- la **viga de la campana** en la torre de la iglesia;
- una **corona** de piedras gordas en lo alto de cada chimenea;
- los **flecos del alero**: las puntas de la paja colgando del canto del tejado por cada lado que da
  afuera, también siguiendo los escalones de lo redondo (`straw_fringe.gdshader`);
- el **marco hondo** de cada ventana: jambas, dintel y peana de madera metidos en el hueco, que dejan
  un ventanuco de unos 46 × 53 cm;
- el **marco de la puerta**, jambas y dintel por fuera del muro, que dejan la hoja metida, y un
  **escalón** de tablas delante, sobre la explanada.

Salen de los bloques que siguen en pie y se rehacen cuando cambia la grid: quitar con el martillo un
trozo de cumbrera quita su tramo de tronco, y tapar una ventana quita su marco.

## Desmontarla

Si se desmonta la obra o se le quitan todos los bloques, la casa se va (`House` mira cada segundo,
con la cámara a menos de 120 m y pasados 10 s desde que aparece); sus hogueras quedan como hogueras
sueltas, que ya se pueden desmontar.

## En los poblados

Las casas de los poblados son casas de estas, con medidas fijas (los prefabs de
`tools/build_settlement_prefabs.tscn`, ver [Poblados](settlements.md#prefabs-y-plantillas)), y llevan su
nodo House en modo de poblado (`House.create_village`): los mismos remates, la campana y los bancos, pero
no se guardan (salen del plano) y en cada hogar arde una lumbre de decorado (`SettlementFire`) de
`VILLAGE_LIT` (17 a 8 h, hora del sitio), con su humo; la herrería, sin lumbre. Su primera mirada (los
remates, de 4 a 15 ms) va de una casa por fotograma. Si el jugador la toca y pasa a la partida, `adopt` la
vuelve una casa normal: se guarda y sus hogares son hogueras de verdad.

## Guardado

La casa se guarda como un objeto del planeta: su marco, la forma con sus medidas y la grid (las casas
de antes, sin forma, son casas largas). Los bloques van con las
grids y cada hoguera por su lado, con su marca de hogar; al cargar, la casa vuelve a dar con ellas por
el sitio.
