# Poblados

Al final de las sendas del mundo y a sus lados hay poblados: granjas, aldeas, villas amuralladas y villas
con castillo, de construcciones de bloques con su gente ([Aldeanos](villagers.md)). Todo es de piedra seca
y bálago, las casas de B → Casas ([Casas](houses.md)): casas largas, en L, redondas y torres, graneros, la
herrería, la tienda, los puestos del mercadillo y la iglesia con su campanario, con su decorado; alrededor,
una cerca, una empalizada o la muralla de B → Murallas ([Murallas](walls.md)), con un castillo dentro en
las mayores. Se eligen y se trazan al crear el
planeta, después de las sendas y sobre el terreno definitivo. Las construcciones se levantan cuando
el jugador se acerca.

| Pieza | Qué hace |
|---|---|
| `SettlementSites` (`scripts/world/settlement_sites.gd`) | Los sitios (las puntas sueltas de las sendas y a sus lados) y el sorteo de cuáles llevan poblado |
| `SettlementLayout` (`scripts/world/settlement_layout.gd`) | El plano de un poblado: la plaza, y dónde va cada construcción, girada cómo, a qué altura, con su zócalo y su rampa |
| `SettlementField` (`scripts/world/settlement_field.gd`) | Lo junta todo en hilos, lo guarda en caché y abre el claro de los árboles |
| `SettlementFlatten` (`scripts/world/settlement_flatten.gd`) | El aplanado del terreno de cada poblado, en el grafo del terreno |
| `SettlementPrefab`, `SettlementTemplate` | Los datos: cada construcción (un blueprint) y cada clase de poblado |
| `SettlementProp` (`scripts/world/settlement_prop.gd`) | El decorado de una construcción: barriles, cajas, sacos, mercancía, letreros, el yunque, la cruz |
| `SettlementWall` (`scripts/world/settlement_wall.gd`) | La cerca: empalizada o cerca de varas, con sus puertas |
| `SettlementRampart` (`scripts/world/settlement_rampart.gd`) | La muralla de piedra de la villa y la del castillo (WallDesign sin terreno cargado) |
| `SettlementStreets` (`scripts/world/settlement_streets.gd`) | Las calles y la plaza de una villa, que pinta el terreno |
| `SettlementCropland` (`scripts/world/settlement_cropland.gd`) | Los campos de labor de alrededor, de adorno (`CropField` en modo `decor`) |
| `SettlementAnimal` (`scripts/world/settlement_animal.gd`) | El ganado de los cercados y los perros sueltos |
| `SettlementManager` (`scripts/world/settlement_manager.gd`) | En partida: levanta y quita las construcciones, y sabe cuáles ya son de la partida |
| `tools/build_settlement_prefabs.tscn` | Genera los prefabs (de HouseDesign) y las plantillas |
| `tools/settlement_plan_preview.tscn` | El plano de un poblado visto desde arriba, en un PNG |
| `tools/build_settlement_flatten.gd` | Genera `data/graph_functions/settlement_flatten.tres`, la función del aplanado |

`PlanetNetworks` lo lee de la caché antes de compilar el grafo (`load_settlements`, que mete el aplanado) o, sin
caché, lo traza después (`trace_settlements`: trazar, aplanar, recompilar y volver a trazar), y lo deja
en `Planet.get_settlements()`. `PlanetLoader._setup_settlements` crea el gestor.

## Dónde

1. **Puntas sueltas** (`SettlementSites.dead_ends`): los extremos de trazo a más de 30 m de cualquier
   otro trazo. Son los finales de los ramales, que ya acaban en un llano, y los de la red que no siguen a
   ninguna parte. La punta de una senda que llega a un cruce queda encima de otra y no cuenta. La
   dirección de llegada sale de los últimos 40 m del trazo.
2. **Junto a la senda** (`SettlementSites.roadside`): uno cada `roadside_spacing` m de trazo,
   apartado `roadside_setback` m del eje, a un lado o al otro según toque. Ninguno a menos de 200 m de
   los extremos de su trazo (cruces y puntas) ni a menos de 60 m de otro trazo. Para el trazado es
   como una punta: la senda llega por detrás y el poblado se abre hacia fuera de ella.
3. **Sorteo** (`SettlementSites.roll`): cada punta lleva poblado con probabilidad `fraction` y cada
   sitio junto a la senda con `roadside_fraction`. La tirada va antes que todo lo demás, así que un
   sitio no cambia de suerte por los de antes, y solo se busca plaza a los que salen.
4. **Plaza** (`SettlementLayout.find_center`): nueve sitios de 6 a 30 m más allá del sitio y hasta
   12 m a los lados. Gana el más llano, con desnivel medido a 12 m en cruz. Se descarta si pasa de
   `max_slope` o si queda a menos de 1,5 m sobre el mar. Un sitio junto a la senda sin plaza lo
   intenta al otro lado.
5. **Separación** (`SettlementSites.space`): por orden, se salta el que cae a menos de `min_spacing`
   de otro ya elegido. Las puntas van primero y mandan.

En la Tierra (todas las puntas, y junto a la senda uno cada 1000 m con la mitad de suerte) hay 291
puntas sueltas y 889 sitios junto a la senda. Salen 725 en el sorteo, 530 tienen plaza y 297 quedan
separados. De ellos, 292 poblados (126 junto a la senda) con 1191 construcciones: 114 granjas, 95
aldeas y 83 poblados, cada uno con su iglesia (medido con las plantillas de antes de las tiendas y la
cerca, que llevan más construcciones). El vecino más cercano queda a unos 1,9 km (mediana;
2,7 km el p90). Tarda 4,3 s la primera vez, con la lectura del suelo repartida en hilos. Con solo una
de cada tres puntas eran 60 poblados, a 4,4 km.

## El plano

Cada sitio elige plantilla al azar por su `weight`, con una semilla que sale de `seed` y del número del
sitio. `SettlementLayout.plan` coloca primero la construcción principal de la plantilla, al fondo de la
plaza y frente a la llegada de la senda; si no cabe, prueba abriéndose a los lados y más lejos. Las
demás van en corona alrededor:

- la puerta hacia el centro, con ±12° de giro al azar;
- fuera del sector de ±35° por el que llega la senda;
- a 3 m como poco unas de otras;
- a 6 m como poco del eje de cualquier senda (`TrailField.distance_at`);
- entre `plaza_radius` y `plaza_radius + ring_depth` del centro.

La huella de cada construcción incluye sus sitios de trabajo de fuera (el huerto, la leñera:
[Aldeanos](villagers.md)), que se asientan en el terreno al trazarla.

Se dan 24 intentos por construcción. La principal es lo que hace a la plantilla (un poblado sin su
iglesia no es un poblado): si no cabe, o al final caben menos de dos, el sitio prueba las demás
plantillas por orden, y si no cabe ninguna no hay poblado.

**El apoyo.** El suelo se lee en una rejilla, a 4 m como mucho, sobre las celdas del suelo de la grid
principal. El desnivel puede llegar a `max_step` o a `max_grade` por el lado largo de la huella, lo que
sea más: una choza no pasa de 3 m de zócalo y la iglesia o la casa larga llegan a unos 4 (con 3 para
todas, en 4 de cada 17 poblados no cabía la iglesia). La cara de arriba del suelo queda 0,3 m sobre
el punto más alto, por debajo del escalón del jugador (0,55). El suelo es una capa de celdas y va casi
enterrado. Bajo cada columna se pone piedra hasta 0,5 m por debajo del terreno, interpolado en la
rejilla. Si delante de la puerta el terreno queda más de 0,4 m por debajo del suelo, sale una rampa
de bloques inclinados de piedra, una celda más abajo cada vez, con piedra debajo. Si hacen falta más
de 4 celdas, la construcción no cabe ahí.

Cada construcción lleva su propio arriba (la vertical en su centro). El plano guarda por construcción
el prefab, su tipo (`kind`), la pose de su grid principal en el marco del terreno, el umbral de la
puerta y los bloques de más (zócalo y rampa: celda, bloque y giro).

## Prefabs y plantillas

Un **prefab** (`SettlementPrefab`, `data/settlements/prefabs/<id>.tres`) es un blueprint en el formato
de `GridBlueprint` y su ficha:

| Campo | |
|---|---|
| `id` | Nombre único; las grids lo llevan como `source_blueprint` |
| `kind` | Para qué sirve: `house`, `longhouse`, `storage`, `church`, `shop`, `smithy`, `stall`, `keep`, `hall` (y `wall`, las obras de la muralla) |
| `blueprint_path` | El JSON |
| `door`, `door_cell` | Lado de la puerta (±X o ±Z) y la celda (x, z) por la que se entra, en la grid principal |
| `foundation_material` | Material del zócalo y la rampa (piedra seca) |
| `design` | Las medidas de HouseDesign, si es una casa de B → Casas: lleva su nodo House (ver abajo) |
| `beds`, `workplaces`, `props` | Los lechos, los sitios de trabajo y el decorado |

La huella y el suelo salen del propio blueprint (`SettlementPrefab.measure`). La grid principal es la
primera, la de más bloques, y su capa más baja es el suelo.

Los genera `tools/build_settlement_prefabs.tscn` (`CATALOG`): casas de `HouseDesign.blueprint` con medidas
fijas, de piedra seca y bálago, con la hoja de la puerta, los ventanucos sin cristal y los hogares de sus
chimeneas. Lo que añade la herramienta:

- **los lechos** (`_beds`): de dos en dos celdas libres de cada piso (con suelo debajo y dos filas de aire
  encima), arrimados a un muro, con una celda libre entre uno y otro, lejos de la puerta (2,2 m), de los
  hogares (1,8 m) y de la escalera; los de abajo antes;
- **el ajuar** (arcón, barril, saco; en el granero sacos, cajas y barriles) y el banco del artesano, en las
  celdas libres de la planta baja arrimadas a un muro;
- **los muebles** (`_furnish`): un banco largo junto al hogar y, en la casa larga, el salón y la torre, una mesa
  larga; en la casa larga y el salón, un barril de cerveza. Los vecinos se sientan en ellos
  ([villagers.md](villagers.md#los-bancos-la-velada-y-el-frío));
- **lo de fuera**: la leñera o el huerto detrás (más allá del alero de -Z) y, en la casa redonda, la casa
  larga y el granero, un cercado con su ganado junto al testero de -X;
- **la tienda**: a un lado de la puerta, un mostrador de tres celdas abierto en la fachada (la fila de
  arriba del muro, sin ella) con la mercancía encima y el tendero detrás, y el letrero en el testero;
- **la herrería**: abierta por delante (sin la hoja de la puerta), la fragua en el hogar de la chimenea,
  el yunque delante y el herrero entre los dos;
- **los puestos**: suelo de piedra seca, un mostrador de dos losas de piedra con el paso entre ellas,
  postes de madera curtida en las esquinas y un tejadillo de paja a cuatro aguas (las piezas de
  `HouseDesign.roof_piece`).

| Prefab | Para qué | Medidas (HouseDesign) | Lechos | Fuera |
|---|---|---|---|---|
| `choza` | casa | redonda de 7 m | 2 | leñera |
| `casa_redonda` | casa | redonda de 9 m | 3 | huerto, cabras |
| `casa_corta` | casa | larga de 9 × 5, una chimenea | 2 | leñera |
| `casa` | casa | larga de 11 × 7, una chimenea | 3 | huerto |
| `casa_alta` | casa | larga de 11 × 7, dos pisos | 4 | leñera |
| `casa_ele` | casa | en L de 13 × 7, ala de 5 | 4 | huerto |
| `casa_torre` | casa | torre de 7 m, tres pisos con tejado | 3 | |
| `casa_larga` | casa larga | larga de 17 × 7, tres chimeneas | 6 | leñera, caballos |
| `granero` | almacén | larga de 11 × 7, sin chimenea | | vacas |
| `tienda` | tienda | larga de 11 × 7 con mostrador | 2 | |
| `herreria` | herrería | larga de 9 × 7, abierta por delante | | |
| `iglesia`, `iglesia_grande` | iglesia | campanario de 7 y de 9 m | | |
| `torre_homenaje` | el castillo | torre de 9 m, cuatro pisos y almenas | 4 | |
| `salon` | el castillo | larga de 15 × 9, dos pisos, dos chimeneas | 6 | |
| `puesto_comida`, `puesto_pieles`, `puesto_cacharros` | puesto | 3 × 3 | | |

**La casa en el poblado.** Un prefab con `design` lleva, como las de B → Casas, su nodo `House`
(`House.create_village`, `SettlementManager._place_house`): los remates (el tronco de la cumbrera, las
lajas, los marcos de las ventanas, los flecos del alero), la campana y los bancos de la iglesia, y en cada
hogar una lumbre de decorado (`SettlementFire`, no una hoguera de la partida) que arde de 17 a 8 h (hora
del sitio) y echa humo por su chimenea; la herrería, sin lumbre (tiene la fragua). No se guarda: va con el
decorado de la casa y se va con ella. Esas casas no se centran en su grid (`_centering`): el nodo lee la
grid en el marco del blueprint. Si la casa pasa a ser de la partida, su nodo también (`House.adopt`): se
guarda y sus hogares pasan a ser hogueras de verdad.

**Uno hecho con el martillo** sustituye a cualquiera: se construye (con sus puertas), se guarda como
blueprint y se copia `user://blueprints/<nombre>.json` encima de `data/settlements/prefabs/<id>.json`.
Después se ajustan `door` y `door_cell` en la ficha (y se vacía `design`). Los blueprints entran en la firma
de la caché, así que en la siguiente carga se vuelven a trazar los poblados.

Una **plantilla** (`SettlementTemplate`, `data/settlements/templates/<id>.tres`) es una clase de
poblado. Las lee todas `SettlementField.load_templates`. Una de otro bioma o de otra gente será una
plantilla nueva, no código nuevo.

| Plantilla | Peso | Principal | Las demás (al azar, con repetición) | Cuántas | Plaza | Cerca |
|---|---|---|---|---|---|---|
| `granja` | 0,36 | casa | granero, choza, casa corta, casa redonda | 1-3 | 8 m, corona de 10 | de varas |
| `aldea` | 0,34 | casa larga | choza, casa corta, casa, casa redonda, casa en L, granero, herrería, puesto de comida | 5-8 | 11 m, corona de 20 | empalizada |
| `villa` | 0,2 | iglesia | en las calles: casas (sin las de cercado), casa torre, herrería; en la plaza: tienda, herrería y puestos (6-9); 10 más arrimadas a la muralla | 16-28 | 16 m; 4 calles de 68 m | muralla de piedra |
| `castillo` | 0,1 | iglesia grande | como la villa, con dos tiendas (7-10 en la plaza) y 12 arrimadas; el castillo con la torre del homenaje y el salón | 18-30 | 18 m; 4 calles de 72 m | muralla de piedra |

**El decorado** (`SettlementPrefab.props`, `SettlementProp`) es como los sitios de trabajo: el plano lo
asienta (`"props"` de cada construcción; los de fuera, `grounded`, en el terreno) y `SettlementManager` lo
pone con la casa (`SettlementDecor.prop`), sin guardarlo. Hay barriles, cajas, sacos y arcones, el yunque y
la fragua, la cruz, el letrero colgado de un brazo con la seña de lo que se vende, el bastidor con una
piel, el secadero con pescado colgado y la mercancía: cualquier objeto del juego, que se ve con su escena
(`SettlementDecor.goods`, solo sus mallas). Los grandes llevan colisión.

`SettlementDecor.prop_mesh` reutiliza una malla por adorno. `village_meshes.gd` genera los barriles,
sacos, letreros, cruces, yunques, bastidores y secaderos. Cada secadero lleva siete ganchos con
sardinas. El secadero y los puestos llaman a `FishingItem.fish` para montar el pescado antes de que
la escena entre en el árbol.

La herramienta no pisa las plantillas que ya existen; con `-- --templates` las rehace.

```sh
godot --headless --path . res://tools/build_settlement_prefabs.tscn [-- --templates]
```

## La villa

Una plantilla con `layout = &"streets"` (`SettlementLayout._plan_streets`) no reparte en corona:

- **La plaza** (`plaza_radius`) es el mercado. La principal va a su fondo, frente a la llegada, con la puerta
  en el borde. Lo de `plaza_buildings` va en corro: los puestos dentro de la plaza, entre la mitad y siete
  décimas de su radio, y lo demás (la tienda, la herrería) en su borde, todo con la puerta al centro.
- **Las calles** (`streets`, de `street_width` de ancho) salen de la plaza y llegan hasta pasar la cerca.
  Primero, una por cada senda que entra en la villa (`_trail_ways`): donde la senda cruza el círculo de
  fuera (`street_length` + 8 m; los mínimos de la distancia a su eje por la vuelta, en el campo fino del
  terreno, el que se pinta) y de ahí hacia dentro por la senda, en círculos cada 4 m mientras la haya;
  luego, derecha a la plaza. Así la calle va encima de la senda y sale por la puerta alineada con la de
  fuera. Después, hasta `streets`, las de siempre por los huecos (a más de 35° de otra): hacia la llegada,
  a los lados y en diagonal hacia el fondo. Los solares llegan hasta `street_length` del centro. Una
  **ronda** las cruza a seis décimas de su largo, en cuerdas de 20°. Si una senda entra por el fondo, la
  principal se aparta a un lado.
- **Las casas** (`buildings`) van a los dos lados de cada tramo de calle, una tras otra, con la cara de la
  puerta a `STREET_SETBACK` m del borde. Por delante la huella llega solo al borde de la calle (la rampa,
  si hace falta, baja a ella). Su cuerpo, sin el decorado ni los sitios de trabajo de fuera, no puede
  pisar ninguna calle. Las sendas solo se miran bajo el cuerpo: la de llegada es la calle de entrada.
- Si no caben `count_min`, no hay villa y el sitio prueba las demás plantillas: solo sale en sitios
  bastante llanos.
- La cerca lleva puerta al final de cada calle.

`SettlementStreets` hace que las calles y la plaza las pinte el propio terreno con el material de las
sendas: el mismo borde con ruido, la misma mezcla por altura con el suelo de al lado, mojadas con la lluvia
y bajo la nieve. No hay malla. Cuando una villa está cerca (con su cerca), sus calles van a los
sombreadores como tramos (`shaders/lib/settlement_streets.gdshaderinc`): el eje de cada calle leído en el
suelo, sin los puntos que no la apartan más de 0,25 m de la recta, con su medio ancho; la plaza, un tramo
de un punto con su radio. Van en una textura global (`settlement_streets`, 192 tramos entre todas las
villas y las [calzadas](roads.md) cercanas, con `settlement_street_count` y una esfera que los abarca, `settlement_street_bounds`) en
coordenadas canónicas (mundo + desplazamiento del origen flotante), como la sangre de la vegetación, así
que no hay que moverlos al recentrar. Los sombreadores no recorren los tramos enteros: una rejilla plana
de 64 × 64 celdas (`settlement_street_cells`, con su marco en `settlement_street_grid`) dice, en cada
celda, qué tramos le pasan a menos de su medio ancho + 8 m, y por píxel solo se miran esos (recorrerlos
todos, con las decenas de tramos de una muralla, costaba unos 2 ms de GPU).
- `planet_biomes.gdshader` suma la calle al peso de la senda por píxel, a cualquier distancia, con el borde
  de la senda de lejos (`trail_edge_softness`, ensanchado con `trail_width_variation`), y solo en la
  superficie.
- `grass_wind.gdshader` encoge a su pie la hierba y el sotobosque cuya mata cae a más de 0,4 m dentro de una
  calle, como las sendas, que no tienen hierba; en el borde se deja algo.
Fuera de la esfera no se mira nada: sin una villa cerca no cuesta nada. En la fila 1, `w` es lo hecho del
tramo: las calles, 1; una calzada a medias se pinta a medias (`settlement_street_edge_done`), y la hierba
solo se esconde de la mitad para arriba.

Con las calles de 68 m, la villa del banco de pruebas sale con 35 construcciones y unos 70 lechos.

## Los cercados y los perros

Un adorno `&"pen"` (`SettlementProp.size`, `.animals`) es un cercado de varas (`SettlementWall` con la cerca
de las granjas, por el contorno leído al trazar, un poste cada 2 m) con su ganado dentro: vacas y un ternero
detrás del granero, cabras junto a la casa de tepe, caballos y un burro detrás de la casa larga.

`SettlementAnimal` es el modelo de la escena de fauna con sus animaciones (su `NPCModel` sin el
`AnimationTree`, que mandaría en el esqueleto, y sin IA, física ni salud): está quieto, pasea a otro sitio de su zona y, el que puede, se tumba; se pega al suelo con un rayo
como los aldeanos (también parado, cada segundo, por si apareció antes que la colisión del terreno). No se caza ni se guarda. A más de 140 m del jugador se oculta y no se anima. Los perros
(labrador o sabueso, uno por cada tres casas con gente, hasta seis) los suelta `SettlementVillagers` cuando
el poblado cobra vida, y van de la plaza a las puertas de las casas por el plano de paso del poblado
(`SettlementNav`, ver «Cómo se mueve» en `docs/villagers.md`).

## La cerca

La plantilla dice si lleva cerca (`SettlementTemplate.wall`). `SettlementLayout._wall` la traza con el
plano: la envolvente convexa de las huellas (con la rampa y los sitios de trabajo) y de la plaza,
apartada `WALL_GAP` (4 m), con un vértice cada 3,75° (`WALL_SEGMENTS`, 96) sobre el suelo y algo ondulada
para que no parezca trazada a compás. Cada tramo es cerca, puerta o hueco (sin suelo o bajo el mar). Lleva
puerta donde una senda pasa a menos de `WALL_GATE_TRAIL` (2,5 m) del centro de un tramo, siempre en la
llegada de la senda del poblado, y ninguna más estrecha que `WALL_GATE_MIN` (3,5 m).

`SettlementWall` la levanta cuando el poblado se levanta y la quita con él: decorado con colisión (una caja
por tramo), ni se guarda ni se toca con el martillo.

La empalizada tiene guardia (ver [Aldeanos](villagers.md)): dos puestos por puerta, por dentro a cada lado
y mirando fuera (`wall.posts`), y una ronda por dentro de la cerca (`wall.patrol`).

- **Empalizada** (aldeas, poblados y villas): troncos de 2,7 a 3,1 m con la punta afilada, uno cada 30 cm y
  enterrados medio metro, algo torcidos, con dos largueros por dentro. Cada puerta, entre dos postes de
  4 m con un dintel y las dos hojas de tablones abiertas hacia fuera.
- **Cerca de varas** (granjas): postes cada 2,2 m y tres varas; la puerta, dos postes.

Los troncos siguen el suelo entre vértices interpolado, no leído: van enterrados lo bastante para que no
floten en un suelo algo abombado. Todo va en `MultiMesh` (una malla por pieza).

## La muralla de piedra

Con `wall = &"stone"` (en una villa, `layout = &"streets"`) la cerca es la muralla de B → Murallas
([Murallas](walls.md)), trazada sola por `SettlementRampart` (`scripts/world/settlement_rampart.gd`) al
final del plano, sin terreno cargado: lee el suelo del generador como el resto del trazado
(`WallDesign.plan` y `Road.sample_with` aceptan una función de suelo en vez del terreno).

- **El recinto** (`SettlementRampart.plan`). Un polígono convexo de 5 a 12 lados circunscrito a las
  huellas y a la plaza: las tangentes a esa envolvente en unos rumbos repartidos con algo de azar,
  apartadas el radio de una torre más `OFFSET_CLEAR` (2,5 m), cortadas entre sí. Los lados que salen más
  cortos de lo que piden sus dos torres se quitan; ninguno pasa de `WallDesign.MAX_SIDE` (120 m). Muro de
  dos pisos y 3 m de grueso, torre redonda de 9 m almenada en cada esquina (`DESIGN`).
- **Los portones**, donde sale cada calle, uno por lado. Si dos calles salen por el mismo lado, se parte
  con una esquina (y su torre) entre ellas. Se prueban `PHASES` giros por número de lados y gana el que
  deja los portones más cerca de sus calles (tienen que caber con sus torres lejos de las esquinas).
- **Las calles** pasan por ellos (`SettlementLayout._through_gates`): cada una llega hasta poco antes de la
  muralla, va al centro de su portón y sigue 8 m más allá.
- **Los postigos**: uno en medio de cada lado sin portón de `POSTERN_SIDE` (36 m) o más.
- **Las casas arrimadas** (`_wall_lots`, hasta `wall_lots` de la plantilla): por dentro de los lienzos, de
  espaldas a la muralla a `WALL_LOT_GAP` (1 m) de su cara de dentro, con la puerta hacia dentro, lejos de
  las torres, los portones y los postigos, sin pisar calles. Llevan `"wall_lot"`.
- **El zócalo.** Cada columna se asienta en el perfil suavizado de su lado, como en la muralla del
  jugador; donde el terreno queda más bajo, piedra hasta 0,5 m bajo él (`"extra"`, como el de las casas).
  La franja y las explanadas no se abren a pico (el terreno ya viene aplanado), así que se pasan por alto
  `TOO_DEEP` y `TOO_STEEP`; si el terreno queda más de `MAX_BURY` (1,2 m) por encima del suelo del paso,
  o cualquier otro problema, no hay muralla y la villa no cabe ahí (el sitio prueba las demás plantillas).
- **Los guardias** (`_guards`): dos puestos por portón, por dentro a cada lado y mirando fuera
  (`wall.posts`), y la ronda (`wall.patrol`): un punto cada 14 m por dentro de los lienzos, lejos de las
  torres y de los portones (como los de la empalizada: [Aldeanos](villagers.md)).

**Las obras** (cada lienzo, torre y portón) van en `plan.buildings`, después de las casas, como unas más
(`SettlementRampart.as_buildings`): con su pose, su zócalo y lo justo para rehacer su blueprint
(`"part"`: las columnas del lienzo con `WallDesign.pack_columns`, o las medidas de la torre o del portón).
Así caben en la caché. Su prefab se hace en memoria la primera vez que hace falta
(`SettlementRampart.prefab`: `SettlementPrefab.built_data`, con un id del hash de lo que la rehace; las
torres iguales lo comparten), y con eso el gestor las levanta por tandas como las casas, pasan a la
partida si se tocan y se quitan al alejarse. Las torres llevan su nodo House (son casas de HouseDesign:
sus remates). La gente no espera a la muralla (`village_ready` se la salta). De lejos salen con lo demás
(`SettlementFar.village_arrays` rehace su blueprint en el hilo).

**En la Tierra.** La villa necesita un llano que la muralla pueda asentar: sus torres y portones van a un
nivel, y el relieve natural a 80 m de la plaza los enterraba de 2 a 6 m. Por eso:

- se descarta pronto (`SettlementLayout._flat_enough`, 21 lecturas del suelo) donde el relieve hasta
  `street_length` + 10 m se aparta de su plano más de 0,85 · `SettlementFlatten.MAX_CUT` (unos 10 m) o
  tiene más pendiente que `MAX_TILT`;
- la primera pasada (`SettlementField.build`, sobre el terreno sin aplanar) no mira lo enterrado
  (`cfg.rampart_loose`; el castillo deja ahí el doble de desnivel bajo la torre y el salón): solo decide
  dónde aplanar;
- el aplanado de una villa amurallada es casi un llano (`SettlementFlatten.STRENGTH_WALLED`, 0,97 en vez
  de 0,75): la muralla tapa su borde;
- la segunda pasada (`replan`, sobre el aplanado) sí lo mira; si no cabe, el sitio prueba las demás.

Medido el 2026-12-20 (semilla de la Tierra, `build/settlements/real_probe.tscn`): 212 poblados, 58 granjas,
144 aldeas, 9 villas y 1 castillo, con 25-34 casas cada una y murallas de 440-516 m enterradas como mucho
1,13 m en los pasos. El trazado tarda 39 s la primera vez (con las villas antiguas, 4,3 s): cada villa son
unos 0,2-1 s de trazado por pasada (las casas, la muralla y su zócalo leen el suelo del generador a
~0,15 ms por punto; el zócalo lo lee en una rejilla de 2 m, `SettlementRampart.FOOT_STEP`).

## El castillo

Una plantilla con `castle` (la torre del homenaje y lo demás, el salón) lleva un castillo
(`SettlementLayout._castle`), que se pone justo después de las calles que siguen a las sendas: un recinto
cuadrado de `CASTLE_SIDE` (44 m) de eje a eje del muro con su propia muralla (`CASTLE_WALL`: dos pisos, 2 m
de grueso, torres cuadradas de 7 m almenadas) y el portón en el lado que da a la plaza, a `CASTLE_GAP`
(3 m) de ella, en el primero de `CASTLE_BEARINGS` (desde el fondo, frente a la llegada, abriéndose a los
lados) que no cruza ninguna de esas calles. Dentro, la torre del homenaje al fondo y el salón a un lado,
con la puerta al patio (llevan `"castle"`). Las demás calles y las cuerdas de la ronda no lo cruzan, y la
iglesia va a un lado de la plaza; si no cabe en ninguno, en una parcela de calle. El recinto entra en las
huellas de la villa, así que la muralla de la villa lo rodea. `plan.castle` guarda sus esquinas y sus
portones.

**El plano desde arriba**, sin ventana, sobre un relieve inventado (con `--cross`, una segunda senda que
cruza de este a oeste; `--wall`, `--count_min`, `--streets` y `--length` cambian la plantilla):

```sh
godot --headless --path . res://tools/settlement_plan_preview.tscn -- --template=castillo --seed=4 [--slope=0.08] [--bumps=1.5] [--cross]
```

Deja `build/settlements/plan_<plantilla>_<semilla>.png` (cada bloque coloreado por material, el más alto
de cada píxel; los portones en dorado, los guardias en rojo y la ronda en azul) y dice lo que mide: con la
semilla 4, el castillo sale con 31 casas, la muralla de 510 m con 7 torres, 4 portones y 3 postigos
(15 000 bloques) y la del castillo (3900); el plano entero, unos 200 ms. Con `SettlementLayout.verbose` (lo
pone la herramienta) dice por qué no cabe.

## Los campos de labor

Alrededor de cada poblado hay campos de labor de adorno: no se aran, no se siembran ni se cosechan, no
se guardan y crecen con la estación. `template.fields` dice cuántos (mínimo y máximo): 2-3 la granja, 3-5
la aldea, 5-7 la villa y 6-8 la villa con castillo. Los traza `SettlementCropland.plan` al final de
`SettlementLayout.plan`, con su propio sorteo (no cambia el de las casas), y van en `plan.fields`; hasta
dónde llegan, en `plan.reach`.

**Dónde.** Cada campo es un bloque de hasta 32 × 32 celdas de 1 m (lo que da de sí un `CropField`):

- en la corona que empieza a `GAP` (6 m) de lo más lejano del poblado (las casas, la cerca o la muralla,
  los corrales) y tiene `BELT` (40 m) de ancho, repartidos alrededor con el ángulo de oro;
- a `TRAIL_GAP` (6 m) del eje de las sendas, a `STREET_GAP` (3 m) del borde de las calles y a `BETWEEN`
  (2 m) de los otros campos (se comprueba cada 4 m);
- el lado largo, el de los surcos, por la curva de nivel (con cinco lecturas del suelo); en llano,
  alrededor del poblado;
- del mayor de `SIZES` (32 × 32, 32 × 24, 28 × 20, 24 × 16, 20 × 12) que cabe en la corona y no sube más
  de `MAX_RISE` (4,5 m) de punta a punta: el terreno pinta los surcos a menos de 3 m del plano del campo
  (`FARMLAND_HEIGHT`).

Del suelo se guarda una rejilla cada 10 m (`STEP`: 4 × 4 lecturas en uno de 32 m), y cada celda saca de
ella la altura de sus cuatro puntos, como si se hubiera medido; con la cámara a menos de 60 m, el campo los
vuelve a medir en el terreno de verdad, como los del jugador. Va partido en franjas a lo largo de los surcos,
de 5 a 10 filas, con una linde de una fila sin arar entre dos. Cada franja lleva su cultivo (`CROPS`): cebada (un tercio), habas,
nabos, lino, arada sin sembrar o en barbecho (sin arar: hierba).

**La estación** (`SettlementCropland.stage`, cada 20 s). En la fase del año local, con un adelanto de
±0,04 por campo (`LAG`):

| Cultivo | Se siembra | Está granado | Se siega |
|---|---|---|---|
| Cebada | 0 (el equinoccio de primavera) | 0,30 | 0,42 |
| Habas | 0,02 | 0,27 | 0,40 |
| Lino | 0,04 | 0,30 | 0,42 |
| Nabos | 0,12 | 0,40 | 0,62 |

Fuera de esas fechas queda la tierra arada. Sin estaciones (en el ecuador, `Seasons.strength` < 0,35, o
sin calendario) cada franja se queda como salió en el sorteo, de 0,3 a 1.

**En partida.** `SettlementManager` los pone con la cerca y los quita con ella (`_build_grounds`): un
`CropField` con `decor` por campo, fuera de `CropField.GROUP` (ni el jugador ni el labrador lo tocan) y de
la partida. `Farmland` pinta su tierra con la de los campos del jugador (los 16 más cercanos a menos de
400 m), y las matas son las de siempre. Para no dar tirones al llegar:

- cada campo rellena sus celdas de 384 en 384 (1,3 ms la tanda), y solo un campo por fotograma;
- el búfer de sus matas se calcula en un hilo (3 ms por campo); en el de juego quedan 1,4 ms de copiar
  las celdas;
- `CropField.warm_looks` hace las mallas de todos los cultivos al cargar (44 ms entre todas; la primera
  costaba 17).

Los árboles no salen en los campos: el claro llega hasta `plan.reach`. La vista previa del plano los
pinta en franjas del color de su cultivo.

## El claro de los árboles

Los árboles no brotan dentro de los poblados. En su grafo de densidad (los generadores con
`"trail_clearance"`, junto al claro de las sendas) se multiplica la función de
`SettlementField.clearance_graph`. Esa función lee una imagen de 4096 × 2048 R8 con la distancia con
signo al borde del claro de cada poblado: el centro de la plaza y el radio de lo más lejano (las casas o
los campos, `plan.reach`), más `clear_margin`. Es la convención del nodo `SdfSphereHeightmap`, con el factor de las sendas.

Una distancia a un círculo se interpola bien salvo cerca del centro, donde no importa. Junto al borde,
con téxeles de 46 × 58 m, el error es de una docena de metros y el claro sale algo irregular;
`clear_margin` (14 m) lo cubre. Los árboles vuelven del todo a 6 m del borde. Cuesta unos 20 ms
compilarlo en cada generador. `"settlement_clearance": false` en un generador lo deja fuera.

La hierba, las matas y las piedras pequeñas siguen saliendo: entre las casas quedan bien y bajo el suelo
no se ven. En los campos la hierba no brota sobre lo arado (como en los del jugador), pero las matas y las
piedras sí. En la esquina más alta de una huella el suelo queda solo 0,3 m sobre el terreno, y ahí
puede asomar alguna brizna por dentro.

## En partida

`SettlementManager` mira cada 0,5 s a qué distancia está el jugador del centro de cada poblado. A
menos de `load_distance` encola sus construcciones. A más de `unload_distance` quita las que nadie ha
tocado.

A 300 m del umbral de carga, el gestor pide en segundo plano las escenas de los prefabs cercanos,
las de los perros y, si hay población, las bibliotecas de animación de los vecinos. El primer
vecino se empieza a vestir cuando terminan esas peticiones de animación. El gestor conserva
los recursos para las siguientes visitas.
Al cargar el planeta se preparan las mallas comunes de las camas, los recipientes, el huerto y
la fragua y, si hay aldeanos, el catálogo y los materiales de los personajes. `ProcMesh` comparte
las texturas de ruido idénticas entre materiales. En estas mallas se genera primero una miniatura
de 16 × 16 y se pide la resolución original en segundo plano. En Godot 4.6 la primera imagen de
`NoiseTexture2D` se calcula en el hilo principal al final del fotograma, fuera de `_process`.
`ForgeVisual` conserva también las mallas de los objetos de la fragua para las siguientes visitas.

Cada casa se levanta en varias etapas.

1. El hilo principal crea las grids, fija su anclaje y resuelve las propiedades de los materiales.
   Las casas de más de 12 celdas en X o Z siguen centradas en sus grids, sin moverse en el mundo.
2. Una tarea de `WorkerThreadPool` lee los bloques del prefab, añade su zócalo y su rampa a una
   copia local y prepara la geometría y las cajas de colisión por chunk. El plano original sigue
   disponible para la malla de lejos. La tarea nunca accede a nodos de la escena.
3. El hilo principal coloca bloques en tandas, revisando cada ocho bloques un presupuesto de
   1,8 ms por fotograma. La instalación de mallas y colisiones y el decorado pueden superar
   ese presupuesto. Si cambia la grid se descarta la geometría preparada y se reconstruye.
4. Si el jugador se aleja a mitad de una casa, se quitan las grids parciales y el resultado del
   hilo se descarta al terminar. Las casas completas se retiran de una en una por fotograma.
   Si el jugador vuelve, se conservan las que todavía están levantadas.

Prueba sin ventana en Godot 4.6 con una villa de 34 edificios (semilla 3, terreno plano).
Tiempos de CPU de `SettlementManager._process` al entrar directamente en el radio de carga
y salir después de que se complete la villa. Se excluyen el arranque del planeta, la población
y el renderizado. El percentil 95 incluye los fotogramas en que se espera al hilo.

| Primera visita | Antes | Después |
|---|---:|---:|
| Carga, percentil 95 | 12,58 ms | 2,18 ms |
| Carga, máximo | 39,51 ms | 3,76 ms |
| Descarga, máximo | 9,45 ms | 0,72 ms |
| Fotogramas hasta completar la villa | 103 | 160 |

En una pasada simulada a 120 m/s, a 40 m de altura y con pasos de 1/60 s, la última casa
estuvo lista 236 m antes de cruzar el centro. Con menos fotogramas disponibles o más velocidad
la malla de lejos puede seguir visible al llegar.

**El guardado.** Las grids de un poblado llevan `GridBase.settlement` ("<poblado>:<casa>") y
`GridManager.get_save_data` se las salta: salen siempre iguales del plano. Una casa pasa a ser de la
partida en cualquiera de estos casos:

- el jugador pone o quita un bloque o un colocable (abrir o cerrar la puerta no cuenta:
  `GridBase.set_prop_state` no avisa);
- un golpe rompe un bloque;
- desaparece alguna de sus grids sin que la quite el poblado (desmontarla, convertirla en dinámica).

Desde entonces la casa es una construcción normal: se guarda con la partida y no se quita al alejarse.
El gestor apunta su clave en `claimed` (`save_category` "planet", `entity_id` "<planeta>_settlements")
y ya no la levanta. Al cargar una partida, `prepare_restore` suelta antes las grids del poblado, para
que no cuenten como tocadas cuando `GridManager` las quita. El daño que no rompe ningún bloque no
cuenta y se pierde al alejarse.

## De lejos y en el mapa

**De lejos** (`SettlementFar`, `scripts/world/settlement_far.gd`). Entre `load_distance` y `far_distance`,
cada poblado es una sola malla sin texturas, con el color medio de cada material (`SettlementFar.COLORS`,
sacado de sus albedos). Sale del blueprint de cada casa, con su zócalo, su rampa y la empalizada:

- los cubos, con las caras de un mismo material en un mismo plano juntas en rectángulos;
- los faldones y las cumbreras de paja, tejuelas o tepe: cada hilera de piezas iguales, como una sola tira
  con el perfil sin las capas;
- las rampas, esquinas, paneles y losas, como en la grid;
- sin carpintería (postes, listones, riostras, escuadras), sin puertas ni decorado, y sin la cerca de
  varas;
- bajo el suelo de cada casa, un faldón de piedra de 2 m, por si el terreno de lejos queda más bajo que el
  de cerca.

Son de 130 a 680 triángulos por casa en vez de 2000-7000, y de 0,3 a 4 ms por casa. La malla de cada poblado
se hace en un hilo (`WorkerThreadPool`) y se suelta pasados `far_distance` + 300 m. Las caras van metidas
5 cm hacia dentro, así que mientras el poblado se levanta las casas de verdad tapan las de lejos sin
parpadear. Cuando ya están todas, la malla se esconde. Las casas que son de la partida no salen en ella:
al pasar una a la partida, la malla se rehace.

**En el mapa** (`SettlementMap`, `scripts/ui/settlement_map.gd`). El mapa grande (M) y el minimapa
dibujan todos los poblados (`SettlementManager.map_sites`) con un icono por plantilla
(`textures/icons/settlements`): la granja con su cerca, la aldea con dos casas, el poblado con la iglesia y
la villa tras la empalizada. En el mapa grande, de lejos, cada poblado es un
punto. Los que el jugador conoce van en hueso y los demás, apagados. Un poblado se conoce cuando se ha
visto de cerca (a menos de `load_distance`, y queda guardado en la partida) o cuando lo nombra un encargo
abierto. Con el zoom cerca, el mapa grande rotula los conocidos con su nombre
(`SettlementPopulation.village_name`).

## Consola

`village` dice qué poblado es el más cercano (su plantilla y cuántas construcciones tiene), a cuántos
metros y en qué rumbo, y cuántos hay en el planeta. `village tp` deja al jugador de pie en su plaza.

## El aplanado

El terreno de cada poblado se acerca a un plano con su pendiente media, hasta 40 m más allá de lo más
lejano y fundiéndose con el de alrededor en 75 m más. Va en el grafo del terreno, como las sendas, así
que el terreno nace aplanado, sin ediciones que guardar, y se ve igual de lejos.

- **No del todo.** El peso dentro es `STRENGTH` (0,75), no 1. Un plano perfecto en terreno ondulado se
  veía como una plataforma recortada en el paisaje; así los bultos se suavizan pero el relieve natural
  se nota. Se mezclan las SDF, no las alturas, y la del terreno crece menos de un metro por metro (bajo
  tierra, un tercio), así que el suelo se acerca al plano entre tres cuartos y nueve décimas de lo
  que le falta, según el sitio.

- **El plano.** Mínimos cuadrados sobre el suelo de lo ocupado: el origen y la puerta de cada
  construcción, la plaza y las calles de una villa. No sobre todo el círculo, porque en el borde de una
  meseta medio círculo es ladera abajo. La pendiente se queda en `MAX_TILT` (0,25, la de una plaza)
  como mucho; con menos, el plano sigue pasando por la media de lo ocupado. En la Tierra la pendiente
  mediana es 0,185.
- **Dónde no.** Bajo el mar, junto a un río (de 15 a 45 m del cauce, para no rellenarlo) y donde haría
  falta mover más de 12 m de tierra (se retira hasta los 21 m). Un risco o un barranco junto al poblado
  se quedan.
- **El grafo.** `settlement_flatten.tres` va entre las sendas y las cuevas. Lee dos imágenes de
  4096 × 2048 RF en la convención de `SdfSphereHeightmap`: la cota del plano (el nodo da directamente su
  SDF) y el peso. Mezcla el campo con la SDF del plano por el peso, solo a menos de 60-90 m de la
  superficie. Lo que cada poblado escribe en ellas (`SettlementFlatten.fit`) va en la caché (`"flats"`);
  al cargar solo se pintan los téxeles.
- **Las cuevas.** Su ruido no sabe del relieve, y donde un túnel pasa justo bajo la superficie abre una
  boca. Dentro de un poblado volvería a vaciar lo rellenado, así que la función saca también su peso y
  las cuevas tienen un techo (`cave_roof`, entrada nueva de `cave_field.tres`, 0 fuera): el peso por
  8 m. Ya no hay bocas de cueva en las plazas.
- **La vegetación de cuevas.** Sus setas brotan donde el punto queda de 3 a 12 m bajo la superficie
  sin tallar que reconstruye su grafo (`cave_vegetation_field.tres`, como con los ríos). Donde el
  aplanado rebaja el suelo, eso es la superficie, y salían setas fuera. Su grafo lleva también la
  función del aplanado, tras el tallado de los ríos, y `VegetationGenerators._load_graph` le mete las
  imágenes (`SettlementFlatten.present`). Medido: de 2418 puntos con setas en la superficie de los
  poblados a 6, de 32 260.
- **Las casas.** Con el aplanado en el grafo se vuelven a trazar todos los poblados en los mismos sitios
  y con la misma plantilla, sobre el suelo aplanado (`SettlementField.replan`): las casas se asientan en
  lo que haya de verdad. Si alguno ya no cabe, su llano se queda igual (los `"flats"` son aparte).

Trampas del nodo, medidas:

- **Las zonas constantes las lee como 0.** Fuera de los poblados es justo el neutro (peso 0), pero
  dentro el peso vale 1 en todo un trozo, y en un llano la cota también es igual. Los téxeles escritos
  llevan un temblor de 1 mm de cota y una millonésima de peso.
- **Solo lee la imagen cerca de su propia superficie.** Dos téxeles del polo llevan cotas de -1200 y
  2200 m para que lea todo el relieve.
- **La poda.** Un Select calcula siempre lo que prueba, aunque pode la rama que no elige, y el peso sale
  de restar dos valores que varían por el bloque, con lo que su rango nunca se cierra. El peso lleva un
  factor de 10⁶ y el Select prueba `max(peso - 0,002, 0)`. Lejos de los poblados ese rango es justo 0 y
  el runtime deja de leer la imagen. Sin esto, generar terreno costaba un 30 % más en todo el planeta.

Medido en la Tierra (`build/flatten_check/planet_flatten.tscn`):
- **Poblados.** Salen 287-288. Con el plano entero (`STRENGTH` 1), donde el peso
  era entero el suelo coincidía con el plano a 3-4 mm.
- **Coste de generar.** Un bloque de 32³ cuesta igual lejos de los poblados (5,2 frente a 5,1 ms) y un
  20 % más dentro de ellos.

## Caché y costes

`user://maps/<planeta>_settlements.bin` (zstd). La clave lleva la de las sendas (y con ella la huella
del generador), `settlement_settings`, la firma de las plantillas y los prefabs (incluido el contenido
de sus blueprints) y `SettlementField.FILE_VERSION`, que hay que subir al cambiar cómo se traza.

| | |
|---|---|
| Primera carga | 12 s (la Tierra, 16 hilos): trazar, aplanar, recompilar el grafo y volver a trazar; leer el suelo cuesta ~0,15 ms por punto |
| Cargas siguientes | La caché, las imágenes del claro y del aplanado, poca cosa; ~20 ms por generador de árboles al compilar el claro |
| Memoria | 8 MB la imagen del claro y 64 MB las dos del aplanado |
| Levantar una construcción | Preparación en un hilo y colocación por tandas (ver «En partida») |

## Configuración

`settlement_settings` en `data/planet/planet_earth.json`. Sin esa clave el planeta no tiene poblados.

| Clave | Por defecto | |
|---|---|---|
| `enabled` | true | |
| `seed` | 1 | El sorteo y las plantillas |
| `fraction` | 0,33 | Probabilidad de que una punta suelta lleve poblado (la Tierra: 1) |
| `min_spacing` | 1500 | Distancia mínima entre poblados (m) |
| `roadside_spacing` | 0 | Un sitio junto a la senda cada tanto (m de trazo); 0 = ninguno (la Tierra: 1000) |
| `roadside_setback` | 14 | Lo que se aparta del eje de la senda (m) |
| `roadside_fraction` | 0,5 | Probabilidad de que un sitio junto a la senda lleve poblado |
| `max_slope` | 0,25 | Desnivel / distancia que se acepta en la plaza |
| `max_step`, `max_grade` | 3, 0,25 | Desnivel dentro de una huella: hasta `max_step` m o `max_grade` por su lado largo, lo que sea más |
| `clear_margin` | 14 | Claro de los árboles más allá de lo más lejano (m) |
| `load_distance`, `unload_distance` | 600, 800 | Cuándo se levantan y se quitan (m) |
| `far_distance` | 4000 | Hasta dónde se ven de lejos (m) |

## Comprobaciones

```sh
godot --headless --path . res://tests/world/test_settlements.tscn [-- --only=prefabs,sites,layout,fields,rampart,walled,clearance,flatten,manager,villagers]
```

La prueba cubre:

- los prefabs: el hueco de su puerta, que delante no haya tejado hasta los 2 m, que desde la puerta se
  entre andando, que tengan ventanas, que cada cristal dé a fuera y que una puerta cierre la entrada
  (menos los puestos y la herrería, abiertos por delante);
- las puntas sueltas de unas sendas inventadas y el sorteo;
- el plano de cada plantilla sobre un llano y sobre una ladera del 12 %: separadas, con la puerta a la
  plaza, la llegada libre, el suelo a menos de un escalón y el zócalo dentro del terreno;
- que no hay plaza en un risco ni bajo el mar;
- que la cerca rodea todas las construcciones y tiene puerta donde llega la senda;
- los campos de labor de cada plantilla, en llano y en ladera del 10 %: los que pide, fuera del poblado
  y de la senda, sin pisarse, con las celdas en el suelo y sin subir más de MAX_RISE; y la estación (la
  cebada crece en primavera, está granada en verano y segada en invierno);
- en la villa amurallada levantada por el gestor, sus campos con todas las celdas sembradas, fuera de los
  del jugador y de la partida, y que se quitan al irse;
- la imagen del claro (también hasta los campos) y los árboles apartados, y la caché;
- el aplanado sobre una ladera: el plano sigue la pendiente con tope, pesa entero dentro y nada lejos, y
  no rellena un barranco de 30 m junto al poblado;
- el gestor con grids de verdad: levanta, no guarda, quita al alejarse, abrir una puerta no cuenta,
  pasa a la partida al poner un bloque o al desmontar, y una partida cargada no cuenta como tocada;
- la cancelación en pleno vuelo, la vuelta durante la descarga y la equivalencia de mallas, cajas, volumen y masa con la reconstrucción normal;
- el mapa: el poblado sale sin nombre hasta verlo de cerca, y se sigue conociendo al cargar;
- de lejos: la malla barata del poblado sale sin las casas de la partida y se esconde con todas
  levantadas.

## Pendiente

- **Las villas.** La campana de la iglesia aún no llama a los aldeanos (solo a los colonos). Sin guarnición en el castillo ni ronda por el adarve (la ronda va por dentro, al pie
  de la muralla). La muralla de lejos pesa (~19 000 triángulos: las almenas y los escalones de los
  lienzos van cara a cara). Al levantar una villa, la primera leñera y los remates de la iglesia (House)
  dan fotogramas de 15-28 ms sin ventana. El trazado de la Tierra pasó de 4 a 39 s (43 con los campos).
- **Los campos.** De adorno: nadie los trabaja, no se cosechan ni se ven de lejos (las matas, hasta 180 m;
  la tierra arada, hasta 400 m y solo los 16 campos más cercanos, contando los del jugador). Las matas y las
  piedras del sotobosque brotan dentro. Sin medir con ventana lo que cuestan en la GPU (el terreno mira los
  campos cercanos en cada píxel).
- **El terreno.** Sin hierba bajo las casas (el aplanado y las calles ya están).
- **De lejos.** Sin los cercados, el ganado ni la cerca de varas. Sin nieve en los tejados. Más allá de
  `far_distance` no se ve nada.
- **Reparar con el prefab.** `RepairSite` busca el blueprint en la biblioteca del jugador.
