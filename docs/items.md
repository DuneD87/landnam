# Objetos

Cada objeto es un `ItemData` (`data/items/`, uno por `.tres`). Lo que **es** se
clasifica con una categoría y un grupo (`ItemTaxonomy`). Lo que **se puede
hacer con él** va aparte, en sus rasgos (`ItemTrait`).

Su nombre y su descripción son claves de `localization/translations.csv`
(`display_name = "ITEM_<ID>"`, `description = "ITEM_<ID>_DESC"`); el juego los
lee traducidos con `get_display_name()` y `get_description()`. Un objeto nuevo
lleva sus dos filas en el CSV. Ver [localization.md](localization.md).

## Clasificación

| Categoría | Grupos |
|---|---|
| Armas | Cuerpo a cuerpo · A distancia · Munición · Escudos |
| Herramientas | Hachas, picos, azadas y martillos · Luz · Recipientes · Mochilas |
| Ropa | Cabeza · Torso · Manos · Piernas · Pies |
| Consumibles | Cocinada · Cruda · Bebida · Remedios |
| Materiales | De caza · Madera · Piedra y mineral · Metales · Otros |
| Construcción | Estaciones de trabajo · Colocables · Bloques |

- Las categorías son los filtros del inventario.
- El grupo (`ItemData.group`) da el orden al pulsar «Ordenar» y la línea de tipo
  de la ficha («Armas · Cuerpo a cuerpo · Tajo»).
- Sin grupo, `ItemTaxonomy.group_of()` le da el que le toca por cómo es (un
  arma a distancia, la ropa por su ranura...).

La categoría que se enseña sale del grupo, no de `ItemData.category`, que sigue
mandando para equipar:

- Un escudo es `ARMOR` (va en la mano secundaria) y se enseña con las armas.
- La flecha es `MATERIAL` (no se empuña) y sale como munición.
- El odre es `CONSUMABLE` (no se empuña: se usa desde la barra) y sale con las
  herramientas.
- La hoguera, el banco de trabajo, el horno y la forja son `MATERIAL` (no entran
  en el modo de construir) y salen en Construcción.

## Rasgos

Van en `ItemData.traits` y se buscan por su tipo con
`data.get_trait(EdibleTrait)`. La ficha del objeto enseña lo que dan.

| Rasgo | Qué hace | Lo llevan |
|---|---|---|
| `EdibleTrait` | Lo que da a cada necesidad, la vida que cura y la probabilidad de intoxicar | carne cruda y asada |
| `FuelTrait` | Segundos de fuego por unidad en una hoguera o en el horno, y lo que funde en el horno cada segundo (`smelt_heat`, de 0 a 1; 0 = no vale para el horno) | rama (60 s, no funde), madera (150 s, 30 %), carbón (300 s, 100 %) |
| `CookableTrait` | En qué se convierte asado y en cuánto | carne cruda → asada (40 s) |
| `WaterContainerTrait` | Tragos que caben | odre (20) |
| `InsulationTrait` | Grados que abriga puesto | ropa de pieles (9 °C el juego entero), de cuero (6 °C) |
| `SkinningTrait` | En la mano, deja despellejar | seax, cuchillo de sílex |
| `GroundPlaceableTrait` | Se planta en el suelo: escena, vista previa, pendiente, separación y cuánto se inclina y se hunde | hoguera, banco de trabajo, horno, forja |
| `CraftingStationTrait` | Es una estación de trabajo: su era y desde qué distancia se usan sus recetas | banco de trabajo, horno, forja |
| `StorageTrait` | Capacidad en huecos y reglas opcionales de lo que se guarda; cada instancia tiene su propio inventario | cofre de madera |
| `InventoryExpansionTrait` | Huecos adicionales del inventario mientras está equipado | mochila de pieles (+8) |
| `SailTrait` | Eficiencia del paño; la superficie se calcula desde el diseño de cada instancia | vela de pieles a medida |
| `DoorTrait` | Cierra un hueco de la construcción: las medidas con que sale en el menú de bloques y si va siempre de pie | puerta (1 × 3, de pie) y trampilla (1 × 1) de madera |
| `RemedyTrait` | Cura: vida al momento, «Recuperándose» unos segundos, corta el sangrado, cierra las partes heridas y quita estados | milenrama, emplasto, bebedizo, tablilla |
| `SeedTrait` | Se siembra en la tierra arada: su cultivo (`Crops.DATA`). La ficha dice qué da y en cuántos días | cebada, habas, semillas de nabo y de lino |
| `LiquidContainerTrait` | Lleva un líquido (`Liquids`) en una parte de 0 a 1 que es de cada objeto (`InventoryItem.state`, se guarda con el inventario). El hueco enseña el % y la ficha el contenido; con algo dentro no se apila | cubo de madera (leche) |
| `LivestockTrait` | Un animal comprado: al entrar en el inventario del jugador sale el animal (`FarmAnimal`) y el objeto se va | cabra, vaca, ternero, toro, macho cabrío |

Un rasgo nuevo es una clase que hereda de `ItemTrait` en
`scripts/items/traits/`, con su `describe()` para la ficha.

## Lo de supervivencia

| Objeto | Id | Qué es |
|---|---|---|
| Seax | `seax` | Cuchillo de un filo: arma ligera (14 de daño) y despelleja |
| Carne cruda | `raw_meat` | Hambre +12 %, cordura −6 %; intoxica el 35 % de las veces; se asa |
| Carne asada | `cooked_meat` | Hambre +35 %, sed −3 %, cordura +3 %, vida +8 |
| Piel | `raw_hide` | Material de caza |
| Hueso, tendón | `bone`, `sinew` | Materiales de caza: casi todos los animales |
| Asta, colmillo de jabalí, marfil, cuerno | `antler`, `boar_tusk`, `ivory`, `horn` | Materiales de caza: los ciervos, el jabalí, el mamut y el elefante, los de cuernos |
| Pluma | `feather` | Material de caza: las aves |
| Fibra vegetal | `plant_fiber` | Se arranca de los arbustos |
| Odre | `waterskin` | 20 tragos de agua |
| Cubo de madera | `wooden_bucket` | Se ordeña en él; desde la barra se bebe a tragos del 10 %. Ver docs/livestock.md |
| Pesebre | `manger` | Se planta; solo cebada y habas, de las que come el ganado sin pasto. Ver docs/livestock.md |
| Milenrama | `yarrow` | Hierba que se arranca en los prados. Masticada: vida +3 y corta el 30 % del sangrado |
| Emplasto de milenrama | `yarrow_poultice` | Corta todo el sangrado (un muñón, a medias), cierra el 35 % de cada parte herida, vida +5 y 12 s de recuperación |
| Bebedizo de milenrama | `yarrow_draught` | 40 s de recuperación (+60), cierra el 15 % de las partes, quita la intoxicación y la sed (+15 %) |
| Tablilla | `splint` | Cura la pierna rota |
| Cebada, habas | `barley`, `broad_bean` | Grano y legumbre: se siembran (con su propio grano) y se asan; las habas crudas se comen, poco. Ver [farming.md](farming.md) |
| Nabo | `turnip` | Se come crudo o se asa |
| Semillas de nabo y de lino | `turnip_seed`, `flax_seed` | Se siembran; el lino da fibra vegetal |
| Torta de cebada, habas tostadas, nabo asado | `barley_flatbread`, `roasted_beans`, `roasted_turnip` | Asados en la hoguera |
| Gachas de cebada, guiso | `barley_porridge`, `stew` | Se cuecen en la hoguera con agua; el guiso (nabo, habas y carne) es la comida más completa |
| Menas | `flint`, `obsidian`, `copper_ore`, `tin_ore`, `bog_iron`, `iron_01`, `coal`, `silver_ore`, `gold_01`, `sulfur` | Los diez materiales del mundo: ver [terrain_materials.md](terrain_materials.md#menas). El carbón arde 300 s y es el mejor combustible del horno |
| Lingote de bronce | `bronze_ingot` | Material (Metales): sale del horno con malaquita y casiterita |
| Lingote de hierro | `iron_ingot` | Material (Metales): sale del horno con hematites o hierro de pantano |
| Hoguera | `campfire` | Se planta en el suelo |
| Banco de trabajo | `stone_workbench` | Estación de trabajo de la Edad de piedra: se planta en el suelo |
| Horno de fundición | `smelting_furnace` | De la Edad del bronce: se planta en el suelo y funde la mena con el tiempo |
| Forja del broncista | `bronze_forge` | Estación de trabajo de la Edad del bronce, de armas y armaduras: se planta en el suelo |
| Hacha, pico y azada de bronce | `bronze_axe`, `bronze_pickaxe`, `bronze_hoe` | Talan, pican y allanan más deprisa que las de piedra; el pico, además, muerde todas las vetas |
| Espada de bronce | `bronze_sword` | Arma de la forja: 30 de daño, más ligera que las de sílex y obsidiana |
| Lábris de las dos lunas | `crescent_labrys` | Hacha de dos manos con doble creciente. Cuesta 28 de aguante y causa 48 de daño de aplomo |
| Espadón Hoja del Alba | `dawn_greatsword` | Hoja lanceolada de dos manos. Alcanza 1,20 m y cuesta 24 de aguante |
| Armadura Cortapiedras (Stone Cutter) | `stonecutter_helm`, `stonecutter_chest`, `stonecutter_gauntlet`, `stonecutter_greaves`, `stonecutter_boot` | Cada pieza añade un punto de protección contra corte, golpe y punta con el mismo abrigo que la pieza básica de pieles correspondiente |
| Armadura Devoralobos (The Wolf Eater) | `wolfeater_helm`, `wolfeater_chest`, `wolfeater_gauntlet`, `wolfeater_greaves`, `wolfeater_boot` | Yelmo, peto, guanteletes, grebas y botas de hierro forrados de piel, de Meshy. La mejor protección del juego en cada hueco, y abrigo. Se forjan con lingotes de hierro en la forja |
| Armadura del Sol | `sunscale_coat`, `sunscale_breeches`, `sunscale_gauntlets`, `sunscale_boots` | Cuatro prendas de piel con láminas y broches de bronce. Cada pieza se fabrica en la forja y aporta protección y abrigo al equiparla |
| Panoplia del Grifo | `hoplite_helm`, `hoplite_cuirass`, `hoplite_pteruges`, `hoplite_bracers`, `hoplite_greaves` | Cinco piezas de bronce con cresta y manto carmesí. Se fabrican por separado en la forja. Los brazales cubren los antebrazos y las grebas cubren las espinillas |
| Aspis de la Palmeta | `hoplite_aspis` | Escudo redondo de la misma forja. Se equipa en la mano secundaria y puede bloquear proyectiles |
| Lecho de pieles | `bedroll` | Se planta en el suelo: E para dormir ocho horas o recogerlo |
| Cofre de madera | `wooden_chest` | Se planta en el suelo: E para guardar y sacar objetos en sus 24 huecos |
| Banco largo, mesa larga | `long_bench`, `long_table` | Se plantan en el suelo: los colonos se sientan en ellos (2 y 6 sitios). Ver [villagers.md](villagers.md#el-descanso) |
| Barril de cerveza | `ale_barrel` | Se planta en el suelo: con cebada y agua da jarras de cerveza (`ale`) en 12 horas. Ver [villagers.md](villagers.md#las-veladas) |
| Lira | `lyre` | En un cofre de la base la coge un colono y la toca de noche junto al fuego |
| Puerta de madera | `wooden_door` | Se construye a medida con el martillo en B → Puertas y cierra un hueco en un muro: E la abre y la cierra. Ver [building.md](building.md#puertas-y-trampillas) |
| Trampilla de madera | `wooden_trapdoor` | Como la puerta, en el plano del hueco: en un techo, un suelo o un muro (contraventana) |
| Mochila de pieles | `hide_backpack` | Se equipa en Espalda y amplía el inventario de 20 a 28 huecos |
| Macuto de pelo | `skin_backpack` | Como la de pieles, con 12 huecos (de 20 a 32); banco de trabajo |
| Mochila Garra de Oso | `bearpaw_backpack` | Como la de pieles, con 16 huecos (de 20 a 36); forja de bronce |
| Vela de pieles | `hide_sail` | Se construye con el martillo en B → Naval → Vela: ancho y alto del paño y altura del mástil ajustables. Ver [sailing.md](sailing.md) |

El jugador empieza con un seax. El resto sale con `give <id> [cantidad]`.

### Caza

Un animal muerto se despelleja con E llevando el seax (o lo que tenga
`SkinningTrait`) en la mano. Sin él, el juego avisa de que hace falta un
cuchillo.

Despellejar lleva un rato (`Butchering`): 20 s por metro de radio del cuerpo,
entre 6 y 22 (un lobo, unos 7 s; un ciervo, 11; un mamut, 22; los pequeños, desde 3: ver
[Animales pequeños](#animales-pequeños)). El jugador se agacha de cara
al cadáver y corta por el lado que le da. Trabaja con el clip `butcher` en bucle
en el canal de tronco y brazos (`ActionChannels.play_task`), sobre las piernas
agachadas. De momento es provisional: un tajo de espada en guardia baja
(Mixamo, *Sword And Shield Slash*, en `models/player/mixamo/tools/`), a ×0,9.

Va por fases (de toda la tarea), y al final del animal queda la canal:

- **Desmembrar** (hasta el 35 %): a cada tajo se le corta un miembro de los que
  le queden, del más cercano al jugador al más lejano: cada pata por arriba, el
  cuello y la cola (`AnimalGore.butcher_cuts`, las mismas mutilaciones del
  combate). Lo cortado sale con un empujón suave y cae junto al cuerpo de una
  pieza, gotea y deja charco; el muñón queda tapado, echa un chorro y deja su
  charco; cruje el hueso (`bone_snap`). Lo que no haya cortado ningún tajo a
  tiempo se corta al acabar la fase.
- **Despellejar** (hasta el 55 %): cada tajo, sincronizado con el clip (`CUT`, a
  0,60 s de cada vuelta, donde la mano va más deprisa), suena a cuchillo en carne
  (`skin_cut`) y salpica unas gotas. Uno de cada dos salpica de verdad
  (`CombatFx.blood`) y mancha la mano del cuchillo. El revés de vuelta
  (`BACKCUT`, 1,07 s) corta más flojo. Tres veces se arranca un buen trozo de
  piel (`skin_tear`).
- **Quitar la piel** (al 55 %): con un desgarro, huesos que se parten y sangre,
  el cuerpo del animal se esconde y en su sitio queda la canal (`Carcass`).
- **Destripar** (hasta el 72 %): al 62 % las vísceras salen al suelo
  (`GutPile`) con un chapoteo y su charco, y cada tajo chapotea
  (`skin_squelch`).
- **Descarnar** (desde el 72 %): se saca la carne y crujen huesos
  (`bone_snap`).
- **Acabar**: el cadáver se llena con lo que da y se abre como un botín.
- **A medias**: moverse, saltar, atacar, rodar, alzar la guardia, trepar, nadar o
  alejarse lo deja; E otra vez lo retoma donde se quedó
  (`NPCController.butcher_progress`).
- **Gore** (Opciones): sin gore, solo el cuchillo y la piel; con sangre, la
  sangre y todos los sonidos; con todo, también los miembros cortados, la canal
  y las vísceras.

#### La canal

Es la misma para todas las especies (`Carcass`): un caballo panza arriba,
abierto por el vientre y destripado, sin cabeza, sin cola y sin las patas de
abajo. La pared de carne entre las costillas forma una artesa, con las
costillas por dentro y sus puntas asomando por el borde; el lomo va a lo largo
de la columna y hay cuartos, paletillas con el hueso asomando y el muñón del
cuello. Se lleva a la medida de cada especie por su cápsula de colisión,
comparada con la del caballo: a lo largo, por el alto de la cápsula; de través,
por su radio, sin apartarse más de un 25-35 % de escalarla igual en todo
(`Carcass.CROSS_LIMITS`). Se pone sobre el suelo bajo el centro del cuerpo, con
su normal y el cuello hacia donde el animal tenía la cabeza. Al volver la
criatura del pool, se quita y el cuerpo vuelve.

`tools/combat/build_carcass.py` (Blender, `--preview DIR` deja renders) la hace
y la exporta a `models/animals/carcass/carcass.glb`:

- **Los huesos**: [*Lowpoly Horse Skeleton (Rigged)*](https://sketchfab.com/3d-models/lowpoly-horse-skeleton-rigged-0a35814ed7e34c05875081ed12266d35),
  de [Azazel750](https://sketchfab.com/BihexmorForgotHisPassword), CC-BY 4.0.
  Se descarga de Sketchfab (glTF) y se le pasa su `scene.gltf`. Se quitan la
  cabeza, el cuello (menos una vértebra), la cola y las patas por debajo del codo
  y del corvejón, se abren las patas y se tumba.
- **La carne**: un campo de distancias a los huesos (OpenVDB, el de Blender),
  cada hueso con su grosor (`MEAT`), unidos con un mínimo suave, con bultos de
  músculo y convertidos en malla. La pared de las costillas se aparta hacia fuera
  (`RIB_SHIFT`) para que asomen por dentro y llega al 72 % de su alto (`RIM`).
- **Las texturas**, horneadas con Cycles: músculo granate a manchas, con zonas
  secas, estrías, fascia, vetas de grasa, hueso donde roza las costillas y
  coágulos en las hondonadas; los huesos, con su textura y sangre.
- **Las vísceras** (`GutPile`): tripas enredadas, la panza, el hígado, los
  pulmones y el corazón, en el suelo junto a la canal.

`build/carcass_probe/preview.tscn` (fuera del repositorio, con ventana) mata
animales (`-- --animal=Deer,Wolf`), los cambia por la canal y la captura.

Para cambiar el clip por el definitivo: añadirlo a `CLIPS` de
`tools/combat/retarget_mixamo.gd` como `butcher` y medir en él los instantes del
corte (`CUT`, `BACKCUT` en `Butchering`). Los sonidos son grabaciones CC0 de
Freesound (`tools/audio/build_combat_sounds.py`, ver
[audio_credits.md](audio_credits.md)).

Lo que da lo dice cada animal en su escena: `NPCController.butcher_loot` (grupo
*Caza* del inspector), un `LootTable` con líneas `LootEntry` (objeto, cantidad
para un adulto de tamaño 1 y probabilidad). Los de las especies están en
`data/fauna/loot/<especie>.tres`. `HuntingLoot` lo escala por el tamaño del
animal y por el cuchillo, con un ±20 %. Lo que va por piezas no se escala
(`LootEntry.scales` apagado): un par de astas es un par en un ciervo pequeño y en
uno grande. Una especie nueva trae el suyo, y sin él da carne y piel según el
grosor de su cuerpo. Algunos ejemplos:

| Especie | Carne | Pieles | Huesos | Tendones | Piezas (fijas) |
|---|---|---|---|---|---|
| Ciervo, caribú | 3 | 2 | 2 | 1 | 2 astas |
| Cierva | 2 | 1 | 1 | 1 | — |
| Alce | 5 | 3 | 3 | 2 | 2 astas |
| Jabalí | 2 | 1 | 1 | 1 | 2 colmillos |
| Búfalo | 5 | 3 | 3 | 2 | 2 cuernos |
| Cabra, cabra montés, muflón, vaca, ñu, berrendo | 2-4 | 1-2 | 1-2 | 0-1 | 2 cuernos |
| Rinoceronte | 8 | 3 | 4 | 2 | 2 cuernos |
| Oso | 5 | 3 | 2 | 1 | — |
| Lobo | 2 | 1 | 1 | — | — |
| Mamut | 12 | 5 | 6 | 3 | 2 marfiles |
| Elefante | 10 | 4 | 5 | 3 | 2 marfiles |

Las mallas de los materiales de caza (hueso, tendón, asta, colmillo, marfil,
cuerno y pluma) salen de `SurvivalMeshes`, como la carne y la piel.

Después se saquea como cualquier botín. Los animales ya no traen madera y
piedra de relleno. Lo que se le quedó clavado (la lanza siempre, seis de cada
diez flechas) sale con lo demás: `HuntingLoot.fill` lo suma a lo que ya llevaba.

#### Animales pequeños

Conejos, liebres árticas, zorros, zorros árticos y aves (los de bosque, las
gaviotas y los patos) se despiezan igual: E sobre su cadáver (`FaunaCorpse`, a
menos de 2,5 m: `PlayerController.SMALL_CORPSE_REACH`) con el cuchillo en la mano.
El cadáver lleva para esto lo mismo que un `NPCController` muerto (`is_dead`,
`butchered`, `butcher_progress`, `inventory`, `butcher_loot`, `body_size`,
`get_skeleton`, `get_lock_point`, `butcher_shape`, `butcher_model`), que es lo que
usan `Butchering`, `Carcass` y `HuntingLoot`. Cambia que:

- Lo que da va en el perfil de la especie (`AmbientFaunaProfile.butcher_loot`,
  grupo *Caza*), que `AmbientAnimal.die` pasa al cadáver con su tamaño, el grueso
  de su cuerpo (el radio de su cápsula, o media esfera en las aves) y el color de
  sus plumas (`FaunaCorpse.set_hunt`). Sin él (ratones, lémmings) no se despieza y
  E sigue a lo demás.
- No se desmiembra. Lleva desde 3 s (`Butchering.SMALL_MIN_TIME`: un conejo o un
  pájaro, 3; un zorro, 3,4) y sangra a su medida (`FX_RADIUS`). La canal y las
  vísceras salen a su tamaño.
- A las aves se las despluma: cada tajo, cada tirón y el final sueltan plumas
  (`FaunaCorpse.pluck`, `FeatherPuff`) que bajan despacio meciéndose, del color de
  la especie (`AmbientBird.PLUMES`).
- Mientras se trabaja en él se queda quieto y no se va; despiezado, dura otros
  90 s, y vacío ya no lo coge la E. Si se va con el botín abierto, se cierra.
- Su cadáver sale con cualquier nivel de gore (antes, sin gore, desaparecía).

| Especie | Da (un adulto de tamaño 1) |
|---|---|
| Conejo | 1 carne y, la mitad de las veces, 1 piel |
| Liebre ártica | 1 carne y, seis de cada diez, 1 piel |
| Zorro, zorro ártico | 1 carne, 1 piel y, la mitad de las veces, 1 hueso |
| Gorrión, petirrojo, herrerillo | 3 plumas y, tres de cada diez, 1 carne |
| Gaviota, pato | 5 plumas y 1 carne |

`tests/items/test_hunting_loot.tscn` comprueba que los perfiles que se despiezan
traen lo suyo, que ratones y lémmings no, y que un cadáver se llena, guarda lo que
se le clavó y deja de cogerse vacío.

### Fibra vegetal

Los arbustos leñosos (redondo, florido, sauce, abedul enano, enebro enano y
brezo), los helechos (de bosque y alto) y la planta de hojas anchas se arrancan
con E **mirándolos**, y dan de 1 a 4 de fibra según el
tamaño de la mata. Usan la misma vía que las ramas y las piedras del suelo
(`GroundPickup`): en `planet_earth.json` sus entradas cercanas (bandas 0 y 1)
llevan `"pickup": true`, `"pickup_item": "plant_fiber"` y
`"collision_distance_m": 40`, y cerca del jugador cada mata tiene un cilindro de
su tamaño en la capa de recogida (`Planet._pickup_shape`). Hay que mirarlos
porque abundan, sobre todo en las orillas, y si no se llevarían la E de beber o
de recoger lo soltado. Al arrancarla suena como todo lo que se recoge (ver abajo).

### Madera y ramas

Cada rama caída del suelo da de 5 a 10 ramas (`GroundPickup.BRANCHES`; se apilan
de 50 en 50). La madera sale de talar con hacha (`TreeFelling`): el árbol cae
(`FallingTree`), y los hachazos en el tronco tumbado lo parten en trozos de unos
2,5 m (`TreeLog`, de 2 a 6 según el largo) que se apartan del golpe y caen al
suelo, mientras la copa se deshace en hojarasca y suelta un puñado de ramas por
cada 6 m de altura. Cada trozo se parte a su vez en un montón de leña que se
recoge con E. La madera va con el diámetro por la altura del árbol (3,6 por m²,
más 3, hasta 90) y se reparte entre los trozos según su grosor.

Todo lo que se recoge (lo del suelo, lo soltado, la leña, las lanzas clavadas)
suena igual y bajito: `item_pickup`, un toque blando de cuero
(`tools/audio/build_pickup_sound.py`, créditos en `docs/pickup_audio_credits.md`).

Los objetos soltados, los montones de leña y piedras y las lanzas clavadas se guardan en
`<slot>_world_items.json`, con cantidad, posición, caída y mallas propias. Al cargar se sustituye
el contenido del suelo por esa instantánea, después de reconstruir los barcos a los que pueda
estar sujeto. También se retiran los colocables posteriores al guardado y los restos de sesión
sin persistencia (proyectiles, troncos y fragmentos por trabajar). Las partidas antiguas sin ese
archivo se siguen leyendo; no contienen objetos del suelo que se puedan recuperar.

### Curarse

Los remedios (`RemedyTrait`) se usan como la comida: clic con ellos en la barra o doble clic en el
inventario (`SurvivalActions._consume`). Uno que no es comida no se gasta si no hay nada que curar
(«Ahora no te hace falta»).

- **Vida** (`health`): al momento.
- **Recuperación** (`recovery_time`): el estado «Recuperándose» (`data/status/recovering.tres`,
  1,5 de vida por segundo) durante esos segundos; dos seguidos suman su tiempo.
- **Sangrado** (`stanch`): la parte del sangrado de cada herida que corta (`BodyDamage.treat`). Un
  muñón se frena algo más de la mitad de eso: sigue sangrando, menos.
- **Heridas** (`mend`): la parte de la vida de cada parte del cuerpo herida que le devuelve. Lo
  perdido no vuelve.
- **Estados** (`cures`): los que respondan a esas etiquetas (`StatusEffects.cure`): `poison`, la
  intoxicación; `fracture`, la pierna rota.

#### Milenrama

Matas de 40-60 cm con hojas finas como plumas y umbelas planas de florecillas blancas (alguna
rosada), que florecen en verano (`UnderstoryGeometry._yarrow`, especie `yarrow`). Salen sueltas en
los prados templados (`yarrow_generator_green`, como las flores silvestres pero cinco veces menos) y
en la taiga y la tundra baja (`yarrow_generator_cold`). Se arrancan con E **mirándolas**, como los
arbustos (`GroundPickup.PLANTS`), y dan 1 o 2 según la mata. Un neandertal de El Sidrón tenía
compuestos de milenrama y manzanilla en el sarro de los dientes: hierbas amargas que no alimentan
y que seguramente tomaba para curarse.

### Comer y beber

- **Comer y beber del odre:** con el objeto seleccionado en la barra, clic; en
  el inventario, doble clic sobre él. La hoguera solo se planta desde la barra,
  porque hay que ver dónde.
  - La carne cruda puede dejar el estado «Intoxicación»: anda un 10 % más
    despacio, el aguante se recupera a la mitad y quita 0,1 de vida por segundo,
    durante 1-3 minutos (`data/status/intoxication.tres`).
- **Junto al agua dulce, E:**
  - **Dónde vale:** a menos de 6 m de un río, o a pie de un lago o una charca
    (a menos de 2,5 m y no más de 2,5 m por encima del agua).
    El terreno cargado comprueba que hay agua real; el mapa aporta su tipo
    también cuando la orilla cae en una celda de tierra. Los ríos se miden
    contra sus segmentos, para que la imagen de distancias no pierda riberas.
  - **Con sed:** bebes un trago, que quita un 20 % de sed, y llenas todos los odres en la misma interacción.
  - **Con la sed saciada:** también llenas todos los odres.
  - **El mar:** no quita la sed, y el juego lo avisa.
- **Los odres:** el agua es del jugador (`SurvivalNeeds.water`), repartida entre
  todos los que lleva. Cada odre admite 20 tragos: dos llevan 40, tres llevan 60.
  Si tiras un odre, cabe menos.

### Fabricar

Cada sitio tiene su menú de recetas, en la ventana de fabricar (cómo es, en
[ui.md](ui.md#fabricar)):

- **A mano:** **Tab**, o «Fabricar» en la cabecera del inventario. Solo lo que el
  personaje hace por sí mismo.
- **Una estación de trabajo:** E junto a ella. Solo sus recetas, con el botón de
  desmontarla.
- **La hoguera encendida:** «Recetas» en su panel.

Lo fabricado va al inventario y lo que no cabe, al suelo. El horno no tiene recetas
en la ventana: funde con el tiempo en su panel (ver [Horno de fundición](#horno-de-fundición)).

- **Recetas:** cada una es un `RecipeData` en `data/recipes/<era>/<dónde>/`. Dice
  qué sale (`result`), cuántos cada vez (`amount`), lo que gasta (`inputs`: id →
  cantidad), dónde se hace (`station`: vacío, a mano; o el id de una estación) y
  su era. Las del horno llevan además lo que tardan (`time`, segundos de fuego a
  pleno calor). `Recipes` las carga todas, da las de cada sitio (`of_station`) y
  hace las cuentas para N veces (`missing`, `max_times`, `craft`).
- **Eras:** `Eras.Era`: la Edad de piedra (`STONE`), la del bronce (`BRONZE`) y la del
  hierro (`IRON`), que aún no trae estaciones: sus recetas usan el horno y la forja.
  Cada era trae sus estaciones de trabajo y sus recetas, y la ventana las agrupa
  por era. Una era nueva es un valor más al final de `Eras`, con la clave de su
  nombre (`ERA_<ERA>`).
- **Agua:** una receta puede gastar tragos de los odres (`RecipeData.water`); la ventana lo enseña
  como un ingrediente más («Agua de los odres»).
- **La hoguera** encendida también es una estación (`Workstation.CAMPFIRE`): sus recetas llevan
  `station = &"campfire"` y se hacen a su alcance (2,6 m). Apagada no vale.
- **Estaciones de trabajo:** objetos con `CraftingStationTrait` que se plantan en
  el suelo como la hoguera (`Workstation`). Sus recetas solo se pueden hacer a
  menos de su alcance (3,5 m desde los pies): si uno se aleja con su menú abierto,
  se apagan. Se desmontan desde su menú, con ella cerca, y se guardan con la
  partida.
- **Qué abre la E:** lo que se mira, sea lo que sea (`UseTarget`; ver
  **Lo que se usa con la E**).

| Sale | Con | Dónde |
|---|---|---|
| Hoguera | 6 piedras y 4 ramas | A mano |
| Odre | 2 pieles | A mano |
| Banco de trabajo | 6 maderas, 4 piedras y 4 ramas | A mano |
| Lecho de pieles | 4 ramas, 8 fibras vegetales y 2 pieles | A mano |
| Antorcha | 1 rama y 1 fibra vegetal | A mano |
| Antorcha de pared | 1 rama y 1 fibra vegetal | A mano |
| Escala de cuerda | 4 ramas y 6 fibras vegetales | A mano |
| Cuchillo de sílex | 1 sílex, 1 rama y 2 fibras vegetales | A mano |
| Puñal de hueso | 2 huesos y 1 tendón | A mano |
| Hacha de piedra | 5 piedras, 2 ramas y 3 fibras vegetales | A mano |
| Martillo de piedra | 2 piedras, 1 rama y 1 fibra vegetal | A mano |
| Pico de piedra | 4 piedras, 2 ramas y 1 piel | Banco de trabajo |
| Azada de piedra | 3 piedras, 2 ramas y 2 fibras vegetales | Banco de trabajo |
| Arco de caza | 3 ramas y 1 piel | Banco de trabajo |
| 4 flechas | 1 rama y 1 piedra | Banco de trabajo |
| Tirachinas | 1 rama y 1 piel | Banco de trabajo |
| Espada de sílex | 4 maderas, 4 sílex y 1 piel | Banco de trabajo |
| Espada de obsidiana | 4 maderas, 4 obsidianas y 1 piel | Banco de trabajo |
| Maza de piedra | 2 maderas, 3 piedras y 1 tendón | Banco de trabajo |
| Mazo de piedra | 4 maderas, 6 piedras, 2 tendones y 1 piel | Banco de trabajo |
| Lanza de sílex | 3 ramas, 1 sílex y 1 tendón | Banco de trabajo |
| Escudo de madera | 3 maderas y 1 rama | Banco de trabajo |
| Escudo de piel | 4 ramas, 2 pieles y 1 tendón | Banco de trabajo |
| Escudo de placas de hueso | 3 maderas, 6 huesos, 2 tendones y 1 piel | Banco de trabajo |
| Pieles con pelo | manto: 5 pieles, 4 fibras vegetales y 1 hueso; faldellín: 2 pieles, 3 fibras y 1 hueso; manoplas: 2 pieles y 1 tendón; mocasines: 3 pieles y 1 tendón. De jabalí, además 3, 3, 2 y 2 colmillos; de ciervo, 4, 2, 2 y 2 huesos; de zorro, 2, 2, 1 y 1 marfiles. Cabeza de lobo: 2 pieles, 1 tendón y 1 hueso; de jabalí, 2 pieles, 1 tendón y 2 colmillos; de ciervo, 2 pieles, 1 tendón y 2 astas | Banco de trabajo |
| Cortapiedras | Pieles, tendones y sílex, respectivamente. Yelmo 3/1/1, peto 6/2/3, guanteletes 2/1/1, grebas 4/2/2 y botas 3/1/1 | Banco de trabajo |
| Pieles de invierno | zamarra: 9 pieles, 3 tendones y 1 hueso; calzones: 5 pieles y 2 tendones; manoplas: 3 pieles y 1 tendón; botas: 5 pieles y 2 tendones. Capucha de oso: 4 pieles, 2 tendones y 1 hueso. De bisonte, además 3, 2, 1 y 1 pieles; laminadas, 5, 2, 1 y 2 astas; de zorro ártico, 2 marfiles la zamarra y 1 las manoplas y las botas | Banco de trabajo |
| Emplasto de milenrama | 3 milenramas y 1 fibra vegetal | A mano |
| Tablilla | 2 ramas y 2 fibras vegetales | A mano |
| Bebedizo de milenrama | 4 milenramas y 2 tragos de agua de los odres | Hoguera encendida |

De la Edad del bronce:

| Sale | Con | Dónde |
|---|---|---|
| Horno de fundición | 24 piedras, 6 maderas y 2 pieles (los fuelles) | Banco de trabajo |
| 2 lingotes de bronce | 3 malaquitas y 1 casiterita, en 3 min de fuego a pleno calor | Horno |
| Forja del broncista | 6 lingotes de bronce, 12 maderas, 16 piedras y 2 pieles | Banco de trabajo |
| Hacha de bronce | 3 lingotes de bronce, 2 ramas y 1 piel | Forja |
| Pico de bronce | 3 lingotes de bronce, 2 ramas y 1 piel | Forja |
| Azada de bronce | 2 lingotes de bronce, 2 ramas y 1 piel | Forja |
| Espada de bronce | 4 lingotes de bronce, 1 madera y 1 piel | Forja |

De la Edad del hierro (en el horno y la forja del broncista):

| Sale | Con | Dónde |
|---|---|---|
| Lingote de hierro | 3 hematites, o 4 hierros de pantano, en 5 min de fuego a pleno calor | Horno |
| Yelmo Devoralobos | 5 lingotes de hierro, 2 pieles y 2 tendones | Forja |
| Peto Devoralobos | 10 lingotes de hierro, 5 pieles y 4 tendones | Forja |
| Guanteletes Devoralobos | 4 lingotes de hierro, 2 pieles y 2 tendones | Forja |
| Grebas Devoralobos | 8 lingotes de hierro, 4 pieles y 3 tendones | Forja |
| Botas Devoralobos | 5 lingotes de hierro, 3 pieles y 2 tendones | Forja |

Las armas, los escudos y la ropa de la Edad de piedra siguen en el banco de
trabajo. Todo lo que lleva bronce se hace en la forja, menos la forja misma, que
sale del banco. Las armaduras de bronce están por hacer.

El hacha de piedra se fabrica a mano para poder talar árboles y conseguir la
madera del primer banco de trabajo.

En el banco de trabajo se fabrican la armadura Cortapiedras y los dos conjuntos
de [pieles con pelo](character_creation.md#prendas-de-pieles-con-pelo) con sus variantes.
La ropa de pieles (`firstage_skin_*`), la de cuero de Meshy (`hide_*`) y la de
cuero curtido (`leather_*`) siguen en el juego, pero sin receta: solo con
`give`.

Una receta nueva es un `.tres` más en su carpeta, con el script
`scripts/items/recipe_data.gd`; si es del horno, con su `time`. Una estación nueva
necesita:

- su objeto, con `GroundPlaceableTrait` y `CraftingStationTrait`;
- su escena, con `Workstation` en la raíz (`item_id`, `visual` y
  `collision_size`);
- recetas que la pidan en `station`.

Todo lo que se planta hereda de `PlacedStructure` (`scripts/world/placed_structure.gd`):
grupos, id, sitio, barco del que cuelga y buscar lo más cercano. Los que arden
(hoguera y horno) heredan de `FireStation`, que añade el combustible, encender y
apagar, la llama, la luz y el calor. Uno nuevo solo pone lo suyo:

- en `_ready`, llama a `_enroll` con su grupo y el principio de su id;
- si guarda algo más que su sitio, amplía `get_save_data` y `restore_save_data`
  llamando a `super`;
- si se usa con la E, un `use(player)` (con eso `_enroll` lo mete en el grupo de
  lo usable);
- si a veces no se puede quitar con el martillo, un `removal_problem` que diga por
  qué. Para quitarlo, `retire`;
- si se busca por cercanía, un `nearest` con su tipo sobre `closest`.

El sitio se guarda con `SavedTransform` (`scripts/core/saved_transform.gd`), que
usan también casas, pozos, cercas y cultivos. Cambiar su formato rompe las
partidas guardadas.

#### Lo que se usa con la E

`UseTarget` (`scripts/player/use_target.gd`) busca lo que cruza el centro de la
pantalla entre lo que está en el grupo `UseTarget.GROUP`, y llama a su `use`. No
hay ninguna lista que ampliar; lo nuevo entra en el grupo y tiene:

| Método | Qué es |
|---|---|
| `use(player) -> bool` | Lo que hace; falso si no ha podido |
| `can_use() -> bool` | Si ahora se puede apuntar (sin él, siempre) |
| `use_box() -> AABB` | Su caja, si no vale la que ocupan sus mallas |
| `use_segment()` y `use_radius()` | En vez de una caja, una cápsula: los cuerpos |
| `use_reach() -> float` | Desde cuánto se alcanza (sin él, 2,6 m) |

### Azada

La azada de piedra (`stone_hoe_01`) allana el terreno (`TerrainLeveling`). Se
lleva en la mano y golpea como el pico: parada, en el sitio.
Con B cambia a **arar**: deja la celda que se mira lista para sembrar (ver
[farming.md](farming.md)). Lo de abajo es el modo de allanar.

- **Dónde:** un círculo donde se mira, a menos de 4,5 m de los pies. Allana del
  todo hasta 1,1 m del centro y desde ahí se funde con lo de fuera hasta 1,9 m.
- **A qué altura:** a un plano perpendicular a la vertical del planeta. Con el
  golpe ligero, el de alrededor: la mediana de la altura del suelo en 17 puntos
  del círculo (el centro, seis a 0,9 m y diez en el borde), así que un bulto o un
  hoyo solos no tiran de él. Con el pesado (manteniendo el clic), el de los pies:
  para hacer una explanada a la altura a la que se está.
- **Cuánto:** cada golpe corta lo que sobresale y rellena lo hundido un 70 % de
  lo que falta, como mucho medio metro. Con dos o tres golpes queda llano, y al
  seguir al lado el plano sale de lo ya allanado. No gasta ni da nada. La azada
  de bronce (`bronze_hoe`, fuerza 1,5: su `harvest_multiplier`) recorre un 84 % y
  hasta 0,75 m (`TerrainLeveling.rate`, `step`).
- **Roca:** en el suelo rocoso y el hielo (lo que suena a roca, `SurfaceAudio`),
  en una mena o en una cueva, rebota y avisa de que hace falta el pico.
- **El círculo** (`HoePreview`): con la azada en la mano marca dónde va a
  golpear, en el plano al que quedará el suelo. Lo que asoma por encima se
  corta y lo que queda debajo se rellena; a través del terreno se ve más tenue.
  Un aro tenue marca dónde acaba el borde. Ocre con el golpe ligero, azul con el
  pesado y rojo sobre la roca.
- **Lo de alrededor:** lo construido que se quede sin apoyo se viene abajo,
  como al excavar con el pico, y quien pise lo rellenado sube con el suelo. Lo
  allanado se guarda con el terreno.

El pincel es un grafo de vóxeles que pasa `VoxelToolLodTerrain.do_graph` sobre la
SDF que hay. `do_graph` multiplica lo que sale del grafo por la longitud del
vector de escala del marco (√3) y divide por lo mismo la SDF que entra; el grafo
lo compensa. Las expresiones del módulo no admiten el menos unario ni paréntesis
tras un operador. `tests/planet/test_terrain_leveling.tscn` lo prueba sobre un
terreno llano: el plano de alrededor, lo que recorre cada golpe, el montículo y
el hoyo, el borde y la subida de quien está encima.

```sh
godot --headless --path . res://tests/planet/test_terrain_leveling.tscn
```

### Lecho de pieles

Se planta desde la barra rápida como la hoguera, sobre suelo llano (hasta 12°
de pendiente y 16 cm de desnivel). Sobre los listones del lecho descansan un jergón,
una piel con pliegues, una manta de listas y una cabecera enrollada. La escena de
vista previa y el icono usan la misma malla (`bedroll_visual.gd`);
`tools/items/bake_bedroll.gd` hornea el icono con el estudio de luz común.

E a menos de 2,6 m abre el panel para dormir o recogerlo. El sueño recupera el
descanso y acelera el mundo; sus reglas están en [survival.md](survival.md).
El lecho conserva su posición e identidad al guardar y cargar. En un barco, quien
duerme va con el lecho, y pisarlo cuenta como estar en cubierta.

### Banco de trabajo

El banco de piedra mide 1,22 m de largo y el tablero queda a 0,76 m del
suelo. Sobre la piel cosida descansa la losa de talla. Del travesaño cuelgan
tres punzones y una madeja de fibra. Junto al mazo de madera hay un cuenco y
varias lascas. La balda inferior guarda los mangos de repuesto.

Los dos bancos se generan en `scripts/items/workshop_meshes.gd`.
`SurvivalMeshes.workbench()` y `SurvivalMeshes.bronze_forge()` producen las
mallas que lleva el nodo `Bench` de cada escena visual. El mundo, la vista
previa de colocación y el icono usan la misma escena con sus útiles.

La madera aprovecha las texturas de *Wooden Stool 02*. El cuenco es *Wooden
Bowl 02* (ambos de Kuutti Siitonen). Las piedras son *Stone 01* (Dario
Barresi y Rico Cilliers) y *Namaqualand Stones 01* (Greg Zaal y Jenelle van
Heerden). Todos son de [Poly Haven](https://polyhaven.com), CC0, en
`models/props/workbench/`.

- **Plantarlo:** como la hoguera, con la vista previa, aunque va casi derecho:
  - se inclina hasta 10° con la pendiente;
  - se apoya en lo más bajo del suelo (hasta 25 cm), y las patas del lado alto
    se clavan;
  - sale rojo con más de 24° de pendiente o más de 0,3 m de desnivel debajo;
  - pide 2 m hasta lo plantado más cerca.

### Horno de fundición

El horno (`smelting_furnace`, `Furnace`) es lo primero de la Edad del bronce: se
hace en el banco de trabajo con piedra, madera y las pieles de los fuelles, y se
planta como la hoguera, casi derecho (hasta 6° de inclinación y 22° de pendiente).
E junto a él abre su panel en la columna de la derecha (ver [ui.md](ui.md#horno)).

- **Huecos:** uno de combustible, cuatro de crisol (lo que pide alguna de sus
  recetas: la malaquita y la casiterita) y dos de salida (no admiten nada de fuera).
- **Combustible:** solo lo que calienta para fundir (`FuelTrait.smelt_heat`). El
  carbón funde a pleno calor; la madera, al 30 %; las ramas no valen. Una tanda
  de 2 lingotes pide 3 minutos de fuego de carbón: unos 0,3 carbones por lingote,
  o 2 maderas.
- **Fundir:** encendido, quema como la hoguera, una pieza tras otra, y cada
  segundo suma al crisol el calor de la que arde. Al llegar al tiempo de la receta
  gasta lo que pide y pone lo que sale en la salida; si queda calor, sigue con la
  siguiente tanda. Con la salida llena, espera. Si cambia lo del crisol y sale otra
  receta, empieza de cero.
- **Qué funde:** de sus recetas (las de `station = &"smelting_furnace"`), la que
  se puede hacer con lo del crisol y cabe en la salida; si hay varias, la que junta
  más cosas distintas (la aleación antes que un metal solo). De momento solo el
  bronce: 3 malaquitas y 1 casiterita dan 2 lingotes.
- **Encendido:** da hasta 10 °C a pie de horno, que se apagan a 4 m, y alumbra
  hasta 6 m, como una hoguera más pequeña (`SurvivalNeeds`). Corre con el tiempo
  del mundo: al dormir funde 60 veces más deprisa.
- **Desmontar:** apagado y vacío, vuelve al inventario.
- **Partida:** se guarda con lo que tiene dentro, el combustible que arde y lo que
  lleva fundido.
- **Modelo** (`FurnaceVisual`). La cuba de barro mide 1,2 m y tiene un borde
  tiznado, una cenefa en relieve y un zócalo de piedra. El arco frontal (+Z)
  deja ver las brasas y por la chimenea asoma la llama. Dos fuelles de cuero
  plegado conectan con la tobera del costado. La cuba, las piedras y los fuelles
  forman una sola malla compartida. Las brasas tienen un material por horno para
  que cada uno se encienda por separado.

### Forja del broncista

La forja (`bronze_forge`) es la estación de lo de metal: herramientas, armas y
armaduras. Es cara: pide 6 lingotes de bronce, además de madera, piedra y pieles,
y se hace en el banco de trabajo. Se planta y se usa como él (`Workstation`, 3,5 m
de alcance). De momento hace el hacha, el pico y la azada de bronce y la espada.

El banco de la forja mide 1,44 m de largo. Lleva flejes de bronce y una balda
con carbón y moldes de repuesto. Encima hay dos moldes de piedra, una espada
recién colada, tres lingotes y un crisol. El martillo cuelga de dos espigas
en el frente. Al lado queda el tocón con una piedra de yunque, otro lingote
y las tenazas. `ForgeVisual` usa las mallas de inventario de la espada,
los lingotes y el martillo.

### Herramientas de bronce

Se hacen en la forja con lingotes de bronce. Su cabeza colada es la misma idea
que la de piedra, de cubo, en el mismo astil (`WeaponMeshes.bronze_*`).
Cunden más por su `harvest_multiplier` (1,5), que multiplica la fuerza de cada
golpe:

| Herramienta | Piedra | Bronce |
|---|---|---|
| Hacha (tala y troceo: `TreeFelling.chop_power`) | 18 | 33: los árboles caen en algo más de la mitad de hachazos |
| Pico (rocas: `RockMining.mine_power`) | 16 | 30, y un hoyo un 23 % más ancho en el terreno |
| Pico (vetas) | lo que dé la veta | ×1,5 de mena por golpe |
| Azada | 70 %, 0,5 m | 84 %, 0,75 m |

El pico tiene además un nivel (`ItemData.mining_power`: piedra 1, bronce 2). Cada
veta pide uno (`pick_tier` en las `ore_settings` de `planet_earth.json`, ver
[terrain_materials.md](terrain_materials.md#vetas)); con menos, la veta se desmenuza
en piedra y el juego avisa. La ficha enseña los dos: **Recolección** y **Nivel de
pico**.

### Almacenamientos

El cofre de madera (`wooden_chest`) se fabrica a mano con 12 de madera y 2 pieles.
Seleccionado en la barra, se planta como el banco de trabajo; E junto a él lo abre
al lado del inventario del jugador. Tiene 24 huecos, configurados en su
`StorageTrait`, y guarda su contenido con la partida. El cofre, su vista previa
y los arcones de los poblados comparten la malla de `wooden_chest_visual.gd`,
con tapa curva de duelas, correas cosidas, asas de cuerda y pasador de hueso.

- Clic izquierdo: coger o colocar un montón; derecho: coger la mitad o colocar una unidad.
- Mayús + clic: transferir al otro inventario lo que quepa; el sobrante sigue en origen.
- «Cogerlo todo» deja el cofre abierto aunque quede vacío.
- «Desmontar», cuando está vacío, lo devuelve al inventario. Si no cabe, se suelta al suelo.
- Al cerrar o alejarse se devuelve al origen lo que se tenía en el cursor.

`Storage` e `InventoryPanel` son comunes a futuros cofres, cestas o estanterías;
su capacidad y restricciones cambian mediante recursos. Ver [storage.md](storage.md).

### Mochilas

La mochila de pieles (`hide_backpack`) se fabrica en el banco de trabajo con 6 pieles,
2 tendones y 4 fibras vegetales. Se coloca desde el inventario en la ranura **Espalda**
de la pantalla de personaje (C) y se ve en el personaje y en su muñeco.

Su `InventoryExpansionTrait.extra_slots` aporta 8 huecos sobre los 20 de base. Otros
modelos pueden cambiar ese valor sin otra lógica:

- el macuto de pelo (`skin_backpack`), 12, en el banco de trabajo con 9 pieles,
  3 tendones y 4 fibras;
- la mochila Garra de Oso (`bearpaw_backpack`), 16, en la forja de bronce con
  10 pieles, 4 tendones, 6 fibras y un lingote de bronce.

Estas dos vienen de Meshy; cómo se hacen, en
[character_creation.md](character_creation.md#mochilas-de-meshy).

Todas cuelgan de `Spine2` (`BackEquipment`), pero cuando el torso se inclina
sobre las lumbares la mochila gira con la parte baja de la espalda
(`FOLLOW_LUMBAR`), sobre donde apoya arriba. Así el fondo no se despega de los
riñones en idle ni al correr. El espacio forma parte del
inventario del jugador; al quitar la mochila no se lleva objetos dentro.

Antes de quitarla o cambiarla se valida la capacidad final, contando también el
espacio para devolver la mochila saliente al cerrar el cursor. Se compactan los
montones compatibles cuando hace falta; si todo no cabe, se conserva el equipo y
se avisa. Guardar y cargar conservan por separado la base y el equipo, de modo que
el bono no se acumula al cargar varias veces. Ver [storage.md](storage.md).

### Hoguera

- **Cómo se ve** (`CampfireVisual`):
  - un corro de piedras, el modelo *Stone Fire Pit* de Sebastian Platen, a 1,1 m;
  - cuatro palos en tienda y un tronco atravesado, de *Dry Branches Medium 01*
    de Rico Cilliers;
  - una calcomanía de ceniza que tizna el suelo, por irregular que sea, y que
    encendida enseña las brasas.

  Los dos modelos son de [Poly Haven](https://polyhaven.com), CC0, y están en
  `models/props/campfire/`. La ceniza la hornea `tools/items/bake_campfire_ash.py`.
- **Plantarla:** con la hoguera seleccionada en la barra se ve, translúcida,
  dónde iría. Lo mismo vale para todo lo que se planta (`GroundPlaceableTrait`).
  - **Cómo se asienta** (`GroundFit`): sondea el suelo en el centro y en un corro
    de 0,55 m, ajusta un plano y la inclina con la pendiente, hasta 20°. El
    fuego sigue recto.
  - **Verde o roja:** sale verde si hay menos de 28° de pendiente y menos de
    0,3 m de desnivel debajo, está a menos de 4,5 m, no hay nada plantado a
    menos de 1,5 m y no estás en el agua; si no, sale roja.
  - El clic la planta.
  - **Sobre la cubierta de un barco** cuelga del barco y se mueve con él; su
    colisión no choca con el casco. Al guardar se apunta el id del barco y, al
    cargar, vuelve a colgarse del barco recreado.
- **Abrirla:** E junto a ella la abre en la columna de la derecha. Se cierra
  sola al alejarse.
  - **Combustible:** el hueco de combustible acepta lo que arde. Hay una barra
    con lo que dura la pieza que quema y el tiempo que queda con todo.
  - **Asador:** ocho huecos de una pieza cada uno, con lo que lleva asado.
  - **Encender / Apagar:** enciende si hay combustible y se apaga sola al
    acabarse. Con temporal y al raso, gasta un 60 % más deprisa.
  - **Recoger lo asado:** pasa al inventario lo que ya no se asa más.
  - **Desmontar:** apagada y vacía, vuelve al inventario.
- **Encendida:**
  - **Asa:** lo que hay en el asador se va asando.
  - **Calor:** a pie de fuego da hasta 18 °C de más, que se apagan del todo a
    6 m (`SurvivalNeeds`).
  - **Secado:** lo mojado se seca antes.
  - **Luz:** a menos de 9 m alumbra, y la oscuridad no quita cordura.
- **Partida:** se guarda con la partida, con lo que tiene dentro y el fuego.

## Herramientas

```sh
# Mallas, escenas e iconos (renderiza: sin --headless)
godot --path . --script res://tools/combat/bake_weapons.gd -- --only=seax,survival --background
# Solo los materiales de caza y la fibra
godot --path . --script res://tools/combat/bake_weapons.gd -- --only=bone,sinew,antler,boar_tusk,ivory,horn,plant_fiber --background
# Los dos bancos, las siete herramientas y sus iconos
godot --path . --script res://tools/combat/bake_weapons.gd -- --only=stone_axe_01,stone_pickaxe_01,stone_hammer_01,stone_hoe_01,bronze_axe,bronze_pickaxe,bronze_hoe,stone_workbench,bronze_forge --background
# Lo de la Edad del bronce: herramientas, espada, lingote e iconos del horno y la forja
godot --path . --script res://tools/combat/bake_weapons.gd -- --only=bronze_axe,bronze_pickaxe,bronze_hoe,bronze_sword,bronze_ingot,smelting_furnace,bronze_forge --background
# Nombres, grupos, rasgos y objetos nuevos del catálogo
godot --headless --path . --script res://tools/items/update_item_catalog.gd
godot --headless --editor --quit --path .   # importa
```

Las mallas están en `SurvivalMeshes`, la hoguera en `scenes/world/campfire.tscn`
(`Campfire`) y el banco en `scenes/world/stone_workbench.tscn` (`Workstation`). Los
iconos de la hoguera y del banco salen de las mallas sencillas de `SurvivalMeshes`.
`tests/world/placeables_review.tscn` planta tres hogueras encendidas, tres bancos,
dos hornos (uno encendido) y una forja en un suelo de prueba (llano, una ladera de
15° y baches), para ver cómo asientan. El horno está en
`scenes/world/smelting_furnace.tscn` (`Furnace`) y la forja en
`scenes/world/bronze_forge.tscn` (`Workstation` con `ForgeVisual`); sus iconos salen de
`SurvivalMeshes.smelting_furnace` y `bronze_forge`. `tests/items/test_furnace.tscn`
prueba el horno: lo que admite, fundir con carbón y con madera, varias tandas, esperar
con la salida llena, guardar y cargar, y su panel.
`tests/items/test_recipes.tscn` prueba el recetario, la ventana de fabricar con
el menú de cada sitio y lo de la Edad del bronce (dónde se hace cada cosa, lo que
cunde cada herramienta y las vetas que pide cada pico):

```sh
godot --path . res://tests/world/placeables_review.tscn [-- --capture=<carpeta>]
godot --headless --path . res://tests/items/test_recipes.tscn
godot --headless --path . res://tests/items/test_furnace.tscn
```
