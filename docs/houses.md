# Casas

Una casa entera, de la edad del hierro: muros de piedra seca, un tejado de bálago a cuatro aguas con un
tronco en la cumbrera, lajas de piedra por las limatesas y el alero desgreñado, puerta de madera curtida,
ventanucos hondos con marco y una o varias chimeneas, cada una con un hogar de verdad en la planta
baja. Se elige su medida, se coloca como un blueprint y se levanta con el martillo, como el brocal de un
[pozo](wells.md).

El modelo es la «Iron Age House 04» de CGTrader (solo como referencia visual): la casa tiene sus
propios materiales, hechos a imagen de ella y no los de siempre del juego (ver
[Materiales de las casas](building.md#materiales-de-las-casas-y-carpintería)):

- **piedra seca** (`drystone`): lajas grises de canto casi recto en hiladas desiguales, sin mortero;
- **bálago** (`straw`): paja larga gris y parda, en manojos, con capas de briznas sueltas que le dan
  bulto;
- **madera curtida** (`weathered`): tablas grises de intemperie, para los forjados, la escalera, la hoja
  de la puerta (`WoodenDoor`, con el estado `"finish": "weathered"`), los marcos y el tronco.

## Colocarla

Con el martillo, **B → Casas** (`HouseBuildPanel`) abre las medidas, con la vista de la casa (se gira
arrastrando), lo que mide y lo que cuesta:

| Medida | Qué es | Límites |
|---|---|---|
| Largo (X) | Por fuera de los muros, a lo largo de la cumbrera | 7 a 25 m |
| Ancho (Z) | Por fuera de los muros; impar, para que la cumbrera caiga en una fila de bloques | 5 a 11 m (7 con dos pisos o más: rellano y escalera), y no más que el largo |
| Pisos | Cada uno de 3 m | 1 o más, sin tope (las flechas llegan a 99; se puede escribir más) |
| Chimeneas | Cada una con su hogar | hasta 4, una por cada 4 m de largo que deje libre la escalera (`max_chimneys`): de un piso, 1 con 7 m, 2 con 9, 3 con 13, 4 con 17; con escalera, algo menos |

Sale de 11 × 7 m, un piso y una chimenea. Va siempre en **bloques de 1 m**, sea cual sea la celda del
martillo: las piezas del tejado y los pisos están hechos a esa medida.

**Colocar la casa** cierra el menú y la pone a colocar como un blueprint (`BlueprintPlacer`), con los
mismos controles (clic izquierdo confirma, derecho cancela, la rueda gira, ctrl + rueda aleja). La
puerta mira de entrada hacia el jugador.

**La explanada.** La casa va sobre un terreno llano: el fantasma enseña, además de la casa, la lámina
de lo que se va a allanar (los aleros y 0,75 m más por cada lado). Sale a la altura de la mediana del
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

`HouseDesign` hace el blueprint, en celdas desde 0:

- **El suelo**, una fila de piedra bajo los muros (fila 0).
- **Los muros**, de piedra seca, un bloque de grueso, de 1 a largo en X y de 1 a ancho en Z, hasta la
  fila 3 × pisos.
- **Los pisos**: el piso i tiene el aire en las filas 1 + 3i a 3 + 3i. El forjado del de encima es una
  losa de tablas en la mitad de arriba de la última fila: 2,5 m de techo libre. Arriba del todo, el
  desván queda abierto al tejado, como en las casas largas.
- **La escalera** (`stair_flights`): un tramo de tres rampas de madera por piso contra un testero, que
  sube hacia la fachada (+Z) desde z = 3 (`STAIR_Z`): la celda de z = 2, entre el muro de atrás y el pie
  de la rampa, es su rellano, para llegar a ella de frente sin saltar. Lleva un hueco de 2 × 2 en el
  forjado de encima (sobre las dos primeras rampas y la columna de al lado): por encima de cada rampa quedan dos filas libres y no hay
  que agacharse. Arriba se sale por la tercera rampa, de frente o de lado. Los tramos alternan de
  testero (el primero contra el de -X, el segundo contra el de +X…), así que el de encima nunca queda
  sobre la cabeza: se cruza la casa de un piso a otro.
- **El tejado**, de paja a cuatro aguas, con un alero de un bloque por cada lado: un anillo de piezas
  por fila (faldones en los lados, limatesas en las esquinas) y la cumbrera arriba, con sus remates de
  cuatro aguas en las puntas (ver [Tejados de paja](building.md#tejados-de-paja)). Sobre muros de un
  piso, el alero arranca a 3 m, justo encima de la puerta.
- **La puerta**, una hoja de madera curtida (`wooden_door`) en el centro del muro de +Z: de 1 × 2, o de
  2 × 2 si el largo es par, para que quede centrada. Se abre con E como cualquier puerta
  ([Puertas y trampillas](building.md#puertas-y-trampillas)).
- **Las ventanas** (`HouseDesign.windows`), huecos sin cristal (estamos en la edad del hierro) en la
  fila del medio de cada piso: a los lados de la puerta cada tres bloques, en el muro de atrás, encima
  de la puerta en los pisos de arriba y en el centro de los testeros. Su marco hondo de madera las
  deja en ventanucos de medio metro (ver Los remates).
- **Las chimeneas**, pegadas al muro de atrás (fila z = 2, `CHIMNEY_Z`): una sola, en el centro,
  frente a la puerta; varias, repartidas a lo largo, a lo menos 4 bloques una de otra y lejos de la
  escalera (`chimney_range`: de x = 5 con escalera, y hasta length - 3 con tres pisos o más). Cada
  una es un **hogar** en el suelo entre dos jambas de piedra de 2 m, con el muro detrás, la campana
  encima (tres bloques) y el cañón de un bloque que sube por todos los pisos arrimado al muro y sale
  por el faldón de atrás, una fila por encima de él. En el muro de atrás no hay ventanas detrás de una
  chimenea.

La grid cuenta siempre como apoyada en el suelo (`House.anchors`, `PlanetGrid.compute_anchor_cells`),
como el brocal de un pozo: por el lado bajo puede quedar en el aire.

## Los hogares

Al acabarse la obra, `House` pone en cada hogar una **hoguera de verdad** (`Campfire`, marcada como
`hearth`): se le echa leña, se enciende, asa en sus ocho huecos, alumbra y calienta como cualquier
hoguera ([Objetos](items.md)), y el cocinero de los colonos la puede usar. No se puede desmontar: es
parte de la casa. Si se quita el suelo bajo un hogar, ahí no se pone.

- **El calor llena la casa.** Fuera, una hoguera calienta a pie de fuego y su calor se va en 6 m. En un
  refugio caldea además el aire hasta 12 m (`SurvivalNeeds.FIRE_ROOM_SHARE`); dentro de una casa
  (`House.contains`, de muro a muro y del suelo a la cumbrera), toda la casa, por grande que sea y en
  cualquier piso. El refugio lo mide cada vez (`_measure_shelter`): con la puerta cerrada, una casa
  cuenta casi entera.
- **El humo.** Encendida, su chimenea echa humo por arriba (`GPUParticles3D` en el marco de la casa),
  hacia donde sopla el viento del planeta. Si se quita la última piedra del cañón, no.

## Los remates

`House` dibuja lo que no son bloques (sin choque), con los materiales de la casa:

- un **tronco** de madera curtida a lo largo de la cumbrera;
- **lajas de piedra** a trechos desiguales por las cuatro limatesas;
- una **corona** de piedras gordas en lo alto de cada chimenea;
- los **flecos del alero**: las puntas de la paja colgando del canto del tejado por los cuatro lados
  (`straw_fringe.gdshader`);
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

## Guardado

La casa se guarda como un objeto del planeta: su marco, las medidas y la grid. Los bloques van con las
grids y cada hoguera por su lado, con su marca de hogar; al cargar, la casa vuelve a dar con ellas por
el sitio.
