# Combate

Combate en tiempo real al estilo souls: los golpes se resuelven por colisión con la
hoja real del arma, se esquiva rodando con fotogramas de invulnerabilidad, se puede
fijar al objetivo y hay armas cuerpo a cuerpo y a distancia. Los osos son hostiles
y sirven de banco de pruebas.

## Controles

| Acción | Tecla |
| --- | --- |
| Golpe ligero (encadena combo) | Clic izquierdo (un toque) |
| Golpe pesado (sigue cargando mientras se mantiene) | Clic izquierdo mantenido |
| Guardia (escudo con arma de una mano, o arma a dos manos) | Clic derecho mantenido |
| Parada | Alzar la guardia justo antes del golpe |
| Apuntar (arco, tirachinas, lanza sin escudo) | Clic derecho mantenido |
| Tensar y disparar / cargar y lanzar | Clic izquierdo mantenido, soltar |
| Picar con la lanza sin apuntar | Clic izquierdo |
| Esquivar rodando (quieto: paso atrás) | Alt o botón lateral del ratón |
| Fijar / soltar objetivo | Q o clic de rueda |
| Cambiar de objetivo | Soltar, mirar al nuevo rival y volver a marcar |
| Recoger una lanza clavada | E |
| Sacar / guardar el arma principal | R (reasignable en Opciones) |

## Equipo y armas guardadas

La pantalla de personaje distingue **arma principal**, **herramienta** y **mano secundaria**.
Equipar un arma la empuña; al seleccionar un pico, hacha o martillo en la barra, el arma sigue
equipada y pasa al cuerpo. Volver a su acceso la saca sin transferir otra unidad del inventario.
Pulsar otra vez el acceso seleccionado la guarda; también se puede usar R. En mando se usa
cruceta arriba (con el martillo sigue abriendo el menú de construcción). En cubierta R conserva
su función de remar.

Las espadas de una mano van en la cintura izquierda; las armas a dos manos, en diagonal sobre
la espalda; arcos y lanzas también tienen su anclaje en la espalda. El escudo queda en el brazo
con un arma de una mano o una herramienta, y pasa a la espalda con arco, arma a dos manos o
las manos guardadas. Transportado no permite bloquear. La antorcha izquierda sigue disponible
al guardar el arma si la mano está libre.

El muñeco de equipo muestra arma y escudo transportados. La barra marca el arma principal
equipada incluso al usar una herramienta. Guardar/cargar conserva el estado de las manos,
y las partidas anteriores migran su arma de la mano al nuevo hueco sin crear otra unidad.

`PlayerLoadout` presenta el equipo y cambia la misma instancia entre mano y cuerpo; los objetos
pertenecen solo a sus huecos de `CharacterWindow`. `WeaponCarry` usa `BoneAttachment3D`, ajusta
sus metros a la escala del esqueleto y deja espacio a la capa. Arma y escudo descansan contra
el cuerpo, bajo la mochila; equiparla no desplaza ninguno de sus anclajes hacia fuera. `ItemData.carry_offset`
permite corregir posición y giro de un modelo sobre el ajuste de su familia. El cambio de anclaje
es inmediato en esta versión; las animaciones de sacar/guardar pueden añadirse sobre ese cambio.

Comprobación de estados, conservación y compatibilidad de partidas:

```sh
godot --headless --path . res://tests/player/test_weapon_loadout.tscn
godot --path . --audio-driver Dummy res://tests/combat/weapon_carry_preview.tscn -- --background
```

La segunda guarda una galería de las posiciones en `build/combat/weapon_carry.png`.
Con `--back-sword` compara el espadón del Alba con/sin mochila desde cuatro ángulos y guarda
`build/combat/weapon_carry_back_sword.png`.
Con `--back-shield` hace la misma comparación con el escudo y guarda
`build/combat/weapon_carry_back_shield.png`.
Con `--hip-carry` muestra las armas de una mano en reposo, andando, corriendo y agachado en
`build/combat/weapon_carry_hip.png`. La punta cae hacia fuera y atrás para dejar libre la pierna.

Con un objetivo fijado, flechas, piedras y lanzas van a él con la caída compensada;
sin fijar, van a lo que hay bajo la mira.

El clic izquierdo decide al soltar: soltado antes de 0,18 s (`HOLD_TO_HEAVY`) es el golpe
ligero; mantenido hasta ahí, sale el pesado, que se sigue cargando mientras no se suelte.

Con una herramienta (hacha, pico o azada de piedra) el clic sigue talando, picando y allanando;
solo pega como arma cuando hay una criatura delante o un objetivo fijado. La azada allana con el
golpe del pico ([items.md](items.md#azada)).

## Armas

Las de la Edad de piedra se fabrican (a mano o en el banco de trabajo, ver
[items.md](items.md#fabricar)); las de hierro, de momento, solo empiezan en el inventario para
probar. `give <id>` en la consola da más. La penetración es la parte de la armadura del blanco que no
cuenta (ver [Armadura](#armadura)).

| Id | Arma | Daño | Tipo | Penetración | Ritmo | Notas |
| --- | --- | --- | --- | --- | --- | --- |
| `branch_01` | Rama | 9 | Contundente | — | 1,15 | Garrote largo (1,1 m); se recoge del suelo |
| `flint_knife` | Cuchillo de sílex | 12 | Tajo | 10 % | 1,40 | Despelleja; a mano |
| `bone_dagger` | Puñal de hueso | 13 | Perforante | 35 % | 1,45 | A mano |
| `flint_sword` | Espada de sílex | 22 | Tajo | 5 % | 0,95 | Pala de madera con lascas de sílex en los filos |
| `obsidian_sword` | Espada de obsidiana | 27 | Tajo | 10 % | 0,95 | La misma con lascas de obsidiana |
| `stone_club` | Maza de piedra | 25 | Contundente | — | 1,05 | Canto atado a un mango; tambalea mucho (36) |
| `stone_maul` | Mazo de piedra | 46 | Contundente | — | 0,95 | A dos manos; para el 55 % en guardia; tambalea 62 |
| `flint_spear` | Lanza de sílex | 21 (×1,5 lanzada) | Perforante | 25 % | 1,40 | Pica a 1,1 m o se arroja |
| `hunting_bow` | Arco de caza | 36 a tensión completa | Perforante | 30 % | — | Gasta `arrow` |
| `slingshot` | Tirachinas | 14 | Contundente | — | — | Gasta piedras (`stone_01`) |
| `stone_axe_01`, `stone_pickaxe_01` | Herramientas | 18 / 16 | Tajo / Perforante | — / 40 % | — | Solo con enemigo delante |
| `seax` | Seax | 14 | Tajo | 10 % | 1,35 | Hierro; con el que se empieza |
| `iron_sword` | Espada de hierro | 30 | Tajo | 10 % | 1,45 | Rápida, alcance 0,93 m |
| `battle_axe` | Hacha de guerra | 38 | Tajo | 15 % | 1,25 | Rompe más la guardia |
| `iron_mace` | Maza de hierro | 34 | Contundente | — | 1,10 | La que más tambalea a una mano |
| `spear` | Lanza de hierro | 26 (×1,5 lanzada) | Perforante | 30 % | 1,40 | Pica a 1,2 m o se arroja; hasta 5 |

Cada tipo vale para algo: el tajo hace mucho contra lo que va sin armadura (lobos, ciervos), el
perforante entra en las pieles gruesas y en las placas (osos, mamuts, rinocerontes) y el contundente
tambalea y pasa las corazas rígidas, que paran mal los golpes secos. La munición suma su daño y su
penetración a los del arco (`PlayerCombat`, la que más de las dos).

Las estadísticas viven en el `.tres` de cada item (grupo *Combat* de `ItemData`):
`reach` y `blade_start` (qué tramo del arma hiere), `blade_radius`, `attack_speed`
(escala de la animación), `stamina_cost`, `poise_damage`, `heavy_multiplier`,
`ammo_id`, `projectile_speed`, `draw_time`, `throwable`, `armor_penetration`.

Las mallas se generan en `scripts/combat/weapon_meshes.gd` y se hornean con sus
escenas e iconos:

```
godot --path . --script res://tools/combat/bake_weapons.gd
godot --headless --path . --import
```

Todas siguen la misma convención: metros, origen en el agarre, +Y hacia la punta y
+Z hacia el filo. `CombatPose.RIGHT_GRIP` / `LEFT_GRIP` las colocan en las manos.

El hacha y el pico de piedra también usan estas mallas y materiales (madera, cuero, piedra y
ataduras), con sus escenas en `scenes/items/weapons/combat/`. Para regenerar solo ambos modelos
e iconos de herramientas con la iluminación común de la interfaz:

```
godot --path . --script res://tools/combat/bake_weapons.gd -- --background --only=stone_axe_01,stone_pickaxe_01
godot --headless --path . --import
```

`tools/ui/bake_item_icons.gd -- --only=stone_axe_01,stone_pickaxe_01` actualiza solo los iconos.
La galería `tests/combat/weapon_preview.gd -- --stone-tools --background` los compara con la
maza de piedra y el cuchillo de sílex; las escenas antiguas conservan sus UID como alias.

### Ramas y piedras del suelo

Las ramas caídas (`scenes/planet/planet_items/litter/fallen_branch_0..2.tscn`) y las
piedras pequeñas (`small_rock_01`) son objetos del planeta como el resto: van en
`planet_earth.json` con `"pickup": true`, `"pickup_item"` (lo que dan; por defecto
`stone_01`) y `"collision_distance_m": 12` (el módulo lo mide hasta el bloque, no hasta cada objeto;
basta con que cubra el alcance de 2,4 m y el informe `litter` de 12 m). Cerca llevan un cuerpo en la capa
física 13 (`PhysicsLayers.PICKUP`), con la que nadie choca, y `GroundPickup` coge lo más
cercano a 2,4 m con la tecla de acción y lo quita del instancer. Una piedra da munición
según su tamaño (1,5 por unidad de escala, hasta 5); las de escala > 3 no se levantan.
Las ramas salen con los generadores `fallen_branches_generator_*` (bosque verde, taiga
y abedules), que copian el ruido y el clima de los árboles de su bioma: caen en las
mismas manchas de bosque. `litter` en la consola dice qué hay para recoger cerca.
Mallas y escenas: `bake_weapons.gd -- --only=branch,litter`.

## Guardia y parada

Se para con un escudo (ranura de mano secundaria de la ventana del personaje, con un arma de una
mano, una herramienta o nada en la derecha) o con un arma a dos manos. Con el arco o el tirachinas
el escudo se transporta en la espalda y el clic derecho apunta; con la lanza y escudo, el
clic derecho bloquea y la lanza solo pica.

Al hacer una parada, el arma a dos manos o el escudo se iluminan en dorado y
se abre un arco de luz en el choque durante 0,36 s. El gesto de desvío se
puede interrumpir enseguida con el contraataque. El bloqueo normal da un
brillo de acero más tenue. En primera persona se reduce el brillo del equipo
para conservar la vista del adversario.

- **`Guard`** (`scripts/combat/guard.gd`): cuelga del `HealthComponent` de quien se defiende y
  decide antes de descontar cada golpe. Sirve igual para un humano enemigo.
  - **Parada**: un golpe cuerpo a cuerpo que llega de frente en los primeros `parry_window`
    segundos de alzarla no hace nada; el atacante recibe `on_parried` (una criatura corta el
    ataque y se queda vendida `parried_time` de su perfil) y el siguiente golpe del jugador contra esa criatura en
    1,2 s es un contraataque (×1,6 de daño, ×2 de desgaste de guardia). Alzarla y bajarla sin
    parar nada cierra las paradas 0,6 s: machacar el botón no sirve.
  - **Bloqueo**: de frente y dentro de `guard_arc`, pasa `1 - guard_reduction` del daño, no
    tambalea y empuja poco; cuesta aguante según la fuerza del golpe (su desgaste de guardia,
    menos lo que absorbe `guard_stability`). En guardia se anda a la mitad y el aguante recupera
    a un tercio.
  - **Rotura**: si no hay aguante (o está agotado), la guardia cede: pasa lo que no se ha podido
    pagar del golpe y tambalea.
  - Por la espalda o de lado no para nada. Las flechas solo las para un escudo
    (`guard_projectiles`) y rebotan en él. Una embestida o un salto de fiera
    (`CreatureHit.parryable = false`) se bloquea pero no se para.
  - Lo parado ni sangra ni corta miembros: suena la guardia (`guard_sound`: `block_wood` o
    `block_metal`), y con metal saltan chispas (`CombatFx.sparks`).
- **Datos** (`ItemData`, grupo *Guard*): `guard_reduction`, `guard_stability`, `guard_arc`,
  `parry_window`, `guard_projectiles`, `guard_sound`.

| Con qué | Para | Estabilidad | Arco | Parada | Flechas |
| --- | --- | --- | --- | --- | --- |
| Escudo de piel (`hide_shield`) | 70 % | 22 | 55° | 0,22 s | sí |
| Escudo de madera (`wooden_shield`) | 70 % | 28 | 55° | 0,15 s | sí |
| Escudo de placas de hueso (`bone_shield`) | 85 % | 40 | 58° | 0,15 s | sí |
| Escudo de hierro (`iron_shield`) | 90 % | 45 | 65° | 0,20 s | sí |
| Escudo de roble (`heater_shield`) | 100 % | 68 | 60° | 0,15 s | sí |
| Espadón | 65 % | 35 | 50° | 0,13 s | no |
| Hacha grande | 55 % | 30 | 45° | 0,10 s | no |
| Martillo de guerra | 60 % | 35 | 45° | 0,10 s | no |
| Mazo de piedra | 55 % | 30 | 45° | 0,10 s | no |

Las criaturas lo leen (`guarding` en `CombatRead`): el oso embiste más contra la guardia para
romperla. El escudo va atado al antebrazo izquierdo (`CombatPose.shield_xform`, sus mallas en
`WeaponMeshes.plank_shield`/`round_shield`/`heater_shield`): sigue el giro del antebrazo y no el
de la mano, como con correas, así que doblar la muñeca no lo mueve. Las escenas de escudo llevan el origen en el
centro de la cara interior de la tabla, y `SHIELD_ON_FOREARM` la separa del brazo. La guardia
es de Mixamo, en el canal de tronco y brazos (`PlayerCombat.GUARD_ANIMS`): con escudo, alzarlo
(`shield_block`, a ×1,4: arriba a los ~0,25 s, lo que dura la parada), sostenerlo
(`shield_block_idle`, en bucle) y encajar (`shield_block_hit`); con un arma a dos manos,
sostenerla (`greatsword_block_idle`) y encajar un golpe (`styles/greatsword_block_hit`),
acompañado de `HitReact`. Las grabaciones están de lado (la cadera girada 50-70°) y en el jugador la
cadera va con las piernas: `CombatPose._apply_guard` gira el tronco sobre ella hasta dejar el
escudo, o las manos en el arma, delante del cuerpo.

## Contacto e impactos

Las cápsulas del jugador y de las criaturas con `CreatureCombatState` se frenan en
ambos sentidos mediante las capas 19 y 20. Esto también vale para los monstruos
que se reparten en corro y pasan entre ellos. La esquiva cambia la detección de
daño y conserva la colisión física.

Al acertar se ilumina el cuerpo golpeado durante 0,24 s. El dorado marca al rival,
el rojo al jugador y el acero un ataque que resiste el golpe. La chispa nace en
el contacto y sigue el tajo. Estas señales funcionan con la sangre desactivada.
`HitReact` tuerce el tronco y aplica el retroceso antes de `move_and_slide` durante
0,19 s. El terreno y los demás cuerpos pueden frenar el empuje.

La marca orienta los golpes, la guardia y los disparos. La cámara sigue en manos
del jugador con el ratón o el stick derecho y conserva el zoom elegido. Al mover
la vista se mantiene la marca hasta soltarla, perder de vista al rival detrás de
un obstáculo durante dos segundos o salir del alcance.

## Avisos de ataque

La mano, la garra o el arma de una criatura que ataca al jugador avisa antes de cada
ventana de daño. El anillo se cierra al comenzar el barrido. El aviso desaparece al
tocar al jugador, acabar la ventana o interrumpir el ataque.

- Una estrella dorada aparece unos 0,30 s antes de un golpe que admite parada con el
  equipo actual. Conviene alzar la guardia justo antes del contacto. Cada arma o escudo
  conserva su propia ventana de parada.
- Una cruz roja avisa unos 0,46 s antes si el ataque no admite parada o el equipo no la
  permite. Conviene esquivar. Algunas embestidas se pueden bloquear.

El aviso sigue el ritmo de la animación, queda oculto tras las paredes y se ve hasta
20 m. La cámara sigue libre incluso con un objetivo marcado.

## Postura y contraataques

La línea ámbar bajo la vida muestra la postura que le queda a una criatura en combate.
El primer golpe que provoca la pelea ya la desgasta. Al dejarle respirar, la criatura la
recupera según su perfil. Si se vacía, suena la rotura y se tambalea. El goblin cede
con 35 puntos de desgaste y el ogro con 260 antes de aplicar los ajustes de variante.
Algunos ataques tienen además un tramo de armadura que absorbe desgaste.

El rombo y el anillo que se vacía sobre la barra indican cuándo se puede responder con
el ataque habitual, incluso sin fijar objetivo. La bonificación se consume al acertar
cuerpo a cuerpo a esa criatura. Si coinciden dos oportunidades se usa el daño mayor.

| Oportunidad | Señal | Hasta cuándo | Daño | Desgaste |
| --- | --- | --- | --- | --- |
| Romper la postura | Dorada | Fin del tambaleo | ×1,5 | La postura se repone al levantarse |
| Parada | Dorada | 1,2 s desde el contacto | ×1,6 | ×2 |
| Esquiva perfecta | Azul | 0,95 s después de terminar la esquiva | ×1,25 | ×1,5 |

Tras una parada se puede atacar directamente con la guardia alzada. Una esquiva precisa
permite dejar el ataque pedido desde el momento del contacto. Solo cuenta una vez por
esquiva, si el barrido de una criatura toca la cápsula en los primeros 0,12 s de
invulnerabilidad. Durante ese tramo la cápsula pasa a la capa 10 (`perfect_dodge`),
que solo consultan esos barridos. El ataque esquivado va al 24 % durante 0,24 s.
El resto del mundo conserva su ritmo.

La dirección de la hoja guía el respingo del tronco. La cabeza concentra parte del giro
en el cuello y las estocadas empujan de frente. El peso del golpe, la carga y los críticos
modulan la pausa de contacto (40–150 ms), el impulso de cámara y el encuadre. Cuando
la armadura de un ataque absorbe el desgaste, el enemigo sigue atacando a su ritmo.
En primera persona se atenúa el cambio de campo de visión.

## Remates

Al perder la postura, los bípedos con los huesos de pierna compatibles hincan una
rodilla. El resto conserva su tambaleo. Dos espadas cruzadas sobre la barra indican
que se puede intentar un remate. Acércate, deja de correr y pulsa el ataque ligero
en parado. Puedes marcar al enemigo o apuntar hacia él con la cámara.

Se necesita un rival en combate contigo y un arma capaz de matarlo con el doble de
su daño base tras aplicar fuerza y armadura del torso. Con un 25 % de vida o menos
basta con tenerlo a tiro. Tras una parada o una rotura de postura, el umbral sube al
60 % mientras dure la oportunidad. El multiplicador sustituye al del contraataque.

El gesto aprovecha un tramo del ataque de la familia equipada. El enemigo tambaleante
aguanta la pose hasta el golpe. Si sigue en pie, puede apartarse. Solo el contacto de
la hoja con la víctima elegida aplica la bonificación. El remate letal prolonga la pausa
y acentúa la caída. Con gore completo añade un segundo abanico de sangre. Los ataques
en carrera, al salir de una esquiva, pesados y de trabajo conservan sus movimientos.

## Estilos de los packs de combate

El **Great Sword Pack** da a los espadones un combo de tres golpes (descendente, barrido y
corte bajo), un pesado cargable con salto y una entrada deslizante tras esquivar. Hachas y
mazos a dos manos usan ese repertorio con los ligeros más lentos. El remate hace más daño y
rompe más guardia; los golpes de dos manos resisten interrupciones durante la descarga.
La izquierda sigue el mango mediante IK y cierra los dedos sobre él, también al bloquear.

Con espada, hacha o maza de una mano y escudo empuñado, el **Pro Sword and Shield Pack**
aporta otro combo de tres tajos, un pesado descendente y su propio ataque tras esquivar.
Quitar o guardar el escudo devuelve el repertorio sin escudo. Las herramientas conservan
sus gestos de trabajo y la lanza conserva sus estocadas.

`CombatStance` mezcla las posturas de reposo y marcha de cada estilo debajo de los ataques
y la guardia. En cuerpo a cuerpo solo afecta al tronco y brazos; las piernas conservan la
locomoción. Al correr y esprintar las posturas se retiran con un fundido: los brazos los pone
`RunCarry` (ver [Correr con cosas en las manos](#correr-con-cosas-en-las-manos)).
El **Longbow Locomotion Pack** aporta reposo y marcha en cuatro direcciones, y la carrera al apuntar,
con las fases de los pasos sincronizadas y el ritmo ajustado a la velocidad real. El tensado
y la suelta existentes se reproducen encima, así que se puede seguir apuntando al desplazarse.
Al guardar el arma, agacharse, nadar, saltar o trepar se retiran las posturas de combate.

Los tres packs originales están en `models/player/mixamo/combat/`. Sus clips adaptados viven
en `models/player/mixamo/combat_styles.tres` (librería `styles`), separada de las acciones
anteriores. Para regenerarla y comprobar ventanas, colisiones y agarres:

```sh
godot --headless --path . --script res://tools/combat/retarget_mixamo.gd -- --set=styles
godot --headless --path . res://tests/combat/test_combat_styles.tscn
godot --headless --path . res://tests/combat/test_combat_run.tscn
godot --path . --audio-driver Dummy --fixed-fps 30 --script res://tests/combat/anim_stage.gd -- --scene=style --clip=greatsword_slash_1 --item=greatsword --tag=styles --views=front,side --background
```

El escenario también acepta `--clip=shield_slash_1 --item=iron_sword` (muestra el escudo) y
`--clip=greatsword_heavy`. Los tiempos de daño, carga, avance y recuperación están en
`MeleeMoveset`; el mazo solo hiere con la cabeza y necesita más separación al entrar o saltar.

## En calma

Sin peligro cerca el jugador no está en guardia (`CalmStance`): erguido, con el peso en una pierna, los
brazos cayendo a plomo y las manos junto al muslo, respira, cambia el peso de pierna y recoge de vez en cuando una mano.

| Capa | Qué se lleva | Postura | Andando |
| --- | --- | --- | --- |
| `calm_onehand` | espada, hacha, maza, herramientas | bajada al costado, la punta hacia fuera | bracea con el paso |
| `calm_spear` | lanza | plantada a su lado | bracea con el paso |
| `calm_shoulder` | espadón, gran hacha, mazo, caña | cruzado tras el cuello, con una mano | igual |
| `calm_shield` | escudo en el brazo | bajo, al flanco | igual |
| `calm_bow` | arco | colgando de la izquierda | igual |
| `calm_torch` | antorcha, en cualquier mano | en alto, delante | igual |

Vuelven la postura agazapada y las guardias de los packs (`CombatStance`) con el blanco fijado, con
una criatura que va a por él a menos de `THREAT_RANGE`, y hasta `COOL_DOWN` segundos después de
golpear, apuntar, esquivar o ser herido. Agachado, lisiado y en primera persona no hay calma.

El brazo se separa lo justo (unos 18°) y el codo mira hacia atrás: más abierto parece que busca pelea,
y con el codo hacia dentro la hombrera se retuerce. Las corazas están hechas con los brazos abiertos, así
que la piel que asomaría por la axila se viste de camisa (`ItemData.undershirt`, en
[character_creation.md](character_creation.md)). Las posturas se juzgan con armadura completa y capa.

Los clips (`models/player/calm_anims.tres`) son hechos a medida; las posturas son las tablas del
generador, que comparte utilidades con el de la carrera (`tools/player/pose_builder.gd`):

```sh
godot --headless --path . --script res://tools/player/build_calm_anims.gd
godot --headless --path . res://tests/player/test_calm_stance.tscn
```

## Correr con cosas en las manos

Correr, esprintar y los brazos de cada cosa que se lleva (`RunCarry`) son clips hechos a medida en
`models/player/run_anims.tres`, no capturas:

| Capa | Qué se lleva | Postura |
| --- | --- | --- |
| `carry_onehand` | espada, hacha, maza, cuchillo, herramientas | bracea al costado, con la hoja adelante y arriba |
| `carry_spear` | lanza | al costado con el codo doblado, la punta adelante y arriba |
| `carry_twohand` | espadón, gran hacha, mazo, caña | al hombro derecho, con las dos manos en el mango |
| `carry_shield` | escudo en el brazo | recogido en el flanco; la derecha sigue con su arma |
| `carry_bow` | arco | tumbado al costado izquierdo |
| `bRunningTorch` | antorcha | en alto y quieta; en la izquierda, el mismo clip reflejado |

Todos duran lo mismo, empiezan con el pie izquierdo tocando el suelo y van bajo un solo `run_scale`
con `sync`: brazos y piernas llevan el mismo reloj, y se pasa de correr a esprintar o se cambia de
arma sin perder el paso. De lado y hacia atrás las piernas siguen siendo las de Mixamo, con los
mismos brazos encima.

### El puño

Los dedos no salen de las animaciones: `CombatPose.pose_grip` los calcula para cada mango.
`ToolGrip.measure` mide en la malla su centro y su radio por donde se coge, el mango se apoya en la
palma, cada falange queda tangente a él y el pulgar lo rodea por el otro lado. Vale para la derecha,
la izquierda de las armas a dos manos, el arco, la caña, el remo, la muleta y la antorcha en cualquier
mano (`hold_torch`), en todas las animaciones. Un arma nueva solo tiene que llevar el origen en el
agarre y el mango a lo largo de +Y.

Las posturas y las zancadas (inclinación, braceo, bote, codo) son las tablas `GAITS` y `CARRIES` del
generador. Tras cambiarlas hay que regenerar los clips, y se pueden ver con el árbol del juego:

```sh
godot --headless --path . --script res://tools/player/build_run_anims.gd
godot --path . --audio-driver Dummy --fixed-fps 30 --script res://tests/combat/anim_stage.gd -- --scene=run --item=iron_sword --shield --tag=carrera --views=side,front --background
godot --headless --path . res://tests/combat/test_combat_run.tscn
```

`--scene=sprint` esprinta. La prueba comprueba que los brazos no tocan el tronco ni las piernas, que
no barren de lado, que van al reloj de la zancada, que la izquierda llega al mango y que los pies
pisan el suelo sin patinar.

## Cómo funciona

- **Hurtbox** (`scripts/combat/hurtbox.gd`): áreas en la capa de física 9, solo para
  recibir golpes. Todo `NPCController` crea el suyo a partir de su cápsula, más uno
  de cabeza (×1,5) si la escena define `head_bone`. El jugador lleva uno propio.
- **Golpes de hoja**: en la ventana activa de cada animación, `MeleeSweep` barre el
  segmento de la hoja desde la pose anterior a la actual con cápsulas intermedias,
  así un tajo rápido no atraviesa el cuerpo sin tocarlo. Cada criatura se golpea
  una vez por pasada. Los animales pequeños sin hurtbox se miden contra el segmento.
- **Ataques del jugador** (`PlayerCombat`): `MeleeMoveset` elige el repertorio según el arma
  y el escudo. Los canales del árbol llevan un `TimeScale` para que cada arma golpee a su ritmo;
  `attack_horizontal` y `attack_vertical` siguen siendo los gestos de las herramientas y de las
  familias sin repertorio específico. El pesado se congela arriba mientras se mantiene el botón
  para cargar. Una pulsación temprana se guarda 0,45 s (buffer).
- **Golpe en marcha**: el que sale andando, corriendo o esprintando no para al jugador: suena
  solo en el tronco y los brazos (canales `run_a`/`run_b`, que se turnan como los de cuerpo
  entero), las piernas siguen con la locomoción y se avanza al 85 % de la marcha
  (`RUN_ATTACK_PACE`), sin el paso adelante del golpe. El giro de cadera de la animación pasa al
  tronco (`CombatPose.swing_twist`) para que el tajo salga hacia donde va. Así se alcanza lo que
  huye: conejos y zorros a 5 m/s, el jugador esprintando a 6. Con hacha o pico, en marcha, también
  tala o pica lo que tenga delante. Saliendo de una voltereta sigue el golpe a la carrera de
  cuerpo entero.
- **Esquiva**: 18 de aguante. La voltereta de Mixamo dura 0,86 s y recorre 4,4 m.
  El jugador es invulnerable entre 0,06 s y 0,56 s (0,04–0,46 s en la versión procedural). Quieto hace un paso atrás más corto. Se puede
  cancelar la recuperación de un golpe rodando, y encadenar otra voltereta desde el 82 % de la
  anterior (empieza entera, con su invulnerabilidad). En primera persona la cámara no rueda con la
  cabeza (ver [first_person.md](first_person.md#rodar)).
- **Animaciones de Mixamo**: la voltereta y el arco vienen de Mixamo
  (`models/player/mixamo/combat/`, descargadas con un personaje de Character Creator; las del
  arco, del Pro Longbow Pack en `Pro_Longbow_Pack/`).
  `tools/combat/retarget_mixamo.gd` reorienta esas animaciones al esqueleto del
  jugador (otros nombres de hueso y reposo en A en vez de en T: se transfiere el giro de
  cada hueso respecto a su reposo, no la rotación local) y las guarda como la librería
  `combat` en `models/player/mixamo/combat_anims.tres`. La librería también trae paso
  atrás, reacción al golpe, muerte y lanzamiento, pero esas acciones se ven mejor con las
  versiones procedurales, y del arquero andar apuntando, reposo, sacar y guardar el arco, que
  aún no se usan. Qué acción usa cuál se elige en
  `PlayerCombat.USE_MIXAMO`. Para añadir o cambiar una animación: dejar el FBX en esa
  carpeta, añadirla a `CLIPS` (con el tramo a usar) y ejecutar
  `godot --headless --path . --script res://tools/combat/retarget_mixamo.gd`.
- **Canales de acción**: `PlayerCombat` pone dos canales encima del árbol de
  animación, uno de cuerpo entero (voltereta, paso atrás, tambaleo, muerte; un OneShot) y otro
  filtrado al tronco y los brazos (arco, lanza: las piernas siguen andando). Este último es un
  Blend2 con el peso llevado a mano: un OneShot cuenta su propio tiempo desde que se dispara y
  se apaga al pasar la duración del clip aunque el clip vaya arrastrado (tensar y sostener).
  `_act_switch` cambia de clip dentro del canal sin fundido, para encadenar clips que empiezan
  donde acaba el anterior. Se pueden
  reproducir, acelerar o arrastrar: el tensado del arco y la carga de la lanza siguen
  exactamente a lo que se mantiene pulsado, y la lanza sale en el instante en que la
  mano la suelta en la animación. El tronco se inclina hacia el blanco sobre la pose.
- **Apoyo en el suelo**: durante esas animaciones el cuerpo sube lo justo si alguna
  parte quedara bajo el suelo real (laderas). Mientras rueda o muere se apagan el IK de
  pies y el de mirada.
- **Voltereta procedural** (`RollMotion`, con `USE_MIXAMO.roll = false`): ocho posturas clave asimétricas
  interpoladas con splines (preparación, impulso, apoyo de manos, de espaldas,
  incorporarse, aterrizaje en cuclillas, arranque y zancada), con las extremidades algo
  retrasadas respecto al tronco. Gira en diagonal sobre un hombro alrededor del centro
  del cuerpo y en cada paso se apoya sobre el suelo real: ni se hunde ni flota.
- **Poses sin animación**: `CombatPose` (modificador del esqueleto) monta por código lo que
  el rig no trae animado, sobre la animación que suene. Tiene utilidades para orientar
  manos (repartiendo la torsión con el antebrazo, como la pronación, para que no se
  retuerza la muñeca, y con un límite de cuánto se dobla), cerrar dedos en poses absolutas y
  girar clavículas. `arm_ik` es el IK de brazo anatómico: el brazo gira sobre su eje hasta que la
  bisagra del codo (medida en las animaciones) queda perpendicular al plano del brazo y el codo
  solo dobla sobre ella. El rig no tiene huesos de torsión: si el codo doblara sobre cualquier
  eje, lo que sobra acabaría retorciendo el antebrazo y la piel (y la armadura) se estrujaría. `HitReact` da
  el respingo al encajar un golpe (jugador y osos).
- **Arco** (Pro Longbow Pack y `BowAnimRig`): el cuerpo lo ponen las animaciones en el canal de
  tronco y brazos, encadenadas sin saltos: `bow_draw` (la mano va por encima del hombro a la
  aljaba, saca la flecha, la encaja y tensa; el tensado arrastra el clip con la tensión real),
  `bow_overdraw` (sostener a tope, con el tiempo que lleva) y `bow_recoil` (soltar; acaba donde
  empieza `bow_draw`, así que si sigue apuntando va a por otra flecha sin cortes). El tronco se
  inclina hacia el blanco. `BowAnimRig` coloca el arco en el puño izquierdo (su orientación en
  el marco de la mano está medida a tope), la cuerda entre el índice y el corazón de la derecha,
  la flecha (en la mano desde que pasa por la aljaba, encajada desde `NOCK_T`) y la flexión de
  las palas por la distancia de tensado; al soltar, la cuerda vibra y las palas rebotan. Con
  `USE_MIXAMO.bow = false` vuelve el arco procedural.
- **Arco procedural** (`ArcheryPose`): ciclo completo del arquero. De perfil al blanco (quieto, el
  cuerpo entero gira 50° y el tronco pone el resto; andando, solo el tronco; en cuestas
  gira menos para no dejar un pie en el aire), la T entera se inclina por la cintura para
  tiros altos o bajos. Puño cerrado en diagonal sobre la empuñadura, gancho de tres dedos
  en la cuerda, tensado por la línea de la flecha hasta el anclaje bajo el pómulo con el
  codo detrás, en línea con la flecha, a la altura del hombro y lejos de la cabeza, y la escápula
  cerrada. La palma de la cuerda mira al cuello algo vuelta hacia abajo: de lado del todo el
  antebrazo tendría que girar más de lo que da de sí. Sostener a tope más de un segundo (o sin aguante)
  hace temblar el pulso. Al soltar se abren los dedos, la mano sigue hacia atrás, la cuerda
  vibra, las palas rebotan (la malla del arco tiene una forma de mezcla "drawn") y el arco
  cabecea. Después, si sigue apuntando, la mano va por encima del hombro a la aljaba de la
  espalda (`QuiverVisual`, muestra las flechas que quedan), saca una flecha, la trae por
  fuera de la cabeza y la encaja (0,72 s). La flecha encajada se conserva al bajar el arco.
- **Lanza** (`ThrowPose`): lista sobre el hombro con la palma arriba y el otro brazo
  señalando el blanco; al cargar, el tronco gira y el brazo va atrás con el peso en la
  pierna de atrás; al lanzar, cadena de látigo (cadera, tronco, hombro, codo, mano) con
  paso adelante, suelta a los 0,13 s y el brazo acaba cruzando el cuerpo.
- **Tambaleo y paso atrás** (`BodyMotion`): claves de tronco, cadera, cabeza y brazos
  sobre la animación de quieto, y pasos de verdad con IK de piernas. Cada pie apoyado se
  queda fijo en el suelo mientras el cuerpo retrocede (conoce el mismo perfil de
  desplazamiento con que `PlayerCombat` mueve el cuerpo) y en el aire hace un arco hasta
  donde aterriza. El primer paso lo da el pie del lado del empujón.
- **Muerte** (`Ragdoll`): muñeco de trapo con cuerpos rígidos sueltos (el esqueleto va en
  centímetros y las físicas no llevan bien los nodos escalados) unidos por articulaciones
  con límites del cuerpo: codos y rodillas en bisagra, cadera, columna y cuello doblan
  mucho más hacia delante que hacia atrás, hombros en cono. Arranca desde la pose del
  momento con el empujón del golpe que lo mata y la gravedad del planeta; al segundo se
  asienta y las partes quietas se congelan (en una ladera no resbala metros). El cuerpo
  del jugador, y con él la cámara, sigue al muñeco.
- **Armas en la mano**: el arma va respecto a la palma (no a un dedo) y los dedos cierran
  el puño sobre el mango.
- **Proyectiles** (`CombatProjectile`): avanzan a mano con la gravedad del planeta y
  un rayo por tick contra terreno y hurtboxes. Flechas y lanzas se clavan. Lo que se
  clava en una criatura va a su inventario; una lanza en el suelo se recoge con E.
- **Aguante**: golpes, esquivas, correr (2/s, y corriendo no se recupera), esprintar
  (11/s), mantener la cuerda tensa y trepar (ver [climbing.md](climbing.md)). Si se
  agota, hay que recuperar un poco antes de volver a gastar.
- **Armadura**: ver [Armadura](#armadura).
- **Atributos**: la fuerza, la destreza y la dureza del personaje multiplican el daño, el tensado y la
  guardia, y le dan armadura natural (ver [progression.md](progression.md)).
- **Guardia (poise)**: un golpe con más desgaste que la guardia del jugador (24, más su dureza) le
  hace tambalearse. Los osos aguantan 110 de desgaste acumulado (más la armadura de su
  ataque) y, al romperla, se quedan 1 s vendidos.

## Armadura

Cada golpe de combate tiene un tipo (tajo, contundente o perforante: `ItemData.DamageKind`) y cada
pieza protege contra cada uno por separado, solo en lo que cubre (`Armor`,
`scripts/combat/armor.gd`). Las caídas no cuentan.

- **Cuánto quita**: un golpe de D contra A de protección deja D·D/(D + A) (`Armor.mitigate`). Con
  tanta armadura como daño se queda en la mitad; un golpe del triple de la armadura entra con tres
  cuartos. La armadura para bien lo flojo (mordiscos, golpes de rama) y poco lo muy fuerte (una
  embestida de mamut).
- **Penetración**: `ItemData.armor_penetration` del arma (o de la munición) y
  `CreatureHit.penetration` de los colmillos y cuernos de las fieras quitan esa parte de A, hasta
  un 80 %.
- **Dónde**: `BodyDamage.locate` dice en qué parte cae el golpe y su región de armadura
  (`Armor.Region`: cabeza, tronco, brazos, antebrazos, manos, muslos, espinillas y pies; columna 7
  de `BodyDamage.SEGMENTS`). Cada pieza cubre lo de su hueco (`Armor.SLOT_COVERAGE`: el peto, el
  tronco y los brazos; los guantes, las manos y los antebrazos; los calzones, muslos y espinillas)
  o lo que marque `ItemData.coverage`. Las capas se suman: una coraza sobre la ropa de pieles
  protege lo de las dos.
- **Datos** (`ItemData`, grupo *Armor Stats*): `armor_slash`, `armor_blunt`, `armor_pierce` y
  `coverage`. `PlayerEquipment.sync_armor` deja la tabla por regiones en `BodyDamage.armor` al
  equipar y al cargar, y `HealthComponent.armor_at` la consulta en cada golpe.
- **Animales**: la piel, el pelo y la grasa protegen igual (`HealthComponent`, grupo *Armadura
  natural*, en la escena de cada especie). Contra un rinoceronte o un mamut un tajo apenas entra;
  hay que ir con lanza o flechas.
- **Pantalla de equipo**: la suma de lo puesto contra cada tipo. La ficha de cada pieza dice cuánto
  protege de cada uno y qué cubre; la de cada arma, su tipo de golpe y su penetración.

| Especie | Tajo | Contundente | Perforante |
| --- | --- | --- | --- |
| Rinoceronte | 18 | 10 | 12 |
| Mamut | 16 | 12 | 10 |
| Caimán | 16 | 6 | 12 |
| Elefante | 14 | 10 | 8 |
| Oso (y oso polar) | 8 | 10 | 5 |
| Búfalo | 7 | 8 | 5 |
| Jabalí | 7 | 5 | 6 |
| Alce | 5 | 6 | 3 |
| León | 4 | 4 | 2 |
| Leona, puma | 3 | 3 | 2 |
| Caballo, vaca, burro, ñu | 3 | 4 | 2 |
| Lobo, hiena | 2 | 3 | 1 |
| Ciervos, cabras, berrendo | 1-2 | 2-3 | 1 |

Los ataques de las fieras: zarpazos de tajo, mordiscos de perforante (el del caimán con 0,3 de
penetración; los de lobo, 0,1; el de hiena, 0,2), embestidas y pisotones contundentes, y colmillos y
cuernos perforantes con 0,3-0,35 de penetración (el jabalí embiste con los colmillos).

Lo que viste el jugador en la Edad de Piedra (`data/items/Armor/`), en tajo/contundente/perforante:
la ropa de pieles es lo básico; las pieles con pelo abrigan más y paran mejor los golpes
contundentes; el cuero, los tajos y lo perforante.

| Hueco | Ropa de pieles | Pieles con pelo | Cuero |
| --- | --- | --- | --- |
| Cabeza | Capucha 2/2/1 | Cabeza de lobo 2/3/1 (de jabalí 3/2/1, de ciervo 2/2/3; capucha de oso 3/5/2) | — |
| Tronco y brazos | Jubón 4/4/3 | Manto 4/6/3 | Túnica 6/4/5 |
| Piernas | Calzas 3/3/2 | Faldellín 2/2/1 (solo muslos) | Calzas 4/3/3 |
| Manos | Manoplas 1/1/1 | Manoplas 1/2/1 (sin antebrazos) | Manoplas 2/1/2 |
| Pies | Botas 2/2/1 | Mocasines 2/3/1 | Botas 3/2/3 (y espinillas) |

## Heridas y mutilaciones

Daño por partes al estilo Kenshi (`BodyDamage`, en el jugador): cabeza, pecho, vientre, brazos y
piernas llevan su propia vida aparte de la general, que sigue siendo la que mata. Un golpe cae en la
parte cuyo tramo del esqueleto queda más cerca de por donde entra. El HUD dibuja a la izquierda de
la consola de la barra rápida una silueta de espaldas con cada parte del color de su estado (solo si
hay algo herido); un miembro perdido queda en contorno con el muñón rojo y una gota late mientras
sangra.

- **Sangrado**: toda herida sangra un rato y resta vida general (más un tajo que un golpe
  contundente); un muñón sangra a borbotones, ~1 de vida/s al principio, y se va cortando.
- **Cercenar**: un tajo (`SLASH`, zarpas incluidas) de al menos `SEVER_MIN_DAMAGE` en un brazo o
  una pierna lo corta con probabilidad `BodyDamage.sever_chance` (0,5; negativa,
  la natural: solo si deja el miembro bajo cero). Cada miembro se corta una vez: por el brazo o el
  antebrazo, el muslo o la pierna, a la altura por donde entra el golpe e inclinado hacia donde iba.
  Sin la mano del arma, el arma vuelve al inventario.
- **El corte** (`Dismemberment`, `LimbCutter`): todas las mallas con piel del esqueleto (cuerpo y
  armadura) se parten por un plano en el marco del hueso; los triángulos que lo cruzan se parten,
  así que el borde es un anillo limpio. Lo que cuelga del hueso cortado se mide con el miembro
  estirado y las articulaciones donde las ponen las proporciones del cuerpo: la caña de una bota se
  corta a la altura de la pierna y una mano no se queda en el muñón por llevar el codo doblado. El
  muñón se tapa con carne, grasa y hueso (`shaders/combat/stump_flesh.gdshader`). Corta en un hilo
  y rehace el corte solo si la armadura o el cuerpo cambian de malla.
- **Lo que cae** (`SeveredLimb`): una copia del esqueleto en la pose del corte con las mallas
  cortadas, movida por un `Ragdoll` solo de sus segmentos (el codo y la rodilla doblan). Gotea por el
  corte unos segundos y, quieto, deja un charco que se extiende. Dura dos minutos.
- **Sangre de los golpes** (`CombatFx.hit_blood`). Los tajos proyectan un abanico
  de gotas en la dirección del filo y salpican de vuelta. Las estocadas producen un
  chorro más estrecho y los golpes contundentes una nube más abierta y corta. El
  daño efectivo y la protección regulan la cantidad. Los críticos y las roturas de
  postura la aumentan. Los bloqueos y las paradas no salpican.
- **Fragmentos de carne** (`scripts/combat/impact_fragments.gd`). Con el gore completo,
  un tajo que causa al menos 10 de daño, o un golpe de otro tipo que causa al menos
  36, puede desprender entre uno y seis trozos. Si la protección absorbe más del
  45 % o el rival resiste por la armadura de su ataque, se omiten. Giran, caen con
  la gravedad local, manchan el suelo al aterrizar y desaparecen en unos cuatro
  segundos. Hay un máximo de 32 a la vez. Solo chocan con el escenario.
- **Sangre en el suelo** (`BloodPool`): decals bajo el punto, siguiendo la gravedad del planeta. Las
  gotas de un golpe fuerte manchan el suelo por delante, cuando llegarían (más lejos, más tarde),
  con salpicaduras alargadas hacia donde iban (`facing`). Un muñón mancha al gotear (un reguero si
  se anda), lo cortado deja su charco y los cadáveres (el jugador y las criaturas) uno a su medida.
  No son una capa de pintura: el color sale del grosor, y donde se encharca es granate casi negro y
  brilla (la rugosidad va en la textura: líquida en lo espeso, mate en lo empapado). Los charcos
  tienen lóbulos torcidos y algún dedo por donde corrió, y un borde que no es una línea pareja:
  espeso hasta el filo casi en todo él (solo a trechos se extiende en una película fina y roja),
  con muescas donde se engancha en el suelo, alguna isla seca y gotitas pegadas al filo. A trechos,
  alrededor, la tierra la ha chupado: un empapado pardo y mate que se deshace en puntitos. Hay tres charcos y cuatro
  salpicaduras: dos que caen de arriba (un goterón con su corona y sus gotitas satélite, un
  salpicado fino a racimos) y dos que llegan de lado (la estela de un tajo, un abanico); cada vez,
  una al azar de las que tocan. Se oscurecen hacia el pardo al secarse y se van a los tres minutos
  (el rastro de una presa herida, a los siete).
- **Sangre en el cuerpo** (`BloodStains`): cada golpe abre una herida pegada al hueso más cercano:
  una mancha irregular que empapa alrededor y unos pocos regueros desiguales que bajan
  serpenteando hacia donde tira la gravedad y acaban en gota. Se abre en el momento y los regueros
  bajan en un par de segundos (`RUN_TIME`). Si el golpe fue bueno, la herida gotea unos segundos
  más desde el pie de los regueros, cada vez más espaciado, y si fue muy bueno deja una
  salpicadura en el suelo debajo. Solo pinta las mallas del personaje (llevan la capa de render 20,
  la única del `cull_mask` de las manchas). Se limpian al reaparecer o al reciclar la criatura.
- **Sangre en la vegetación** (`BloodFoliage`): cada mancha o charco en el suelo, cada golpe (a su
  altura) y cada corte apuntan una salpicadura en una lista de 128 (las que caen casi encima se
  juntan) que el shader de la hierba y los arbustos (`shaders/lib/blood_splats.gdshaderinc`) lee
  como textura global, repartidas por cercanía en 16 grupos de 8 con su esfera: una hoja solo
  recorre los grupos en cuya esfera cae, así que el coste no crece con el total. Tiñe a gotas las
  hojas que caen dentro, sobre su posición en reposo: la sangre va pegada a la hoja con el viento.
  Se secan y se van con los charcos.
- **Presas heridas** (`CreatureWounds`, en las criaturas): cada golpe abre una herida que sangra
  según el daño y el tipo (`BodyDamage.BLEED_PER_DAMAGE`, con vida media de 45 s) y le va quitando
  vida sin respingo ni quejido (`HealthComponent.drain`). Mientras sangra deja gotas por donde pasa
  (cada 5 m sangrando poco, cada 1,2 m sangrando mucho) y un charco donde se para más de 2,5 s.
  Ese rastro va en su propia lista de `BloodPool` (160, para que la sangre de una pelea no se lo
  lleve) y dura siete minutos, también en la hierba. Herida va más despacio
  (`NPCController.wound_slowdown`: a media vida, al 70 %; la embestida de un ataque no se frena).
  Una presa (la que huye cuando la hieren) huye como mucho `FleeState.wounded_flee_time` (25 s) de
  cada vez y huye en cuanto tiene a su objetivo a menos de `wounded_wary_radius` (20 m). Mientras su
  rastro siga fresco, el spawner no la recicla hasta `AmbientFaunaSpawner.TRACKED_RANGE` (600 m) ni la
  retira, y su cadáver espera lo que dura el rastro. Un ciervo con una flecha en el costado pierde una
  veintena de vida desangrándose, huye unos 25 s más despacio y deja rastro un par de minutos: se le
  sigue hasta donde se para. `ai` en la consola dice cuánto sangra cada criatura herida y a qué paso va.
- **Desangrarse**: con mucha sangre perdida por segundo o poca vida, el mundo pierde color y los
  bordes se oscurecen a cada latido (`blood_loss.gdshader`), y se oye el corazón cada vez más
  deprisa.
- Las texturas de la sangre las hornea `tools/combat/bake_blood_decals.gd`
  (`textures/combat/blood_<tipo>_<n>.png`, con `_normal` y `_orm`).

*Opciones > Juego > Sangre y mutilaciones*: sin sangre, solo sangre (no se cercena) o completo.

Los remedios (emplasto y bebedizo de milenrama, tablilla) cortan el sangrado, cierran las partes
heridas y curan la pierna rota: ver [items.md](items.md#curarse). Todo se cura al reaparecer tras
morir o con `heal`. Al cargar partida se cierran las heridas, pero
los miembros perdidos y los estados (pierna rota…) siguen como se guardaron.

### Miembros perdidos en la partida guardada

La partida del jugador guarda los miembros perdidos (`"severed"`: zona, hueso y el plano
del corte en el marco del hueso, `BodyDamage.save_data`). Al cargar, después de
`on_restored` (que deja el cuerpo entero), `BodyDamage.load_data` los rehace con
`Dismemberment.add_saved`: corta las mallas y tapa el muñón otra vez, sin sangre ni
miembro que caiga. Reaparecer tras morir sigue devolviendo el cuerpo entero.

### Animales mutilados al morir

`AnimalGore` (`scripts/combat/animal_gore.gd`) se monta en cada `NPCController`. Su tabla de
cortes es la del esqueleto (oso, ciervo y búfalo, león) o, si no tiene, se saca de sus huesos en
reposo (`AnimalGore._auto_table`: jabalí, vaca, ternero, burro, cabra, caballo y mamut): el cuello
justo antes de la cabeza, la cola en su raíz y cada pata (de donde sale del camino de la raíz a la
cabeza hasta el pie; los dedos de un pie se juntan si se unen por debajo de media altura) al 30 %
y al 65 % de su largo. El golpe que lo mata, si es un tajo
o un porrazo de 14 o más (un pinchazo necesita 45) y el gore está entero, corta con
probabilidad `AnimalGore.sever_chance` (0,5) el tramo más cercano al
golpe: dos tramos por pata, el cuello o la cola. Un cañonazo letal (`die(point)`) cuenta
como porrazo. Lo cortado cae de una pieza (`SeveredChunk`: la malla horneada en la pose
del corte, en el hilo del corte, dentro de un RigidBody con caja), gotea, deja charco y
se va a los 2 minutos (10 a la vez). Los cuernos se van con la cabeza. Al volver del
pool el animal está entero.

Al despiezarlo (`Butchering`, ver [items.md](items.md)) se le cortan, de uno en uno, los miembros
que le queden (`AnimalGore.butcher_cuts`: cada pata por el corte de arriba, el cuello y la cola;
una pata que ya perdió algo no se vuelve a cortar). `tests/combat/test_butcher_cuts.tscn` comprueba
que todas las especies tienen cuatro patas y el cuello que cortar.

### Muerte de la fauna

Al morir, la fauna ambiental (`AmbientAnimal.die`) sangra con los efectos del combate
(`CombatFx.blood`: chorro, gotas, salpicaduras en el suelo y en la hierba) en vez de la
nube vieja, que se queda solo para peces y animales marinos (bajo el agua). Conejos,
zorros, ratones y aves dejan un cadáver (`FaunaCorpse`), también sin gore: copia quieta de las
mallas del modelo en la pose en que murió, en un RigidBody que cae y se vuelca; al pararse deja un
charco (con sangre) y se va a los 90 s (16 a la vez). Un pato o una gaviota posados en el agua no
dejan cadáver (se hundiría). Las aves sueltan además una nube de plumas (`FeatherPuff`) del color
de su plumaje. Los animales grandes ya dejaban cuerpo; ahora también sangran así. El cadáver de los
que dan algo se despieza como el de uno grande (ver [items.md](items.md#animales-pequeños)), y la
flecha o la lanza que los mata se queda en él (`CombatProjectile._keep_in`, como en los grandes).

### Lisiado

`Cripple` (`scripts/combat/cripple.gd`) decide cómo anda el jugador según lo que le falta:
sin una pierna y con una rama (`branch_01`) empuñada, cojea con la rama de muleta en el
lado de esa pierna (hace falta la mano de ese lado); sin rama, sin esa mano o sin las dos
piernas, se arrastra. Lisiado no corre, no salta, no esquiva ni pega. Las animaciones
(`injury/` de Mixamo: Injured Idle/Walk/Walk Backwards y Zombie Crawl) van en un canal
encima de la locomoción; la cojera original es de la pierna izquierda y el retarget saca
su espejo (`*_mirror`). Velocidades medidas en los clips: cojear ~0,9 m/s, arrastrarse
~0,4 m/s. La muleta es un pie más: la punta se queda clavada y da un paso cuando se queda
atrás; el brazo la agarra por IK (`CombatPose._apply_crutch`).

## Criaturas

El combate de las criaturas es común a todas las especies; lo propio de cada una son datos. El
tono es realista y letal: avisan poco, castigan los errores y no se las deja atrás corriendo.

- **`CreatureCombatState`** (`scripts/npc/ai/states/`): el estado de combate. Amenaza al
  empezar contra el jugador; persigue hacia donde va a estar el objetivo (`chase_lead`), a fondo
  si está lejos y le queda fuelle (`sprint_*`); lanza un ataque en cuanto alguno llega; encadena
  otros (`follow_ups`) o se queda vendido después y a veces rodea al objetivo; y se tambalea si
  le rompen la guardia. Si el objetivo huye, ataca a la carrera y, si falla, a los 0,2 s
  (`FLEEING_RECOVER`) sigue persiguiéndolo en vez de quedarse vendido.
- **`CreatureCombatProfile`** (`data/fauna/combat/<especie>_combat.tres`): el temperamento de la
  especie (velocidades, fuelle, distancias, guardia, recuperación, combo máximo, penalización por
  repetir, sonidos, clip de tambaleo) y la lista de sus ataques.
- **`CreatureAttack`** (`data/fauna/combat/attacks/*.tres`): un ataque. Los tiempos están en
  segundos del clip a ritmo 1.
  - Clip, distancias y ángulo a los que se elige, peso, cooldown.
  - `situations`: multiplicadores del peso según lo que hace el objetivo (ver `CombatRead`).
  - Aviso: `tell` (plantado) y `windup_speed` (el clip lento hasta poco antes del primer golpe).
  - Seguimiento: gira hacia el objetivo a `track_windup` °/s hasta comprometerse (`commit`, por
    defecto justo antes del primer golpe) y a `track_active` °/s después, apuntando a donde
    estará (`lead`). Apartarse en el momento justo funciona; hacerlo pronto, no.
  - Avance (`lunge`), que se frena para quedarse a `lunge_min_distance` del objetivo.
  - A la carrera: si el objetivo huye, hasta la última ventana de golpe la criatura corre tras él
    a lo que se aleja (como mucho su `chase_speed`/`sprint_speed`), y el `lunge` se suma encima.
    Plantada, quien huía recuperaba en cada intento la distancia del golpe y no la pillaba nunca.
  - Armadura (`armor`): guardia extra en un tramo, que los golpes gastan antes que la suya.
  - Combo: `follow_ups` (ids del mismo perfil), su probabilidad y desde cuándo pueden salir.
  - Ventanas de golpe (**`CreatureHit`**): tramo del clip, huesos que hieren, radio, daño,
    desgaste de guardia, empujón y tipo de daño.

  Las especies con el mismo esqueleto comparten ataques (el oso polar usa los del oso).
- **`CreatureAttackRunner`** (`scripts/npc/ai/combat/`): ejecuta un ataque, sea cual sea el estado
  que lo lanza: aviso, seguimiento, avance, barrido de los huesos contra los hurtboxes y armadura.
- **`CombatRead`**: lo que la criatura sabe de su objetivo. El objetivo cuenta lo suyo con
  `get_combat_situation()` (`windup`, `active`, `recovering`, `dodging`, `aiming`, `staggered`;
  el jugador lo saca de `PlayerCombat.get_situation()` y una criatura de su estado de combate) y
  desde fuera se ve `fleeing`, `back_turned` y `weak`. Un objetivo nuevo (un humano) entra con
  solo implementar `get_combat_situation()`.
- **`CreatureActionChannel`**: el canal de animación de acción de cada criatura, encima de la
  locomoción y sobre su propia copia del árbol. Son dos ranuras que se turnan, para que un golpe
  encadenado se funda sobre el anterior. Lo da `NPCController.get_action_channel()`.
- **`TerritorialState`**: defender un sitio sin ir a por nadie mientras no haga falta. Lo enciende
  `IdleState`/`WanderState` (su `threat_state`) cuando el objetivo entra en su radio. Lo vigila
  encarado; a menos de `warn_distance` le amenaza cada poco (clips y sonido) y se le gasta la
  paciencia, más deprisa cuanto más cerca; a menos de `attack_distance`, al acabarse la paciencia
  o si le hieren (`NPCController.provoked_state`), pasa al combate; más allá de `calm_distance`
  se calma. La paciencia gastada se recupera despacio. En combate, `leash_distance` del perfil
  hace que deje de perseguir al que se aleja de su sitio (`NPCController.get_home()`, guardado en
  el marco del planeta para que sobreviva a los rebases del origen flotante).
- **Cuerpo**: `AIController.desired_facing` y `turn_rate` separan hacia dónde mira de hacia dónde
  anda y limitan el giro; `AIController.target_velocity` mide cómo se mueve el objetivo.
- **Agua**: no se meten en el mar, en los lagos ni en los ríos, tampoco en los de montaña, que van muy por
  encima del mar (`AIController.steer_clear_of_water`, `RiverField.surface_at`): los bordean, y un río
  sirve de barrera. Si están dentro, salen por la orilla más cercana. Prueba:
  `tests/fauna/test_creature_rivers.tscn`.
  `NPCController.sprint_anim_speed` pasa al clip de esprintar por encima de esa velocidad, y
  `run_clip_speed`/`sprint_clip_speed` (la velocidad de suelo de cada clip, medida en él) aceleran
  o frenan esos clips a la velocidad del cuerpo para que las patas no patinen.
- **Percepción** (`Perception`): un cono hacia donde mira el cuerpo (+Z) y una esfera de oído.
  La línea de visión va de los ojos (`eye_height`) al pecho del objetivo, así que un murete no lo
  tapa y una pared sí. Al objetivo que ya tiene no lo pierde por girarse: mientras lo tenga a tiro
  y a la vista, lo ve aunque quede fuera del cono. Si el estado suelta al objetivo (se rinde, se
  calma) y lo sigue viendo, se lo vuelve a dar; los muertos no se perciben. Las criaturas
  hostiles las busca solo entre las que están en juego en las celdas cercanas (`CreatureGrid`,
  celdas de 64 m que se rehacen como mucho una vez por fotograma de física), no en el grupo `npc`
  entero; las que esperan en el pool no se perciben. El aviso a la manada (`alert_radius`) pregunta
  igual.
- **Sigilo**: al jugador que aún no tiene, la criatura lo oye según el ruido que hace
  (`PlayerController.get_noise`, que escala `hearing_range`): todo corriendo, 1,3 esprintando, la
  mitad andando, un cuarto agachado y 0,15 quieto. Agachado también se le ve desde menos lejos
  (`get_visibility`, 0,6 de `vision_range`). Así `hearing_range` es lo que oye a uno que corre; al
  que ya tiene no lo pierde porque se agache o se quede quieto.
- **Memoria** (`Perception.memory_time`): al perderlo de vista no lo suelta enseguida.
  `AIController.target_seen` se apaga y guarda dónde lo vio y a qué velocidad iba
  (`last_seen_position`, en el marco del planeta). El combate deja de atacar y va a buscarlo
  (fase `SEARCH`): adonde lo vio, adelantado lo que iba corriendo (`search_lead`), y allí mira a
  un lado y a otro. Si lo vuelve a ver, sigue; si pasa `memory_time`, lo olvida. Al que le hiere
  también lo recuerda: sabe de dónde le vino el golpe.
- **Varios a la vez** (`CombatDirector`): como mucho dos criaturas atacan a la vez a un mismo
  objetivo. Las demás esperan turno en corro a `wait_distance` (fase `FLANK`), gruñendo
  (`wait_sound`), repartidas lejos unas de otras y a la espalda del objetivo cuanto más
  `flank_bias`. Tras atacar, si hay otras esperando, se aparta `wait_time` para cederles el
  turno. Si el objetivo se mete encima de una que espera, se defiende sin turno; si se aleja, lo
  persigue. Las de la misma especie (`npc_type`) no se hieren entre ellas (`is_ally`).
- **Variantes** (`CreatureVariant`, en `variants` de la escena): al aparecer cada una sortea la
  suya por peso, y su tamaño dentro de ella (`AmbientAnimal.roll_variant`, el mismo sorteo que la
  fauna ambiental; ver [ambient_fauna.md](ambient_fauna.md#tamaños)). Oso, búfalo, ciervo y león
  (y el oso polar y el caribú, que heredan su escena) comparten `data/fauna/variants/mammal_*`:
  joven, adulto y grande; el lobo tiene las suyas. Con el tamaño crecen el modelo, la cápsula, la cabeza
  que se golpea, la altura de los ojos, el alcance y el avance de los ataques y la zancada (los
  clips de correr se ajustan a ella). La variante multiplica la vida, el daño, la guardia, la
  velocidad y el tono de voz de la especie, y puede quitarle ataques (`excluded_attacks`); dentro
  de una variante la vida, el daño y la guardia van además con el cuadrado del tamaño.
  `max_per_group` limita cuántas salen en una misma manada (`join_group`). `coat_tints` tiñe el
  pelaje de cada individuo, en una copia propia del material.

Una especie nueva necesita su perfil, sus ataques medidos sobre sus clips y un nodo
`CombatState` con `CreatureCombatState` y el perfil en su escena. `test_creature_combat` comprueba
que los ataques de cada escena casen con sus clips y su esqueleto, y que cada uno acierte a un
blanco quieto en los dos extremos de su distancia. `ai [radius]` en la consola dice qué piensa cada
criatura cercana.

Para medir los clips (ninguno de los animales trae movimiento de raíz: el avance lo pone el
`lunge`), lo que sirve es la posición y la velocidad de zarpas y cabeza respecto a la raíz a lo
largo del clip, y la velocidad de suelo de los pies en apoyo en los de correr.

### Osos

El oso ve al jugador a 32 m (cono de 140° por delante) y lo oye a 14 m, ruge y persigue a 8 m/s,
la velocidad de suelo de su clip de correr; a más de 12 m esprinta a 11,5 m/s mientras le dura el fuelle (6 s).
El jugador esprintando va a 9 m/s: no se le deja atrás. Sus ataques (`bear_combat.tres`):

| Ataque | Animación | Distancia | Daño | Prefiere | Encadena |
| --- | --- | --- | --- | --- | --- |
| Zarpazo (`bear_swipe`) | `atk stand2` | < 3,3 m | 48 | al que se recupera, se tambalea o da la espalda | doble (35 %) |
| Doble zarpazo (`bear_double`) | `atk stand` | < 3 m | 28 + 42 | al que se tambalea o esquiva | zarpazo (25 %) |
| Embestida (`bear_charge`) | `atk run` | 4,5–7,5 m | 42 | al que huye o apunta | zarpazo (50 %) |

Avisa poco (0,12–0,15 s plantado y el clip algo lento) y, comprometido, aún sigue al objetivo a
25–60 °/s. Tiene 240 de vida (el polar, 320) y 110 de guardia, más la armadura de cada ataque; al
romperla se queda vendido 1 s. Deja de perseguir a 60 m. Te recuerda 10 s sin verte y, con
otros osos, espera en corro a 8,5 m resoplando (`bear_huff`); apenas flanquea (`flank_bias` 0,2).

### León

Defiende su territorio: no va a por el jugador por verlo. Lo ve a 60 m (cono de 220°) y lo oye a
20 m. Si se le acerca a menos de 28 m pasa a `TerritorialState`: lo vigila; a menos de 22 m ruge
(`lion_aggressive_roar_01`, `lion_alerted_roar`) cada 3–4,5 s y se impacienta (6 s al borde,
unos 2 s pegado a 10 m); a menos de 10 m, al acabarse la paciencia o si le hieren, ataca. Se calma
si el intruso se aleja a más de 34 m, y en combate deja de perseguir al que se va a más de 45 m
de su sitio. Carga a 12,5 m/s con el clip de esprintar. Sus ataques (`lion_combat.tres`):

| Ataque | Animación | Distancia | Daño | Prefiere | Encadena |
| --- | --- | --- | --- | --- | --- |
| Zarpazo izquierdo (`lion_swipe_l`) | `lion_attack_close_lft` | < 2,6 m | 38 | al que se recupera o se tambalea | el derecho (50 %) |
| Zarpazo derecho (`lion_swipe_r`) | `lion_attack_close_rgt` | < 2,6 m | 38 | ídem | el izquierdo (50 %) |
| Salto (`lion_pounce`) | `lion_attack_fwd_01` | 3–7 m | 52 | al que huye, da la espalda o apunta | un zarpazo (60 %) |

Apenas avisa (0,06–0,08 s) y es ágil (sigue al objetivo a 70 °/s comprometido en los zarpazos).
Tiene 170 de vida y 70 de guardia; al romperla se tambalea 0,8 s con `lion_hit_chest_lft/rgt_01`.
Te recuerda 12 s sin verte y, con otros leones, espera en corro a 8 m buscando tu espalda
(`flank_bias` 0,6).

### Lobos

Van en manada de 3 a 5 por encima de 10° de latitud en los dos hemisferios (`wolves.tres`), más
al anochecer y de noche, y deambulan sin alejarse 25 m de su casa, que es la de toda la manada.
Ven a 45 m (cono de 240°) y oyen a 16 m. El que ve al jugador aúlla (`wolf_howl`) y acuden los de
su manada a menos de 45 m. Persiguen a 9,5 m/s y a más de 10 m esprintan a 13 m/s (10 s de
fuelle). Esperan turno a 5,5 m buscando la espalda (`flank_bias` 0,9) y gruñendo, y recuerdan al
jugador 15 s sin verlo. Sus ataques (`wolf_combat.tres`):

| Ataque | Animación | Distancia | Daño | Encadena |
| --- | --- | --- | --- | --- |
| Mordisco (`bite`) | `Attack_BiteForward` | < 2,2 m | 24 | otro mordisco (25 %) |
| Salto (`leap`) | `Attack_Run_01_AttackF` | 2,5–5,5 m | 34, no se para | |
| Derribo (`takedown`) | `Attack_JumpBearDown_01` | 1,8–4,5 m | 30 + 22, no se para | |

Tienen 85 de vida y 45 de guardia. Cada uno es de una variante:

| Variante | Sale | Tamaño | Vida | Daño | Guardia | Velocidad | |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Joven (`wolf_young.tres`) | 30 % | 0,80–0,88 | ×0,6 | ×0,6 | ×0,6 | ×1,05 | no derriba, voz aguda |
| Adulto (`wolf_adult.tres`) | 55 % | 0,95–1,05 | ×1 | ×1 | ×1 | ×1 | |
| Grande (`wolf_large.tres`) | 15 %, uno por manada | 1,12–1,22 | ×1,6 | ×1,4 | ×1,7 | ×0,95 | voz grave |

El pelaje sale natural, pardo, gris frío u oscuro.

## Sonido

Cada sonido del combate es un `SoundEvent` del catálogo de `AudioManager`,
`data/audio/events/combat_<id>.tres`, con varias variantes que se turnan. `CombatFx.play(id)` lo
busca ahí y, si no existe, suena su versión sintetizada (la de antes; `SYNTH_STANDIN` dice cuál
hace las veces de los que solo existen grabados). `heartbeat`, `lock` y `dodge` siguen siendo
sintéticos.

| Ids | Qué |
| --- | --- |
| `swing_light`, `swing_heavy` | Silbido del arma (hachas, mazas y armas a dos manos: el pesado) |
| `hit_slash`, `hit_pierce`, `hit_blunt` | Golpe en carne según el tipo de daño |
| `hit_world`, `bow_release`, `throw` | Arma contra el suelo, suelta del arco, lanzamiento |
| `block_wood`, `block_metal`, `parry`, `guard_break` | Golpe parado con madera o metal, parada en seco, guardia que cede |
| `player_hurt`, `player_death` | Voz del jugador (un solo actor); con `_female`, la de la jugadora (una sola actriz), que se elige por el sexo del personaje |
| `claw_swipe` | Zarpazo de las fieras |
| `bear_growl`, `bear_roar`, `bear_huff`, `bear_hurt`, `bear_death` | Oso |
| `lion_roar`, `lion_growl`, `lion_hurt`, `lion_death` | León |

Las criaturas los nombran en sus datos: el perfil de combate (`threaten_sound`, `attack_sound`,
`swing_sound`, `stagger_sound`), cada ataque (`sound`, la embestida del oso resopla) y cada golpe,
`TerritorialState.warn_sound` y `NPCController.hurt_sound`/`death_sound`. `test_creature_combat`
comprueba que todos suenen.

Los clips son grabaciones CC0 de Freesound (créditos en [audio_credits.md](audio_credits.md)):

```
build/fauna_tools/bin/python tools/audio/build_combat_sounds.py [--only=bear_roar,...] [--sheets]
godot --headless --editor --quit --path .
godot --headless --path . --script res://tools/audio/build_combat_events.gd
```

El primero descarga las fuentes (en `build/audio/freesound/`), las recorta (entera, desde el
golpe o troceando una grabación larga en vocalizaciones), las pasa a mono, iguala el volumen de
las variantes y escribe `audio/combat/<evento>/`; `--sheets` deja un espectrograma por evento en
`build/audio/` para revisar los cortes. El último crea los `SoundEvent` con la mezcla de cada uno
(volumen, tono, alcance, voces, cooldown: la tabla `MIX`). En la consola, `audio combat_bear_roar`
suena un evento junto al jugador.

## Muerte

Al llegar a cero, el personaje cae, aparece **HAS MUERTO** y, a los 5 s, funde a
negro y reaparece en el último lecho en el que empezó a dormir. Si ese lecho se ha
recogido o no se ha usado ninguno, reaparece donde empezó la partida. Vuelve con
la vida y el aguante llenos. Las criaturas que iban a por él se calman y recuperan la vida.

El inventario y todo el equipo, incluida la mochila, quedan en una bolsa (`DeathLoot`)
en el lugar de la muerte. **E** junto a ella abre el botín común: se recupera lo que
quepa y el resto sigue allí. **Morir de nuevo destruye lo que quedaba en la bolsa anterior**,
incluso si esta vez no se llevaba nada encima. La bolsa nueva solo contiene lo que se llevaba
en esta muerte; los objetos recuperados parcialmente y que se llevaban encima vuelven a caer
en ella. No caducan por tiempo y se retiran al vaciarse. Se guardan con la partida, igual que la identidad
del último lecho y el punto inicial (con coordenadas canónicas para el origen flotante).
Los accesos de la barra rápida se conservan, sin entregar objetos nuevos al reaparecer.
El mapa señala la **Última muerte** con un icono de tumba. La siguiente muerte actualiza
ese marcador; se guarda con la partida y no desaparece al recuperar el botín.

### Devorado

Si lo mata una fiera que come carne (`Devouring`), se lo come. Cuenta la última criatura que le ha
herido, hace menos de 30 s y a menos de 40 m, así que desangrarse de sus mordiscos también vale.
Comen carne las especies cuyo perfil trae `feed_anims`: lobo, oso (y oso polar), león, leona, puma,
hiena y caimán.

1. El cuerpo cae como siempre. Cuando se asienta, en su sitio quedan unos **restos**
   (`PlayerRemains`): una copia del cuerpo en la pose en que ha caído, con lo que llevaba puesto,
   los miembros que ya hubiera perdido y la sangre que llevaba encima. La pose se lee en
   `skeleton_updated`, porque fuera de esa señal el esqueleto da la pose sin el muñeco.
2. La fiera, y hasta dos de su manada que peleaban con él, van a comérselos (`FeedState`). La
   primera trabaja la parte que toca arrancar y las demás muerden otra cada una (`bite_point`).
3. Mientras comen, entre 6 y 9 s (menos si son varias):
   - cada bocado (`devour_bite`) desgarra, salpica, mancha el cuerpo y le da un tirón hacia la
     fiera, y la cabeza de esta entra en la carne y tira. Dos de cada tres se llevan la carne
     (**bocados**, hasta 7) y, al tirar, se estiran hebras de carne entre la boca y el cuerpo que se
     rompen (`FleshStrand`);
   - la fiera se mancha el morro a cada bocado y el pecho cada tres (`BloodStains`), y el hocico le
     gotea mientras come y unos 45 s después, cada vez menos (`MuzzleBlood`). Las manchas se secan
     y se quedan hasta que la criatura vuelve al pool;
   - entre bocados mastica (`devour_chew`) y a veces traga (`devour_gulp`); al gruñir sigue
     masticando;
   - le arrancan uno a uno los brazos y las piernas que le queden. Quien lo arranca se lo lleva
     colgando de la boca por el corte, lo sacude y lo suelta, y se queda junto al cuerpo. Entre el
     muñón y lo arrancado se estiran unos tendones que se rompen uno tras otro;
   - a media comida le abren el vientre y el pecho (la canal), con las costillas crujiendo
     (`rib_crunch`, también al comer luego de dentro), y le sacan las vísceras;
   - grita (`player_agony`, con quejidos entre medias) cada vez más débil, hasta el estertor
     (`player_gurgle`), hacia el 70 % de la comida.
4. La cámara lo mira todo de cine: se separa, lo mira desde arriba y gira despacio alrededor
   (`CameraController.cinematic`). El ratón aún la gira.
5. Acabado, sale **HAS MUERTO** y, a los 3,5 s, reaparece. Las fieras siguen comiendo unos segundos
   (`feed_time`; 15 s en total como mucho, `NPCController.MEAL_TIME`) y se van.

**Espacio** (la tecla de saltar) se lo salta. A oscuras, lo que faltaba se hace de golpe: lo que
quedaba por arrancar ya se lo han comido (quedan los muñones, pero los miembros no caen), y queda
abierto en canal.

**La boca, en la carne.** La punta de la mandíbula sale de la malla de cada especie: es el vértice
de la mandíbula más adelantado (`BiteReach.tip_of`). Dónde queda de media en sus clips de comer se
calcula de las pistas del clip, sin reproducirlo (`BiteReach.clip_mouth`), y con eso se coloca la
fiera. Si aun así no cae, se arrima sin dejar de comer. `BiteReach` gira cabeza, cuello y pecho
(CCD) para llevarla a la carne por donde caiga (`bite_surface`; con la canal abierta, dentro del
hueco).

Cada clip se repite solo en el tramo en que la cabeza va al suelo (`feed_ranges`):
- **Lobo, oso y león:** sus propios clips de comer.
- **Leona y puma:** los del león, prestados con `tools/fauna/borrow_clips.gd`. A la leona le valen
  tal cual (el mismo esqueleto); al puma se le reajustan al reposo de su esqueleto. Van en
  `feed_library`.
- **Hiena:** su mordisco.
- **Caimán:** su llamada y el final de su ataque.

`test_devouring` mide la boca de las siete en la carne del tronco a 0–2 cm de media.

**La canal** (`HumanCarcass`): un hueco en el vientre y el pecho, a la medida del cuerpo (se mide en
su malla). Se vacía de la piel y de lo que lleve puesto con `Dismemberment.carve`, que se rehace
como los cortes si la malla cambia. Dentro, una cavidad de carne con sangre encharcada, la columna y
las costillas rotas, pegada al hueso del tronco.

**Los bocados** (`BiteWound`): un hueco corto que entra por donde muerde la fiera hacia el hueso
(`Dismemberment.carve` con su propio marco y una hondura máxima, para no atravesar el cuerpo), y
dentro un cráter de carne con el borde empapado de sangre y, si es hondo, el hueso asomando. Muerden
el tronco (hasta que se abre en canal) y los brazos y muslos. El borde del cráter sigue la piel de
verdad: al montarse los restos se mide en un hilo, de la malla del cuerpo, lo más cerca del eje que
pasa la piel de cada parte en tramos y sectores (`BiteWound.measure`). Como no se parten triángulos,
el hueco sale en estrella (se van también los triángulos con el centro dentro) y el borde del
cráter, más ancho y algo hundido bajo la piel, asoma entre las puntas como piel desgarrada. Si se
arranca el miembro, la malla arrancada sale ya vaciada y el cráter se va con ella (solo el que queda
del lado de la punta del corte). Cada bocado cuesta ~1 ms en el hilo principal, más volver a vaciar
las mallas en un hilo.

Los restos se quedan en el mundo y van con el origen flotante. Una vez sellados ya no cuestan nada
cada fotograma: sin `Dismemberment`, y con los miembros arrancados quietos y sin muñeco
(`SeveredLimb.keep` y `settle`). Caben 8; al pasar, se va el más viejo.

**Se guardan en la partida** (categoría `remains`): su aspecto y lo que llevaba puesto, la pose, los
cortes, los bocados, la canal, las vísceras y dónde quedó cada miembro. Al cargar se rehacen igual
con un cuerpo de personaje temporal. Los que salieron después de guardar se van al cargar
(`discard_on_load`).

**Rendimiento.** Las mallas que se cortan se leen de la GPU una sola vez por malla para todo el juego
(`LimbCutter.source`), no una por cadáver: los compañeros y los aldeanos comparten cuerpo y prendas. Un
bocado solo rehace las mallas cuya piel lleva el hueso mordido, y unos restos sin nada en marcha miran si
ha cambiado alguna malla cada 0,5 s, no cada fotograma. Abrir en canal mide el tronco una vez por malla
de cuerpo y reutiliza la cavidad montada (`HumanCarcass.cavity_mesh`). La pila de vísceras, la cavidad,
la carne de las hebras y la tapa de los muñones se dibujan una vez lejos en el menú
(`CombatFx.prewarm`): montarlas y compilar sus materiales en partida eran ~60 ms de golpe con el primer
devorado. `perf` lo reparte en `devorar` (`:arrancar`, `:visceras`, `:bocado`), `desgarre:cortes`
(`:leer`, `:montar`, `:soltar`), `desgarre:restos` y `desgarre:hebras`.

Con menos gore no hay despiece, ni bocados que se lleven la carne, ni hebras (solo sangre, y la fiera
manchada) o no hay sangre ni desgarros. Si no llega ninguna fiera, o dejan de comer 6 s, se queda
como esté.

## Consola

- `spawn bear [amount] [distance] [variant]`: suelta osos delante (también `deer`, `lion`,
  `buffalo`, `wolf`...; el tabulador da la lista) y también monstruos: `goblin`, `ogre`, `wraith`,
  `obsidian_terror` y `minion`. Los monstruos no se lanzan a por el jugador al salir (no se les
  llama a hunt()): atacan cuando lo perciben, como el oso; el Obsidian Terror soltado así no es el
  de CaveGuardian y matarlo no cuenta como derrotar al jefe. Los que salen juntos van en manada; con
  variante (`spawn wolf 4 large`, `spawn bear young`) salen todos de esa. Sus cadáveres duran dos
  minutos.
- `ai [radius]`: variante, estado, fase, ataque, combo, guardia y fuelle de cada criatura
  cercana, y lo que lee de su objetivo.
- `die`: mata al jugador para probar la muerte y la reaparición.
- `cut [arm|forearm|thigh|shin] [left|right]`: cercena un miembro del jugador al momento.
- `sever [0-1|auto]`: probabilidad de que un tajo en un brazo o una pierna lo cercene.
- `heal` sin argumento también cierra las heridas y devuelve los miembros.
- `blood`: cuántos charcos y salpicaduras hay y a qué distancia está el más cercano.
- `god`, `heal`, `give <id> [n]` siguen igual.

## Pruebas

```
godot --headless --path . res://tests/combat/test_combat_core.tscn
godot --headless --path . res://tests/combat/test_reactive_combat.tscn
godot --headless --path . res://tests/combat/test_creature_combat.tscn
godot --headless --path . res://tests/combat/test_devouring.tscn
godot --path . res://tests/combat/combat_capture.tscn -- --tag=x [--runs=melee,bow,death,bowterrain]
godot --path . --script res://tests/combat/pose_preview.gd -- --tag=x
godot --path . --audio-driver Dummy --script res://tests/combat/anim_preview.gd -- --tag=x --background
godot --path . --audio-driver Dummy --script res://tests/combat/roll_preview.gd -- --tag=x --background
godot --path . --script res://tests/combat/weapon_preview.gd -- --tag=x
godot --path . --audio-driver Dummy --fixed-fps 30 --script res://tests/combat/anim_stage.gd -- --tag=x --scene=bow [--views=front,side,game] [--frames] [--armor=leather_armor] [--twist] --background
```

`anim_stage` es el escenario de animación: el cuerpo del jugador sobre suelo plano con
las poses conducidas por una línea de tiempo fija y varias cámaras a la vez (también
primeros planos que siguen a manos o cabeza). Escenas: `bow`, `bow_walk`, `throw`,
`bow_anim`, `stagger`, `backstep`, `death`, `melee_h`, `melee_v`, `grip`, `fingers`, `sling`, `combo`
y `heavy` (el combo y el pesado de la espada). La vista `eye` es la de primera persona: la cámara en
el ojo, en 16:9, mirando al frente (`--pitch` grados) o hacia donde apunta, con `FirstPersonSquare`,
la pose de primera persona del tirachinas y la hoja metida en la vista en los golpes (`--no-reach`
la quita, `--two-handed` mueve también la izquierda); `--eye-log` imprime dónde quedan el pecho, los
hombros y el cuello respecto al ojo. `--armor` viste un
conjunto (los fallos de deformación se ven mucho más con armadura) y `--twist` imprime cuánto se
retuerce cada hueso de los brazos en el arco.
`combat_capture` acepta `--showcase` para sacar los fotogramas desde una cámara cercana.

`combat_capture --runs=bowterrain` dispara un minuto andando por terreno irregular y cuenta los
fotogramas con el brazo dentro del tronco y los tirones de la mano. En `anim_stage`, la escena
`bow_anim` es el ciclo del arco con las animaciones.

`test_combat_core` comprueba el barrido, las esquivas, el daño, el aguante y los
proyectiles. `roll_preview` compara la voltereta anterior con la actual fotograma a fotograma
sobre suelo plano e imprime cuánto se hunde en cada fase. `combat_capture` juega contra un oso en el planeta real con entradas
simuladas y guarda fotogramas en `build/combat/`. Las otras dos renderizan las poses
y las armas.
