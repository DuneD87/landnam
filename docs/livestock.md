# Ganadería

El ganado es una inversión, como el campo. Una vaca o una cabra comprada da leche cada día que come y
bebe. Un ternero, más barato, se hace vaca. Con un toro o un macho cabrío cerca, las hembras paren, y
el rebaño crece hasta llenar el cercado. Al final, todos se pueden sacrificar por su carne y su piel.

Por defecto nada se muere. El animal sin comida o sin agua no da leche ni crece, pero espera a que se le
atienda. La regla dura está en `FarmingRules` (docs/farming.md).

## Comprarlos

El granjero de los poblados (el del huerto, `SettlementTrade.STOCK[&"garden"]`) vende a veces animales:

| Animal | `id` | Valor | Cuántos y con qué probabilidad al día |
|---|---|---|---|
| Cabra | `goat` | 30 | 1-2, 50 % |
| Ternero | `calf` | 35 | 1, 35 % |
| Vaca | `cow` | 70 | 1, 25 % |
| Macho cabrío | `buck` | 25 | 1, 25 % |
| Toro | `bull` | 60 | 1, 15 % |
| Yegua | `mare` | 110 | 1, 20 % |
| Semental | `stallion` | 120 | 1, 12 % |
| Potro | `foal` | 50 | 1, 20 % |

Los caballos se ensillan y se montan: docs/horses.md.

El cabrito (`kid`) no se vende: solo nace.

Son objetos con `LivestockTrait`, con el icono del modelo de la fauna (`tools/combat/bake_weapons.gd`,
`LIVESTOCK`). No llegan a quedarse en el inventario:

- Al cerrar el trato, `VillagerChat` se los pasa a `Livestock.receive` y el animal sale junto al
  jugador, siguiéndolo.
- Si uno entra en el inventario por otro camino (la consola: `give goat`), `Livestock` lo saca de allí y
  sale el animal.

## El animal

`FarmAnimal` (`scripts/livestock/farm_animal.gd`) es el modelo de la fauna (el de `SettlementAnimal`, sin
IA) con el cuerpo de las mascotas (`CompanionBody`): anda sobre el planeta, busca camino, no se cae por
un borde, nada y va a bordo de un barco. Lo que cambia por especie está en `FarmAnimal.SPECIES`: clips,
velocidades, cápsula, apetito, leche, sitio en el cercado y cría.

El toro es el búfalo de la fauna (`scenes/animals/Buffalo.tscn`). El macho cabrío y el cabrito son la
cabra: el macho, a escala 1,15 y más oscuro; el cabrito, a 0,6 y más claro (el tinte está en
`SettlementAnimal.SPECIES`, y la escala en `FarmAnimal.SPECIES`).

**Seguir y esperar.**

- **Siguiendo**, anda tras el jugador y corre si se queda atrás. A más de 45 m, aparece detrás de él.
- **Esperando**, pasea despacio a menos de 4 m de su sitio. Si espera dentro de un cercado (ver «La
  cerca»), pasea por todo el cercado. La cabra a veces se tumba.
- **Cada uno en su hueco.** Entre ellos no chocan (como las mascotas), así que se apartan solos:
  - al pasear, de 10 sitios al azar elige el más lejos de los otros y de adonde van ellos; le basta uno
    con 1 m de holgura entre los cuerpos (`FarmAnimal._next_stroll`, `SPACING`);
  - andando, se aparta de los que tiene cerca (`_apart`);
  - quieto, si otro se le ha metido encima (los cuerpos a menos de 0,25 m), se va uno de los dos a otro
    hueco: el de pie antes que el tumbado (`_must_make_room`).
- A más de 120 m del jugador no se mueve: allí no hay colisión del terreno.

**Comer y beber.** Lleva la comida y el agua en días de reserva, hasta 1,5:

- Gasta un día de cada por día de juego.
- **Pasto:** quieto y en tierra, pasta (cuatro días de comida por día). En invierno no hay pasto: con
  frío (`Seasons.chill`) por encima de 0,55 hay que darle de comer.
- **De la mano:** clic con cebada o habas en la barra, mirándolo (`LivestockActions.FEED`). Cada bocado
  da medio día; a la vaca, que come el doble, un cuarto.
- **Agua:** clic con el odre en la barra, mirándolo (un trago del jugador da medio día; a la vaca, un
  cuarto).
- **Bebederos:** con sed (menos de 0,6 días), bebe del que tenga al lado. Si espera, va andando al que
  tenga agua a menos de 20 m de su sitio. Cada trago del bebedero le da medio día (a la vaca, un
  cuarto): al día, la vaca bebe 4 tragos y la cabra 2. Lo llenan el jugador con el odre, el aguador y la
  lluvia (con lluvia fuerte se llena en unos 40 s), esta solo cerca del jugador.
- **Pesebre:** con hambre (menos de 0,6 días) y sin pasto, o casi sin comida, come cebada y habas del
  pesebre que tenga al lado. Si espera, va andando al que tenga comida a menos de 20 m de su sitio. Ver
  «El pesebre».

Lejos del jugador, sin moverse, pasta igual, y bebe y come de lo que tenga cerca de su sitio.

**Contento.** Con comida y agua (más de cero de cada) está contento. Solo así:

- La ubre se llena: la vaca, un cubo al día; la cabra, el 40 %. Guarda como mucho día y medio.
- La cría crece: el ternero en 4 días contento, el cabrito en 3 (cambia de modelo). El ternero
  comprado se hace vaca; el nacido, vaca o toro al azar, y el cabrito, cabra o macho cabrío.
- La hembra cría (ver «La cría»).

## La cría

La vaca cría con el toro y la cabra con el macho cabrío (`FarmAnimal.SPECIES`: `mate`, `young`). Cada
5 s, la hembra (`FarmAnimal._try_mate`) se queda preñada si se cumple todo esto:

- ella está contenta, no está preñada ni descansando;
- un macho de su pareja, contento, está a menos de 15 m (`MATE_REACH`) o en su mismo cercado
  (`Livestock.find_mate`);
- queda sitio para la cría (`Livestock.room_left`).

| | Preñez (días contenta) | Descanso tras parir | Cría |
|---|---|---|---|
| Vaca | 5 | 4 | ternero |
| Cabra | 3 | 3 | cabrito |

La preñez solo avanza los días que está contenta. Al cumplirse pare (`Livestock.born`): la cría sale a
su lado, sigue al jugador o espera en el mismo sitio que la madre, y un aviso lo dice si el jugador está
a menos de 60 m.

**El sitio.** Cada animal ocupa unos m² (`room`): vaca 12, toro 14, ternero 6, cabra y macho cabrío 5,
cabrito 2.

- En un cercado, caben tantos como mida: si la suma de lo que ocupan los de dentro, más las crías que
  esperan las preñadas, deja menos de lo que ocupa la cría, no se preña.
- Fuera de un cercado, la cuenta es la misma con 60 m² (`FREE_ROOM`) y los animales a menos de 20 m.
- Nunca más de 48 animales (`MAX_ANIMALS`), contando las crías por nacer.

Así el rebaño crece hasta llenar el cercado; para que crezca más, hay que agrandarlo, hacer otro o
sacrificar.

## El jugador

Mirando al animal:

| Con | Qué hace |
|---|---|
| **E** | Que te siga o que se quede ahí, con cómo está: comida, agua, leche (o lo crecido) y, la hembra, la cría: preñada (cuánto), descansando, sin macho cerca o sin sitio |
| **E** con un cuchillo en la mano (`SkinningTrait`) | Lo sacrifica si se repite antes de 3 s |
| Clic con el **cubo** | Lo ordeña: lo que tenga la ubre, hasta llenar el cubo |
| Clic con **cebada** o **habas** | Come una |
| Clic con el **odre** | Bebe un trago |

Al sacrificarlo sale la fauna de su especie (`scenes/animals/Cow.tscn`, `Calf.tscn`, `Goat.tscn`,
`Buffalo.tscn`), que
muere ahí mismo. Su cadáver dura 15 minutos y se despelleja como el cazado (docs/items.md: carne, piel,
hueso).

## La cerca

Con el martillo, **B → Cercas** (`FenceBuildPanel`) tiene dos pestañas:

- **Cerca de varas** (`BuildingSystem.pick_fence(&"fence")`): postes clavados con tres varas atadas entre
  ellos. El clic sobre el suelo clava un poste:
  - El primero empieza una cerca.
  - Los siguientes, a entre 1 y 3 m del último (`FenceMesh.MIN_SPAN`, `MAX_SPAN`), la siguen con sus
    varas. Un tramo sube o baja como mucho 1,2 m.
  - El clic sobre el primer poste (con tres o más) cierra el cercado y dice lo que mide.
  - El clic sobre la punta de una cerca abierta la sigue desde ahí.
  - Solo en el terreno, no muy empinado (40°) y a más de 0,8 m de otro poste. Alejarse más de 25 m de la
    punta la deja; el siguiente clic empieza otra.
- **Portillo** (`&"fence_gate"`): el clic sobre un tramo de varas lo cambia por una hoja de tablas con
  bisagras de cuero. **E** la abre hacia el lado contrario del que empuja y la cierra (`FenceGate`).

Un fantasma enseña dónde irá el poste y sus varas, verde si se puede y rojo si no. El clic que no se
puede dice por qué. **H** pasa a quitar: el clic sobre un poste o un tramo lo quita y devuelve lo que
costó. Quitar un poste o un tramo de un cercado lo abre por ahí; de una cerca abierta, la parte en dos.

| Parte | Cuesta |
|---|---|
| Poste | 1 de madera |
| Tramo de varas | 3 ramas y 1 de fibra vegetal |
| Portillo | 3 de madera y 1 piel (devuelve las varas del tramo) |

Con `freebuild` no cuesta ni devuelve nada.

**Cómo es** (`Fence`, `scenes/world/fence.tscn`): una fila de postes (los pies en el suelo, en el marco
de la cerca) que cuelga del planeta y se guarda con él (`save_category "planet"`). Cada poste va derecho
según la vertical del planeta en su sitio; las varas van de poste a poste a 0,35, 0,75 y 1,15 m del
suelo, algo combadas. La geometría es de `FenceMesh`.

**Choca con todo** (capa `WORLD`): un poste es un cilindro y cada tramo una caja de 1,3 m de alto que
baja 0,4 m bajo el suelo. El ganado no sale de un cercado salvo por un portillo abierto. El jugador
tampoco pasa: salta o trepa, o usa el portillo.

**El cercado.** `Fence.contains` mira si un sitio está dentro del polígono de los postes, y
`Fence.pen_at` busca el cercado de un sitio. El animal que espera dentro pasea por sitios al azar del
cercado, a más de su largo de la cerca (`Fence.random_inside`).

## El pesebre

El **pesebre** (`manger`) se hace en el banco de piedra con 6 de madera, 6 ramas y 2 de fibra. Se planta
en el suelo como el bebedero. Es un `Storage` de 6 huecos que solo admite cebada y habas
(`MangerInventoryRules`); E lo abre para echárselas.

El ganado que espera a menos de 20 m va a él cuando tiene hambre y no hay pasto (el invierno), o casi
sin comida. Come un bocado tras otro hasta llenarse (`FarmAnimal._consume`). Lejos del jugador come
igual, sin moverse.

## El cubo y la leche

El **cubo de madera** (`wooden_bucket`) se hace en el banco de piedra con 4 de madera y una piel.

- Lleva un líquido (`Liquids`: por ahora la leche) en una parte de 0 a 1, que es de cada cubo
  (`InventoryItem.state`, `LiquidContainerTrait`).
- El hueco del inventario enseña el %, y la ficha, el contenido.
- Con algo dentro no se apila, y se guarda con el inventario.
- Ordeñando se llena primero el cubo que ya lleva leche a medias, luego uno vacío.
- Con el cubo en la barra y sin mirar a un animal, el clic bebe un trago: el 10 % del cubo. Un trago de
  leche quita un 8 % de sed y un 5 % de hambre, y da un punto de vida.

## Guardar

`Livestock` cuelga de `SettlementManager`, como las mascotas. Se guarda en la categoría `"npc"`, y por
cada animal guarda:

- dónde está (marco del terreno) y hacia dónde mira;
- la especie;
- si sigue o espera, y dónde;
- la comida, el agua, la ubre y lo crecido;
- la cría: en qué se hará (`adult`), lo que lleva preñada y lo que le queda de descanso;
- los días que lleva sin comer o sin beber.

Al cargar, salen cuando el jugador pisa suelo.

## Reglas y consola

| `FarmingRules` | Por defecto | Qué hace |
|---|---|---|
| `livestock_speed` | 1,0 | Lo rápido que pasa todo: comer, beber, la leche, crecer y la preñez |
| `starve_kills` | no | `starve_days` (4) días seguidos sin comer o sin beber lo matan (queda su cadáver) |

`farm speed <0.1-100>` cambia también `livestock_speed`, solo en la sesión.

## Comprobaciones

`tests/world/test_livestock.tscn` prueba, sin mundo:

- la cerca: cerrarla, lo de dentro y lo que mide, pasear por dentro, apuntar postes y tramos, el
  portillo, guardarse, y quitar postes y tramos (abrir el cercado, partir una cerca);
- el pesebre: lo que admite y que el animal coma de él;

- los objetos, sus iconos y que el granjero los vende;
- el cubo: llenarlo, beberlo y guardarlo;
- comer, beber y la leche, y lo blando por defecto;
- que el ternero crezca;
- que el animal se guarde;
- la cría: preñarse con el macho cerca, parir, la cría que será hembra o macho, el descanso, y que en un
  cercado sin sitio no se preñe;
- que los que están unos dentro de otros se separen, y adónde se van.

```
godot --headless --path . --audio-driver Dummy res://tests/world/test_livestock.tscn
```

Lo que se ve (andar, seguir, ordeñar, sacrificar, la cerca y su fantasma, el portillo), en juego.

## Limitaciones

- Lo que lleva un cubo va con él entre huecos y cofres (se mueve el mismo objeto, y los inventarios
  guardan `InventoryItem.state`), pero se pierde si se suelta al suelo o se da a un aldeano.
- Con varios cubos en el inventario, la barra usa el primero que sirve.
- Las varas van en línea recta de poste a poste: si el suelo sube entre dos postes, las de abajo pueden
  meterse en él. La colisión, que baja bajo el suelo, no deja hueco.
- Siguiendo al jugador, un animal encerrado que se atasca contra la cerca aparece junto a él, como las
  mascotas. Esperando no sale.
- El cadáver del cabrito sacrificado es el de una cabra entera (la fauna no tiene cabrito).
- Pendiente (fase 2): el Pastor.
