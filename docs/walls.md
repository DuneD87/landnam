# Murallas

Una muralla es un muro de piedra seca alrededor de un poblado o a lo largo de un paso. Lleva adarve y
parapeto almenado, torres en las esquinas que se marquen y, si se quiere, un portón grande entre dos
torres. Mezcla las [calzadas](roads.md) y las [casas](houses.md):

- Se traza punto a punto sobre el terreno, como una calzada.
- Su terreno (una franja bajo cada lado y una explanada bajo cada torre) se abre a pico, tramo a tramo.
- Sus obras (cada lienzo, cada torre y el portón) se levantan con piedra y martillo, como una casa.

| Pieza | Qué hace |
|---|---|
| `WallBuildPanel` (`scripts/ui/menu/wall_build_panel.gd`) | B → **Murallas**: las medidas, la vista de una muestra, lo que cuesta y «Trazar la muralla» |
| `WallPlacer` (`scripts/building/wall_placer.gd`) | El trazado punto a punto, con la franja, el muro, las torres, el portón y el panel |
| `WallDesign` (`scripts/building/wall_design.gd`) | Las medidas y el plan: el perfil de cada lado, los niveles, las torres, el portón y los blueprints de cada obra |
| `Wall` (`scripts/world/wall.gd`, `scenes/world/wall.tscn`) | La muralla trazada: ata sus calzadas y sus obras, dice qué obra espera al terreno y se guarda |
| `Road` (con `wall_id`) | La franja de cada lado y la explanada de cada torre: se abren y se pintan como una calzada |
| `RoadGuide` | El replanteo: las franjas con sus estacas y las explanadas, redondas |
| `House` / `HouseDesign` | Las torres: casas de forma torre (redondas o cuadradas), con huecos al adarve (`openings`) |
| `WoodenDoor` | Las dos hojas del portón: llevan el mismo `"gate"` en su estado y se abren juntas |

## Las medidas

Con el martillo, **B → Murallas**:

| Medida | Valores | De serie |
|---|---|---|
| Alto del muro | 1 a 3 pisos de 3 m (`STOREY`), del suelo al adarve | 2 (6 m) |
| Grueso | 2 a 4 m | 3 m |
| Torres | redondas (9 a 15 m de diámetro) o cuadradas (7 a 11 m de lado), siempre impares | redondas de 9 m |
| Pisos sobre el adarve | 1 a 3 | 1 |
| Remate de las torres | almenas o paja (los de las casas) | almenas |
| Ancho del portón | 2 a 6 m, pares | 4 m |
| Alto del portón | 2 m hasta un metro menos que el muro (y lo que da una hoja de puerta) | 4 m |

La vista enseña una torre, un lienzo, el portón y otro lienzo, y se gira arrastrando. Debajo sale lo que
cuestan 10 m de lienzo, una torre y el portón. Es piedra seca: con las medidas de serie, unas 225
piedras cada 10 m de lienzo y unas 520 cada torre.

## Trazarla

**Trazar la muralla** cierra el menú y empieza el trazado:

| Tecla | Qué hace |
|---|---|
| Clic izquierdo | Pone un punto donde se mira (a menos de 60 m de los pies). En el primero (con tres o más) cierra el recinto; en el último, termina la muralla abierta |
| E o Intro | Deja la muralla trazada |
| Clic derecho | Quita el último punto (si estaba cerrada, la vuelve a abrir); sin puntos, nada |
| T | Quita o pone la torre del punto que se mira (todos salen con torre) |
| P | Pone el portón en el lado que se mira, centrado donde se mira (uno por lado); otra vez, lo quita |
| F | En una muralla abierta, pasa el parapeto al otro lado (un recinto lo lleva siempre hacia fuera) |
| Rueda | El alto del muro, de piso en piso |
| Supr | Quita la muralla trazada que se mira, con su terreno y sus obras sin acabar. Devuelve lo que se les había aportado y lo levantado se queda en pie |
| Esc dos veces | Descarta el trazado |

**El trazado a medias no se pierde.** Al soltar el martillo, al colocar otra cosa (una casa, un pozo,
un blueprint) o al empezar otro trazado, se aparca (`hold`): se sigue viendo, sin la mirada, pero no
recoge teclas, así que se puede, por ejemplo, cavar con el pico mirándolo. Con el martillo en la mano y
nada más entre manos, se vuelve a él solo (`PlayerController._resume_trace`). Volver a pedirlo desde
el menú también sigue con él, con las medidas nuevas. Solo se descarta con **Esc dos veces**: el primero
avisa y el segundo, antes de 3 s, lo descarta. No se guarda con la partida.

Sobre el terreno se ve:

- la franja que habrá que abrir, en verde lo que vale y en rojo lo que no;
- encima, la cara de fuera del muro con su parapeto, para ver qué lado queda fuera;
- el contorno de cada torre, con una marca en su puerta de abajo;
- el portón, en dorado.

Arriba, un panel dice lo que mide, los golpes de pico, la piedra y por qué no se puede trazar. Como en
las calzadas, cada lado se mide al poner su punto (`Road.sample`), así que se puede ir andando mientras
se traza.

**Sin torre**, los dos lienzos se juntan a inglete: cada uno llega hasta el plano que parte el ángulo y
lo pasa medio metro (`MITER_OVERLAP`), para que no quede hueco en la esquina de fuera. En un ángulo
abierto esa esquina puede sobresalir hasta medio metro.

No se puede trazar si:

- un tramo no tiene suelo, pasa bajo el mar o tiene que cortar o rellenar demasiado (lo mismo que en una calzada);
- entre dos torres o en el portón hay más pendiente de la que admite una calzada (`Road.MAX_GRADE`);
- un lado mide más de 120 m (`MAX_SIDE`): se pone un punto en medio;
- un lado es tan corto que sus torres no dejan muro entre ellas;
- el portón y sus torres no caben en su lado (el aviso dice cuánto piden y cuánto mide el lado).

## El plan (`WallDesign.plan`)

**Los niveles.** El suelo del primer punto da el radio `r0`. Las torres, el portón y los extremos de cada
lado van fijos a un número entero de metros por encima o por debajo de él. Así la base de los lienzos,
el suelo de las torres y el del portón casan fila con fila. El adarve (lo alto del muro, `b + 3·pisos`)
queda justo al piso de la torre a esa altura, y por ahí van sus puertas.

**El perfil de cada lado** sigue el de una calzada: el suelo suavizado y sin pasar de `Road.MAX_GRADE`.
Además lleva los extremos fijos a su nivel, y el tramo del portón, llano a su nivel. Con eso,
`Road.layout` saca los tramos, lo que hay que cavar y los problemas.

**Los lienzos** van entre torres, inglete, extremo del portón o punta suelta (`_runs`). Cada uno es un
grid a lo largo del lado, con +Z hacia dentro del recinto: la fila 0 es la del parapeto.

- Cada columna de 1 m se asienta en el perfil, con su fila de abajo medio enterrada como el suelo de una
  casa, y sube los pisos del muro.
- Donde la columna de al lado sube una fila, el adarve lleva una rampa.
- Junto a una torre, el lienzo llega hasta su centro y se recorta celda a celda contra el borde de la
  torre, metiéndose 0,4 m (`TOWER_BITE`).
- El parapeto lleva almenas, una sí y una no.

**Las torres** son casas de `HouseDesign`:

- La puerta de abajo da hacia dentro del recinto.
- Cada lienzo que llega tiene una puerta al adarve en el piso a esa altura. Es la celda del muro de la
  torre más cerca del lienzo que no pisa la escalera (`tower_opening`).
- Se sube al adarve por su escalera.
- Su explanada es una calzada de un solo tramo, ancha como la torre más 1,5 m de margen (`PAD_APRON`).

**El portón** (`gate_blueprint`) tiene:

- dos torres macizas de 4 m a lo largo del muro (`GATE_TOWER`), cada una con una sala a la altura del
  adarve, con puertas a él, techo, parapeto almenado y saeteras;
- en medio, el paso de `gate_width` × `gate_height` con dintel y, encima, el adarve;
- dos hojas de madera curtida, que se abren juntas con E.

## Abrir el terreno y levantar las obras

Las franjas y las explanadas son calzadas con `wall_id`. Se abren a pico como cualquier calzada y se
replantean con las mismas estacas (con el pico o el martillo en la mano). Las explanadas se ven redondas.
Al cavar, el aviso habla de la muralla entera: el tramo, los tramos hechos, los golpes que faltan y las
obras listas para el martillo. El Supr de las calzadas no quita los tramos de una muralla.

Cada obra es un blueprint (`BlueprintSite`). Se le puede aportar la piedra con E cuando se quiera, pero
no se levanta hasta que estén hechos los tramos de terreno que pisa (`Wall.waits_for_ground`; avisa con
«Primero hay que abrir con el pico el terreno que pisa»). Esto vale para el jugador y para los colonos
constructores (`settler_build`). Las grids de los lienzos y del portón cuentan como apoyadas en el suelo,
como las de una casa (`Wall.anchors` → `PlanetGrid.standing_columns`). Las torres ya lo están por su casa.

**Los colonos y los compañeros** también abren el terreno:

- el oficio **Abrir terreno** (`SettlerDig`, `SettlerWork.Job.DIG`), desde el trono (en Obras) o con la
  rueda del grupo (Trabajad → Cavad), abre a pico los tramos de calzada, franja y explanada de su zona,
  antes los que espera alguna obra de muralla (`Wall.awaited`). Ver [Colonos](villagers.md);
- el **constructor**, cuando no tiene obra que levantar y una obra de muralla de su zona espera su
  terreno, lo abre él (`Wall.pending_ground`). Si no lleva pico, lo pide como cualquier herramienta.

Solo cavan con el jugador cerca (el terreno tiene que estar cargado). La piedra que sale va al cofre de
los mineros (la del constructor, al de los constructores).

Construyendo gratis (`BuildingSystem.free_build`), la muralla sale entera al trazarla: el terreno abierto
y las obras levantadas.

## Guardado

`Wall` es un objeto del planeta (`SAVEABLE_GROUP`) y guarda:

- las medidas y los puntos;
- si está cerrada;
- los `entity_id` de sus calzadas;
- cada obra con su grid, los tramos de los que depende y si ya está lista.

Las calzadas guardan su `wall_id`. Si una calzada de muralla se parte (`Road.remove_piece`), los dos
trozos lo conservan.
