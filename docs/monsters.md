# Monstruos

Además de las fieras, el mundo tiene monstruos. Algunos no se pueden matar hasta llegar a eras
futuras: el peligro es topárselos. El primero es Cthulhu. Los espectros de las cuevas sí se pueden
matar, pero son duros y van en grupo: al principio lo que sirve es el fuego.

## Cthulhu

Un gigante de unos 117 m (122 m con las alas) que cruza el mar a pie. No ataca. Lo que hace es
**mirar**: si ve al jugador, este se queda paralizado y pierde la cordura, toda si le sostiene la
mirada. La única forma de morir por él es un accidente: que pase por encima de tu barco.

Cómo se juega: los **presagios** avisan un minuto antes y dan tiempo a esconderse (bajo cubierta,
buceando, lejos de la costa). Si aun así te ve, **no le mires**: aparta la vista o tápate los ojos.

### Cuándo aparece

`CthulhuDirector` (lo crea `PlanetLoader` en planetas con mar, mapa del mundo y clima):

- El jugador tiene que estar **cerca del mar**: agua de mar o de océano de al menos 30 m de fondo
  bajo él o a menos de 700 m (en la costa vale, navegando también).
- Con esa condición sale de media una vez cada **10 h de juego** (`MEAN_INTERVAL`, 36 000 s).
- Después de un encuentro pasan al menos **5 días de calendario** sin otro (`COOLDOWN_DAYS`). Esa espera
  es lo único que se guarda en la partida (`abyss` en los datos del planeta).
- Primero llegan **su tormenta y los presagios** (ver abajo). **60 s después** sale de lo hondo a
  1,3–1,7 km, por donde se le oyó llamar, andando hacia un punto de mar a 200–420 m del jugador, para
  que pase cerca.
- Se hunde andando y se va (y con él la tormenta) cuando está a más de 2,6 km, cuando han pasado
  9 min o 75 s después de mirar al jugador. Un encuentro a medias no se guarda: al cargar no está.

### Presagios

Durante el minuto antes de salir (`CthulhuDirector._omens`):

- **Su tormenta** (el evento de clima `abyss`, forzado): cielo casi negro, lluvia, rayos, algo de
  niebla y la **mitad del oleaje** de `storm`. Entra en los 30 s de transición del clima.
- **El silencio**: las aves posadas cerca echan a volar al empezar. En 15 s se va toda la fauna
  (`AmbientFaunaSpawner.hush`): las aves se pierden de vista y los peces se alejan, como al anochecer.
  A los 10 s sale el aviso «El mar se ha quedado en silencio.». Al irse él, la fauna vuelve en 90 s.
- **El retumbar**: un zumbido grave que late y sube durante todo el aviso.
- **El mar hierve**: desde el 30 % del aviso brotan manchas de borbotones a 25–200 m del jugador, casi
  todas delante de la cámara y nunca bajo un casco. Cada una dura unos segundos y tiene sus burbujas,
  su vaho y un anillo de olas. Son cada vez más seguidas y más grandes.
- **La llamada**: 14 s antes de salir se le oye rugir, apagado, desde el punto por donde va a salir.
  Sale por ahí salvo que el jugador se haya alejado mucho.

### Cómo anda

- Cerca de la costa **pisa el fondo**. En lo hondo **vadea con el agua por la cintura** (52 m bajo
  el agua); el fondo no se ve.
- No se acerca a menos de 14 m de fondo. Si tiene la costa delante (260 m), frena y gira más deprisa.
- Anda a unos 10 m/s, con la animación de andar a 0,6× para que pese.
- Cada 70–140 s se para: a veces en reposo y a veces **despliega la amenaza** (alas y tentáculos),
  rugiendo.

### Agua y sonido

- **Al salir le chorrea el agua**: gotas que caen hasta el mar desde los hombros, los brazos, las garras,
  los bordes de las alas, la barba y la cola, con su sonido de cortina de agua. Se escurre en 45 s
  (`DRAIN_TIME`).
- **Espuma** donde las piernas y la cintura cortan el agua al andar, y un **reventón** en cada pisada y
  al asomar la cabeza.
- Es `AbyssSpray`: los shaders de los rociones (`OceanSpray`), con nubes de metros y gotas de un palmo.
  Más allá de 2,5 km de la cámara no se emite.
- **Sonido propio** (`tools/audio/build_cthulhu_sounds.py`): el rugido (león, oso, caimán y algo de
  elefante, bajados de tono, con un sub grave y la reverberación del mar abierto), la pisada (un golpe
  sub, el agua que revienta y la ola), la cortina de agua y el retumbar (bucles 3D suyos, fuertes al
  salir y al hundirse). Los clips son CC0 (ver [créditos](monster_audio_credits.md)).

### Olas

- **Al andar**: la cintura corta el agua como una proa ancha (estela de casco en `HullWaves`, que se
  dibuja hasta 2,5 km).
- **En cada pisada**: un anillo donde la espinilla corta el agua, de 1,3 m, que corre a 7,5 m/s
  durante 14 s.
- **Al asomar la cabeza** al salir: un anillo grande.
- Los anillos levantan y apartan de verdad los barcos al llegarles, por el lado que reciben primero
  (`Cthulhu._update_rings`). La flotación no ve las olas de `HullWaves`; esto lo suple.

### La mirada

Ve al jugador si se cumple todo esto, durante 0,8 s seguidos:

- Está a menos de 750 m y dentro de 110° de su frente.
- Hay **línea de visión** entre sus ojos y la cabeza o el pecho del jugador: nada en medio, ni una
  cubierta, ni una pared, ni el terreno. **Bajo cubierta no te ve**.
- El jugador no está con la cabeza más de 1,2 m bajo el agua (**buceando no te ve**).

Esconderse sirve sobre todo **antes** de que te vea. Una vez te ha visto:

1. Ruge, se para, se gira hacia el jugador y lo mira (animaciones Alerta y La mirada del abismo).
   El lomo, el pecho, el cuello y la cabeza giran por código (`CthulhuLookAt`) para clavar la cara
   en el jugador.
2. El jugador queda **paralizado** (`AbyssStare`, `PlayerController.is_transfixed`): sin moverse,
   sin acciones y sin timón. El cuerpo sigue con la gravedad, el agua y el barco. La vista **tira** sola
   hacia sus ojos, se cierra el encuadre, el mundo se retuerce y late el corazón. Sale el aviso «No le
   mires a los ojos. Aparta la vista o tápatelos (clic derecho).».
3. **No le mires.** En los ~7 s que dura, la cordura cae según lo que se le mire:
   - Con sus ojos a menos de 9° del centro de la vista, un 24 % por segundo: sostenerle la mirada la
     vacía entera.
   - Desde 38°, un 1,5 % por segundo: apartando la vista se pierde poco más de un 10 %.
   - El ratón gira la cámara al 60 % contra el tirón, que es proporcional al ángulo y tiene un tope de
     70°/s: se le puede ganar.
   - **Taparse los ojos** (clic derecho, el botón de la guardia): todo se queda casi negro, con algo de
     luz rojiza entre los dedos. Pasa un 10 % y el tirón baja al 35 %.
   - Si algo se pone en medio (una cubierta, la cabeza bajo el agua), no cuenta: él sigue comprobando
     la línea de visión mientras mira (`Cthulhu.target_visible`).
   - Con la vista apartada el efecto de pantalla y el latido bajan: así se nota que funciona.
4. Al acabar quedan **secuelas** (distorsión suave y latido): 3 min si se perdió un 60 % o más de
   cordura, menos si se perdió menos. Mira una sola vez por encuentro; después sigue andando y se va.

Lo que hace la cordura baja después está en [survival.md](survival.md#cordura-baja).

`notarget` hace que no vea al jugador.

### Accidentes

Las piernas, el cuerpo, la cola y los antebrazos son cápsulas (`Cthulhu.LIMBS`). Si una toca un barco:

- Le arranca el casco: `apply_damage_at` con 600 000 J en 5 m, cada 0,25 s mientras toca.
- Lo empuja hacia un lado y hacia delante.

Si el pecho del jugador queda dentro de una cápsula, muere aplastado (respeta `god`).

### Consola

| Comando | Qué hace |
|---|---|
| `cthulhu` | Dónde está, en qué estado, o cuánto falta para que pueda volver |
| `cthulhu spawn` | Trae la tormenta y lo saca en 6 s, a la distancia normal (los presagios, apretados) |
| `cthulhu omen` | Igual, con el minuto entero de presagios |
| `cthulhu gaze [distancia]` | Lo planta fuera del agua delante del jugador (420 m por defecto), mirándolo |
| `cthulhu leave` | Lo hunde |
| `cthulhu reset` | Lo quita y borra la espera entre encuentros |
| `cthulhu minions` | Hace saltar ya a los esbirros que lleva encima |
| `cthulhu off <pieza>` | Apaga o vuelve a encender una pieza para medirla: `model`, `riders`, `spray`, `shadow`, `wake`, `minions`, `minionshadow` |
| `weather abyss` | Solo la tormenta |

### Modelo

- La fuente es `~/Descargas/Cthulhu_Abyssal_Dreadwing_v6.blend` (Meshy, riggeado a mano).
- Se exporta con `tools/monsters/blender/export_cthulhu.py` a `models/monsters/cthulhu/cthulhu.glb`:
  solo el rig y la malla, con las acciones renombradas (`idle`, `walk`, `alert`, `threat`, `gaze`,
  `sweep`, `turn_l`, `turn_r`).
- Los bucles cierran con una copia de la primera pose, así que en Godot duran exactamente el ciclo.
- Mira a +Z. Escala ×72 en el juego.

```
blender -b ~/Descargas/Cthulhu_Abyssal_Dreadwing_v6.blend \
    -P tools/monsters/blender/export_cthulhu.py -- models/monsters/cthulhu/cthulhu.glb
```

`sweep` y los giros están exportados pero no se usan todavía.

### Pendiente

- Que compañeros y aldeanos reaccionen (huir, esconderse, perder cordura).

## Esbirros (Abyssal Maw)

Criaturas de 1,58 m que viven en comuna sobre Cthulhu. Cuando él anda cerca del jugador saltan al mar,
nadan deprisa dejando estela y van a por el jugador y sus compañeros para comérselos.

### La comuna

`CthulhuBrood` (la crea Cthulhu) lleva **40** (eran 80: sobraban y el abordaje hundía el juego) posados en su piel (`COUNT`): en los hombros, los brazos,
los antebrazos, la base de las alas, el lomo, el pecho, la nuca y la cadera, cada uno pegado a su hueso. Los sitios salen de `data/monsters/cthulhu_perches.json`,
que calcula `tools/monsters/build_cthulhu_perches.gd`: puntos de la malla que miran hacia arriba (o
hacia atrás en el lomo), por encima del agua, a unos 2,5 m unos de otros; hay 98 y se eligen 40 al azar.
Hay que rehacerlo si cambia el modelo de Cthulhu. Los posados solo respiran, y lo hacen con el coro de
poses (`PoseChoir`, ver Rendimiento): su propio esqueleto solo se anima al agacharse para saltar.

- **Cuándo saltan**: con el jugador a menos de **700 m** de Cthulhu (`LAUNCH_RANGE`, en horizontal desde
  donde corta el agua), o en cuanto él lo ve, esté a la distancia que esté. Solo mientras anda, se para
  o mira; no mientras sale o se hunde. Una sola oleada por encuentro.
- **El salto**: uno tras otro, cada 0,03–0,12 s (los 40 en unos 3 s). Cada uno se agacha (el principio del clip `leap`) y en
  el impulso deja su sitio a un esbirro de verdad que sale disparado hacia su presa: a 16–24 m/s, 5–9 m/s
  hacia arriba, más lo que avance Cthulhu. Cae al mar con salpicadura, anillo de olas y sonido.
- **La presa**: el jugador o uno de sus compañeros vivos cerca, al azar; el jugador cuenta doble.

### El esbirro

`Minion` (`scenes/monsters/Minion.tscn`) es una fiera más, sobre `NPCController`: persigue con
`CombatState` (perfil `data/fauna/combat/minion_combat.tres`), ve a 500 m y, si mata a alguien, se lo
come como las fieras (`Devouring`, clip `devour`). Lo que tiene de suyo:

- **No suelta a su presa**: la huele a 1,5 km (`PREY_SENSE`) aunque no la vea, y si se queda parado
  vuelve a por ella. Solo la suelta cuando muere.

- **Nada**: en agua honda flota con la espalda a flor de agua (en el sitio, de pie, con la cabeza
  fuera) y va a **9 m/s**. Al tocar fondo en la orilla se pone a correr y, al meterse en agua honda, nada.
  El agua no la esquiva (`AIController.amphibious`).
- **Estela**: es un vadeador de `HullWaves` (se dibuja hasta 450 m) y suelta rocío nadando deprisa (solo
  a menos de 150 m de la cámara). Los vadeadores tienen un tope (`MAX_WADERS`, 5, los más cercanos): el
  resto de huecos queda para los barcos.
- **En el agua no pelea con quien nada**: un compañero que nada a menos de 2,2 m (en plano; 2 m en
  vertical) de un esbirro que lo tiene de objetivo se va al fondo de un tirón (`Minion._try_snatch`,
  `Companion.drag_under`). Muere como siempre (aviso, morral en un saco) pero sin cuerpo: se hunde
  forcejeando 2,2 s y desaparece. Chapoteo, ola, salpicón de sangre y un **charco de sangre** en la
  superficie (`WaterBloodPool`, `shaders/combat/water_blood_pool.gdshader`): se abre en 7 s hasta 4,2 m de
  radio, sigue la altura y la inclinación de las olas en su centro y se apaga en los 15 s últimos de 50.
  Sin gore, no hay charco. El esbirro se zambulle 2,2 m con él (1,8 s) y vuelve a por su presa. (Antes
  se quedaban en un bucle: ni el esbirro ni el compañero sabían golpearse nadando.)
- **Aborda** (`Minion`, sección Abordaje): con su presa en un barco (dentro de su casco y a más de 0,8 m
  por encima de sus pies) mira cada 6 pasos el casco hacia ella; a menos de 14 m nada derecho a él (el
  corro lo dejaría esperando en el agua, `_steer`) y a menos de 0,9 m, o al chocar con él, se agarra.
  - **Trepa** (`climb`, en bucle relanzándolo sobre su misma pose) a 1,3 m/s con los pies a 0,28 m del
    casco, de cara a él y siguiéndolo con rayos (pecho y rodillas). Todo en el marco del barco: se mueve
    con él aunque navegue o cabecee.
  - **Remonta la borda** (`board`) cuando no hay casco a 1,6 m sobre sus pies y la borda queda a 1,65
    como mucho: el clip sube el hueso `Raiz` 1,35 m arriba y 0,94 adelante, y ese recorrido se le quita
    al clip (`_strip_board_root`) y lo hace el cuerpo, corrido poco a poco para casar con la borda (con
    la subida) y con donde se pone de pie (con el avance): el primer sitio con suelo y 1,3 m libres de
    0,65 a 2,5 m dentro del casco y hasta 2,5 m por debajo de la borda.
  - Con su presa a bordo no ataca desde el agua (`can_use_attack`): con ella asomada a un barco bajo la
    tenía a tiro y se quedaba dando zarpazos al casco.
  - **Como mucho 10 a la vez por barco** (`BOARD_MAX`), contando los que trepan y los vivos en cubierta
    (`_boarders`, `_boarders_on`). En juego subían los 80 que tenía entonces la comuna y el juego se hundía: a bordo cada
    uno va con su animación y su pelea. Sin sitio, no va derecho al casco ni se agarra: espera nadando en
    el corro (barato, en el coro) y sube cuando uno de arriba muere o cae al agua.
  - Deja en el log (`[Esbirro]`) cuándo trepa, remonta, sube a bordo y por qué se suelta.
  - Prueba: `tests/monsters/test_minion_boarding.tscn` (desde tierra, desde el agua, con la presa en la
    borda y, si está guardado, con `barco_01`; y el charco).
  - Se suelta y cae al agua si le dan, si se queda sin pared, si su presa deja el barco o tras 40 s; no
    vuelve a agarrarse en 2,5 s.
  - **En cubierta** el barco lo lleva (`_carry_deck`, como al jugador; sin el enganche de plataforma de
    Godot) y no lo atropella su propio barco (`_check_moving_ships`).
- **Solo choca con el mundo** (terreno, construcciones, barcos), como los compañeros: no con otras
  criaturas ni con el jugador. El corro los reparte.
- **Zarpazos** (`claws`): dos golpes, izquierda en F17 y derecha en F33, de 16 cada uno.
- **Vida** 55; corre a 5,2 m/s en tierra.
- **Sonido**: el del caimán (gruñido, siseo, herida y muerte), de momento.
- Muere cayéndose de lado (una muerte de reserva hecha por código: no hay clip). En el agua se hunde.
- Sus cadáveres duran 90 s. Ido Cthulhu, los que no cazan a nadie se quitan cuando no se ven y están a
  más de 60 m; cualquiera a más de 1,5 km, también.

`spawn minion [n] [distancia]` los pone sueltos delante (en el mar caen al fondo y suben a nado).
`cthulhu minions` hace saltar ya a los que lleva encima.

### Modelo

- La fuente es `~/Descargas/Abyssal_Maw_v2_2_Reducido.blend`: la `v2_1_Clips` (104k triángulos, de Meshy)
  reducida a **16k triángulos** (colapso, UV y pesos conservados, 4 huesos por vértice) con las normales
  de la alta horneadas en un mapa nuevo (`normal_reducida`, material `Abyssal Maw · Piel · reducida`). La
  alta va oculta en el .blend como `Abyssal Maw · Malla alta (referencia)` y no se exporta.
- Se exporta con `tools/monsters/blender/export_minion.py` a `models/monsters/minion/minion.glb`, con
  los clips renombrados: `idle`, `idle_water`, `swim`, `run`, `climb`, `board`, `leap`, `claws`, `grab`,
  `devour`. A 30 fps. Mira a +Z. `climb` sube 0,48 m/s a ritmo 1 (la mano que agarra baja 0,45 m en
  0,93 s) y es el único ciclo que no se pone en bucle (se relanza).
- Los ciclos se ponen en bucle en el juego (`Minion.prepare_clips`).

```
blender -b ~/Descargas/Abyssal_Maw_v2_2_Reducido.blend \
    -P tools/monsters/blender/export_minion.py -- models/monsters/minion/minion.glb
```

### Rendimiento

Con la comuna entera (entonces 80; ahora 40) todo lo de cada esbirro se multiplica; medido con `perf` en juego:

- **Coro de poses** (`scripts/monsters/pose_choir.gd`): los que hacen lo mismo que la masa (nadar,
  flotar, correr, quietos) no animan su esqueleto: su malla apunta a una "voz", un títere invisible que
  reproduce ese clip en bucle (4 fases por clip; se une a la más cercana a la suya). Godot manda las
  poses en el espacio del esqueleto y cada malla se dibuja en su sitio, así que 80 cuestan lo que unos
  pocos esqueletos (80 árboles propios: 2,9 ms por fotograma en CPU; 8 compartidos: 0,14 ms). Con algo
  propio (atacar, comer, saltar, un golpe, morir, un cambio de clip a medio fundir) vuelve a su árbol;
  entra al coro tras CHOIR_SETTLE s en el mismo estado. Mientras está en el coro, su hitbox de la cabeza
  se queda en la última pose de su esqueleto.
- **Ritmo** (`Minion._update_pace`): nadando a más de 40 m de su presa, paso entero de física e IA uno
  de cada 3 (entre medias se desliza); sin turno de ataque y a más de 8 m, la IA una de cada 3.
- **Altura del agua**: una sola evaluación de las olas en su sitio (`rest_displacement`, sin la búsqueda
  del punto exacto que hacen los barcos), sin el rizo de menos de 6 m, cada 8 pasos cerca de la cámara,
  24 lejos y 30 en tierra, prolongada entre muestras con la velocidad de la superficie, con un
  muestreador para todos y compartida por celdas de 3 m durante 0,1 s. Con `get_height_at` eran 5–9 ms.
- **El corro** (`CreatureCombatState._pick_flank_dir`): los demás se cuentan por 16 sectores alrededor
  del objetivo (antes, 80 × 80 × 16 ángulos), y `CombatDirector.engaged` se guarda por paso de física.
- **Cthulhu**: su `extra_cull_margin` va en el espacio local de la malla y se escala con el modelo (×72):
  `30.0 / MODEL_SCALE`. Un 30 a secas eran 2,2 km: nunca se descartaba, siempre iba a 104k triángulos y
  entraba en todas las cascadas de sombra.
- `perf` reparte el coste en `cthulhu`, `cthulhu:posados`, `esbirros`, `esbirros:agua`, `npc:ia`,
  `npc:mover` y `npc:anim`; `cthulhu off <pieza>` apaga una pieza para medirla.

### Pendiente de los esbirros

- **Abordaje**: probarlo en juego (cascos de varias alturas, con regala, navegando). Sube bien en juego
  (2026-11-28); tope de 10 a bordo pendiente de medir con `perf on`. Tres se soltaron «a 9,7 m sobre
  el agua»: mirar si el barco vuelca o trepan unos sobre otros.
- **El agarre** (`grab`): sujetar a la víctima en `Anclaje.Agarre` entre F25 y F86.
- **Clips que faltan**: la muerte (en tierra y en el agua) y la carrera con una zancada más larga (el
  clip avanza ~1,1 m/s a ritmo 1; para correr a 5 m/s patina aunque se acelere al doble).
- **Voz propia**.

## Espectros de las cuevas (Crimson Eyed Wraith)

Criaturas de 1,9 m con tres ojos en la cara y uno en cada palma. Viven en lo hondo de las cuevas (más
abajo que los trasgos), en grupos de 3 a 5.
Son fieras más (`Wraith`, `scripts/monsters/wraith.gd`, escena `scenes/monsters/Wraith.tscn`, sobre
`NPCController`): persiguen con `CombatState` (perfil `data/fauna/combat/wraith_combat.tres`), en corro
como los lobos, y si matan a alguien se lo comen (`Devouring`, clip `feed`).

### Cuándo salen

Los saca `WraithDirector` (`scripts/monsters/wraith_director.gd`). `PlanetLoader` crea uno por especie
(`SPECIES`: `wraith` y `goblin`, ver [Trasgos](#trasgos-de-las-cuevas-goblin-nightmare)), cada uno con
su franja de roca encima del jugador:

- Los espectros, con el jugador en **lo hondo de las cuevas**: de 70 m de roca encima para abajo (lo
  hondo del nivel 1, a 50±9 m, las bajadas y el nivel 2). Más arriba salen los trasgos. El sitio donde
  salen puede tener 10 m menos (o más) que la franja: la galería sube y baja.
- Se cuenta como **dentro de una cueva** con 10 m de roca encima o más (`UndergroundDepth`, la
  roca contra la superficie sin cuevas, la misma que oscurece las cuevas: la boca no cuenta; vale a
  cualquier altura, también en una montaña); la espera de 45 s corre solo dentro de la franja. Se lee en la cámara (donde la lee
  la luz del cielo), en la cabeza y a un metro de los pies, y vale la mayor; `wraith status` da las tres.
  Se lee con `Planet.get_underground_depth_generated`: el vóxel cargado de lo generado y sin editar no
  trae las capas (al leerlo con el VoxelTool solo vuelve la forma, y daba siempre 0), así que entonces
  se le pide ese vóxel al generador (`generate_block` de un vóxel), el mismo que hace la malla.
- Entonces, cada 3 s, un 20 % de que salga un **grupo de 3 a 5**. A 14–45 m en línea recta, donde el
  jugador no lo vea (más de 75° fuera de donde mira la cámara, o con roca en medio), en suelo de pie con
  1,9 m libres encima y también bajo tierra (8 m de roca o más). Suena el susurro de la cordura desde
  donde salen.
  - El sitio se busca **recorriendo la cueva** desde el pecho del jugador (`_walk`): 10 recorridos (la
    mitad hacia su espalda) de hasta 9 pasos de 3 a 8 m, cada uno hacia donde hay más aire de 9 rayos
    de 14 m abiertos 80° a cada lado, pegado a 1,2 m del suelo. Así sigue el túnel y dobla sus recodos.
    (Con rayos rectos al azar, en un túnel casi todos chocaban con la pared a 1-3 m y no salía nada.)
  - Prueba: `tests/monsters/test_wraith_spawn.tscn` (un túnel de cajas con un recodo).
- Lo han olido: **van a por él** desde que salen (sin verlo, a donde estaba, y lo buscan).
- **Un grupo vivo a la vez.** Cuando no queda ninguno (muertos o idos), 5 min bajo tierra sin otro.
- Mientras el jugador sigue bajo tierra, el que pierde la presa (dejó de verlo y se le pasó el
  recuerdo) lo vuelve a oler y va a por él otra vez. Antes se quedaban quietos tras un recodo y se
  quitaban sin haber llegado: el grupo salía y nadie lo veía.
- Se quitan los que no cazan a nadie cuando el jugador ya ha salido (a más de 90 m y fuera de su
  vista), y cualquiera a más de 260 m. Cada salida va al log con su motivo. **No se guardan**: al
  cargar no hay ninguno.
- En el log (`[Espectros]`): al crearse, cuando ya pueden salir, cada grupo que sale y, como mucho cada
  30 s, cuando quiere sacar uno y no encuentra sitio.

### El espectro

- **Vida** 150 (armadura 6 de corte, 4 de golpe, 3 de perforación) y guardia 60: un golpe suelto no los
  tambalea. Ven a 45 m (110° a cada lado, con línea de visión), oyen a 14 m y recuerdan 25 s. Avisan al
  grupo a 60 m.
- **Andan** acechando (`stalk`, encorvados y a tirones) y **corren** (`run`) a 4,2 m/s, hasta 7 m/s en
  carrera. Antes de entrar se plantan y alzan los brazos (`threaten`, 1,8 s).
- **Ataques**:
  - Zarpazo izquierdo y derecho (`claw_left` / `claw_right`): 18 cada uno, encadenados hasta tres.
  - Ráfaga (`flurry`): tres golpes seguidos (10, 10 y 12).
  - Salto (`pounce`): de 3 a 8 m, cae con las dos zarpas y la cabeza (34, no se para con el escudo) y
    puede seguir con un zarpazo. Es el `Basic_Jump` del trasgo pasado a su esqueleto (Meshy no lo
    sacaba para el espectro), sin el avance de la cadera (lo hace el cuerpo, 5 m) y con el arco hacia
    arriba al 70 %.
  - **La mirada de las palmas** (`gaze`): de 3,5 a 18 m, cada 18 s como mucho. Se planta, alza las manos
    y, con las palmas hacia su presa (~5 s), la paraliza. Necesita verla (de sus palmas a los ojos de
    ella, sin roca en medio).
    - Al **jugador**: la mirada del abismo de Cthulhu (`AbyssStare`), con menos sangría (`stare_drain`):
      mirándole de lleno quita ~30 % de cordura; con la vista apartada, casi nada. Como con Cthulhu, se
      puede apartar la vista o taparse los ojos (clic derecho).
    - A un **compañero** (`Companion.transfix`): quieto mirándole, sin pelear, sin alzar el escudo ni
      esquivar.
    - Con la presa paralizada, el que mira cede su turno (`CombatDirector`): entran otros dos. Los
      demás ataques valen el triple contra quien está paralizado (`CombatRead`: `transfixed`).
    - Si le hieren y se tambalea, o muere, suelta la mirada. Tras una mirada, ningún otro espectro
      mira a esa misma presa en 7 s (`GAZE_GAP`).
- **Solo chocan con el mundo** (como los esbirros): en una cueva estrecha se empujarían sin parar.
- **Voz propia** (`audio/monsters/wraith/`, eventos `combat_wraith_*`): una garganta humana rota, no
  un animal. Antes eran el puma y el lince, y en grupo sonaban a gatos peleándose.
  - `rattle`, estertor grave: acecha, espera su turno y come.
  - `hiss`, bufido con estertor: avisa, ataca y se topa con el fuego.
  - `shriek`, chillido ronco: al ver a su presa y al dejarse caer sobre ella.
  - `hurt` (quejido ahogado), `death` (lamento que acaba en gorgoteo) y `crawl` (chasquidos de
    articulaciones y dientes mientras trepa).
  - Al alzar las palmas, el susurro de la cordura (`sanity_whisper`).
  - Dos voces como mucho por sonido a la vez, para que un grupo no tape todo.
  - Los hace `tools/audio/build_wraith_sounds.py`: pulso glotal sintetizado con fritura vocal por
    formantes de vocal, trozos de las voces CC0 del jugador bajados de tono y reverberación de cueva.
    Créditos en `docs/monster_audio_credits.md`.
- **Ojos que brillan**: los tres de la cara y los de las palmas emiten en rojo (máscara
  `crimson_wraith_eyes.png`, `tools/monsters/make_eye_mask.py`: crece desde un punto de la UV de cada
  ojo por el rojo de la textura, sin las encías; un material propio por espectro, con la emisión que
  multiplica). En la oscuridad de la cueva se ven antes que el cuerpo.
  Brillan con un pulso leve, cuatro veces más durante la mirada y se apagan al morir.
- Mueren cayéndose de lado (`death`, hecha al exportar: no hay clip de Meshy).

### Trepar

Mientras se agarra, su gravedad es la de la superficie (`NPCController._gravity_here`): anda por la
pared o el techo como por el suelo, con la misma IA, el mismo `move_and_slide` y la animación de
trepar (`climb_up` en el hueco `swim` del árbol y `climb_idle` en `swim_idle`; siempre mira hacia donde
va). Va a 1,8 m/s.

- **Cuándo sube.**
  - Cualquiera sube por la pared que tiene delante si su presa está más de 1,5 m por encima.
  - Los **trepadores** (el 60 % del grupo, sorteado al nacer) buscan pared cuando la presa está a
    7–35 m: 8 rayos de 9 m a la altura del pecho, prefiriendo la pared cercana y hacia la presa. Van
    hacia ella y se agarran a 1 m.
  - No sube atacando, mirando, herido, dentro del círculo de luz ni en los 5–9 s después de bajar.
- **Por dónde va.** Apunta a 40 m por encima de su presa: en la pared casi todo es subir, así que
  llega al techo; en el techo lo vertical no cuenta y va derecho sobre ella.
  - Sigue la superficie con rayos: delante, para pasar una esquina hacia dentro (de la pared al
    techo); debajo; y, si debajo no hay nada, rodea la arista.
  - Al agarrarse y soltarse se endereza deprisa. Boca abajo del todo se le da un empujón de lado para
    que el giro tenga eje.
- **Se deja caer** sobre su presa (`_drop_onto`) si está al menos 1,6 m más abajo, a menos de 4,5 m en
  horizontal (más medio metro por metro de altura) y sin roca en medio.
  - Cae en un tiro con la gravedad del planeta que acaba a su lado en 0,35–0,75 s, con el ataque
    `drop` (`wraith_drop.tres`): las dos zarpas y la cabeza, 30, no se para con el escudo, chillido, y
    a veces sigue con un zarpazo.
  - Lo lanza `CreatureCombatState.force_attack`, sin turno ni distancia.
- **Se suelta** al llegar al suelo (la normal casi vertical), si no encuentra superficie, si le hieren
  boca abajo o pasados 14 s (cae).
  - Se da la vuelta sobre el centro del cuerpo, no sobre los pies: colgado del techo, girar sobre los
    pies metía la cápsula en la roca y la física lo sacaba por encima.
  - No se hace daño al caer (3 s de gracia).
- Agarrado o cayendo no da zarpazos ni mira. La luz de la antorcha lo aparta igual: en el techo, si la
  presa está en el círculo, no se deja caer.
- Prueba: `tests/monsters/test_wraith_climb.tscn`. Es una galería de cajas con el techo a 7 m: se
  agarra, sube, anda por el techo, cae junto a la presa y acaba de pie, sin daño.

### El fuego: la antorcha alzada

Manteniendo el ataque (clic izquierdo) con la antorcha en la mano derecha, el personaje la **alza**
(`idle_torch_focus`) y **anda** con ella en alto (no corre ni esprinta; `Anim.WALK_TORCH_FOCUS`: las
piernas andan y el brazo derecho la sostiene). Alzada, se abre un **círculo de luz** de 6 m alrededor
del jugador (`PlayerController.torch_ward`, en 0,6 s; se cierra en 0,35 al bajarla) y la luz de la
antorcha llega 1,6 veces más lejos y brilla 1,8 veces más (`VolumetricFire.boost`).

- Ningún espectro entra en el círculo (`Wraith._steer`, `PlayerController.torch_ward_at`): el que está
  dentro suelta lo que hacía y sale corriendo; el que llega lo rodea por el borde, siseando.
- A quien está dentro (el jugador o un compañero) no lo atacan ni lo miran; desde dentro tampoco.
- Nadando, trepando o paralizado no se sostiene. Se empieza quieto (como cualquier ataque); ya alzada,
  se puede andar. La antorcha de la mano izquierda no la alza (su clic es el del arma).

### Clips

`models/monsters/crimson_wraith/crimson_wraith.glb` (el FBX de Meshy con rig de Mixamo, 32 huesos, mira
a +Z), sacado con `tools/monsters/blender/export_cave_mixamo.py` (Blender 4.5):

```
blender -b --factory-startup -P tools/monsters/blender/export_cave_mixamo.py -- \
    wraith <Crimson_Eyed_Wraith…All_animation.fbx> models/monsters/crimson_wraith/crimson_wraith.glb \
    --donor=<Goblin_Nightmare…All_animation.fbx>
```

| Clip | De dónde sale |
|---|---|
| `idle` | Postura del primer fotograma de `Right_Hand_Sword_Slash`, respirando (6,4 s) |
| `walk` | `Walking` |
| `stalk` | `test` (el andar encorvado a tirones), en el sitio |
| `run` | `Run_02` |
| `claw_left` | `Shield_Push_Left` desde el fotograma 9; hiere de 0,74 a 1,02 s |
| `claw_right` | `Right_Hand_Sword_Slash`; hiere de 0,45 a 0,75 s |
| `flurry` | `Punch_Combo` |
| `palm_gaze` | `mage_soell_cast_3`: las palmas al frente de 1,0 a 2,6 s |
| `threaten` | `test2` (alza los brazos) |
| `pounce` | `Basic_Jump` del trasgo, pasado a su esqueleto (giro de cada hueso desde el reposo, en el espacio de la armadura) |
| `drop` | El mismo salto desde el despegue, sin subir: la caída la hace el cuerpo |
| `climb_up` / `climb_down` | `climbing_down_wall` (al revés para subir), tumbado contra la pared |
| `climb_idle` | Un fotograma de ese clip, colgado y respirando |
| `feed` | El aterrizaje agachado del salto del trasgo, más bajo (IK de las piernas) y dando bocados (1,6 s) |
| `death` | Hecha al exportar: se le doblan las rodillas y cae de lado |

Todos van sin avance de la cadera (lo hace el cuerpo). Los de trepar de Meshy suben de pie con la pared
delante: se giran 90° para que la pared quede bajo los pies del modelo, como trepa en el juego.
`Hang_and_Climb_Left` y los de lado metían las piernas en la pared: el espectro no los usa. `BiteReach`
ajusta la boca a la posición de los restos. En el juego (`Wraith.prepare_clips`, una vez para todos)
solo se hace `gaze`: `palm_gaze` con el gesto sostenido prolongado 3,4 s, incluido el movimiento de
cabeza y manos.

### Consola

`wraith [cantidad] [distancia]` suelta un grupo (6 si no se dice; 1-12) delante, a 12 m, en el suelo a
la altura del jugador: dentro de una cueva, en ella (el `spawn` de los animales los pondría encima, en la
superficie). `wraith spawn [cantidad]` saca un grupo como salen solos (bajo tierra, fuera de la vista, a por el
jugador), sin esperas ni azar. `wraith status` dice cuánto lleva bajo tierra, la roca que tiene encima, la
espera y cuántos quedan vivos. `wraith clear` los quita. `goblin` hace lo mismo con los trasgos. Pruebas:
`tests/monsters/test_wraith.tscn`, `test_wraith_climb.tscn`, `test_wraith_spawn.tscn` y
`test_goblin.tscn`.

### Pendiente de los espectros

- Clips de encajar un golpe y de morir de Meshy (la muerte se hace al exportar).
- Trepando solo se usa `climb_up`: `climb_down` (y en el trasgo `climb_left/right`) servirían para bajar
  de cara o moverse de lado sin girar el cuerpo.
- Saltar de una pared a otra, y subir a por la presa cuando es ella la que está en lo alto de una
  repisa.

## Trasgos de las cuevas (Goblin Nightmare)

Flacos, encorvados y más bajos que un hombre (la cabeza a ~1,1 m). Salen en el **primer nivel de las
cuevas**, por encima de los espectros, en grupos de 2 a 4, y **fuera, rondando las bocas**; con algunos grupos va un ogro. Son el espectro sin lo sobrenatural
(`Goblin`, `scripts/monsters/goblin.gd`, hereda de `Wraith`; escena `scenes/monsters/Goblin.tscn`, perfil
`data/fauna/combat/goblin_combat.tres`): trepan por paredes y techo, se dejan caer encima, saltan, cazan
en grupo y se comen lo que matan, pero las diferencias las dicen las propiedades de la escena:

- Sin la mirada de las palmas, sin ojos que brillan (`eye_mask` vacío) y **sin miedo al fuego**
  (`fears_fire`): la antorcha alzada no los aparta, hay que pelear.
- Grupo propio (`creature_group` `goblin`): `wraith clear` no los quita ni ellos cuentan como espectros.
- **Cuándo salen** (`WraithDirector`, especie `goblin`): con el jugador de 10 a 70 m de roca encima,
  pasados 30 s en esa franja, un 25 % cada 3 s; 4 min sin otro grupo cuando se acaba uno. Suena su
  parloteo desde donde salen.
- **Fuera, junto a las bocas** (`CaveMouthGoblins`, `scripts/monsters/cave_mouth_goblins.gd`, lo crea
  `PlanetLoader`): si das con un trasgo en la superficie, hay una cueva cerca.
  - Con el jugador fuera (menos de 10 m de roca encima), cada 20 s o al moverse 60 m se buscan las bocas
    del nivel 1 a 320 m (`CaveLevels.find_mouths`, en un hilo, unos 3-10 ms). Es una rejilla de 8 m
    que descarta casi todo con el ruido de las bocas y se queda con los puntos del eje de la galería
    cuyo centro está a 7 m bajo la superficie sin cuevas (`ENTRANCE_DEPTH`): ahí el techo llega
    arriba. Las que caen a menos de 60 m son la misma boca.
  - Cada boca nueva se mira una vez en el terreno (`_inspect`): la superficie sin cuevas encima de la
    entrada (Newton con `Planet.get_ground_sdf`) y si el generador entero deja aire 1,5 m por debajo,
    en la entrada o hasta 15 m hacia fuera (`Planet.get_generated_sdf`). Un poblado o una senda le
    ponen techo a la cueva, y entonces no hay boca; sobre el mar tampoco cuenta.
  - Cada 4 s, con menos de 2 grupos fuera, la boca abierta más cercana a 45-260 m sin grupo y con su
    espera cumplida tiene un 30 % de sacar 1-3 trasgos en la superficie de alrededor (3-20 m de la
    entrada, algo más hacia fuera): de pie, fuera de la roca, sin agua y, a menos de 150 m, donde el
    jugador no los vea. Viven ahí (`set_home`, deambulan a 20 m) sin ir a por nadie; si ven al
    jugador, pelean. La boca espera 10 min. Se quitan los que no cazan a nadie a más de 340 m y fuera
    de la vista.
  - Consola: `goblin mouths` lista las bocas que conoce (distancia, rumbo, abierta o tapada, espera) y
    `goblin mouth [cantidad]` saca un grupo junto a la abierta más cercana. En el registro aparece como
    `[Trasgos fuera]`.
- **Vida** 80 (armadura 2 de corte, 1 de golpe, 1 de perforación), guardia 35. Ven a 35 m y oyen a
  18 m. Más rápidos: persiguen a 4,6 m/s y rodean a 1,8.
- **Ataques**: zarpazo (`claw`, 12), tajo hacia arriba (`slash`, tres golpes de 9-10), combo de cuatro
  (`combo`, 7-9), salto (`pounce`, 20) y dejarse caer (`drop`, 18, con chillido).
- **Voz** (`audio/monsters/goblin/`, eventos `combat_goblin_*`, `tools/audio/build_goblin_sounds.py`,
  con las piezas de las de los espectros y de Cthulhu, más aguda): `chatter` (parloteo: acecha, espera y
  come), `snarl` (ataca), `screech` (avisa y se deja caer), `hurt` y `death`. Secos, sin la
  reverberación de cueva de los espectros: también salen fuera.
- **Clips** (`models/monsters/goblin/goblin.glb`, `export_cave_mixamo.py -- goblin <fbx> <glb>`): `idle`,
  `walk` (también para perseguir), `run`, `claw`, `slash` (`Charged_Upward_Slash`), `combo`
  (`Weapon_Combo`), `pounce` y `drop` (`Basic_Jump`), `feed`, `death`, `climb_up/down`
  (`climbing_down_wall`), `climb_left/right` (`Climb_*_with_Both_Limbs_inplace`) y `climb_idle`.
- Prueba: `tests/monsters/test_goblin.tscn` (también la búsqueda de bocas).

## El ogro de las cuevas (Pale Cave Ogre)

Pálido, barrigón y dos veces y media más alto que un hombre (~4,4 m; la cabeza a 4,0 m de pie). Hasta
2026-12-19 medía ~7 m (cuatro veces) y no cabía por todas las galerías. Va con los
trasgos: un 35 % de sus grupos sale con un ogro (`Ogre.GROUP_CHANCE`), dentro del primer nivel de las
cuevas (`WraithDirector`, especie `goblin`) y fuera, junto a las bocas (`CaveMouthGoblins`), si cabe
(`Ogre.has_room`: 4,8 m libres encima y 0,9 m alrededor; en una galería baja no sale).

- `Ogre` (`scripts/monsters/ogre.gd`) hereda de `Wraith` como el trasgo; escena `scenes/monsters/Ogre.tscn`
  (modelo a escala 2,35, cápsula de 0,7 × 4,2 m), perfil `data/fauna/combat/ogre_combat.tres`.
- No trepa (`climbs`), no tiene la mirada ni ojos que brillen y el fuego no lo aparta. Trasgos y ogro son
  **aliados** (`allies`, por `npc_type`): no se hieren con los barridos del otro.
- **Vida** 700 (armadura 8 de corte, 6 de golpe, 10 de perforación) y guardia 260: casi no se tambalea;
  cuando lo hace, `hurt`. Ve a 40 m (ojos a 3,9 m) y oye a 25 m. Lento (persigue a 3,4 m/s) y embiste a
  6,5.
- **Arma de dos manos** al azar entre las del juego (`Ogre.WEAPONS`: gran hacha, martillo de guerra,
  maza de piedra, espadón y labrys), a su escala (~2,4 m de hacha). Cuelga del esqueleto (que va escalado
  con el modelo) y se coloca cada fotograma en el puño derecho (`_place_weapon`, en `skeleton_updated`).
  El marco de agarre sale de los nudillos en reposo (`_grip_frame`): el mango del meñique al índice (+Y
  del arma) y el filo hacia los nudillos (+Z). Los golpes de arma hieren con `weapon_head` y
  `weapon_mid`, puntos sobre el arma (`Ogre.hit_point`, que `CreatureAttackRunner` usa para los nombres
  de `CreatureHit.bones` que no son huesos), y con el tipo de daño del arma (`Ogre.hit_kind`).
- **Ataques**: `smash`, de arriba abajo al suelo (60); `hammer`, el martillazo por encima de la cabeza
  (70); `spin`, el barrido girando, que da a todo alrededor (45); y `charge`, la embestida con la cabeza
  baja, de 6 a 15 m (40, 7 m de empujón). Ninguno se para con el escudo, y los de arma tienen
  superarmadura en el golpe.
- **Clips** (`models/monsters/ogre/ogre.glb`, `export_cave_mixamo.py -- ogre <fbx> <glb>`): `idle` (las
  manos juntas delante, respirando: el primer fotograma de `Attack`), `walk`, `run`, `smash` (`Attack`),
  `hammer` (`Heavy_Hammer_Swing`), `spin` (`Axe_Spin_Attack`), `charge` (`Male_Head_Down_Charge`, tres
  veces seguidas), `hurt` (`Face_Punch_Reaction_1`) y `death` (`Fall_Dead_from_Abdominal_Injury`).
- **Voz** (`audio/monsters/ogre/`, eventos `combat_ogre_*`, `tools/audio/build_ogre_sounds.py`: el oso y
  el león bajados de velocidad con una garganta sintetizada): `roar` (avisa y ataca), `grunt` (espera su
  turno), `hurt` y `death`, secos como los del trasgo. El golpe del arma suena a `swing_heavy`.
- Consola: `ogre [axe|hammer|maul|greatsword|labrys] [distancia]` saca uno delante (14 m si no se dice)
  y `ogre clear` los quita. Prueba: `tests/monsters/test_ogre.tscn`.

## El Terror Alado de Obsidiana (primer jefe)

Guarda las bajadas al nivel 2 de las cuevas (`docs/caves.md`): sale una sola vez por partida en la sala del
guardián de la primera bajada a la que llega el jugador, delante del sello de obsidiana. Al morir se rompen
todos los sellos y el nivel 2 queda abierto para siempre. Lo saca `CaveGuardian`; script
`scripts/monsters/obsidian_terror.gd`, escena `scenes/monsters/ObsidianTerror.tscn`, perfil
`data/fauna/combat/obsidian_terror_combat.tres`.

- **Tamaño**: el modelo mide 0,95 m y la escena lo escala ×4,5: la cabeza a ~3,3 m, las alas abiertas ~8,6 m.
  Cápsula de 0,95 × 3,9 m. Choca con el mundo y con los cuerpos: no atraviesa al jugador.
- **Vida** 900 (armadura 6 de corte, 4 de golpe y 8 de perforación: las flechas le hacen poco) y guardia
  260: un golpe suelto no lo tambalea; al romperla, 1,25 s vendido. Ve a 60 m, oye a 25 y recuerda 40 s. Territorial: no persigue más de
  70 m lejos de donde salió (`leash_distance`).
- **Anda** a 1,4 m/s y **corre** a 4,4 (los clips avanzan 0,32 y 0,98 m/s sin escalar).
- **Ataques**:
  - Zarpazo derecho (`claw`, clip `claw_right`): hasta 4,2 m, 38 de corte, se para con la guardia. Carga el
    brazo de 0,1 a 0,5 s y barre de 0,5 a 0,76.
  - Salto y golpe doble (`slam`, clip `jump_slam`): de 3,5 a 12 m, cada 7 s como mucho. Despega a ~0,5 s,
    avanza hasta 8 m hacia su presa y cae con los dos puños a 1,27 s: 60 de golpe a quien pillan las manos (no
    se para con la guardia) y una **onda** de 6,5 m que quita de 12 (borde) a 30 (centro), empuja y hace
    temblar la cámara. Aguanta los golpes en el aire (armadura 250 de 0,3 a 1,45 s). Lo prefiere contra quien
    se cubre, apunta o huye.
- **Clips** (`models/monsters/obsidian_terror/obsidian_terror.glb`, del v8 del .blend): `idle`, `walk`,
  `run`, `claw_right`, `jump_slam`, `hurt` (Hit_React, 1,03 s: retrocede, se apoya y vuelve) y `death` (2,57 s:
  cae en diagonal y queda tendido). Se exporta con
  `~/tools/blender-5.2.3-linux-x64/blender -b <Obsidian_Winged_Terror_Rig_vN.blend> -P
  tools/monsters/blender/export_obsidian_terror.py -- models/monsters/obsidian_terror/obsidian_terror.glb` (el
  Blender del sistema no trae numpy). Las acciones con hit/hurt/damage/daño/golpe en el nombre salen como
  `hurt` y las de death/die/muerte/morir como `death`. `-- --measure` saca la velocidad de la garra y la altura
  de las manos por fotograma para ajustar los golpes. La malla aparte con los dedos entrelazados del
  Jump_Slam no se exporta.
  - `hurt` es el tambaleo (al romperle la guardia o pararle un golpe): `stagger_time` 1,25 s, lo que dura el
    clip y un respiro. Un golpe suelto no lo hace reaccionar entero, solo el respingo del pecho y la cabeza.
  - Un modelo sin `death` se cae de espaldas girando la raíz (hecho en el juego).
- **Sonido**: el oso más grave (rugido, gruñido, herida), el mamut al morir, el rugido de Cthulhu al
  despertar y golpes de casco y roca en el golpe doble. De momento.

### Pendiente del jefe

- Voz propia y un clip de rugir al despertar.
- Volar: tiene alas y ningún clip de vuelo.
- Barra de vida de jefe en el HUD.
